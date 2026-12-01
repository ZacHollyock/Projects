
    

    create  table
      "mine"."main"."fact_loads__dbt_tmp"
  
    
    as (
      -- One row per truck load

with loads as (
    select * from "mine"."main"."stg_production"
),

trucks as (
    select asset_id, nominal_payload_t from "mine"."main"."dim_equipment"
)

select
    -- keys
    l.load_id,
    l.shift_date,
    l.truck,
    l.excavator,
    l.truck_operator,

    -- descriptors
    l.shift,
    l.crew,
    l.pit,
    l.bench_rl,
    l.block_id,
    l.material,
    l.destination,
    l.dump_time,
    hour(l.dump_time) as dump_hour,

    -- measures
    l.payload_t,
    round(l.payload_t / t.nominal_payload_t * 100, 1) as payload_pct_of_nominal,
    l.fe_grade_pct,
    l.haul_distance_km,
    l.wait_at_shovel_min,
    l.load_min,
    l.haul_full_min,
    l.dump_min,
    l.wait_at_shovel_min + l.load_min + l.haul_full_min + l.dump_min as shovel_to_dump_min,

    -- business rules
    case
        when l.material = 'HG Ore' and l.destination <> 'Primary Crusher'      then true
        when l.material = 'LG Ore' and l.destination <> 'LG Stockpile'         then true
        when l.material = 'Waste'  and l.destination not like 'Waste Dump%'    then true
        else false
    end as is_misrouted,

    -- kept so the dashboard can exclude suspect payloads
    l.payload_issue is not null as has_payload_issue

from loads l
left join trucks t
    on l.truck = t.asset_id
    );
    
  