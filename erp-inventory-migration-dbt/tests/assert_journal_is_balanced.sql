-- Every month's journal must balance: total debits = total credits.
select month, sum(debit) as debits, sum(credit) as credits
from {{ ref('fct_stock_change_journal') }}
group by month
having abs(sum(debit) - sum(credit)) > 0.005
