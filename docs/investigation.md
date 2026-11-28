# Investigation: why the first build failed reconciliation in all 35 months

Reproduce it with:

```bash
make investigate
# or: dbt run --vars '{include_manual_corrections: false}' && python scripts/recon_report.py
```

## 1. Symptom

The first version of the pipeline was built only from the ERP movement feed. The reconciliation gate failed:

```
0 of 35 closed months identical to the legacy system.
1,193 of 6,300 rows: quantity_mismatch
```

Every closed month was off, in both directions. On a few months the total difference was small (€217 in 2024-09), so a check on totals alone would have let them through.

## 2. Narrowing it down

**Quantities or prices?** Every mismatched row had the status `quantity_mismatch`, and none had `value_mismatch` with a matching quantity. Prices and valuation logic were therefore fine; the stock levels themselves differed.

**Which direction?** In every mismatched row the legacy closing quantity was **higher** than the new one. The legacy system had stock additions that the ERP feed did not contain.

**When did it start?** The number of mismatched item × warehouse rows per month grew in steps and then stopped:

| Month | Mismatched rows |
|---|---|
| 2022-01 | 3 |
| 2022-06 | 15 |
| 2023-01 | 31 |
| 2023-06 | 40 |
| 2023-10 | **48** |
| 2023-11 → 2024-11 | 48 (no new ones) |

A curve like this points to individual events before November 2023, not a logic error. A logic error would hit new rows every month.

**Why are months after October 2023 still wrong?** Closing stock is a running total. A quantity missing in March 2022 is still missing in every later month, and because prices change, the value difference changes every month too. The error is old, but it shows up as fresh differences in current months.

## 3. Root cause

The legacy history table contained **60 rows that someone had inserted by hand**: stocktake corrections dated 2022-01-15 to 2023-10-06, spread over exactly **48** item × warehouse combinations, which matches the number of mismatched rows. These rows were never part of the ERP feed, so a pipeline built only from the source system could not see them.

## 4. Fix and decision

The manual rows are business-valid: they record real physical stock counts. Leaving them out would mean the new system reports a different stock history than the one already booked in the general ledger.

- The rows were landed as their own source, `raw.manual_corrections`. They are kept separate from ERP movements so they can be audited.
- `int_inventory_movements` unions them in, tagged `source_system = 'legacy_manual'`.
- The var `include_manual_corrections` makes the decision explicit and reversible.

Result after the fix: **35 of 35 closed months match, all 6,300 rows**, each within €0.01 per row.

## 5. What this changed in the process

- **Compare rows, not totals.** Several months had small net differences that a total-only check could have accepted.
- **Classify every mismatch** (quantity, value, or missing on either side). The status column cut the search from "something is wrong" to "stock quantities are missing on the new side" in one query.
- **Make the reconciliation a failing test, not a report.** A report can be ignored, but a failing CI build cannot.
- **Ask where history was edited by hand.** Data that exists only in the old system has to be identified before migration, not after.
