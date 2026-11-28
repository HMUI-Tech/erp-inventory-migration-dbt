-- One row per closed month: is it identical to the legacy system?
select
    month,
    count(*)                                                       as rows_compared,
    sum(case when recon_status = 'match' then 1 else 0 end)        as rows_matched,
    sum(case when recon_status <> 'match' then 1 else 0 end)       as rows_mismatched,
    round(sum(coalesce(legacy_stock_change, 0)), 2)                as legacy_total,
    round(sum(coalesce(new_stock_change, 0)), 2)                   as new_total,
    round(sum(stock_change_diff), 2)                               as total_diff,
    case when sum(case when recon_status <> 'match' then 1 else 0 end) = 0
         then 'MATCH' else 'MISMATCH' end                          as month_status
from {{ ref('recon_stock_change_vs_legacy') }}
group by month
