{#- Weather Series: one row per series. FMI counterpart of d_dtn_weather_series.
    Station attributes (name, coordinates) come with the data, so no station reference table is needed.

    Location is keyed on location_wmo_id, per the FMI CDM design (observation slide), not on
    fmisid. -#}

with series as (

    select
        sys_bkey,
        alpiq_series_name,
        parameter,
        measure_type,
        resolution,
        unit,
        source_timezone,
        location_wmo_id,
        location_fmi_id,
        provider_code,
        max(sys_loadid)                                  as sys_loadid,
        min(value_time)                                  as valid_from,
        max_by(location_name,    sys_loadid)             as location_name,
        max_by(latitude,         sys_loadid)             as latitude,
        max_by(longitude,        sys_loadid)             as longitude
    from {{ ref('tl_fmi_observation_rows') }}
    group by 1, 2, 3, 4, 5, 6, 7, 8, 9, 10

)

select
    {{ fmi_series_key('s.parameter', 's.location_wmo_id', 's.measure_type', 's.resolution', 's.valid_from') }} as sys_key,
    s.sys_bkey,
    s.alpiq_series_name,
    'FMI'                                                            as provider,
    s.parameter,
    s.measure_type,
    cast(null as varchar)                                            as member,
    s.resolution,
    s.unit,
    s.source_timezone,
    s.location_wmo_id,
    s.location_fmi_id,                                               -- fmisid, kept for traceability only, not part of the key
    'FI'                                                             as location_country,
    cast(null as varchar)                                            as location_zone,
    s.location_name,
    cast(s.latitude  as decimal(9, 6))                               as latitude,
    cast(s.longitude as decimal(9, 6))                               as longitude,
    s.provider_code,
    'FMI averaged hourly air temperature observations (TA_PT1H_AVG)'
        || coalesce(', ' || s.location_name, '')                     as description,
    'FMI_OPEN_DATA'                                                  as technical_data_source,
    s.sys_loadid,
    s.valid_from,
    cast(null as timestamp(6))                                       as valid_to,
    true                                                             as is_current
from series s
