
    

    create  table
      "mine"."main"."fact_downtime__dbt_tmp"
  
    
    as (
      -- One row per maintenance work order (machine down event)

with work_orders as (
    select * from "mine"."main"."stg_maintenance"
)

select
    -- keys
    wo_number,
    asset_id,
    cast(down_time as date) as down_date,

    -- descriptors
    work_type,
    component,
    comment,
    down_time,
    up_time,
    hour(down_time)         as down_hour,

    -- measures
    downtime_hrs,
    case when work_type = 'Unplanned' then downtime_hrs else 0 end as unplanned_hrs,
    case when work_type = 'Planned'   then downtime_hrs else 0 end as planned_hrs,

    -- business rules
    work_type = 'Unplanned' as is_breakdown,
    downtime_hrs >= 24      as is_long_breakdown,
    is_open

from work_orders
    );
    
  