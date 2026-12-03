{#- Output port: observation values joined with the current Weather Series on Series ID. -#}
select
    f.sys_bkey as series_id,
    f.value_time,
    f.value,
    f.ingestion_time,
    s.alpiq_series_name,
    s.provider,
    s.parameter,
    s.measure_type,
    s.resolution,
    s.unit,
    s.source_timezone,
    s.location_wmo_id,
    s.location_country,
    s.location_zone,
    s.location_name,
    s.latitude,
    s.longitude,
    s.provider_code,
    s.description,
    s.technical_data_source
from {{ ref('f_fmi_weather_observation') }} f
join {{ ref('d_fmi_weather_series') }} s
  on s.sys_bkey = f.sys_bkey
 and s.is_current