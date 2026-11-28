"""Generate synthetic ERP inventory data and a 'legacy system' export.

Scenario: a construction-materials distributor with three warehouses.
The legacy pipeline computed monthly stock-value changes. We rebuild it in dbt
and must prove the new numbers match the legacy export for every closed month.

Outputs (all deterministic, seed=42):
  raw.items, raw.warehouses, raw.stock_movements, raw.item_prices,
  raw.manual_corrections   -> loaded into DuckDB (the "Bronze" layer)
  legacy.stock_change_export -> what the old system reported (closed months only)

The legacy export is computed here in pandas, independently of the dbt SQL,
so the reconciliation compares two separate implementations.
"""
import argparse
from pathlib import Path

import duckdb
import numpy as np
import pandas as pd

SEED = 42
START = pd.Timestamp("2022-01-01")
END = pd.Timestamp("2024-12-31")          # data runs into an open month
LAST_CLOSED_MONTH = pd.Timestamp("2024-11-01")
CORRECTION_CUTOFF = pd.Timestamp("2023-11-01")  # manual rows only before this

CATEGORIES = {
    "Cement & Mortar": ("bag", 6.5),
    "Rebar & Steel": ("t", 780.0),
    "Timber": ("m3", 410.0),
    "Insulation": ("m2", 14.0),
    "Pipes & Drainage": ("m", 9.5),
    "Tiles": ("m2", 28.0),
}
WAREHOUSES = [("WH01", "Schweinfurt"), ("WH02", "Wuerzburg"), ("WH03", "Bamberg")]


def build(rng: np.random.Generator):
    items = []
    for cat, (unit, base) in CATEGORIES.items():
        for i in range(10):
            items.append({
                "item_id": f"{cat[:3].upper()}-{i + 1:03d}",
                "item_name": f"{cat} item {i + 1}",
                "category": cat,
                "unit": unit,
                "base_price": round(base * rng.uniform(0.6, 1.6), 2),
            })
    items = pd.DataFrame(items)
    warehouses = pd.DataFrame(WAREHOUSES, columns=["warehouse_id", "city"])

    # Month-end unit prices with a small random drift
    months = pd.date_range(START, END, freq="MS")
    prices = []
    for it in items.itertuples():
        p = it.base_price
        for m in months:
            p = max(0.5, p * (1 + rng.normal(0.004, 0.02)))
            prices.append({"item_id": it.item_id, "price_month": m.date(), "unit_price": round(p, 4)})
    prices = pd.DataFrame(prices)

    # Weekly movements per item x warehouse, never letting stock go negative
    weeks = pd.date_range(START, END, freq="W-MON")
    moves, mid = [], 0
    for it in items.itertuples():
        for wh, _ in WAREHOUSES:
            stock = float(rng.integers(50, 300))
            mid += 1
            moves.append((mid, it.item_id, wh, START.date(), "OPENING", stock))
            for w in weeks:
                d = (w + pd.Timedelta(days=int(rng.integers(0, 5)))).date()
                if rng.random() < 0.55:
                    q = float(rng.integers(10, 120))
                    stock += q
                    mid += 1
                    moves.append((mid, it.item_id, wh, d, "RECEIPT", q))
                if rng.random() < 0.65 and stock > 0:
                    q = float(min(stock, rng.integers(5, 110)))
                    stock -= q
                    mid += 1
                    moves.append((mid, it.item_id, wh, d, "ISSUE", -q))
    moves = pd.DataFrame(moves, columns=["movement_id", "item_id", "warehouse_id",
                                         "movement_date", "movement_type", "quantity"])
    moves = moves[pd.to_datetime(moves.movement_date) <= END]

    # Manual inventory corrections inserted directly into the legacy history table
    # (stocktake differences). They are NOT in the ERP movement feed.
    corr_days = pd.date_range(START, CORRECTION_CUTOFF - pd.Timedelta(days=1), freq="D")
    corr = pd.DataFrame({
        "correction_id": range(1, 61),
        "item_id": rng.choice(items.item_id, 60),
        "warehouse_id": rng.choice([w for w, _ in WAREHOUSES], 60),
        "correction_date": pd.to_datetime(rng.choice(corr_days, 60)).date,
        "quantity": rng.integers(5, 60, 60).astype(float),
        "reason": "stocktake difference (manual entry)",
    })
    return items, warehouses, prices, moves, corr


def legacy_export(items, prices, moves, corr):
    """Independent re-implementation of the old system's monthly stock change."""
    all_moves = pd.concat([
        moves[["item_id", "warehouse_id", "movement_date", "quantity"]],
        corr.rename(columns={"correction_date": "movement_date"})[
            ["item_id", "warehouse_id", "movement_date", "quantity"]],
    ])
    all_moves["month"] = pd.to_datetime(all_moves.movement_date).dt.to_period("M").dt.to_timestamp()
    net = all_moves.groupby(["item_id", "warehouse_id", "month"]).quantity.sum()

    months = pd.date_range(START, LAST_CLOSED_MONTH, freq="MS")
    keys = all_moves[["item_id", "warehouse_id"]].drop_duplicates()
    grid = keys.merge(pd.DataFrame({"month": months}), how="cross")
    grid["net_qty"] = grid.set_index(["item_id", "warehouse_id", "month"]).index.map(net).fillna(0).values
    grid = grid.sort_values(["item_id", "warehouse_id", "month"])
    grid["closing_qty"] = grid.groupby(["item_id", "warehouse_id"]).net_qty.cumsum()

    p = prices.copy()
    p["month"] = pd.to_datetime(p.price_month)
    grid = grid.merge(p[["item_id", "month", "unit_price"]], on=["item_id", "month"])
    grid["closing_value"] = grid.closing_qty * grid.unit_price
    grid["prev_value"] = grid.groupby(["item_id", "warehouse_id"]).closing_value.shift(1).fillna(0)
    grid["stock_change"] = grid.closing_value - grid.prev_value

    out = grid[["month", "warehouse_id", "item_id", "closing_qty", "closing_value", "stock_change"]].copy()
    out["month"] = out.month.dt.date
    out[["closing_value", "stock_change"]] = out[["closing_value", "stock_change"]].round(2)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", default="data/warehouse.duckdb")
    args = ap.parse_args()
    Path(args.db).parent.mkdir(parents=True, exist_ok=True)

    rng = np.random.default_rng(SEED)
    items, warehouses, prices, moves, corr = build(rng)
    legacy = legacy_export(items, prices, moves, corr)

    con = duckdb.connect(args.db)
    con.execute("create schema if not exists raw; create schema if not exists legacy;")
    for name, df in [("items", items), ("warehouses", warehouses), ("item_prices", prices),
                     ("stock_movements", moves), ("manual_corrections", corr)]:
        con.register("df", df)
        con.execute(f"create or replace table raw.{name} as select * from df")
    con.register("df", legacy)
    con.execute("create or replace table legacy.stock_change_export as select * from df")
    con.close()

    print(f"items={len(items)} movements={len(moves)} corrections={len(corr)} "
          f"legacy_rows={len(legacy)} -> {args.db}")


if __name__ == "__main__":
    main()
