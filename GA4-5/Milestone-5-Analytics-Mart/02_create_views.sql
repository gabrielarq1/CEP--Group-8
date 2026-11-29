-- ============================================================
-- IBM 6500 | Milestone 5: Analytics Mart v1 | Group 8
-- Objects 2 and 3: Looker Studio-ready views (no UNNEST)
-- Both read only from mart_sessions, so every KPI uses the
-- same session logic. Views store counts only; rates are
-- calculated in Looker Studio (e.g. SUM(engaged_sessions)/SUM(sessions))
-- so they stay correct at any level of rollup.
-- Run each CREATE VIEW statement separately.
-- ============================================================

-- Object 2: daily KPIs by channel, device and country
CREATE OR REPLACE VIEW `gen-lang-client-0044636010.ga4_mart.v_daily_kpis` AS
SELECT
  session_date,
  channel_group,
  device_category,
  country,
  COUNT(*)                        AS sessions,
  COUNT(DISTINCT user_pseudo_id)  AS users,          -- NOT additive across rows
  SUM(is_new_user)                AS new_user_sessions,
  SUM(is_engaged_session)         AS engaged_sessions,
  SUM(page_views)                 AS page_views,
  SUM(has_view_item)              AS sessions_with_view_item,
  SUM(has_add_to_cart)            AS sessions_with_add_to_cart,
  SUM(has_begin_checkout)         AS sessions_with_checkout,
  SUM(is_converting_session)      AS converting_sessions,
  SUM(purchases)                  AS purchases,
  ROUND(SUM(revenue_usd), 2)      AS revenue_usd,
  ROUND(SUM(engagement_time_sec), 1) AS engagement_time_sec
FROM `gen-lang-client-0044636010.ga4_mart.mart_sessions`
GROUP BY session_date, channel_group, device_category, country;


-- Object 3: landing page performance by day, channel and device
CREATE OR REPLACE VIEW `gen-lang-client-0044636010.ga4_mart.v_landing_pages` AS
SELECT
  session_date,
  IFNULL(landing_page, '(no page_view in session)') AS landing_page,
  landing_page_title,
  channel_group,
  device_category,
  COUNT(*)                        AS sessions,         -- = entrances to this page
  SUM(is_engaged_session)         AS engaged_sessions,
  SUM(is_new_user)                AS new_user_sessions,
  SUM(has_add_to_cart)            AS sessions_with_add_to_cart,
  SUM(is_converting_session)      AS converting_sessions,
  SUM(purchases)                  AS purchases,
  ROUND(SUM(revenue_usd), 2)      AS revenue_usd
FROM `gen-lang-client-0044636010.ga4_mart.mart_sessions`
GROUP BY 1, 2, 3, 4, 5;   -- by position, so the IFNULL'd landing_page is what gets grouped
