-- One row per turn, without conversation content.
-- Source: the CX Agent Studio conversation export (diagnostic spans).
SELECT
  t.app_id,
  t.conversation_id,
  t.turn_index,
  t.create_time,
  t.app_version_id,
  t.deployment_id,
  -- The channel and the modality are only recorded in the first turn.
  IFNULL(MAX(session.channel) OVER conversation, 'UNKNOWN') AS channel,
  IFNULL(MAX(session.modality) OVER conversation, 'UNKNOWN') AS modality,
  LAX_INT64(root.attributes['perceived latency (ms)']) AS perceived_latency_ms,
  spans.llm_calls,
  spans.input_tokens,
  spans.output_tokens,
  spans.cached_tokens,
  spans.thought_tokens,
  spans.tool_calls,
  spans.tool_errors,
  spans.tools,
  spans.guardrail_triggers,
  spans.guardrails_triggered,
  spans.errors,
  spans.session_ended,
  spans.session_escalated,
  (
    SELECT COUNT(*)
    FROM UNNEST(t.messages) AS m, UNNEST(JSON_QUERY_ARRAY(m.chunks)) AS c
    WHERE c.agentTransfer IS NOT NULL
  ) AS agent_transfers
FROM source AS t
LEFT JOIN UNNEST(t.root_spans) AS root ON root.name = 'root'
LEFT JOIN UNNEST([(
  SELECT AS STRUCT
    JSON_VALUE(c, '$.defaultVariables._session.channel') AS channel,
    JSON_VALUE(c, '$.defaultVariables._session.modality') AS modality
  FROM UNNEST(t.messages) AS m, UNNEST(JSON_QUERY_ARRAY(m.chunks)) AS c
  WHERE c.defaultVariables._session IS NOT NULL
  LIMIT 1
)]) AS session
LEFT JOIN UNNEST([(
  SELECT AS STRUCT
    COUNTIF(JSON_VALUE(s.name) = 'LLM') AS llm_calls,
    IFNULL(SUM(IF(JSON_VALUE(s.name) = 'LLM', LAX_INT64(s.attributes['input token count']), 0)), 0) AS input_tokens,
    IFNULL(SUM(IF(JSON_VALUE(s.name) = 'LLM', LAX_INT64(s.attributes['output token count']), 0)), 0) AS output_tokens,
    IFNULL(SUM(IF(JSON_VALUE(s.name) = 'LLM', LAX_INT64(s.attributes['cached token count']), 0)), 0) AS cached_tokens,
    IFNULL(SUM(IF(JSON_VALUE(s.name) = 'LLM', LAX_INT64(s.attributes['thought token count']), 0)), 0) AS thought_tokens,
    -- end_session is reported separately.
    COUNTIF(JSON_VALUE(s.name) IN ('Tool', 'Async Tool') AND JSON_VALUE(s.attributes.name) != 'end_session') AS tool_calls,
    COUNTIF(JSON_VALUE(s.name) IN ('Tool', 'Async Tool') AND s.attributes.error IS NOT NULL) AS tool_errors,
    ARRAY_AGG(IF(JSON_VALUE(s.name) IN ('Tool', 'Async Tool') AND JSON_VALUE(s.attributes.name) != 'end_session', JSON_VALUE(s.attributes.name), NULL) IGNORE NULLS) AS tools,
    COUNTIF(JSON_VALUE(s.name) = 'Guardrail' AND LAX_BOOL(s.attributes.triggered)) AS guardrail_triggers,
    ARRAY_AGG(IF(JSON_VALUE(s.name) = 'Guardrail' AND LAX_BOOL(s.attributes.triggered), JSON_VALUE(s.attributes.name), NULL) IGNORE NULLS) AS guardrails_triggered,
    COUNTIF(s.attributes.error IS NOT NULL) AS errors,
    COUNTIF(JSON_VALUE(s.attributes.name) = 'end_session') > 0 AS session_ended,
    COUNTIF(JSON_VALUE(s.attributes.name) = 'end_session' AND LAX_BOOL(s.attributes.args.session_escalated)) > 0 AS session_escalated
  FROM UNNEST(JSON_QUERY_ARRAY(root.child_spans)) AS s
)]) AS spans
WINDOW conversation AS (PARTITION BY t.app_id, t.conversation_id)
