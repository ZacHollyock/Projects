
    
    

select
    asset_id as unique_field,
    count(*) as n_records

from "mine"."main"."dim_equipment"
where asset_id is not null
group by asset_id
having count(*) > 1


