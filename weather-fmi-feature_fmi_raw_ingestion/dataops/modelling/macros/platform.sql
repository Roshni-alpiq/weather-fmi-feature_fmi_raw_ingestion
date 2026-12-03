{#- Platform helpers for the FMI (Finnish Meteorological Institute) hourly weather package.
    The raw layer is an Iceberg table written by base_job__ingest_s3_to_iceberg:
    one row per chunk, the source rows as a JSON array in the column `data`. On Athena dbt
    unpacks that array. For local runs on DuckDB the raw layer is typed Parquet views, so the
    same models run in both places. #confirm about this raw parquet file and duckdb

    Source: FMI hourly air temperature (TA_PT1H_AVG), see generate_input.py. One source row = one station,
    with its hourly values nested inside:

      {"fmisid": 100968,
       "location_wmo_id": "02974",
       "station_name": "Vantaa Helsinki-Vantaa airport",
       "name_fi": "Helsinki-Vantaa lentoasema",
       "location": {"latitude": 60.32937, "longitude": 24.97274},
       "unit": "degC", "timezone": "utc", "observation_count": 241,
       "observations": [{"time": "2026-11-16T00:00:00", "temperature": 6.0}, ...]}

    Because of the nesting, the generic raw_rows() (flat rows only) is not enough: use
    fmi_observations() which unpacks the station array and then its observations array,
    returning one row per station and hour.

      {{ weather_fmi.fmi_observations(source('fmi', 'raw_fmi_hourly')) }}
-#}

{#- One row per station and hour, typed:
      fmisid bigint, location_wmo_id varchar, station_name varchar, name_fi varchar, latitude double, longitude double,
      unit varchar, timezone varchar, observed_at timestamp (UTC), temperature double.
    Observation times arrive as ISO strings without offset (2026-11-16T00:00:00); the source
    timezone is "utc", so they are read as UTC. Rows without a temperature are dropped. -#}
{% macro fmi_observations(source_table) %}
  {{ return(adapter.dispatch('fmi_observations', 'weather_fmi')(source_table)) }}
{% endmacro %}

{% macro default__fmi_observations(source_table) %}
  select
    s.fmisid as fmisid,
    s.location_wmo_id as location_wmo_id,
    s.station_name as station_name,
    s.name_fi as name_fi,
    s.location.latitude as latitude,
    s.location.longitude as longitude,
    s.unit as unit,
    s.timezone as timezone,
    cast(date_parse(substr(o.time, 1, 19), '%Y-%m-%dT%H:%i:%s') as timestamp) as observed_at,
    o.temperature as temperature
  from {{ source_table }} as t
  cross join unnest(
    cast(json_parse(t.data) as array(row(
      fmisid bigint,
      location_wmo_id varchar,
      station_name varchar,
      name_fi varchar,
      location row(latitude double, longitude double),
      unit varchar,
      timezone varchar,
      observations array(row(time varchar, temperature double))
    )))
  ) as u (s)
  cross join unnest(s.observations) as v (o)
  where o.temperature is not null
{% endmacro %}

{% macro duckdb__fmi_observations(source_table) %}
  select
    s.fmisid as fmisid,
    s.location_wmo_id as location_wmo_id,
    s.station_name as station_name,
    s.name_fi as name_fi,
    s.location.latitude as latitude,
    s.location.longitude as longitude,
    s.unit as unit,
    s.timezone as timezone,
    cast(strptime(substr(o.time, 1, 19), '%Y-%m-%dT%H:%M:%S') as timestamp) as observed_at,
    o.temperature as temperature
  from (
    select unnest(from_json(t.data, '[{
      "fmisid":"BIGINT",
      "location_wmo_id":"VARCHAR",
      "station_name":"VARCHAR",
      "name_fi":"VARCHAR",
      "location":{"latitude":"DOUBLE","longitude":"DOUBLE"},
      "unit":"VARCHAR",
      "timezone":"VARCHAR",
      "observations":[{"time":"VARCHAR","temperature":"DOUBLE"}]
    }]')) as s
    from {{ source_table }} as t
  ) as u,
  unnest(u.s.observations) as v (o)
  where o.temperature is not null
{% endmacro %}


{#- One row per source row, with only the declared fields, typed (flat sources only). `fields`
    maps a field name in the source row to a type: varchar, double, bigint, date or timestamp.
    Timestamps arrive as ISO strings (2026-11-16T12:00:00.000Z) and are converted to UTC.
    Kept for other flat FMI datasets; the hourly temperature file needs fmi_observations(). -#}
{% macro raw_rows(source_table, fields) %}
  {{ return(adapter.dispatch('raw_rows', 'weather_fmi')(source_table, fields)) }}
{% endmacro %}

{% macro default__raw_rows(source_table, fields) %}
  select
    {%- for name, type in fields.items() %}
    {% if type == 'timestamp' -%}
      cast(from_unixtime(to_unixtime(from_iso8601_timestamp(r.{{ name }})), 'UTC') as timestamp)
    {%- elif type == 'date' -%}
      cast(r.{{ name }} as date)
    {%- else -%}
      r.{{ name }}
    {%- endif %} as {{ name }}{{ "," if not loop.last }}
    {%- endfor %}
  from {{ source_table }} as t
  cross join unnest(
    cast(json_parse(t.data) as array(row(
      {%- for name, type in fields.items() %}
      {{ name }} {{ 'varchar' if type in ('timestamp', 'date') else type }}{{ "," if not loop.last }}
      {%- endfor %}
    )))
  ) as u (r)
{% endmacro %}

{#- UTC timestamp without time zone. -#}
{% macro to_utc(col) %}{{ return(adapter.dispatch('to_utc', 'weather_fmi')(col)) }}{% endmacro %}
{% macro default__to_utc(col) %}cast({{ col }} as timestamp){% endmacro %}

{% macro utc_now() %}{{ return(adapter.dispatch('utc_now', 'weather_fmi')()) }}{% endmacro %}
{% macro default__utc_now() %}cast(current_timestamp as timestamp){% endmacro %}

{#- md5 hex of the given columns, NULL-safe. Used for the placeholder series keys. -#}
{% macro hash_columns(cols) %}{{ return(adapter.dispatch('hash_columns', 'weather_fmi')(cols)) }}{% endmacro %}
{% macro default__hash_columns(cols) -%}
  lower(to_hex(md5(to_utf8(concat_ws('|'
  {%- for c in cols %}, coalesce(cast({{ c }} as varchar), '~'){% endfor -%}
  ))))){%- endmacro %}


{#- Timestamp n hours before now, UTC, without time zone. Used by the freshness test. -#}
{% macro hours_ago(n) %}{{ return(adapter.dispatch('hours_ago', 'weather_fmi')(n)) }}{% endmacro %}
{% macro default__hours_ago(n) %}(cast(current_timestamp as timestamp) - interval '{{ n }}' hour){% endmacro %}


{% macro fmi_series_name(parameter, location_id, measure_type, resolution) -%}
concat(
  cast({{ parameter }} as varchar), '.',
  cast({{ location_id }} as varchar), '.',
  cast({{ measure_type }} as varchar), '.FMI.',
  cast({{ resolution }} as varchar)
)
{%- endmacro %}

{% macro fmi_series_id(parameter, location_id, measure_type, resolution) -%}
concat_ws('||',
  cast({{ parameter }} as varchar),
  cast({{ location_id }} as varchar),
  cast({{ measure_type }} as varchar),
  'FMI',
  cast({{ resolution }} as varchar)
)
{%- endmacro %}

{% macro fmi_series_key(parameter, location_id, measure_type, resolution, valid_from) -%}
{{ return(adapter.dispatch('fmi_series_key', 'weather_fmi')(parameter, location_id, measure_type, resolution, valid_from)) }}
{%- endmacro %}

{% macro default__fmi_series_key(parameter, location_id, measure_type, resolution, valid_from) -%}
lower(to_hex(sha256(to_utf8(concat_ws('||',
    cast({{ parameter }} as varchar),
    cast({{ location_id }} as varchar),
    cast({{ measure_type }} as varchar),
    'FMI',
    cast({{ resolution }} as varchar),
    cast({{ valid_from }} as varchar)
  )))))
{%- endmacro %}

{% macro duckdb__fmi_series_key(parameter, location_id, measure_type, resolution, valid_from) -%}
sha256(concat_ws('||',
    cast({{ parameter }} as varchar),
    cast({{ location_id }} as varchar),
    cast({{ measure_type }} as varchar),
    'FMI',
    cast({{ resolution }} as varchar),
    cast({{ valid_from }} as varchar)
  ))
{%- endmacro %}


{#- ---- Local DuckDB variants (not used on Athena) ----------------------------------------- -#}

{% macro duckdb__raw_rows(source_table, fields) %}
  select
    {%- for name, type in fields.items() %}
    {% if type == 'timestamp' -%}
      (cast(u.r.{{ name }} as timestamptz) at time zone 'UTC')
    {%- elif type == 'date' -%}
      cast(u.r.{{ name }} as date)
    {%- else -%}
      u.r.{{ name }}
    {%- endif %} as {{ name }}{{ "," if not loop.last }}
    {%- endfor %}
  from (
    select unnest(from_json(t.data, '[{
      {%- for name, type in fields.items() -%}
      "{{ name }}":"{{ 'VARCHAR' if type in ('timestamp', 'date') else type | upper }}"{{ "," if not loop.last }}
      {%- endfor -%}
    }]')) as r
    from {{ source_table }} as t
  ) as u
{% endmacro %}

{% macro duckdb__to_utc(col) %}cast({{ col }} as timestamp){% endmacro %}
{% macro duckdb__utc_now() %}(current_timestamp at time zone 'UTC'){% endmacro %}
{% macro duckdb__hash_columns(cols) %}md5(concat_ws('|'
  {%- for c in cols %}, coalesce(cast({{ c }} as varchar), '~'){% endfor -%}
)){% endmacro %}
{% macro duckdb__hours_ago(n) %}((current_timestamp at time zone 'UTC') - interval '{{ n }}' hour){% endmacro %}
