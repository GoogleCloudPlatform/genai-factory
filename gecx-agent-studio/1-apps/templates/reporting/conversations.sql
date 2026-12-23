-- One row per conversation, without conversation content.
-- outcome: ESCALATED (end_session with session_escalated), COMPLETED (other
-- end_session calls) or ABANDONED (not ended by the agent, including
-- conversations still in progress).
SELECT
  app_id,
  conversation_id,
  MIN(create_time) AS start_time,
  MAX(create_time) AS last_turn_time,
  ANY_VALUE(channel) AS channel,
  ANY_VALUE(modality) AS modality,
  ARRAY_AGG(app_version_id IGNORE NULLS ORDER BY turn_index DESC LIMIT 1)[SAFE_OFFSET(0)] AS app_version_id,
  ARRAY_AGG(deployment_id IGNORE NULLS ORDER BY turn_index DESC LIMIT 1)[SAFE_OFFSET(0)] AS deployment_id,
  COUNT(*) AS turns,
  CASE
    WHEN LOGICAL_OR(session_escalated) THEN 'ESCALATED'
    WHEN LOGICAL_OR(session_ended) THEN 'COMPLETED'
    ELSE 'ABANDONED'
  END AS outcome,
  SUM(tool_calls) AS tool_calls,
  SUM(tool_errors) AS tool_errors,
  SUM(guardrail_triggers) AS guardrail_triggers,
  SUM(agent_transfers) AS agent_transfers,
  SUM(errors) AS errors,
  SUM(input_tokens) AS input_tokens,
  SUM(output_tokens) AS output_tokens,
  SUM(cached_tokens) AS cached_tokens,
  SUM(thought_tokens) AS thought_tokens,
  APPROX_QUANTILES(perceived_latency_ms, 100)[SAFE_OFFSET(50)] AS latency_p50_ms,
  APPROX_QUANTILES(perceived_latency_ms, 100)[SAFE_OFFSET(95)] AS latency_p95_ms
FROM turns
GROUP BY app_id, conversation_id
