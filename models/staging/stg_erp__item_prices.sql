select
    cast(item_id as varchar)              as item_id,
    cast(price_month as date)             as price_month,
    cast(unit_price as decimal(18, 4))    as unit_price
from {{ source('erp', 'item_prices') }}
