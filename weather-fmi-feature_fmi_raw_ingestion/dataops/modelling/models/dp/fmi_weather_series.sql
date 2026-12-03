{#- Output port: Weather Series (current version of every series). -#}
select
    sys_key, sys_bkey, alpiq_series_name, provider, parameter, measure_type, member,
    resolution, unit, source_timezone, location_wmo_id, location_country, location_zone, location_name,
    latitude, longitude, provider_code, description, technical_data_source, sys_loadid, valid_from,
    valid_to, is_current
from {{ ref('d_fmi_weather_series') }}
where is_current

