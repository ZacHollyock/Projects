{% macro parse_fms_timestamp(column) %}

    coalesce(
        -- full date-times (every month except May)
        try_strptime(trim({{ column }}), '%d/%m/%Y %I:%M %p'),
        try_strptime(trim({{ column }}), '%d/%m/%Y %H:%M'),
        try_strptime(trim({{ column }}), '%Y-%m-%d %H:%M:%S'),

        -- time only (May): shift date + time, plus a day for night-shift times after midnight
        shift_date
        + cast(try_strptime(trim({{ column }}), '%H:%M:%S') as time)
        + case
            when shift = 'Night'
             and hour(try_strptime(trim({{ column }}), '%H:%M:%S')) < 6
                then interval 1 day
            else interval 0 day
          end
    )

{% endmacro %}