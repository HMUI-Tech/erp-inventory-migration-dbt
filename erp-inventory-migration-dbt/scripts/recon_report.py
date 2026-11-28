"""Print the go-live reconciliation report (one line per closed month)."""
import sys
import duckdb

con = duckdb.connect(sys.argv[1] if len(sys.argv) > 1 else "data/warehouse.duckdb", read_only=True)
rows = con.sql("""
    select strftime(month, '%Y-%m'), rows_compared, rows_mismatched,
           legacy_total, new_total, total_diff, month_status
    from recon.recon_monthly_summary order by month
""").fetchall()

print(f"{'month':<8} {'rows':>5} {'diff rows':>9} {'legacy EUR':>14} {'new EUR':>14} {'diff EUR':>12}  status")
for m, n, bad, leg, new, diff, status in rows:
    print(f"{m:<8} {n:>5} {bad:>9} {leg:>14,.2f} {new:>14,.2f} {diff:>12,.2f}  {status}")

ok = sum(r[6] == "MATCH" for r in rows)
print(f"\n{ok} of {len(rows)} closed months identical to the legacy system.")
sys.exit(0 if ok == len(rows) else 1)
