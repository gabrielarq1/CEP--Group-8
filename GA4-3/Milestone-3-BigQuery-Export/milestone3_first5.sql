-- IBM 6500 | Milestone 3: BigQuery Export + "First 5 Queries" (Team)
-- Dataset: bigquery-public-data.ga4_obfuscated_sample_ecommerce (GA4 export, Google Merchandise Store)
-- Analysis window for every query: Nov 1, 2020 to Jan 31, 2021 (the full range of the sample)
-- Definitions used throughout:
--   events   = rows in the export (one row per event)
--   users    = COUNT(DISTINCT user_pseudo_id)
--   sessions = COUNT(DISTINCT user_pseudo_id + ga_session_id)


-- ============================================================
-- V0. Export verification: tables exist and contain rows
-- ============================================================
SELECT
  COUNT(DISTINCT _TABLE_SUFFIX)  AS daily_tables,
  MIN(_TABLE_SUFFIX)             AS first_table,
  MAX(_TABLE_SUFFIX)             AS last_table,
  COUNT(*)                       AS total_events,
  COUNT(DISTINCT user_pseudo_id) AS total_users
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131';


-- ============================================================
-- Q1. Events per day: is tracking alive and stable?
-- ============================================================
SELECT
  PARSE_DATE('%Y%m%d', event_date) AS day,
  COUNT(*)                         AS events,
  COUNT(DISTINCT user_pseudo_id)   AS users,
  COUNT(DISTINCT CONCAT(user_pseudo_id, '-',
        CAST((SELECT value.int_value FROM UNNEST(event_params)
              WHERE key = 'ga_session_id') AS STRING))) AS sessions
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
GROUP BY day
ORDER BY day;


-- ============================================================
-- Q2. Top events: do the key events exist and are they named correctly?
-- ============================================================
SELECT
  event_name,
  COUNT(*)                       AS event_count,
  COUNT(DISTINCT user_pseudo_id) AS users,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_of_events
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
GROUP BY event_name
ORDER BY event_count DESC;


-- ============================================================
-- Q3. Top pages: which pages get the most views? (UNNEST parameter extraction)
-- ============================================================
WITH page_views AS (
  SELECT
    user_pseudo_id,
    (SELECT value.string_value FROM UNNEST(event_params) WHERE key = 'page_title')    AS page_title,
    REGEXP_REPLACE(
      (SELECT value.string_value FROM UNNEST(event_params) WHERE key = 'page_location'),
      r'\?.*$', '')                                                                  AS page_path
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'page_view'
)
SELECT
  page_title,
  page_path,
  COUNT(*)                       AS page_views,
  COUNT(DISTINCT user_pseudo_id) AS users
FROM page_views
GROUP BY page_title, page_path
ORDER BY page_views DESC
LIMIT 15;


-- ============================================================
-- Q4. Acquisition: which source / medium brings users in?
-- Note: traffic_source.* is the user's FIRST acquisition source, not the session source.
-- ============================================================
SELECT
  traffic_source.source          AS source,
  traffic_source.medium          AS medium,
  COUNT(DISTINCT user_pseudo_id) AS users,
  COUNT(DISTINCT IF(event_name = 'purchase', user_pseudo_id, NULL)) AS purchasers,
  ROUND(100 * SAFE_DIVIDE(
    COUNT(DISTINCT IF(event_name = 'purchase', user_pseudo_id, NULL)),
    COUNT(DISTINCT user_pseudo_id)), 2) AS purchaser_rate_pct
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
GROUP BY source, medium
ORDER BY users DESC
LIMIT 15;


-- ============================================================
-- Q5. Ecommerce funnel: view_item > add_to_cart > begin_checkout > purchase
-- Counted as distinct users who did each step at least once in the window.
-- ============================================================
WITH steps AS (
  SELECT
    COUNT(DISTINCT IF(event_name = 'view_item',      user_pseudo_id, NULL)) AS s1_view_item,
    COUNT(DISTINCT IF(event_name = 'add_to_cart',    user_pseudo_id, NULL)) AS s2_add_to_cart,
    COUNT(DISTINCT IF(event_name = 'begin_checkout', user_pseudo_id, NULL)) AS s3_begin_checkout,
    COUNT(DISTINCT IF(event_name = 'purchase',       user_pseudo_id, NULL)) AS s4_purchase
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
)
SELECT
  s1_view_item,
  s2_add_to_cart,
  s3_begin_checkout,
  s4_purchase,
  ROUND(100 * SAFE_DIVIDE(s2_add_to_cart,    s1_view_item),      1) AS view_to_cart_pct,
  ROUND(100 * SAFE_DIVIDE(s3_begin_checkout, s2_add_to_cart),    1) AS cart_to_checkout_pct,
  ROUND(100 * SAFE_DIVIDE(s4_purchase,       s3_begin_checkout), 1) AS checkout_to_purchase_pct,
  ROUND(100 * SAFE_DIVIDE(s4_purchase,       s1_view_item),      2) AS view_to_purchase_pct
FROM steps;
