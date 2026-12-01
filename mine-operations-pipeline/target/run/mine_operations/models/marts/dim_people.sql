
  
  create view "mine"."main"."dim_people__dbt_tmp" as (
    -- One row per person on the roster

select
    person_name,
    first_name,
    last_name,
    crew,
    role,
    'Crew ' || crew as crew_label
from "mine"."main"."people"
  );
