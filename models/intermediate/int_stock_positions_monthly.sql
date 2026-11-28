-- Closing quantity per item, warehouse and month.
-- A dense month grid is needed: an item without movements in a month still has stock
-- (and its value changes when the price changes).
with month_spine as (
    select distinct price_month as month from {{ ref('stg_erp__item_prices') }}
),

item_warehouse as (
    select distinct item_id, warehouse_id from {{ ref('int_inventory_movements') }}
),

grid as (
    select iw.item_id, iw.warehouse_id, m.month
    from item_warehouse iw
    cross join month_spine m
),

net_by_month as (
    select
        item_id,
        warehouse_id,
        cast({{ dbt.date_trunc('month', 'movement_date') }} as date) as month,
        sum(quantity) as net_quantity
    from {{ ref('int_inventory_movements') }}
    group by 1, 2, 3
)

select
    g.item_id,
    g.warehouse_id,
    g.month,
    coalesce(n.net_quantity, 0) as net_quantity,
    sum(coalesce(n.net_quantity, 0)) over (
        partition by g.item_id, g.warehouse_id
        order by g.month
        rows between unbounded preceding and current row
    ) as closing_quantity
from grid g
left join net_by_month n
    on  n.item_id = g.item_id
    and n.warehouse_id = g.warehouse_id
    and n.month = g.month
