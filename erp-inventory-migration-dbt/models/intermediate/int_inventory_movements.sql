-- All quantity changes per item and warehouse, from the ERP feed plus (optionally)
-- the manual stocktake corrections that only existed in the legacy history table.
select
    item_id,
    warehouse_id,
    movement_date,
    movement_type,
    quantity,
    'erp' as source_system
from {{ ref('stg_erp__stock_movements') }}

{% if var('include_manual_corrections') %}
union all

select
    item_id,
    warehouse_id,
    correction_date as movement_date,
    'MANUAL_CORRECTION' as movement_type,
    quantity,
    'legacy_manual' as source_system
from {{ ref('stg_erp__manual_corrections') }}
{% endif %}
