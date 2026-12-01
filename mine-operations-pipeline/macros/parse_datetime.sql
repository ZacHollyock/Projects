{% macro parse_datetime(column) %}

    coalesce(
        try_strptime(trim({{ column }}), '%d/%m/%Y %I:%M %p'),   -- 05/01/2026 06:58 AM
        try_strptime(trim({{ column }}), '%d/%m/%Y %H:%M'),      -- 05/01/2026 06:58
        try_strptime(trim({{ column }}), '%Y-%m-%d %H:%M:%S'),   -- 2026-01-05 06:58:00
        try_strptime(trim({{ column }}), '%Y-%m-%d %H:%M')       -- 2026-01-05 06:58
    )

{% endmacro %}