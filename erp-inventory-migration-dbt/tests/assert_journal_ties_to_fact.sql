-- The journal must carry exactly the net stock change of the fact table, per warehouse and month.
with fact as (
    select month, warehouse_id, sum(stock_change) as amount
    from {{ ref('fct_stock_value_change') }}
    group by 1, 2
),
journal as (
    select month, warehouse_id,
           sum(case when account = '{{ var("inventory_account") }}' then debit - credit else 0 end) as amount
    from {{ ref('fct_stock_change_journal') }}
    group by 1, 2
)
select f.month, f.warehouse_id, f.amount as fact_amount, j.amount as journal_amount
from fact f
left join journal j on j.month = f.month and j.warehouse_id = f.warehouse_id
where j.amount is null or abs(f.amount - j.amount) > 0.005
