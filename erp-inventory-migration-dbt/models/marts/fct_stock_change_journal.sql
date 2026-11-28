-- Stock change posted as a balanced journal entry per warehouse and month:
-- an increase debits inventory and credits the stock-change account; a decrease does the reverse.
with totals as (
    select month, warehouse_id, sum(stock_change) as amount
    from {{ ref('fct_stock_value_change') }}
    group by 1, 2
)

select
    month,
    warehouse_id,
    case when amount >= 0 then '{{ var("inventory_account") }}' else '{{ var("stock_change_account") }}' end as account,
    abs(amount) as debit,
    cast(0 as decimal(18, 2)) as credit
from totals

union all

select
    month,
    warehouse_id,
    case when amount >= 0 then '{{ var("stock_change_account") }}' else '{{ var("inventory_account") }}' end as account,
    cast(0 as decimal(18, 2)) as debit,
    abs(amount) as credit
from totals
