
  
  create view "mine"."main"."dim_date__dbt_tmp" as (
    -- One row per calendar day, covering every date in the data

with all_dates as (
    -- the earliest and latest dates across all three datasets
    select min(d) as first_date, max(d) as last_date
    from (
        select shift_date              as d from "mine"."main"."stg_production"
        union all
        select cast(down_time as date) as d from "mine"."main"."stg_maintenance"
        union all
        select report_date             as d from "mine"."main"."stg_hse"
    )
),

calendar as (
    -- generate every day between them
    select cast(unnest(generate_series(first_date, last_date, interval 1 day)) as date) as date_day
    from all_dates
)

select
    date_day,
    year(date_day)                              as year,
    month(date_day)                             as month_number,
    strftime(date_day, '%b')                    as month_name,
    cast(date_trunc('month', date_day) as date) as month_start,
    cast(date_trunc('week', date_day) as date)  as week_start,
    strftime(date_day, '%a')                    as day_name,
    isodow(date_day)                            as day_of_week,
    isodow(date_day) in (6, 7)                  as is_weekend
from calendar
  );
