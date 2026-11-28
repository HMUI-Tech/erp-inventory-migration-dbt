select
    cast(correction_id as bigint)         as correction_id,
    cast(item_id as varchar)              as item_id,
    cast(warehouse_id as varchar)         as warehouse_id,
    cast(correction_date as date)         as correction_date,
    cast(quantity as decimal(18, 3))      as quantity,
    cast(reason as varchar)               as reason
from {{ source('erp', 'manual_corrections') }}
