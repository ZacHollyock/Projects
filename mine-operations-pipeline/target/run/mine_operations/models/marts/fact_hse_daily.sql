
    

    create  table
      "mine"."main"."fact_hse_daily__dbt_tmp"
  
    
    as (
      -- One row per person per day, one column per HSE metric

with hse as (
    select * from "mine"."main"."stg_hse"
)

select
    -- keys
    person_name,
    report_date,

    -- attendance: if any cell says they worked, they worked
    case
        when count(*) filter (where day_status = 'Worked')       > 0 then 'Worked'
        when count(*) filter (where day_status = 'Sick')         > 0 then 'Sick'
        when count(*) filter (where day_status = 'Annual leave') > 0 then 'Annual leave'
        else 'Off'
    end as day_status,

    -- one column per metric
    sum(metric_value) filter (where metric = 'Pre-start')          as prestarts,
    sum(metric_value) filter (where metric = 'Take 5')             as take5s,
    sum(metric_value) filter (where metric = 'JSEA')               as jseas,
    sum(metric_value) filter (where metric = 'Hazard report')      as hazard_reports,
    sum(metric_value) filter (where metric = 'Near miss')          as near_misses,
    sum(metric_value) filter (where metric = 'Pre-shift meeting')  as preshift_meetings,
    sum(metric_value) filter (where metric = 'Safety interaction') as safety_interactions,

    -- data quality
    bool_or(value_uncertain) as has_uncertain_value

from hse
group by person_name, report_date
    );
    
  