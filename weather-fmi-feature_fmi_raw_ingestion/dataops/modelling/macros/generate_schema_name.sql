-- Schema naming for Athena/Glue.
-- * no custom schema   -> target.schema (= internal Glue DB, AWS_GLUE_DATABASE)
-- * custom schema set  -> used 1:1 as the Glue database name (the ports pass AWS_GLUE_DATA_PRODUCT_DATABASE).
-- No prefix/suffix is added: Glue database names are fixed by the platform provisioning.
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}

