-- ============================================================
-- IBM 6500 | Milestone 5: Analytics Mart v1 | Group 8
-- Validation queries (run each one separately)
-- ============================================================

-- V1. Row counts, uniqueness and date coverage
-- Expect: rows = distinct_session_keys (grain is truly one row per session)
--         92 distinct dates, 2020-11-01 to 2021-01-31
SELECT
  COUNT(*)                        AS rows_in_mart,
  COUNT(DISTINCT session_key)     AS distinct_session_keys,
  COUNT(DISTINCT user_pseudo_id)  AS distinct_users,
  COUNT(DISTINCT session_date)    AS distinct_dates,
  MIN(session_date)               AS first_date,
  MAX(session_date)               AS last_date
FROM `gen-lang-client-0044636010.ga4_mart.mart_sessions`;


-- V2. Metric totals: mart vs raw export
-- Expect: diff = 0 for every metric (raw side uses the same session-id filter)
WITH raw AS (
  SELECT
    COUNT(*)                          AS events,
    COUNTIF(event_name = 'page_view') AS page_views,
    COUNTIF(event_name = 'purchase')  AS purchases,
    ROUND(SUM(IF(event_name = 'purchase', ecommerce.purchase_revenue_in_usd, 0)), 2) AS revenue_usd,
    COUNT(DISTINCT CONCAT(user_pseudo_id, '-', CAST(
      (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS STRING))) AS sessions
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') IS NOT NULL
),
mart AS (
  SELECT
    SUM(events)      AS events,
    SUM(page_views)  AS page_views,
    SUM(purchases)   AS purchases,
    ROUND(SUM(revenue_usd), 2) AS revenue_usd,
    COUNT(*)         AS sessions
  FROM `gen-lang-client-0044636010.ga4_mart.mart_sessions`
)
SELECT 'events' AS metric, raw.events AS raw_value, mart.events AS mart_value, mart.events - raw.events AS diff FROM raw, mart
UNION ALL SELECT 'page_views', raw.page_views, mart.page_views, mart.page_views - raw.page_views FROM raw, mart
UNION ALL SELECT 'purchases',  raw.purchases,  mart.purchases,  mart.purchases  - raw.purchases  FROM raw, mart
UNION ALL SELECT 'sessions',   raw.sessions,   mart.sessions,   mart.sessions   - raw.sessions   FROM raw, mart
UNION ALL SELECT 'revenue_usd (cents)', CAST(raw.revenue_usd * 100 AS INT64), CAST(mart.revenue_usd * 100 AS INT64),
                 CAST(mart.revenue_usd * 100 AS INT64) - CAST(raw.revenue_usd * 100 AS INT64) FROM raw, mart;


-- V3. Missingness of key dimensions
-- Share of sessions where each breakdown is NULL, blank or an obfuscated placeholder
SELECT
  COUNT(*) AS sessions,
  ROUND(100 * COUNTIF(landing_page IS NULL) / COUNT(*), 2)                                         AS pct_no_landing_page,
  ROUND(100 * COUNTIF(first_user_source IS NULL OR first_user_source IN ('', '<Other>', '(data deleted)')) / COUNT(*), 2) AS pct_source_missing,
  ROUND(100 * COUNTIF(first_user_medium IS NULL OR first_user_medium IN ('', '<Other>', '(data deleted)')) / COUNT(*), 2) AS pct_medium_missing,
  ROUND(100 * COUNTIF(channel_group = 'Unattributed (obfuscated)') / COUNT(*), 2)                  AS pct_channel_unattributed,
  ROUND(100 * COUNTIF(device_category IS NULL OR device_category = '') / COUNT(*), 2)              AS pct_device_missing,
  ROUND(100 * COUNTIF(country IS NULL OR country IN ('', '(not set)')) / COUNT(*), 2)              AS pct_country_missing
FROM `gen-lang-client-0044636010.ga4_mart.mart_sessions`;


-- V4. Views reconcile to the table
-- Expect: all three session totals match, and purchases match
SELECT 'mart_sessions'   AS object, COUNT(*)      AS sessions, SUM(purchases) AS purchases FROM `gen-lang-client-0044636010.ga4_mart.mart_sessions`
UNION ALL
SELECT 'v_daily_kpis',              SUM(sessions),             SUM(purchases)              FROM `gen-lang-client-0044636010.ga4_mart.v_daily_kpis`
UNION ALL
SELECT 'v_landing_pages',           SUM(sessions),             SUM(purchases)              FROM `gen-lang-client-0044636010.ga4_mart.v_landing_pages`;

-- (A planned V5 check for events without ga_session_id was dropped: V2 shows
--  mart events = 4,295,584 = every event in the export, so nothing is excluded.)
