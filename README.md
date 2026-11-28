# ERP Inventory Migration with dbt: proving the new pipeline matches the old one

![dbt CI](https://github.com/HMUI-Tech/erp-inventory-migration-dbt/actions/workflows/ci.yml/badge.svg)

A legacy pipeline calculates the **monthly stock-value change** (German: *Bestandsveränderung*) for a construction-materials distributor with three warehouses. Finance books that number every month. This project rebuilds the pipeline in dbt using a medallion layout and **proves, row by row, that the new numbers match the old system for every closed month** before go-live.

All data is synthetic. The scenario is modelled on real migration work on Microsoft Fabric.

```
$ make demo
...
Done. PASS=31 WARN=0 ERROR=0 SKIP=0
month     rows diff rows     legacy EUR        new EUR     diff EUR  status
2022-01    180         0   7,730,421.16   7,730,421.19         0.03  MATCH
...
2024-11    180         0    -278,171.07    -278,171.07         0.00  MATCH

35 of 35 closed months identical to the legacy system.
```

## Why this is hard

Migrating a finance pipeline is easy to get almost right. "Almost" is not acceptable when the output becomes a journal entry. The main risks are:

- **History that only lived in the old system.** Rows that someone inserted by hand never show up in the source feed.
- **Cumulative errors.** Closing stock is a running total, so one missing row breaks every month after it, not only the month it belongs to.
- **Totals that hide errors.** Two wrong rows can cancel out, which is why the comparison works row by row and not only on totals.

The first build of this pipeline failed reconciliation in all 35 months. **[docs/investigation.md](docs/investigation.md)** explains how the cause was traced and fixed. Run `make investigate` to reproduce it.

## Architecture

```mermaid
flowchart LR
    subgraph Bronze["Bronze (raw)"]
        A[items]
        B[warehouses]
        C[item_prices]
        D[stock_movements]
        E[manual_corrections]
    end
    subgraph Silver["Silver"]
        S[stg_erp__*<br/>typed + tested]
        I1[int_inventory_movements<br/>ERP feed + manual history]
        I2[int_stock_positions_monthly<br/>dense month grid, running total]
    end
    subgraph Gold["Gold"]
        F[fct_stock_value_change<br/>month x warehouse x item]
        J[fct_stock_change_journal<br/>balanced GL entries]
    end
    subgraph Recon["Reconciliation gate"]
        L[(legacy export)]
        R[recon_stock_change_vs_legacy<br/>row-for-row status]
        M[recon_monthly_summary<br/>MATCH / MISMATCH]
    end
    A & B & C & D & E --> S --> I1 --> I2 --> F --> J
    F --> R
    L --> R --> M
```

| Layer | Models | What happens |
|---|---|---|
| Staging | `stg_erp__*` | Cast types, rename columns, and test keys and relationships |
| Intermediate | `int_inventory_movements` | Combine the ERP movements with the manual history rows (controlled by a var) |
| | `int_stock_positions_monthly` | Build a dense item × warehouse × month grid so months without movements still carry stock, then compute a running closing quantity |
| Marts | `fct_stock_value_change` | Value stock at the month-end price and compute the month-over-month change |
| | `fct_stock_change_journal` | Post the change as a balanced two-line journal entry per warehouse and month |
| Reconciliation | `recon_stock_change_vs_legacy` | Full outer join against the legacy export. Each row gets one status: `match`, `quantity_mismatch`, `value_mismatch`, `missing_in_new` or `missing_in_legacy` |
| | `recon_monthly_summary` | The go-live gate: one line per closed month |

## Quality gates (all run in CI)

| Test | Catches |
|---|---|
| `recon_status` accepted values = `match` | Any closed-month row that differs from legacy by more than €0.01 **fails the build** |
| `assert_journal_is_balanced` | Debits ≠ credits in any month |
| `assert_journal_ties_to_fact` | Journal amount ≠ the fact table's net change |
| `assert_no_negative_stock` | Missing or duplicated movements |
| `unique_combination` (custom generic test) | Grain violations, for example a duplicated item × month row |
| `relationships`, `accepted_values`, `unique`, `not_null` | Broken keys and unexpected movement types |

The legacy export is produced by a **separate pandas implementation** (`scripts/generate_data.py`), not by the dbt SQL. The reconciliation therefore compares two independent pieces of code, not one query with itself.

## Run it

Requires Python 3.10+. No cloud account is needed: it runs locally on DuckDB.

```bash
pip install -r requirements.txt
make demo          # generate data → dbt build (31 models and tests) → reconciliation report
make investigate   # rebuild WITHOUT the manual history rows and watch the gate fail
```

Without `make` (for example on Windows):

```bash
python scripts/generate_data.py
dbt build
python scripts/recon_report.py
```

### Running on Microsoft Fabric

`profiles.yml` contains a `fabric` target (Fabric Warehouse, service principal auth, secrets from environment variables such as Key Vault-backed pipeline variables). The SQL avoids DuckDB-only features: it uses `dbt.date_trunc`, standard window functions, and integer flags instead of booleans. CI only tests the DuckDB target. Running on Fabric requires a workspace, `pip install dbt-fabric`, and loading the Bronze tables into the warehouse first.

```bash
dbt build --target fabric
```

## Configuration

| Var | Default | Purpose |
|---|---|---|
| `last_closed_month` | `2024-11-01` | Months up to and including this one must reconcile; later months are still open |
| `include_manual_corrections` | `true` | Include the legacy-only manual history rows |
| `inventory_account` / `stock_change_account` | `1400` / `4800` | GL accounts (placeholders; set them to the client's chart of accounts) |
| `recon_tolerance` | `0.01` | Allowed difference per row in EUR |

## What I would add in production

- **Incremental models** for `fct_stock_value_change`: reprocess only open months, with a lookback window for late postings.
- **Snapshot of each closed month** so a closed period can never change silently. A change should be an explicit correction, not a rerun.
- **Load log** (run id, row counts, status) written by the orchestrating pipeline, plus alerting when the reconciliation fails.
- **Branch-to-environment deployment** (develop → Dev workspace, main → Prod) with the reconciliation as a required check before merge.

## Project layout

```
models/
  staging/          sources + typed staging views + tests
  intermediate/     movement union, monthly positions
  marts/            stock value change, GL journal
  reconciliation/   row-level comparison, monthly go-live gate
macros/             schema naming, custom generic test
tests/              singular business-rule tests
scripts/            synthetic data + legacy implementation, report
docs/               investigation write-up
```
