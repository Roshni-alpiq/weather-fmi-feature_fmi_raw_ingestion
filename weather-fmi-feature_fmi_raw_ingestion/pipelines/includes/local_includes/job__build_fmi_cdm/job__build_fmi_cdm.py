"""Build the FMI CDM (second DP layer) with dbt on Athena.

Runs, in this order:   dbt deps -> dbt seed -> dbt run (tl, cdm, dp) 
Input : Iceberg table <AWS_GLUE_DATABASE>.psa_fmi_raw  (job "Ingest FMI Raw To Iceberg")
Output: Iceberg tables d_fmi_weather_series, f_fmi_weather_observation in AWS_GLUE_DATABASE
        views fmi_weather_series, fmi_weather_observation in AWS_GLUE_DATA_PRODUCT_DATABASE (output port)

Environment (all set by job-config.yml / the reference project): AWS_GLUE_DATABASE,
AWS_GLUE_DATA_PRODUCT_DATABASE, AWS_ATHENA_QUERY_RESULT_S3_LOCATION, TEAM_S3_BUCKET, DATA_PRODUCT_NAME_SNAKECASE,
BRANCHED_ENV_NAME_SNAKECASE, DATA_PRODUCT_TECHNICAL_NAME_SNAKECASE, ENVIRONMENT_NAME_LOWERCASE,
BRANCHED_ENV_NAME_KEBABCASE, optional AWS_ATHENA_WORKGROUP, DBT_FULL_REFRESH, DBT_SKIP_TESTS.
"""
from __future__ import annotations

import logging
import os
import subprocess
import sys
from pathlib import Path

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s - %(message)s")
logger = logging.getLogger("build_fmi_cdm")

PROJECT_DIR = Path(os.environ.get("CI_PROJECT_DIR", Path(__file__).resolve().parents[4]))
DBT_DIR = PROJECT_DIR / "dataops" / "modelling"


def athena_workgroup(env: dict[str, str]) -> str:
    """Same rule as base_job__run_athena_query: explicit variable, else the data product workgroup."""
    explicit = env.get("AWS_ATHENA_WORKGROUP", "").strip()
    if explicit:
        return explicit
    technical = env["DATA_PRODUCT_TECHNICAL_NAME_SNAKECASE"]
    if env["ENVIRONMENT_NAME_LOWERCASE"] == "feature":
        # feature branches share one non-dp workgroup
        return f"{technical}__{env['BRANCHED_ENV_NAME_KEBABCASE']}"
    return f"dp__{technical}__{env['ENVIRONMENT_NAME_LOWERCASE']}"


def build_env(env: dict[str, str]) -> dict[str, str]:
    """Environment variables used by dataops/modelling/profiles/profiles.yml."""
    required = ["AWS_GLUE_DATABASE", "AWS_GLUE_DATA_PRODUCT_DATABASE", "AWS_ATHENA_QUERY_RESULT_S3_LOCATION",
                "TEAM_S3_BUCKET", "DATA_PRODUCT_NAME_SNAKECASE", "BRANCHED_ENV_NAME_SNAKECASE",
                "DATA_PRODUCT_TECHNICAL_NAME_SNAKECASE", "ENVIRONMENT_NAME_LOWERCASE"]
    missing = [k for k in required if not env.get(k)]
    if missing:
        raise SystemExit(f"Missing environment variables: {', '.join(missing)}")
    out = dict(env)
    out["DBT_ATHENA_WORKGROUP"] = athena_workgroup(env)
    out["DBT_ATHENA_S3_STAGING_DIR"] = env["AWS_ATHENA_QUERY_RESULT_S3_LOCATION"].rstrip("/") + "/dbt/"
    out["DBT_ATHENA_S3_DATA_DIR"] = (
        f"s3://{env['TEAM_S3_BUCKET']}/{env['DATA_PRODUCT_NAME_SNAKECASE']}/"
        f"{env['BRANCHED_ENV_NAME_SNAKECASE']}/sources/fmi/bus/"
    )
    out["DBT_PROFILES_DIR"] = str(DBT_DIR / "profiles")
    out["DBT_PROJECT_DIR"] = str(DBT_DIR)
    out.setdefault("AWS_REGION", "eu-central-1")
    return out


def commands(env: dict[str, str]) -> list[list[str]]:
    full = env.get("DBT_FULL_REFRESH", "false").lower() == "true"
    refresh = ["--full-refresh"] if full else []
    cmds = [
        ["dbt", "deps"],
        ["dbt", "seed", *refresh],
        # Two steps so the output port views (tag: dp) are built only after ALL cdm tables (tag: cdm) succeeded.
        # The ref() graph alone would let fmi_weather_series finish before f_fmi_weather_observation or the AWB mapping.
        # The tl model is ephemeral and is compiled into the cdm models, so it needs no step of its own.
        ["dbt", "run", "--select", "tag:cdm", *refresh],
        ["dbt", "run", "--select", "tag:dp", *refresh],
    ]
    if env.get("DBT_SKIP_TESTS", "false").lower() != "true":
        # dbt tests here are structural (keys, accepted values); quality tests proper are out of scope
        cmds.append(["dbt", "test"])
    return cmds


def main() -> int:
    env = build_env(dict(os.environ))
    logger.info("Glue DB %s | port DB %s | workgroup %s", env["AWS_GLUE_DATABASE"],
                env["AWS_GLUE_DATA_PRODUCT_DATABASE"], env["DBT_ATHENA_WORKGROUP"])
    for cmd in commands(env):
        logger.info("Running: %s", " ".join(cmd))
        result = subprocess.run(cmd, cwd=DBT_DIR, env=env, check=False)
        if result.returncode != 0:
            logger.error("%s failed with exit code %s", " ".join(cmd), result.returncode)
            return result.returncode
    return 0


if __name__ == "__main__":
    sys.exit(main())
