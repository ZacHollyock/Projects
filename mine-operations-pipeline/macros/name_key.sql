{% macro name_key(column) %}
    case
        -- White, A
        when {{ column }} like '%,%' then
            regexp_replace(upper(left(trim(split_part({{ column }}, ',', 2)), 1) || split_part({{ column }}, ',', 1)), '[^A-Z]', '', 'g')
        -- Amy White / A. White / amy white / Josh O'Neill
        when trim({{ column }}) like '% %' then
            regexp_replace(upper(left(trim({{ column }}), 1) || regexp_extract(trim({{ column }}), '(\S+)$', 1)), '[^A-Z]', '', 'g')
        -- AWHITE / agray / Beth
        else
            regexp_replace(upper(trim({{ column }})), '[^A-Z]', '', 'g')
    end
{% endmacro %}