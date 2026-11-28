-- Month-end stock value and month-over-month change per item and warehouse.
-- Stock is valued at the month-end unit price.
with valued as (
    select
        p.month,
        p.warehouse_id,
        p.item_id,
        p.closing_quantity,
        pr.unit_price,
        p.closing_quantity * pr.unit_price as closing_value
    from {{ ref('int_stock_positions_monthly') }} p
    join {{ ref('stg_erp__item_prices') }} pr
        on  pr.item_id = p.item_id
        and pr.price_month = p.month
)

select
    month,
    warehouse_id,
    item_id,
    closing_quantity,
    unit_price,
    round(closing_value, 2) as closing_value,
    round(
        closing_value - coalesce(lag(closing_value) over (
            partition by item_id, warehouse_id order by month
        ), 0),
        2
    ) as stock_change,
    -- 0/1 flag instead of a boolean: T-SQL (Fabric Warehouse) has no boolean column type.
    case when month <= cast('{{ var("last_closed_month") }}' as date) then 1 else 0 end as is_closed_month
from valued
