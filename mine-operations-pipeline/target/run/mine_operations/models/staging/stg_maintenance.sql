
  
  create view "mine"."main"."stg_maintenance__dbt_tmp" as (
    with source as (

    select * from "mine"."main"."raw_maintenance"

),

-- 1. Rename columns and keep only real work orders
work_orders as (

    select
        "WO No"             as wo_number,
        "Asset No"          as asset_raw,
        "Type"              as type_raw,
        "Down"              as down_raw,
        "Back In Service"   as up_raw,
        "Comment"           as comment_raw,
        "Entered By"        as entered_by,
        source_sheet
    from source
    where regexp_matches("WO No", '^WO[0-9]{6}$')

),

-- 2. Standardise the asset from the column and from the comment
assets_fixed as (

    select
        *,
        

    case
        when regexp_matches(upper(trim(asset_raw)), '^(HT|TRUCK|HAUL TRUCK|793)')       then 'HT'
        when regexp_matches(upper(trim(asset_raw)), '^(EX|DIGGER|EXCAVATOR|SHOVEL)')   then 'EX'
        when regexp_matches(upper(trim(asset_raw)), '^(DZ|DOZER|D11)')                 then 'DZ'
        when regexp_matches(upper(trim(asset_raw)), '^(GR|GRADER|16M)')                then 'GR'
        when regexp_matches(upper(trim(asset_raw)), '^(WC|WATERCART|WATER CART|777)')  then 'WC'
    end
    || lpad(try_cast(nullif(regexp_extract(asset_raw, '([0-9]+)\s*$', 1), '') as int)::varchar, 2, '0')

                               as asset_from_column,
        

    case
        when regexp_matches(upper(trim(split_part(trim(comment_raw), ' ', 1))), '^(HT|TRUCK|HAUL TRUCK|793)')       then 'HT'
        when regexp_matches(upper(trim(split_part(trim(comment_raw), ' ', 1))), '^(EX|DIGGER|EXCAVATOR|SHOVEL)')   then 'EX'
        when regexp_matches(upper(trim(split_part(trim(comment_raw), ' ', 1))), '^(DZ|DOZER|D11)')                 then 'DZ'
        when regexp_matches(upper(trim(split_part(trim(comment_raw), ' ', 1))), '^(GR|GRADER|16M)')                then 'GR'
        when regexp_matches(upper(trim(split_part(trim(comment_raw), ' ', 1))), '^(WC|WATERCART|WATER CART|777)')  then 'WC'
    end
    || lpad(try_cast(nullif(regexp_extract(split_part(trim(comment_raw), ' ', 1), '([0-9]+)\s*$', 1), '') as int)::varchar, 2, '0')

 as asset_from_comment
    from work_orders

),

-- 3. Choose the asset, and flag where it came from
assets_chosen as (

    select
        * exclude (asset_from_column, asset_from_comment),
        coalesce(asset_from_column, asset_from_comment) as asset_id,
        asset_from_column is null                       as asset_from_comment_only,
        asset_from_column <> asset_from_comment         as asset_comment_mismatch
    from assets_fixed

),

-- 4. Planned / Unplanned
type_fixed as (

    select
        *,
        case
            when upper(trim(type_raw)) in ('PLANNED', 'PM', 'SCHED', 'SCHEDULED', 'SERVICE')    then 'Planned'
            when upper(trim(type_raw)) in ('UNPLANNED', 'BD', 'BREAKDOWN', 'U/P', 'UN-PLANNED') then 'Unplanned'
        end as work_type
    from assets_chosen

),

-- 5. Read the dates (Down both ways, Back In Service where it has a full date)
dates_parsed as (

    select
        *,
        

    coalesce(
        try_strptime(trim(down_raw), '%d/%m/%Y %I:%M %p'),   -- 05/01/2026 06:58 AM
        try_strptime(trim(down_raw), '%d/%m/%Y %H:%M'),      -- 05/01/2026 06:58
        try_strptime(trim(down_raw), '%Y-%m-%d %H:%M:%S'),   -- 2026-01-05 06:58:00
        try_strptime(trim(down_raw), '%Y-%m-%d %H:%M')       -- 2026-01-05 06:58
    )

                  as down_dayfirst,
        try_strptime(trim(down_raw), '%m/%d/%Y %H:%M')    as down_us,
        

    coalesce(
        try_strptime(trim(up_raw), '%d/%m/%Y %I:%M %p'),   -- 05/01/2026 06:58 AM
        try_strptime(trim(up_raw), '%d/%m/%Y %H:%M'),      -- 05/01/2026 06:58
        try_strptime(trim(up_raw), '%Y-%m-%d %H:%M:%S'),   -- 2026-01-05 06:58:00
        try_strptime(trim(up_raw), '%Y-%m-%d %H:%M')       -- 2026-01-05 06:58
    )

                    as up_full
    from type_fixed

),

-- 6. Problem 1: pick the right reading of Down (US dates)
dates_chosen as (

    select
        * exclude (down_dayfirst, down_us, up_full),

        case
            when down_dayfirst is null then down_us
            when down_us is not null
             and up_full is not null
             and abs(date_diff('hour', down_dayfirst, up_full)) > 168
             and abs(date_diff('hour', down_us,       up_full)) <= 168
                then down_us
            else down_dayfirst
        end as down_time_raw,

        (down_dayfirst is null
         or (down_us is not null and up_full is not null
             and abs(date_diff('hour', down_dayfirst, up_full)) > 168
             and abs(date_diff('hour', down_us,       up_full)) <= 168)) as down_was_us_format,

        up_full

    from dates_parsed

),

-- 7. Problem 2: give time-only Back In Service values a date
dates_fixed as (

    select
        * exclude (down_time_raw, up_full),

        coalesce(
            up_full,
            cast(down_time_raw as date)
              + cast(try_strptime(trim(up_raw), '%H:%M') as time)
              + case
                  when cast(try_strptime(trim(up_raw), '%H:%M') as time) < cast(down_time_raw as time)
                      then interval 1 day
                  else interval 0 day
                end
        ) as up_time_raw,

        down_time_raw

    from dates_chosen

),

-- 8. Problems 3 and 4: fix swaps, flag open work orders, calculate downtime
downtime as (

    select
        * exclude (down_time_raw, up_time_raw),

        least(down_time_raw, up_time_raw)     as down_time,
        greatest(down_time_raw, up_time_raw)  as up_time,
        up_time_raw < down_time_raw           as dates_swapped,
        up_time_raw is null                   as is_open,

        round(date_diff('minute', least(down_time_raw, up_time_raw),
                                  greatest(down_time_raw, up_time_raw)) / 60.0, 1) as downtime_hrs

    from dates_fixed

),

-- 9. What broke, from key words in the comment (most specific rules first)
component_fixed as (

    select
        *,
        case
            when regexp_matches(upper(comment_raw), 'SERVICE|SERV|SVC|\bPM\b')                    then 'Service'
            when regexp_matches(upper(comment_raw), 'WATER PUMP|NOZZLE|SPRAY|WATER TANK')          then 'Water system'
            when regexp_matches(upper(comment_raw), 'TYRE|TIRE')                                   then 'Tyres'
            when regexp_matches(upper(comment_raw), 'BRAKE|RETARDER')                              then 'Brakes'
            when regexp_matches(upper(comment_raw), 'RADIATOR|\bRAD\b|COOLANT|OVERHEAT|COOLER')    then 'Cooling'
            when regexp_matches(upper(comment_raw), 'TRANS|FINAL DRIVE|GEARBOX|SHIFTING')          then 'Transmission'
            when regexp_matches(upper(comment_raw), 'TEETH|GET|SHROUD|CUTTING EDGE|RIPPER')        then 'GET'
            when regexp_matches(upper(comment_raw), 'TRACK|IDLER')                                 then 'Undercarriage'
            when regexp_matches(upper(comment_raw), 'HYD|HOSE|CYL|PUMP|SEAL|SWING MOTOR')          then 'Hydraulics'
            when regexp_matches(upper(comment_raw), 'TURBO|ENGINE|INJECTOR|ROCKER|FUEL')           then 'Engine'
            when regexp_matches(upper(comment_raw), 'ALTERNATOR|BATTER|ELEC|SENSOR|RELAY|DISPLAY|PAYLOAD SYSTEM') then 'Electrical'
            when regexp_matches(upper(comment_raw), 'AIRCON|A/C')                                  then 'Cab'
            when regexp_matches(upper(comment_raw), 'TRAY|LINER|WELD')                             then 'Body'
            else 'Other'
        end as component
    from downtime

),

-- 10. Remove duplicate work orders
deduplicated as (

    select * exclude (copy_number)
    from (
        select
            *,
            row_number() over (partition by wo_number order by down_time) as copy_number,
            count(*)     over (partition by wo_number) > 1                as had_duplicate
        from component_fixed
    )
    where copy_number = 1

),

-- 11. The finished table
final as (

    select
        wo_number,
        asset_id,
        left(asset_id, 2)           as asset_type,
        work_type,
        component,
        down_time,
        up_time,
        downtime_hrs,
        comment_raw                 as comment,
        entered_by,

        -- data quality flags
        asset_from_comment_only,
        asset_comment_mismatch,
        down_was_us_format,
        dates_swapped,
        is_open,
        had_duplicate

    from deduplicated

)

select * from final
  );
