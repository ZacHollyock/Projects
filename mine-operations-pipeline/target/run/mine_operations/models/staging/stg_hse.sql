
  
  create view "mine"."main"."stg_hse__dbt_tmp" as (
    with source as (
    select * from "mine"."main"."raw_hse"
),

hse_rows as (
    select
        * exclude ("Name", "Role", "Metric", "Total", source_file, loaded_at),
        "Name"   as name_raw,
        "Role"   as role,
        "Metric" as metric_raw
    from source
    where "Metric" is not null
),

unpivoted as (
    unpivot hse_rows
    on columns('^[0-9]+$')
    into name day_of_month value cell_raw
),

-- Step 2a: tidy the cell text (remove '?' and spaces)
cells_trimmed as (
    select
        *,
        trim(replace(cell_raw, '?', '')) as cell_trim,
        cell_raw like '%?%'              as value_uncertain
    from unpivoted
),

-- Step 2b: work out what the cell means
cells_classified as (
    select
        * exclude (cell_trim),
        case
            when cell_trim in ('A/L', 'AL', 'Leave')  then 'Annual leave'
            when cell_trim in ('S', 'Sick', 'PCL')    then 'Sick'
            when cell_trim in ('R', '-')              then 'Off'
            when cell_trim in ('Y', 'y', 'Yes', '✓', 'N', 'x')
              or try_cast(cell_trim as int) is not null then 'Worked'
            else 'Unknown'
        end as day_status,
        case
            when cell_trim in ('Y', 'y', 'Yes', '✓') then 1
            when cell_trim in ('N', 'x')             then 0
            else try_cast(cell_trim as int)
        end as metric_value
    from cells_trimmed
),

-- Step 2c: build a real date from the sheet name + day number
dates_built as (
    select
        *,
        cast(try_strptime(day_of_month || ' ' || source_sheet, '%d %b %y') as date) as report_date
    from cells_classified
),

-- Step 2d: one name per metric
metrics_fixed as (
    select
        * exclude (metric_raw),
        case
            when trim(metric_raw) in ('Pre-start', 'Prestart', 'Pre Start')        then 'Pre-start'
            when trim(metric_raw) in ('Take 5', 'Take 5''s', 'T5')                 then 'Take 5'
            when trim(metric_raw) in ('JSEA', 'JHA', 'JSEA/JHA')                   then 'JSEA'
            when trim(metric_raw) in ('Hazard Report', 'Hazard Rpt', 'Hazards')    then 'Hazard report'
            when trim(metric_raw) in ('Near Miss', 'NM')                           then 'Near miss'
            when trim(metric_raw) in ('Pre-shift Mtg', 'Pre-shift', 'Toolbox')     then 'Pre-shift meeting'
            when trim(metric_raw) in ('Safety Interaction', 'VFL', 'Interactions') then 'Safety interaction'
        end as metric,
        metric_raw
    from dates_built
    where report_date is not null
),
-- Step 3a: initial + surname key
names_keyed as (
    select *,
        trim(name_raw)            as name_clean,
        
    case
        -- White, A
        when name_raw like '%,%' then
            regexp_replace(upper(left(trim(split_part(name_raw, ',', 2)), 1) || split_part(name_raw, ',', 1)), '[^A-Z]', '', 'g')
        -- Amy White / A. White / amy white / Josh O'Neill
        when trim(name_raw) like '% %' then
            regexp_replace(upper(left(trim(name_raw), 1) || regexp_extract(trim(name_raw), '(\S+)$', 1)), '[^A-Z]', '', 'g')
        -- AWHITE / agray / Beth
        else
            regexp_replace(upper(trim(name_raw)), '[^A-Z]', '', 'g')
    end
 as name_key
    from metrics_fixed
),

-- Step 3b: try the key first, then the two fallbacks
names_matched as (
    select
        n.* exclude (name_clean, name_key),
        coalesce(by_key.person_name, by_first_initial.person_name, by_first.person_name) as person_name,
        coalesce(by_key.crew,        by_first_initial.crew,        by_first.crew)        as crew
    from names_keyed n

    left join "mine"."main"."people" by_key
        on n.name_key = 
    case
        -- White, A
        when by_key.person_name like '%,%' then
            regexp_replace(upper(left(trim(split_part(by_key.person_name, ',', 2)), 1) || split_part(by_key.person_name, ',', 1)), '[^A-Z]', '', 'g')
        -- Amy White / A. White / amy white / Josh O'Neill
        when trim(by_key.person_name) like '% %' then
            regexp_replace(upper(left(trim(by_key.person_name), 1) || regexp_extract(trim(by_key.person_name), '(\S+)$', 1)), '[^A-Z]', '', 'g')
        -- AWHITE / agray / Beth
        else
            regexp_replace(upper(trim(by_key.person_name)), '[^A-Z]', '', 'g')
    end


    left join "mine"."main"."people" by_first_initial          -- Liam M
        on regexp_matches(n.name_clean, '^\S+ [A-Za-z]$')
        and upper(n.name_clean) = upper(by_first_initial.first_name || ' ' || left(by_first_initial.last_name, 1))

    left join "mine"."main"."people" by_first                  -- Beth (needs role)
        on upper(n.name_clean) = upper(by_first.first_name)
        and n.role = by_first.role
),
-- Step 4a: number each copy of the same person + date + metric
duplicates_numbered as (
    select *,
        row_number() over (
            partition by person_name, report_date, metric
            order by source_row
        ) as copy_number,
        count(*) over (partition by person_name, report_date, metric) > 1 as had_duplicate
    from names_matched
),

-- Step 4b: keep the first copy only
deduplicated as (
    select * exclude (copy_number)
    from duplicates_numbered
    where copy_number = 1
),

-- Final: clean columns in a sensible order
final as (
    select
        -- what and when
        report_date,
        person_name,
        crew,
        role,
        metric,

        -- the value
        day_status,
        metric_value,

        -- data quality flags
        value_uncertain,
        had_duplicate,

        -- lineage (where it came from)
        name_raw,
        metric_raw,
        cell_raw,
        source_sheet,
        source_row
    from deduplicated
),

select * from final
  );
