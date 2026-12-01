
  
  create view "mine"."main"."dim_equipment__dbt_tmp" as (
    -- One row per machine on site, from the asset register

select
    asset_id,
    asset_type,
    fleet,
    make_model,
    home_pit,
    nominal_payload_t,
    asset_id || ' - ' || make_model as asset_label
from "mine"."main"."equipment"
  );
