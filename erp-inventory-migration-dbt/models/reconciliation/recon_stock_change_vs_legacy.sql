-- Row-for-row comparison of the new pipeline against the legacy export,
-- for closed months only. Every row gets a status.
{% set tol = var('recon_tolerance') %}

with new as (
    select month, warehouse_id, item_id, closing_quantity, closing_value, stock_change
    from {{ ref('fct_stock_value_change') }}
    where is_closed_month = 1
),

legacy as (
    select
        cast(month as date)                     as month,
        cast(warehouse_id as varchar)           as warehouse_id,
        cast(item_id as varchar)                as item_id,
        cast(closing_qty as decimal(18, 3))     as closing_quantity,
        cast(closing_value as decimal(18, 2))   as closing_value,
        cast(stock_change as decimal(18, 2))    as stock_change
    from {{ source('legacy', 'stock_change_export') }}
)

select
    coalesce(n.month, l.month)               as month,
    coalesce(n.warehouse_id, l.warehouse_id) as warehouse_id,
    coalesce(n.item_id, l.item_id)           as item_id,
    l.closing_quantity as legacy_closing_quantity,
    n.closing_quantity as new_closing_quantity,
    l.stock_change     as legacy_stock_change,
    n.stock_change     as new_stock_change,
    coalesce(n.stock_change, 0) - coalesce(l.stock_change, 0) as stock_change_diff,
    case
        when l.item_id is null then 'missing_in_legacy'
        when n.item_id is null then 'missing_in_new'
        when n.closing_quantity <> l.closing_quantity then 'quantity_mismatch'
        when abs(n.closing_value - l.closing_value) > {{ tol }}
          or abs(n.stock_change - l.stock_change) > {{ tol }} then 'value_mismatch'
        else 'match'
    end as recon_status
from new n
full outer join legacy l
    on  l.month = n.month
    and l.warehouse_id = n.warehouse_id
    and l.item_id = n.item_id
