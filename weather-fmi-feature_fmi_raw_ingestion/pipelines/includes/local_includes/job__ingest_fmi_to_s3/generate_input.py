"""
FMI Weather API Input Generator 
Uses the FMI legacy query with a rolling UTC window.
- Makes actual API calls via fmiopendata library
- Parses XML/GML into structured data
- Converts to JSON
- Uploads directly to S3 (bypasses base job HTTP calling)
"""

import os
import json
import logging
import sys
from pathlib import Path
from datetime import datetime, timedelta, timezone as datetime_timezone
import uuid

import pandas as pd
import fmiopendata.wfs
from fmiopendata import station as fmi_station
import boto3

logging.basicConfig(
    format='%(asctime)s %(levelname)s %(message)s',
    level=logging.INFO,
    stream=sys.stderr
)
logger = logging.getLogger(__name__)

# Configuration paths (set by job-config.yml)
SOURCE_ENDPOINT_CONFIG_PATH = Path(os.environ.get('SOURCE_ENDPOINT_CONFIG_PATH', '.'))
INPUT_JSON_PATH = Path(os.getenv('INPUT_JSON_PATH', 'input_params.json'))

# FMI station configuration (from legacy fmi.py)
FMI_STATIONS = {
    100968: 'Vantaa Helsinki-Vantaa airport',
    101570: 'Siilinjärvi Kuopio airport'
}

# FMI API constraints (from legacy fmi.py)
PERIOD_PER_REQUEST = 30  # days - FMI WFS API limit
LOOKBACK_DAYS = 10  # days - how far back to fetch


def get_station_wmo_ids(fmi_sids: dict):
    """Fetch WMO identifiers from FMI station metadata, keyed by FMI station ID."""
    wmo_ids = {}

    for fmi_sid in fmi_sids:
        station_response = fmi_station.download_and_parse(
            query_id='fmi::ef::stations',
            args=[f'fmisid={fmi_sid}']
        )
        station_info = station_response.get_station_by_id(str(fmi_sid))
        if station_info is None or not station_info.get('wmo'):
            raise ValueError(f'FMI station {fmi_sid} has no WMO identifier')

        # FMI may omit the leading zero from a five-digit WMO station number.
        wmo_id = station_info['wmo'].strip()
        if not wmo_id.isdigit():
            raise ValueError(f'FMI station {fmi_sid} has an invalid WMO identifier: {wmo_id!r}')
        wmo_ids[fmi_sid] = wmo_id.zfill(5)
        logger.info(f'FMI station {fmi_sid} has WMO identifier {wmo_ids[fmi_sid]}')

    return wmo_ids


def get_observations(fmi_sids: dict):
    """
    Fetch observations from FMI API using fmiopendata library.
    Uses the legacy query parameters over a rolling 10-day UTC window.

    Args:
        fmi_sids: Dict of {station_id: station_name}

    Returns:
        Tuple of (DataFrame with observations, dict of station metadata)
    """
    valid_to = datetime.now(datetime_timezone.utc).replace(minute=0, second=0, microsecond=0)
    valid_from = valid_to - timedelta(days=LOOKBACK_DAYS)
    wmo_ids = get_station_wmo_ids(fmi_sids)

    logger.info(
        f'Retrieving observations for FMI stations '
        f'{", ".join("%s %s" % (name, sid) for sid, name in fmi_sids.items())}.'
    )

    period_per_request = pd.Timedelta(days=PERIOD_PER_REQUEST)

    start_times = pd.date_range(
        valid_from, valid_to, freq=period_per_request, inclusive='left'
    )

    observation_periods = {sid: [] for sid in fmi_sids}
    timeseries_infos = {}

    for start_time in start_times:
        end_time = min(start_time + period_per_request, valid_to)
        start_time_utc = start_time.strftime('%Y-%m-%dT%H:%M:%SZ')
        end_time_utc = end_time.strftime('%Y-%m-%dT%H:%M:%SZ')
        logger.info(f'Retrieving from {start_time_utc} till {end_time_utc}.')

        # Build args list EXACTLY like fmi.py lines 63-68
        args = [
            f'starttime={start_time_utc}',
            f'endtime={end_time_utc}',
            'parameters=TA_PT1H_AVG',
            'timeseries=True'
        ] + [f'fmisid={sid}' for sid in fmi_sids.keys()]

        try:
            # Call fmiopendata EXACTLY like fmi.py lines 69-71
            logger.info(f'Calling fmiopendata.wfs.download_stored_query with {len(args)} args')
            response = fmiopendata.wfs.download_stored_query(
                query_id='fmi::observations::weather::hourly::multipointcoverage',
                args=args
            )

            # Extract data EXACTLY like fmi.py lines 73-74
            data = response.data
            locations = response.location_metadata

            logger.info(f'Got response with {len(data)} locations')

            # Process each location - EXACTLY like fmi.py lines 76-96
            for name_fi, timeseries in data.items():
                location = locations[name_fi]
                fmi_sid = location['fmisid']
                latitude = location['latitude']
                longitude = location['longitude']
                unit = timeseries['Air temperature']['unit']
                timezone = 'utc'

                name_en = fmi_sids[fmi_sid]

                logger.info(f'Processing {fmi_sid}: {name_en} at ({latitude}, {longitude})')

                observation = pd.Series(
                    index=timeseries['times'],
                    data=timeseries['Air temperature']['values']
                )
                observation_periods[fmi_sid].append(observation)

                timeseries_infos[fmi_sid] = {
                    'name_fi': name_fi,
                    'name_en': name_en,
                    'location': (longitude, latitude),
                    'unit': unit,
                    'timezone': timezone,
                    'fmisid': fmi_sid,
                    'location_wmo_id': wmo_ids[fmi_sid]
                }

        except Exception as e:
            logger.error(f'Error fetching data for period {start_time}Z to {end_time}Z: {e}')
            raise

    # Combine all observations
    observations = {}
    for fmi_sid, periods in observation_periods.items():
        if not periods:
            logger.warning(f'No observations for station {fmi_sid}')
            continue

        observations_concat = pd.concat(periods, sort=True)
        observations_concat = observations_concat[
            ~observations_concat.index.duplicated(keep='first')
        ]
        observations[fmi_sid] = observations_concat

        logger.info(
            f'Station {fmi_sid}: {len(observations_concat)} observations collected'
        )

    return observations, timeseries_infos


def convert_observations_to_json(observations: dict, timeseries_infos: dict):
    """
    Convert pandas DataFrames to JSON-serializable format for S3 upload.

    Returns list of dicts, one per station with all time-value pairs.
    """
    json_data = []

    for fmi_sid, obs_series in observations.items():
        info = timeseries_infos[fmi_sid]

        # Build time-value pairs
        time_values = []
        for value_time, value in obs_series.items():
            # Skip NaN values (same logic as legacy fmi.py)
            if not pd.isna(value):
                time_values.append({
                    'time': value_time.isoformat(),
                    'temperature': float(value)
                })

        station_data = {
            'fmisid': fmi_sid,
            'location_wmo_id': info['location_wmo_id'],
            'station_name': info['name_en'],
            'name_fi': info['name_fi'],
            'location': {
                'latitude': info['location'][1],
                'longitude': info['location'][0]
            },
            'unit': info['unit'],
            'timezone': info['timezone'],
            'observation_count': len(time_values),
            'observations': time_values
        }

        json_data.append(station_data)
        logger.info(f'Converted {fmi_sid}: {len(time_values)} observations to JSON')

    return json_data


def upload_to_s3(json_data: list):
    """
    Upload observations directly to S3.

    Uses environment variables:
    - TEAM_S3_BUCKET: S3 bucket name
    - BRANCHED_ENV_NAME_SNAKECASE: Environment name (dev, staging, prod, etc.)
    """
    try:
        # Get S3 configuration from environment
        s3_bucket = os.getenv('TEAM_S3_BUCKET', '')
        env_name = os.getenv('BRANCHED_ENV_NAME_SNAKECASE', 'dev')
        data_product_name = os.getenv('DATA_PRODUCT_NAME_SNAKECASE', 'weather_fmi')

        if not s3_bucket:
            logger.warning('TEAM_S3_BUCKET not set, skipping S3 upload')
            return False

        # Build S3 path matching the endpoint configuration
        load_id = str(uuid.uuid4())
        sequence = '1'
        s3_key = f'{data_product_name}/{env_name}/src/FMI_weather_Hourly_data_{load_id}_{sequence}.json'

        # Create S3 client and upload
        s3_client = boto3.client('s3')

        logger.info(f'Uploading to S3: s3://{s3_bucket}/{s3_key}')

        s3_client.put_object(
            Bucket=s3_bucket,
            Key=s3_key,
            Body=json.dumps(json_data, indent=4, default=str),
            ContentType='application/json'
        )

        logger.info(f'✅ Successfully uploaded to S3: s3://{s3_bucket}/{s3_key}')
        return True

    except Exception as e:
        logger.error(f'Failed to upload to S3: {e}')
        raise


def generate_output_json_file():
    """
    Main function to generate input parameters for the FMI API ingestion job.

    Workflow:
    1. Call fmiopendata to fetch observations from FMI API
    2. Parse structured response into pandas DataFrames
    3. Convert to JSON format
    4. Write to input.json (for reference)
    5. Upload directly to S3

    This approach bypasses the base job's HTTP calling since we handle
    the API call and XML parsing ourselves.
    """
    logger.info('=== FMI Weather API - Generating Input Parameters ===')

    try:
        # Step 1: Fetch observations using fmiopendata (same as legacy fmi.py)
        observations, timeseries_infos = get_observations(FMI_STATIONS)
        logger.info(f'Retrieved observations for {len(observations)} stations')

        # Step 2: Convert to JSON format
        json_data = convert_observations_to_json(observations, timeseries_infos)

        # Step 3: Write to input.json file (for reference/debugging)
        output = {
            'fmi_api': json_data
        }

        with INPUT_JSON_PATH.open('w', encoding='utf8') as f:
            json.dump(output, f, indent=4, default=str)

        logger.info(f'Input parameters written to: {INPUT_JSON_PATH.as_posix()}')
        logger.info(f'Total stations: {len(json_data)}')

        # Count total observations
        total_obs = sum(s['observation_count'] for s in json_data)
        logger.info(f'Total observations to be ingested: {total_obs}')

        # Step 4: Upload directly to S3
        logger.info('Uploading observations to S3...')
        upload_to_s3(json_data)

    except Exception as e:
        logger.error(f'Failed to generate input parameters: {e}')
        raise


if __name__ == '__main__':
    generate_output_json_file()
