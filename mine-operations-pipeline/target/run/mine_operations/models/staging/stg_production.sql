
  
  create view "mine"."main"."stg_production__dbt_tmp" as (
    with source as (

    select * from "mine"."main"."raw_production"

),

loads_only as (

    select
        "Load ID"                       as load_id,
        coalesce("Truck", "Equip ID")   as truck_raw,
        coalesce("Loader", "Shovel")    as excavator_raw,
        "Date"                          as date_raw,
        "Shift"                         as shift_raw,
        "Dump Time"                     as dump_time_raw,
        coalesce("Payload (t)", "Tonnes", "Payload (kt)")      as payload_raw,
        case when "Payload (kt)" is not null then 'kt' else 't' end as payload_unit,
        "Crew"                          as crew_raw,
        "Pit"                           as pit_raw,
        "Material"                      as material_raw,
        coalesce("Dump Location", "Destination")   as destination_raw,
        "Fe %"                          as fe_raw,
        "Block"                         as block_raw,
        "RL"                            as rl_raw,
        "Arrive Shovel"                 as arrive_shovel_raw,
        "Start Load"                    as start_load_raw,
        "Full"                          as full_raw,
        "Arrive Dump"                   as arrive_dump_raw,
        "Operator"                      as operator_raw,
        "Operator"                      as operator_raw,
        "Haul Dist (km)"                as haul_distance_raw,
        source_sheet
    from source
    where regexp_matches("Load ID", '^L[0-9]{7}$')

),

trucks_fixed as (

    select
        *,

        -- was the excavator typed into the truck column?
        regexp_matches(upper(trim(truck_raw)), '^(EX|EXCAVATOR|SHOVEL|DIGGER)') as is_swapped,

        -- take the last number, pad to 2 digits, add HT
        'HT' || lpad(
            regexp_extract(
                case
                    when regexp_matches(upper(trim(truck_raw)), '^(EX|EXCAVATOR|SHOVEL|DIGGER)')
                        then excavator_raw
                    else truck_raw
                end,
                '([0-9]+)\s*$', 1
            )::int::varchar,
        2, '0') as truck

    from loads_only

),

excavators_fixed as (

    select
        *,

        -- take the last number, pad to 2 digits, add EX
        'EX' || lpad(
            regexp_extract(
                case
                    when is_swapped then truck_raw
                    else excavator_raw
                end,
                '([0-9]+)\s*$', 1
            )::int::varchar,
        2, '0') as excavator

    from trucks_fixed

),

dump_time_parsed as (

    select
        *,

        -- try each known format until one works
        coalesce(
            try_strptime(trim(dump_time_raw), '%d/%m/%Y %I:%M %p'),   -- 01/04/2026 06:54 AM   (Apr, Jun)
            try_strptime(trim(dump_time_raw), '%d/%m/%Y %H:%M'),      -- 01/01/2026 06:59      (Jan, Jun)
            try_strptime(trim(dump_time_raw), '%Y-%m-%d %H:%M:%S')    -- 2026-02-01 06:55:10   (Feb, Mar, Jun)
        ) as dump_time

    from excavators_fixed

),

shift_fixed as (

    select
        *,
        case
            when upper(trim(shift_raw)) like 'D%' then 'Day'
            when upper(trim(shift_raw)) like 'N%' then 'Night'
        end as shift

    from dump_time_parsed

),

shift_date_fixed as (

    select
        *,
        case
            -- 1. Rows with a parsed dump time: work it out from the dump time
            when dump_time is not null then
                case
                    when shift = 'Night' and hour(dump_time) < 6
                        then cast(dump_time as date) - 1
                    else cast(dump_time as date)
                end

            -- 2. May (no date in dump time): read the typed date, day-first or US-style
            when month(try_strptime(trim(date_raw), '%d/%m/%Y')) = 5
                then cast(try_strptime(trim(date_raw), '%d/%m/%Y') as date)
            when month(try_strptime(trim(date_raw), '%m/%d/%Y')) = 5
                then cast(try_strptime(trim(date_raw), '%m/%d/%Y') as date)
        end as shift_date

    from shift_fixed

),

may_times_filled as (

    select
        * replace (
            coalesce(
                -- already parsed (every month except May): keep it
                dump_time,

                -- May: shift date + the time, plus a day for night-shift times after midnight
                shift_date
                + cast(try_strptime(trim(dump_time_raw), '%H:%M:%S') as time)
                + case
                    when shift = 'Night'
                     and hour(try_strptime(trim(dump_time_raw), '%H:%M:%S')) < 6
                        then interval 1 day
                    else interval 0 day
                  end
            ) as dump_time
        )

    from shift_date_fixed

),

-- Turn the payload text into a number
payload_parsed as (

    select
        *,
        try_cast(
            regexp_replace(
                replace(trim(payload_raw), ',', '.'),   -- 227,4  -> 227.4
                '[^0-9.\-]', '', 'g'                    -- strip anything that isn't a digit, . or -
            )
        as double) as payload_number

    from may_times_filled

),

-- Apply the payload rules
payload_fixed as (

    select
        *,

        -- step 1: kt to t, and make negatives positive
        case
            when payload_unit = 'kt' and abs(payload_number) < 10 then abs(payload_number) * 1000
            else abs(payload_number)
        end as payload_converted

    from payload_parsed

),

payload_checked as (

    select
        *,

        -- step 2: the final clean payload in tonnes
        case
            when payload_converted is null or payload_converted = 0 then null   -- blank or sensor zero
            when payload_converted between 1500 and 2800 then payload_converted / 10   -- typo x10
            when payload_converted between 15 and 28     then payload_converted * 10   -- typo /10
            when payload_converted between 150 and 280   then payload_converted        -- normal
            else null                                                                   -- impossible value
        end as payload_t,

        -- what (if anything) was wrong with it
        case
            when payload_raw is null                         then 'blank'
            when payload_converted = 0                       then 'sensor_zero'
            when payload_number < 0                          then 'negative'
            when payload_converted between 1500 and 2800
              or payload_converted between 15 and 28         then 'typo_corrected'
            when payload_converted not between 150 and 280   then 'out_of_range'
            when regexp_matches(payload_raw, '[^0-9.]')      then 'text_cleaned'
            when payload_unit = 'kt'                         then 'converted_from_kt'
            else 'ok'
        end as payload_issue

    from payload_fixed

),

crew_cleaned as (
    select
        *,
        regexp_replace(upper(crew_raw), 'CREW|\s', '', 'g') as crew_clean
    from payload_checked
),

crew_fixed as (
    select
        *,
        case when crew_clean in ('A', 'B', 'C', 'D') then crew_clean end as crew
    from crew_cleaned
),

pit_cleaned as (
    select
        *,
        regexp_replace(upper(pit_raw), 'PIT|\s', '', 'g') as pit_clean
    from crew_fixed
),

pit_fixed as (
    select
        * exclude (pit_clean),
        case when pit_clean in ('A', 'B') then 'Pit ' || pit_clean end as pit
    from pit_cleaned
),

material_fixed as (
    select
        *,
        case
            when upper(trim(material_raw)) like 'H%' then 'HG Ore'
            when upper(trim(material_raw)) like 'L%' then 'LG Ore'
            when upper(trim(material_raw)) like 'W%' then 'Waste'
            when upper(trim(material_raw)) like 'O%' then 'Waste'
        end as material
    from pit_fixed
),

destination_fixed as (
    select
        *,
        case
            when upper(destination_raw) like '%CRUSH%'
              or upper(trim(destination_raw)) = 'PC1'              then 'Primary Crusher'

            when upper(trim(destination_raw)) like 'L%'            then 'LG Stockpile'

            when upper(destination_raw) like '%NORTH%'
              or upper(destination_raw) like '%NTH%'
              or upper(trim(destination_raw)) = 'WDN'              then 'Waste Dump North'

            when upper(destination_raw) like '%SOUTH%'
              or upper(destination_raw) like '%STH%'
              or upper(trim(destination_raw)) = 'WDS'              then 'Waste Dump South'
        end as destination
    from material_fixed
),

fe_parsed as (
    select
        *,
        -- remove the % sign, then turn it into a number (placeholders become NULL)
        try_cast(replace(trim(fe_raw), '%', '') as double) as fe_number
    from destination_fixed
),

fe_fixed as (
    select
        * exclude (fe_number),
        case
            when fe_number > 100 then fe_number / 10    -- 612 -> 61.2  (missing decimal point)
            else fe_number
        end as fe_grade_pct
    from fe_parsed
),

-- Block ID: strip it down to 7 characters, e.g. A485012
block_parsed as (
    select
        *,
        upper(replace(trim(block_raw), '-', '')) as block_compact
    from fe_fixed
),

-- Rebuild the Block ID and read the RL out of it
block_fixed as (
    select
        * exclude (block_compact),
        case when regexp_matches(block_compact, '^[AB][0-9]{6}$')
             then substr(block_compact, 1, 1) || '-' ||
                  substr(block_compact, 2, 3) || '-' ||
                  substr(block_compact, 5, 3)
        end as block_id,
        case when regexp_matches(block_compact, '^[AB][0-9]{6}$')
             then cast(substr(block_compact, 2, 3) as int)
        end as bench_rl,
        -- the RL someone typed, as a number (for checking)
        try_cast(regexp_extract(rl_raw, '[0-9.]+') as double) as rl_typed
    from block_parsed
),

-- Compare the typed RL with the RL from the Block ID
rl_checked as (
    select
        * exclude (rl_typed),
        case
            when rl_raw is null        then 'blank'
            when rl_typed = bench_rl   then 'ok'
            else 'typo'
        end as rl_issue
    from block_fixed
),

timestamps_parsed as (
    select
        *,
        

    coalesce(
        -- full date-times (every month except May)
        try_strptime(trim(arrive_shovel_raw), '%d/%m/%Y %I:%M %p'),
        try_strptime(trim(arrive_shovel_raw), '%d/%m/%Y %H:%M'),
        try_strptime(trim(arrive_shovel_raw), '%Y-%m-%d %H:%M:%S'),

        -- time only (May): shift date + time, plus a day for night-shift times after midnight
        shift_date
        + cast(try_strptime(trim(arrive_shovel_raw), '%H:%M:%S') as time)
        + case
            when shift = 'Night'
             and hour(try_strptime(trim(arrive_shovel_raw), '%H:%M:%S')) < 6
                then interval 1 day
            else interval 0 day
          end
    )

  as arrive_shovel,
        

    coalesce(
        -- full date-times (every month except May)
        try_strptime(trim(start_load_raw), '%d/%m/%Y %I:%M %p'),
        try_strptime(trim(start_load_raw), '%d/%m/%Y %H:%M'),
        try_strptime(trim(start_load_raw), '%Y-%m-%d %H:%M:%S'),

        -- time only (May): shift date + time, plus a day for night-shift times after midnight
        shift_date
        + cast(try_strptime(trim(start_load_raw), '%H:%M:%S') as time)
        + case
            when shift = 'Night'
             and hour(try_strptime(trim(start_load_raw), '%H:%M:%S')) < 6
                then interval 1 day
            else interval 0 day
          end
    )

     as start_load,
        

    coalesce(
        -- full date-times (every month except May)
        try_strptime(trim(full_raw), '%d/%m/%Y %I:%M %p'),
        try_strptime(trim(full_raw), '%d/%m/%Y %H:%M'),
        try_strptime(trim(full_raw), '%Y-%m-%d %H:%M:%S'),

        -- time only (May): shift date + time, plus a day for night-shift times after midnight
        shift_date
        + cast(try_strptime(trim(full_raw), '%H:%M:%S') as time)
        + case
            when shift = 'Night'
             and hour(try_strptime(trim(full_raw), '%H:%M:%S')) < 6
                then interval 1 day
            else interval 0 day
          end
    )

           as full_time,
        

    coalesce(
        -- full date-times (every month except May)
        try_strptime(trim(arrive_dump_raw), '%d/%m/%Y %I:%M %p'),
        try_strptime(trim(arrive_dump_raw), '%d/%m/%Y %H:%M'),
        try_strptime(trim(arrive_dump_raw), '%Y-%m-%d %H:%M:%S'),

        -- time only (May): shift date + time, plus a day for night-shift times after midnight
        shift_date
        + cast(try_strptime(trim(arrive_dump_raw), '%H:%M:%S') as time)
        + case
            when shift = 'Night'
             and hour(try_strptime(trim(arrive_dump_raw), '%H:%M:%S')) < 6
                then interval 1 day
            else interval 0 day
          end
    )

    as arrive_dump
    from rl_checked
),

timestamps_fixed as (
    select
        * replace (
            least(full_time, arrive_dump)    as full_time,     -- the earlier of the two
            greatest(full_time, arrive_dump) as arrive_dump    -- the later of the two
        ),
        full_time > arrive_dump as times_swapped               -- record which rows were fixed
    from timestamps_parsed
),
durations as (
    select
        *,
        date_diff('second', arrive_shovel, start_load) / 60.0  as wait_at_shovel_min,
        date_diff('second', start_load,    full_time)  / 60.0  as load_min,
        date_diff('second', full_time,     arrive_dump) / 60.0 as haul_full_min,
        date_diff('second', arrive_dump,   dump_time)  / 60.0  as dump_min
    from timestamps_fixed
),


duplicates_numbered as (
    select
        *,
        row_number() over (
            partition by load_id
            order by (payload_issue = 'ok') desc, payload_t
        ) as copy_number,
        count(*) over (partition by load_id) as copies_found
    from durations
),

deduplicated as (
    select
        * exclude (copy_number),
        copies_found > 1 as had_duplicate
    from duplicates_numbered
    where copy_number = 1
),


operator_keys as (
    select
        *,
        
    case
        -- White, A
        when operator_raw like '%,%' then
            regexp_replace(upper(left(trim(split_part(operator_raw, ',', 2)), 1) || split_part(operator_raw, ',', 1)), '[^A-Z]', '', 'g')
        -- Amy White / A. White / amy white / Josh O'Neill
        when trim(operator_raw) like '% %' then
            regexp_replace(upper(left(trim(operator_raw), 1) || regexp_extract(trim(operator_raw), '(\S+)$', 1)), '[^A-Z]', '', 'g')
        -- AWHITE / agray / Beth
        else
            regexp_replace(upper(trim(operator_raw)), '[^A-Z]', '', 'g')
    end
 as op_key
    from deduplicated
),

operator_matched as (
    select
        k.* exclude (op_key),
        coalesce(by_key.operator_name, by_first.operator_name) as truck_operator
    from operator_keys k

    left join "mine"."main"."operators" by_key
        on k.op_key = 
    case
        -- White, A
        when by_key.operator_name like '%,%' then
            regexp_replace(upper(left(trim(split_part(by_key.operator_name, ',', 2)), 1) || split_part(by_key.operator_name, ',', 1)), '[^A-Z]', '', 'g')
        -- Amy White / A. White / amy white / Josh O'Neill
        when trim(by_key.operator_name) like '% %' then
            regexp_replace(upper(left(trim(by_key.operator_name), 1) || regexp_extract(trim(by_key.operator_name), '(\S+)$', 1)), '[^A-Z]', '', 'g')
        -- AWHITE / agray / Beth
        else
            regexp_replace(upper(trim(by_key.operator_name)), '[^A-Z]', '', 'g')
    end


    left join "mine"."main"."operators" by_first
        on k.op_key = upper(by_first.first_name)
),

final as (
    select
        -- identifiers
        load_id,
        shift_date,
        shift,
        crew,

        -- equipment and people
        truck,
        truck_operator,
        excavator,

        -- where the material came from and went
        pit,
        bench_rl,
        block_id,
        material,
        fe_grade_pct,
        destination,
        try_cast(haul_distance_raw as double)   as haul_distance_km,

        -- cycle timestamps
        arrive_shovel,
        start_load,
        full_time,
        arrive_dump,
        dump_time,

        -- cycle durations (minutes)
        wait_at_shovel_min,
        load_min,
        haul_full_min,
        dump_min,

        -- payload
        payload_t,

        -- data quality flags: what was fixed on each row
        payload_issue,
        rl_issue,
        is_swapped      as ids_swapped,
        times_swapped,
        had_duplicate,
        source_sheet

    from operator_matched
)

select * from final
  );
