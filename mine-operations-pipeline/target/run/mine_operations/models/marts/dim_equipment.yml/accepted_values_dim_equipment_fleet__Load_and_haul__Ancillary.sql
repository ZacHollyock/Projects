
    
    select
      count(*) as failures,
      count(*) != 0 as should_warn,
      count(*) != 0 as should_error
    from (
      
    
  
    
    

with all_values as (

    select
        fleet as value_field,
        count(*) as n_records

    from "mine"."main"."dim_equipment"
    group by fleet

)

select *
from all_values
where value_field not in (
    'Load and haul','Ancillary'
)



  
  
      
    ) dbt_internal_test