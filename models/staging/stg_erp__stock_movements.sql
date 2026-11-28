select
    cast(movement_id as bigint)           as movement_id,
    cast(item_id as varchar)              as item_id,
    cast(warehouse_id as varchar)         as warehouse_id,
    cast(movement_date as date)           as movement_date,
    cast(movement_type as varchar)        as movement_type,
    cast(quantity as decimal(18, 3))      as quantity
from {{ source('erp', 'stock_movements') }}
