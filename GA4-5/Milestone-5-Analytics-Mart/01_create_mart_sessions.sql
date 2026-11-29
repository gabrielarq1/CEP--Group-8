-- ============================================================
-- IBM 6500 | Milestone 5: Analytics Mart v1 | Group 8
-- Step 0 + Object 1: dataset + mart_sessions (TABLE)
-- Grain: ONE ROW PER SESSION (user_pseudo_id + ga_session_id)
-- Source: bigquery-public-data.ga4_obfuscated_sample_ecommerce
-- Window: 2020-11-01 to 2021-01-31 (full sample)
-- This is the only object that uses UNNEST. Everything downstream
-- reads flat columns from here.
-- Note: not partitioned on purpose. BigQuery sandbox expires
-- partitions older than 60 days, which would delete all 2020 data.
-- Clustered instead, which still speeds up filtered queries.
-- ============================================================

-- Step 0: create the mart dataset (same US location as the source)
CREATE SCHEMA IF NOT EXISTS `gen-lang-client-0044636010.ga4_mart`
OPTIONS (location = 'US');

-- Object 1: session-level table
CREATE OR REPLACE TABLE `gen-lang-client-0044636010.ga4_mart.mart_sessions`
CLUSTER BY session_date, channel_group, device_category
AS
WITH events AS (
  -- Flatten the parameters we need once, at event level
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS ga_session_id,
    PARSE_DATE('%Y%m%d', event_date) AS event_date,
    event_timestamp,
    event_name,
    REGEXP_REPLACE(
      (SELECT value.string_value FROM UNNEST(event_params) WHERE key = 'page_location'),
      r'\?.*$', '')                                                                    AS page_location,
    (SELECT value.string_value FROM UNNEST(event_params) WHERE key = 'page_title')      AS page_title,
    (SELECT COALESCE(value.string_value, CAST(value.int_value AS STRING))
       FROM UNNEST(event_params) WHERE key = 'session_engaged')                         AS session_engaged,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'engagement_time_msec') AS engagement_time_msec,
    ecommerce.purchase_revenue_in_usd,
    traffic_source.source  AS first_user_source,
    traffic_source.medium  AS first_user_medium,
    traffic_source.name    AS first_user_campaign,
    device.category        AS device_category,
    device.operating_system,
    device.web_info.browser AS browser,
    geo.country,
    geo.region
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
)
SELECT
  -- Identifiers
  CONCAT(user_pseudo_id, '-', CAST(ga_session_id AS STRING)) AS session_key,
  user_pseudo_id,
  ga_session_id,
  MIN(event_date)                                       AS session_date,
  TIMESTAMP_MICROS(MIN(event_timestamp))                AS session_start_ts,

  -- Landing page = first page_view of the session
  ARRAY_AGG(IF(event_name = 'page_view', page_location, NULL) IGNORE NULLS
            ORDER BY event_timestamp LIMIT 1)[SAFE_OFFSET(0)] AS landing_page,
  ARRAY_AGG(IF(event_name = 'page_view', page_title, NULL) IGNORE NULLS
            ORDER BY event_timestamp LIMIT 1)[SAFE_OFFSET(0)] AS landing_page_title,

  -- Acquisition (user's FIRST source, the only source field in this export)
  ANY_VALUE(first_user_source)   AS first_user_source,
  ANY_VALUE(first_user_medium)   AS first_user_medium,
  ANY_VALUE(first_user_campaign) AS first_user_campaign,
  CASE
    WHEN ANY_VALUE(first_user_medium) IN ('<Other>', '(data deleted)')
      OR ANY_VALUE(first_user_medium) IS NULL                          THEN 'Unattributed (obfuscated)'
    WHEN ANY_VALUE(first_user_source) = '(direct)'                     THEN 'Direct'
    WHEN ANY_VALUE(first_user_medium) = 'organic'                      THEN 'Organic Search'
    WHEN ANY_VALUE(first_user_medium) IN ('cpc', 'ppc', 'paid')        THEN 'Paid Search'
    WHEN ANY_VALUE(first_user_medium) = 'referral'                     THEN 'Referral'
    WHEN LOWER(ANY_VALUE(first_user_medium)) LIKE '%email%'            THEN 'Email'
    ELSE 'Other'
  END                                                                  AS channel_group,

  -- Device and geo (first value seen in the session)
  ANY_VALUE(device_category)   AS device_category,
  ANY_VALUE(operating_system)  AS operating_system,
  ANY_VALUE(browser)           AS browser,
  ANY_VALUE(country)           AS country,
  ANY_VALUE(region)            AS region,

  -- Metrics (all additive)
  COUNT(*)                                        AS events,
  COUNTIF(event_name = 'page_view')               AS page_views,
  COUNTIF(event_name = 'view_item')               AS view_item_events,
  COUNTIF(event_name = 'add_to_cart')             AS add_to_cart_events,
  COUNTIF(event_name = 'begin_checkout')          AS begin_checkout_events,
  COUNTIF(event_name = 'add_payment_info')        AS add_payment_info_events,
  COUNTIF(event_name = 'purchase')                AS purchases,
  ROUND(SUM(IF(event_name = 'purchase', purchase_revenue_in_usd, 0)), 2) AS revenue_usd,
  ROUND(SUM(IFNULL(engagement_time_msec, 0)) / 1000, 1)                  AS engagement_time_sec,

  -- Session flags (0/1, so they sum into counts)
  IF(MAX(session_engaged) = '1', 1, 0)                   AS is_engaged_session,
  IF(COUNTIF(event_name = 'first_visit') > 0, 1, 0)       AS is_new_user,
  IF(COUNTIF(event_name = 'view_item') > 0, 1, 0)         AS has_view_item,
  IF(COUNTIF(event_name = 'add_to_cart') > 0, 1, 0)       AS has_add_to_cart,
  IF(COUNTIF(event_name = 'begin_checkout') > 0, 1, 0)    AS has_begin_checkout,
  IF(COUNTIF(event_name = 'purchase') > 0, 1, 0)          AS is_converting_session
FROM events
WHERE ga_session_id IS NOT NULL        -- events without a session id can't be sessionized (counted in validation V5)
GROUP BY user_pseudo_id, ga_session_id;
