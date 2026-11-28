select
    cast(warehouse_id as varchar) as warehouse_id,
    cast(city as varchar)         as city
from {{ source('erp', 'warehouses') }}
