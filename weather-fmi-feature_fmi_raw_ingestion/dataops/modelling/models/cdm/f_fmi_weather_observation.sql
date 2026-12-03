{#- Weather Observation Value: one row per series and value time. -#}

with ranked as (

    select
        sys_bkey,
        value_time,
        value,
        ingestion_time,
        -- same hour delivered in several files / loads -> latest load wins
        row_number() over (
            partition by sys_bkey, value_time
            order by sys_loadid desc
        ) as rn
    from {{ ref('tl_fmi_observation_rows') }}

)

select
    sys_bkey,
    value_time,
    value,
    ingestion_time
from ranked
where rn = 1
