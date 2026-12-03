{#- AWB mapping: alpiq_series_id <-> legacy_ts_id, one row per alias. FMI counterpart of d_dtn_awb_series_mapping.
    INTERNAL: not exposed through an output port and not an output port until the location is decided
    (docs/cdm/awb_mapping_proposal.md). Series that exist in the CDM but have no alias row are listed with
    status NO_ALIAS so gaps are visible. -#}

with aliases as (

    select
        alpiq_series_name,
        legacy_system,
        legacy_path,
        legacy_ts_id,
        is_canonical,
        status
    from {{ ref('ref_fmi_awb_series_mapping_seed') }}

)

select
    s.sys_bkey                                   as alpiq_series_id,
    s.alpiq_series_name,
    coalesce(a.legacy_system, 'AWB')             as legacy_system,
    a.legacy_path,
    a.legacy_ts_id,
    coalesce(a.is_canonical, false)              as is_canonical,
    coalesce(a.status, 'NO_ALIAS')               as status
from {{ ref('d_fmi_weather_series') }} s
left join aliases a
       on a.alpiq_series_name = s.alpiq_series_name
