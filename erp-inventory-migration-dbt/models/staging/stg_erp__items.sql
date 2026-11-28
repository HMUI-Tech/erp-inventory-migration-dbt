select
    cast(item_id as varchar)   as item_id,
    cast(item_name as varchar) as item_name,
    cast(category as varchar)  as category,
    cast(unit as varchar)      as unit
from {{ source('erp', 'items') }}
