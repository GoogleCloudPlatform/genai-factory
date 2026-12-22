-- Daily KPIs per app and channel (UTC days, by conversation start).
-- containment_rate: conversations not escalated to a human agent.
-- completion_rate: conversations ended by the agent without escalation.
SELECT
  DATE(c.start_time) AS date,
  c.app_id,
  c.channel,
  COUNT(*) AS conversations,
  SUM(c.turns) AS turns,
  COUNTIF(c.outcome = 'COMPLETED') AS completed,
  COUNTIF(c.outcome = 'ESCALATED') AS escalated,
  COUNTIF(c.outcome = 'ABANDONED') AS abandoned,
  SAFE_DIVIDE(COUNTIF(c.outcome != 'ESCALATED'), COUNT(*)) AS containment_rate,
  SAFE_DIVIDE(COUNTIF(c.outcome = 'COMPLETED'), COUNT(*)) AS completion_rate,
  SAFE_DIVIDE(COUNTIF(c.outcome = 'ESCALATED'), COUNT(*)) AS escalation_rate,
  SAFE_DIVIDE(COUNTIF(c.outcome = 'ABANDONED'), COUNT(*)) AS abandonment_rate,
  AVG(c.turns) AS avg_turns,
  AVG(TIMESTAMP_DIFF(c.last_turn_time, c.start_time, SECOND)) AS avg_duration_seconds,
  SUM(c.tool_calls) AS tool_calls,
  SUM(c.tool_errors) AS tool_errors,
  SAFE_DIVIDE(SUM(c.tool_errors), SUM(c.tool_calls)) AS tool_error_rate,
  SUM(c.guardrail_triggers) AS guardrail_triggers,
  COUNTIF(c.guardrail_triggers > 0) AS conversations_with_guardrail_triggers,
  SUM(c.errors) AS errors,
  SUM(c.input_tokens) AS input_tokens,
  SUM(c.output_tokens) AS output_tokens,
  SUM(c.cached_tokens) AS cached_tokens,
  SUM(c.thought_tokens) AS thought_tokens,
  ANY_VALUE(l.latency_p50_ms) AS latency_p50_ms,
  ANY_VALUE(l.latency_p95_ms) AS latency_p95_ms
FROM conversations AS c
LEFT JOIN (
  SELECT
    DATE(create_time) AS date,
    app_id,
    channel,
    APPROX_QUANTILES(perceived_latency_ms, 100)[SAFE_OFFSET(50)] AS latency_p50_ms,
    APPROX_QUANTILES(perceived_latency_ms, 100)[SAFE_OFFSET(95)] AS latency_p95_ms
  FROM turns
  GROUP BY date, app_id, channel
) AS l
  ON l.date = DATE(c.start_time) AND l.app_id = c.app_id AND l.channel = c.channel
GROUP BY date, app_id, channel
