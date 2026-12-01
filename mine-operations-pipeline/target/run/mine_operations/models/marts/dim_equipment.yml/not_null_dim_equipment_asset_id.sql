
    
    select
      count(*) as failures,
      count(*) != 0 as should_warn,
      count(*) != 0 as should_error
    from (
      
    
  
    
    



select asset_id
from "mine"."main"."dim_equipment"
where asset_id is null



  
  
      
    ) dbt_internal_test