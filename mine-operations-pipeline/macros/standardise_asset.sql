{% macro standardise_asset(column) %}

    case
        when regexp_matches(upper(trim({{ column }})), '^(HT|TRUCK|HAUL TRUCK|793)')       then 'HT'
        when regexp_matches(upper(trim({{ column }})), '^(EX|DIGGER|EXCAVATOR|SHOVEL)')   then 'EX'
        when regexp_matches(upper(trim({{ column }})), '^(DZ|DOZER|D11)')                 then 'DZ'
        when regexp_matches(upper(trim({{ column }})), '^(GR|GRADER|16M)')                then 'GR'
        when regexp_matches(upper(trim({{ column }})), '^(WC|WATERCART|WATER CART|777)')  then 'WC'
    end
    || lpad(try_cast(nullif(regexp_extract({{ column }}, '([0-9]+)\s*$', 1), '') as int)::varchar, 2, '0')

{% endmacro %}