{#-
  Parses the raw FMI table into one row per station and hour (technical clean-up only).

  Raw row = one file (or a chunk of it). DATA = JSON array with one object per station and the hourly
  values nested in `observations` (see platform.sql, macro fmi_observations), produced by
  fmi.py calling the FMI stored query fmi::observations::weather::hourly::multipointcoverage
  (TA_PT1H_AVG, last 10 days).

  Series are keyed on the WMO station id (e.g. 02917 for Kuopio), not on fmisid (101570), so
  series line up with DTN. generate_input.py fetches the WMO id from FMI station metadata and
  includes it in the raw JSON; fmisid is kept as location_fmi_id for traceability.
-#}

with obs as (

    {{ fmi_observations(source('psa', 'psa_fmi_raw_v1')) }}

),

typed as (

    select
        sys_loadid,
        cast(location_wmo_id as varchar)                                         as location_wmo_id,
        cast(fmisid as varchar)                                                  as location_fmi_id,    -- fmisid, kept for traceability only
        name_fi                                                                  as location_name_fi,
        station_name                                                             as location_name,
        cast(latitude  as decimal(9, 6))                                         as latitude,
        cast(longitude as decimal(9, 6))                                         as longitude,
        'TEMPERATURE'                                                            as parameter,   -- FMI TA_PT1H_AVG
        'OBS'                                                                    as measure_type,
        'H'                                                                      as resolution,
        unit,
        upper(timezone)                                                          as source_timezone,
        with_timezone(observed_at, 'UTC')                                        as value_time,
        cast(temperature as decimal(12, 4))                                      as value,
        -- PSA has no ingestion timestamp, sys_loadid is YYYYMMDDHHMMSS (UTC)
        with_timezone(date_parse(cast(sys_loadid as varchar), '%Y%m%d%H%i%s'), 'UTC') as ingestion_time
    from obs

)

select
    sys_loadid,
    'FMI'                                                                        as provider_code,
    location_wmo_id,
    location_fmi_id,
    location_name,
    location_name_fi,
    latitude,
    longitude,
    parameter,
    measure_type,
    resolution,
    unit,
    source_timezone,
    value_time,
    value,
    ingestion_time,
    {{ fmi_series_name('parameter', 'location_wmo_id', 'measure_type', 'resolution') }} as alpiq_series_name,
    {{ fmi_series_id('parameter', 'location_wmo_id', 'measure_type', 'resolution') }}   as sys_bkey
from typed
where value_time is not null
  and value is not null
  and location_wmo_id is not null
