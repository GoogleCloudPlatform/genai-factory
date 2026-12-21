-- One row per tool call, without arguments, responses or error messages.
SELECT
  t.app_id,
  t.conversation_id,
  t.turn_index,
  t.create_time,
  JSON_VALUE(s.attributes.agent) AS agent,
  JSON_VALUE(s.attributes.name) AS tool,
  JSON_VALUE(s.attributes.type) AS tool_type,
  TIMESTAMP_DIFF(
    SAFE.TIMESTAMP(JSON_VALUE(s.endTime)),
    SAFE.TIMESTAMP(JSON_VALUE(s.startTime)),
    MILLISECOND
  ) AS latency_ms,
  s.attributes.error IS NOT NULL AS failed
FROM source AS t,
  UNNEST(t.root_spans) AS root,
  UNNEST(JSON_QUERY_ARRAY(root.child_spans)) AS s
WHERE root.name = 'root'
  AND JSON_VALUE(s.name) IN ('Tool', 'Async Tool')
  AND JSON_VALUE(s.attributes.name) != 'end_session'
