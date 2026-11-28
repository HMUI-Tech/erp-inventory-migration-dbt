-- A warehouse cannot hold negative stock. Negative values point to missing or duplicated movements.
select *
from {{ ref('int_stock_positions_monthly') }}
where closing_quantity < 0
