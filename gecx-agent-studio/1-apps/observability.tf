# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# tfdoc:file:description Alerts, log-based metrics and dashboards.

locals {
  _alerts     = var.observability_config.alerts
  _thresholds = var.observability_config.alerts.thresholds
  # Changes made by the automation service account (Terraform and agent
  # deployments) are expected: the change alerts ignore them.
  automation_principals = [
    local.service_account_emails["service-01/iac-rw"],
  ]
  create_log_metrics = (
    var.observability_config.alerts.enabled ||
    var.observability_config.dashboard
  )
  log_filters = {
    activity    = "logName=\"projects/${var.project_id}/logs/cloudaudit.googleapis.com%2Factivity\""
    data_access = "logName=\"projects/${var.project_id}/logs/cloudaudit.googleapis.com%2Fdata_access\""
    # Written for each turn if Cloud Logging is enabled on the app. Session
    # errors are always written.
    responses = "logName=\"projects/${var.project_id}/logs/ces.googleapis.com%2Fresponses\""
  }
  # De-identification calls made by the CX Agent Studio service agent with
  # the app templates, for every turn. They are only logged if Data Access
  # audit logs (ADMIN_READ) are enabled for dlp.googleapis.com (0-prereqs).
  log_filter_redaction = join(" AND ", [
    local.log_filters.data_access,
    "protoPayload.serviceName=\"dlp.googleapis.com\"",
    "protoPayload.methodName=\"google.privacy.dlp.v2.DlpService.DeidentifyContent\"",
    "protoPayload.authenticationInfo.principalEmail=~\"^service-[0-9]+@gcp-sa-ces.iam.gserviceaccount.com$\"",
  ])
  _log_metrics = {
    "ces/escalations" = {
      description = "CX Agent Studio sessions ended with an escalation to a human agent."
      filter = join(" AND ", [
        local.log_filters.responses,
        "jsonPayload.diagnosticInfo.rootSpan.childSpans.attributes.name=\"end_session\"",
        "jsonPayload.diagnosticInfo.rootSpan.childSpans.attributes.args.session_escalated=true",
      ])
    }
    "ces/guardrail_triggers" = {
      description = "CX Agent Studio turns in which at least one guardrail was triggered."
      filter      = "${local.log_filters.responses} AND jsonPayload.diagnosticInfo.rootSpan.childSpans.attributes.triggered=true"
    }
    "ces/llm_fallbacks" = {
      description = "CX Agent Studio turns where the LLM fell back to another model or response."
      filter      = "${local.log_filters.responses} AND jsonPayload.diagnosticInfo.rootSpan.childSpans.attributes.\"fallback reason\":*"
    }
    "ces/reasoning_loop_limit" = {
      description = "CX Agent Studio turns that hit the maximum reasoning loop limit."
      filter      = "${local.log_filters.responses} AND severity>=ERROR AND jsonPayload.message:\"reasoning loops for the input\""
    }
    "ces/redaction_calls" = {
      description = "PII redaction (DLP de-identification) calls made by CX Agent Studio, by status code (0 if successful)."
      filter      = local.log_filter_redaction
      labels      = { status_code = "EXTRACT(protoPayload.status.code)" }
    }
    "ces/session_errors" = {
      description = "Failed CX Agent Studio session requests, by status code."
      filter      = "${local.log_filters.responses} AND severity>=ERROR"
      labels = {
        app_id = "EXTRACT(labels.app_id)"
        code   = "EXTRACT(jsonPayload.code)"
      }
    }
    "ces/tool_errors" = {
      description = "CX Agent Studio turns with at least one failed tool call."
      filter      = "${local.log_filters.responses} AND jsonPayload.diagnosticInfo.messages.chunks.toolResponse.response.status=\"error\""
    }
    "ces/turn_latency" = {
      description     = "Latency of the CX Agent Studio responses, as perceived by the user."
      filter          = "${local.log_filters.responses} AND jsonPayload.turnCompleted=true"
      unit            = "ms"
      value_extractor = "EXTRACT(jsonPayload.diagnosticInfo.rootSpan.attributes.\"perceived latency (ms)\")"
    }
    "ces/turns" = {
      description = "Completed turns of CX Agent Studio sessions."
      filter      = "${local.log_filters.responses} AND jsonPayload.turnCompleted=true"
    }
  }
  log_metrics = {
    for k, v in local._log_metrics : k => {
      description     = v.description
      filter          = v.filter
      labels          = tomap(try(v.labels, { app_id = "EXTRACT(labels.app_id)" }))
      unit            = try(v.unit, "1")
      value_extractor = try(v.value_extractor, null)
    }
  }
  notification_channels = concat(
    local._alerts.notification_channels,
    [for k, v in google_monitoring_notification_channel.email : v.id]
  )
}

resource "google_monitoring_notification_channel" "email" {
  for_each = (
    local._alerts.enabled
    ? toset(local._alerts.notification_emails)
    : toset([])
  )
  project      = var.project_id
  display_name = "CX Agent Studio ${var.name} - ${each.key}"
  type         = "email"
  labels = {
    email_address = each.key
  }
}

resource "google_logging_metric" "default" {
  for_each         = local.create_log_metrics ? local.log_metrics : {}
  project          = var.project_id
  name             = each.key
  description      = each.value.description
  filter           = each.value.filter
  value_extractor  = each.value.value_extractor
  label_extractors = each.value.labels
  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = each.value.value_extractor == null ? "INT64" : "DISTRIBUTION"
    unit        = each.value.unit
    dynamic "labels" {
      for_each = keys(each.value.labels)
      content {
        key        = labels.value
        value_type = "STRING"
      }
    }
  }
  dynamic "bucket_options" {
    for_each = each.value.value_extractor == null ? [] : [""]
    content {
      explicit_buckets {
        bounds = [
          250, 500, 750, 1000, 1500, 2000, 3000, 4000, 5000, 7500, 10000,
          15000, 20000, 30000, 60000
        ]
      }
    }
  }
}

locals {
  _log_match_alerts = {
    # CX Agent Studio redaction fails open: if a template is deleted or not
    # readable, conversations are stored unredacted, with no other signal.
    redaction-failures = {
      enabled       = local.redaction.enabled
      display_name  = "CX Agent Studio - PII redaction failures"
      severity      = "CRITICAL"
      filter        = "${local.log_filter_redaction} AND severity>=ERROR"
      labels        = { error = "EXTRACT(protoPayload.status.message)" }
      subject       = "PII redaction is failing for CX Agent Studio conversations"
      documentation = <<-EOT
        CX Agent Studio could not de-identify conversation data with the DLP templates configured on the apps: $${log.extracted_label.error}

        - **NOT_FOUND or PERMISSION_DENIED** (deleted template, missing permissions): conversations are stored **unredacted** in the conversation history, in Cloud Logging and in the BigQuery export.
        - **Other errors**: the affected content is replaced with `[REDACTED]`.

        Restore the templates (`terraform apply`) or the permissions of the CX Agent Studio service agent. Then delete the affected conversations from the conversation history and from the BigQuery export.
      EOT
    }
    governance-changes = {
      enabled      = true
      display_name = "CX Agent Studio - governance controls changed outside Terraform"
      severity     = "CRITICAL"
      filter = join(" AND ", [
        local.log_filters.activity,
        "(${join(" OR ", [
          "(protoPayload.serviceName=\"dlp.googleapis.com\" AND protoPayload.methodName=~\"DlpService.(Update|Delete)(Inspect|Deidentify)Template$\")",
          "(protoPayload.serviceName=\"ces.googleapis.com\" AND protoPayload.methodName=~\"AgentService.(UpdateSecuritySettings|DeleteApp)$\")",
          "(protoPayload.serviceName=\"serviceusage.googleapis.com\" AND protoPayload.methodName:\"DisableService\" AND protoPayload.resourceName=~\"/services/(bigquery|ces|dlp|logging).googleapis.com$\")",
        ])})",
        "NOT protoPayload.authenticationInfo.principalEmail=\"${local.service_account_emails["service-01/iac-rw"]}\"",
      ])
      labels = {
        method    = "EXTRACT(protoPayload.methodName)"
        principal = "EXTRACT(protoPayload.authenticationInfo.principalEmail)"
        resource  = "EXTRACT(protoPayload.resourceName)"
      }
      subject       = "A CX Agent Studio governance control was changed outside Terraform"
      documentation = <<-EOT
        $${log.extracted_label.principal} called $${log.extracted_label.method} on $${log.extracted_label.resource}.

        PII redaction templates, the tools endpoint control policy, the apps and the APIs they depend on are owned by Terraform. Review the change, then run `terraform plan` to detect and revert the drift.
      EOT
    }
    out-of-band-changes = {
      enabled      = local._alerts.out_of_band_changes
      display_name = "CX Agent Studio - app changes outside the deployment pipeline"
      severity     = "WARNING"
      filter = join(" AND ", [
        local.log_filters.activity,
        "protoPayload.serviceName=\"ces.googleapis.com\"",
        "NOT protoPayload.authenticationInfo.principalEmail=(${join(" OR ", [for p in local.automation_principals : "\"${p}\""])})",
        "NOT protoPayload.authenticationInfo.principalEmail=~\"@gcp-sa-ces.iam.gserviceaccount.com$\"",
      ])
      labels = {
        method    = "EXTRACT(protoPayload.methodName)"
        principal = "EXTRACT(protoPayload.authenticationInfo.principalEmail)"
        resource  = "EXTRACT(protoPayload.resourceName)"
      }
      subject       = "A CX Agent Studio app was changed outside the deployment pipeline"
      documentation = <<-EOT
        $${log.extracted_label.principal} called $${log.extracted_label.method} on $${log.extracted_label.resource}.

        In this environment, apps are only changed by the automation service account, which runs Terraform and deploys the agents. Review the change, then redeploy the app from the repository to revert it.
      EOT
    }
  }
  _threshold_alerts = {
    api-errors = {
      enabled       = local._thresholds.api_errors_per_5m != null
      display_name  = "CX Agent Studio - API 5xx / 429 errors"
      severity      = "ERROR"
      subject       = "CX Agent Studio API calls are returning 5xx or 429 errors"
      documentation = "More than ${coalesce(local._thresholds.api_errors_per_5m, 0)} CX Agent Studio API requests returned 5xx or 429 responses in 5 minutes. Check Cloud Logging, the CES Quotas dashboard (for 429 throttling), and Google Cloud Service Health."
      conditions = [
        {
          display_name = "CES API 5xx responses"
          filter       = "resource.type=\"consumed_api\" AND resource.label.service=\"ces.googleapis.com\" AND metric.type=\"serviceruntime.googleapis.com/api/request_count\" AND metric.label.response_code_class=\"5xx\""
          aligner      = "ALIGN_SUM"
          reducer      = "REDUCE_SUM"
          group_by     = ["resource.label.method", "metric.label.response_code"]
          period       = "300s"
          threshold    = local._thresholds.api_errors_per_5m
        },
        {
          display_name = "CES API 429 responses"
          filter       = "resource.type=\"consumed_api\" AND resource.label.service=\"ces.googleapis.com\" AND metric.type=\"serviceruntime.googleapis.com/api/request_count\" AND metric.label.response_code=\"429\""
          aligner      = "ALIGN_SUM"
          reducer      = "REDUCE_SUM"
          group_by     = ["resource.label.method", "metric.label.response_code"]
          period       = "300s"
          threshold    = local._thresholds.api_errors_per_5m
        },
      ]
    }
    backend-errors = {
      enabled = (
        var.cloud_run_config.enable && local._thresholds.backend_5xx_per_5m != null
      )
      display_name  = "CX Agent Studio - tool backend errors"
      severity      = "ERROR"
      subject       = "The sample Cloud Run tool backend returns errors"
      documentation = "The Cloud Run tool backend or its internal load balancer returned more than ${coalesce(local._thresholds.backend_5xx_per_5m, 0)} 5xx responses in 5 minutes. Check the Cloud Run logs and the load balancer health."
      conditions = [
        {
          display_name = "Cloud Run 5xx responses"
          filter       = "resource.type=\"cloud_run_revision\" AND resource.label.service_name=\"${var.name}\" AND metric.type=\"run.googleapis.com/request_count\" AND metric.label.response_code_class=\"5xx\""
          aligner      = "ALIGN_SUM"
          reducer      = "REDUCE_SUM"
          group_by     = ["resource.label.service_name"]
          period       = "300s"
          threshold    = local._thresholds.backend_5xx_per_5m
        },
        {
          display_name = "Internal load balancer 5xx responses"
          filter       = "resource.type=\"internal_http_lb_rule\" AND resource.label.forwarding_rule_name=\"${var.name}-internal\" AND metric.type=\"loadbalancing.googleapis.com/https/internal/request_count\" AND metric.label.response_code_class=500"
          aligner      = "ALIGN_SUM"
          reducer      = "REDUCE_SUM"
          group_by     = ["resource.label.forwarding_rule_name"]
          period       = "300s"
          threshold    = local._thresholds.backend_5xx_per_5m
        },
      ]
    }
    guardrail-triggers = {
      enabled       = local._thresholds.guardrail_triggers_per_15m != null
      display_name  = "CX Agent Studio - guardrail trigger spike"
      severity      = "WARNING"
      subject       = "CX Agent Studio guardrail triggers spiked"
      documentation = "More than ${coalesce(local._thresholds.guardrail_triggers_per_15m, 0)} turns triggered a guardrail in 15 minutes. Check recent prompt/guardrail changes and the turns reporting view for affected apps."
      conditions = [{
        display_name = "Turns with triggered guardrails"
        filter       = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/guardrail_triggers\""
        aligner      = "ALIGN_SUM"
        reducer      = "REDUCE_SUM"
        group_by     = ["metric.label.app_id"]
        period       = "900s"
        threshold    = local._thresholds.guardrail_triggers_per_15m
      }]
    }
    llm-fallbacks = {
      enabled       = local._thresholds.llm_fallbacks_per_10m != null
      display_name  = "CX Agent Studio - LLM fallbacks"
      severity      = "WARNING"
      subject       = "CX Agent Studio LLM fallbacks increased"
      documentation = "More than ${coalesce(local._thresholds.llm_fallbacks_per_10m, 0)} turns triggered an LLM fallback in 10 minutes. Inspect `fallback reason` attributes in `ces.googleapis.com/responses` logs and check model quotas and latency."
      conditions = [{
        display_name = "Turns with LLM fallbacks"
        filter       = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/llm_fallbacks\""
        aligner      = "ALIGN_SUM"
        reducer      = "REDUCE_SUM"
        group_by     = ["metric.label.app_id"]
        period       = "600s"
        threshold    = local._thresholds.llm_fallbacks_per_10m
      }]
    }
    quota-exceeded = {
      enabled       = true
      display_name  = "CX Agent Studio - quota exceeded"
      severity      = "ERROR"
      subject       = "CX Agent Studio requests are throttled"
      documentation = "Requests exceeded a CX Agent Studio quota (LLM tokens, concurrent audio sessions, evaluation tokens, or API rate/allocation limits), so calls are rejected. Check the CX Agent Studio - ${var.name} - Quotas dashboard, and request a quota increase if needed."
      conditions = [
        {
          display_name = "LLM token quota exceeded"
          filter       = "resource.type=\"ces.googleapis.com/Location\" AND metric.type=\"ces.googleapis.com/quota/run_session_llm_token_consumption/exceeded\""
          aligner      = "ALIGN_SUM"
          reducer      = "REDUCE_SUM"
          group_by     = ["metric.label.base_model"]
          period       = "300s"
          threshold    = 0
        },
        {
          display_name = "Concurrent audio sessions quota exceeded"
          filter       = "resource.type=\"ces.googleapis.com/Location\" AND metric.type=\"ces.googleapis.com/quota/concurrent/concurrent_bidi_run_session_operations/exceeded\""
          aligner      = "ALIGN_SUM"
          reducer      = "REDUCE_SUM"
          group_by     = ["metric.label.base_model"]
          period       = "300s"
          threshold    = 0
        },
        {
          display_name = "Evaluation LLM token quota exceeded"
          filter       = "resource.type=\"ces.googleapis.com/Location\" AND metric.type=\"ces.googleapis.com/quota/evaluation_llm_token_consumption/exceeded\""
          aligner      = "ALIGN_SUM"
          reducer      = "REDUCE_SUM"
          group_by     = ["metric.label.base_model"]
          period       = "300s"
          threshold    = 0
        },
        {
          display_name = "CES API quota exceeded"
          filter       = "resource.type=\"consumer_quota\" AND resource.label.service=\"ces.googleapis.com\" AND metric.type=\"serviceruntime.googleapis.com/quota/exceeded\""
          aligner      = "ALIGN_COUNT_TRUE"
          reducer      = "REDUCE_SUM"
          group_by     = ["resource.label.location", "metric.label.quota_metric"]
          period       = "300s"
          threshold    = 0
        },
      ]
    }
    reasoning-loop-limit = {
      enabled       = local._thresholds.reasoning_loop_limits_per_10m != null
      display_name  = "CX Agent Studio - reasoning loop limit reached"
      severity      = "WARNING"
      subject       = "CX Agent Studio agents are hitting the reasoning loop limit"
      documentation = "More than ${coalesce(local._thresholds.reasoning_loop_limits_per_10m, 0)} turns hit the maximum reasoning loop limit in 10 minutes. Check `ces.googleapis.com/responses` error logs for multi-agent handoff loops or stuck tool retries."
      conditions = [{
        display_name = "Turns hitting reasoning loop limit"
        filter       = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/reasoning_loop_limit\""
        aligner      = "ALIGN_SUM"
        reducer      = "REDUCE_SUM"
        group_by     = ["metric.label.app_id"]
        period       = "600s"
        threshold    = local._thresholds.reasoning_loop_limits_per_10m
      }]
    }
    session-errors = {
      enabled       = local._thresholds.session_errors_per_5m != null
      display_name  = "CX Agent Studio - session errors"
      severity      = "ERROR"
      subject       = "CX Agent Studio session requests are failing"
      documentation = "More than ${coalesce(local._thresholds.session_errors_per_5m, 0)} session requests failed in 5 minutes, excluding client errors (CANCELLED, INVALID_ARGUMENT, FAILED_PRECONDITION). Check the ERROR entries of the ces.googleapis.com/responses log."
      conditions = [{
        display_name = "Failed session requests"
        filter       = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/session_errors\" AND NOT metric.label.code=monitoring.regex.full_match(\"1|3|9\")"
        aligner      = "ALIGN_SUM"
        reducer      = "REDUCE_SUM"
        group_by     = ["metric.label.app_id", "metric.label.code"]
        period       = "300s"
        threshold    = local._thresholds.session_errors_per_5m
      }]
    }
    tool-errors = {
      enabled       = local._thresholds.tool_errors_per_5m != null
      display_name  = "CX Agent Studio - tool errors"
      severity      = "WARNING"
      subject       = "CX Agent Studio tool calls are failing"
      documentation = "More than ${coalesce(local._thresholds.tool_errors_per_5m, 0)} turns had failed tool calls in 5 minutes. Check the tool backends, their connectivity (Service Directory, endpoint control policy) and the tool_calls reporting view."
      conditions = [{
        display_name = "Turns with failed tool calls"
        filter       = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/tool_errors\""
        aligner      = "ALIGN_SUM"
        reducer      = "REDUCE_SUM"
        group_by     = ["metric.label.app_id"]
        period       = "300s"
        threshold    = local._thresholds.tool_errors_per_5m
      }]
    }
    turn-latency = {
      enabled       = local._thresholds.turn_latency_p95_ms != null
      display_name  = "CX Agent Studio - response latency"
      severity      = "WARNING"
      subject       = "CX Agent Studio responses are slow"
      documentation = "The 95th percentile of the response latency perceived by users was above ${coalesce(local._thresholds.turn_latency_p95_ms, 0)} ms over 10 minutes. Check the LLM, tool and callback latencies in the turns and tool_calls reporting views."
      conditions = [{
        display_name = "Response latency (p95)"
        filter       = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/turn_latency\""
        aligner      = "ALIGN_PERCENTILE_95"
        reducer      = "REDUCE_MAX"
        group_by     = ["metric.label.app_id"]
        period       = "600s"
        threshold    = local._thresholds.turn_latency_p95_ms
      }]
    }
  }
  log_match_alerts = {
    for k, v in local._log_match_alerts : k => merge(v, {
      labels = tomap(v.labels)
    }) if local._alerts.enabled && v.enabled
  }
  threshold_alerts = {
    for k, v in local._threshold_alerts : k => merge(v, {
      conditions = tolist([
        for c in v.conditions : merge(c, { group_by = tolist(c.group_by) })
      ])
    }) if local._alerts.enabled && v.enabled
  }
}

resource "google_monitoring_alert_policy" "log_match" {
  for_each              = local.log_match_alerts
  project               = var.project_id
  display_name          = each.value.display_name
  combiner              = "OR"
  severity              = each.value.severity
  notification_channels = local.notification_channels
  conditions {
    display_name = each.value.display_name
    condition_matched_log {
      filter           = each.value.filter
      label_extractors = each.value.labels
    }
  }
  alert_strategy {
    auto_close = "1800s"
    notification_rate_limit {
      period = "300s"
    }
  }
  documentation {
    content   = each.value.documentation
    mime_type = "text/markdown"
    subject   = each.value.subject
  }
}

resource "google_monitoring_alert_policy" "threshold" {
  for_each              = local.threshold_alerts
  project               = var.project_id
  display_name          = each.value.display_name
  combiner              = "OR"
  severity              = each.value.severity
  notification_channels = local.notification_channels
  dynamic "conditions" {
    for_each = each.value.conditions
    content {
      display_name = conditions.value.display_name
      condition_threshold {
        filter          = conditions.value.filter
        comparison      = "COMPARISON_GT"
        threshold_value = conditions.value.threshold
        duration        = "0s"
        aggregations {
          alignment_period     = conditions.value.period
          per_series_aligner   = conditions.value.aligner
          cross_series_reducer = conditions.value.reducer
          group_by_fields      = conditions.value.group_by
        }
        trigger {
          count = 1
        }
      }
    }
  }
  alert_strategy {
    auto_close = "1800s"
  }
  documentation {
    content   = each.value.documentation
    mime_type = "text/markdown"
    subject   = each.value.subject
  }
  # Conditions on log-based metrics can only be created once they exist.
  depends_on = [google_logging_metric.default]
}

locals {
  # PromQL queries computing % utilization (usage / limit * 100) across all five
  # GCP-monitored CES quota families. Limits and allocation metrics are emitted
  # infrequently (up to once per day), so last_over_time uses a 23h window
  # (Cloud Monitoring PromQL alerting caps lookback at 24h including 1h padding).
  _quota_promql = {
    run_session_llm_tokens = join(" ", [
      "100 * sum by (location, base_model)",
      "(sum_over_time({\"__name__\"=\"ces.googleapis.com/quota/run_session_llm_token_consumption/usage\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[1m]))",
      "/ max by (location, base_model)",
      "(last_over_time({\"__name__\"=\"ces.googleapis.com/quota/run_session_llm_token_consumption/limit\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[23h]))",
    ])
    concurrent_bidi_sessions = join(" ", [
      "100 * max by (location, base_model)",
      "(max_over_time({\"__name__\"=\"ces.googleapis.com/quota/concurrent/concurrent_bidi_run_session_operations/usage\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[1m]))",
      "/ max by (location, base_model)",
      "(last_over_time({\"__name__\"=\"ces.googleapis.com/quota/concurrent/concurrent_bidi_run_session_operations/limit\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[23h]))",
    ])
    evaluation_llm_tokens = join(" ", [
      "100 * sum by (location, base_model)",
      "(sum_over_time({\"__name__\"=\"ces.googleapis.com/quota/evaluation_llm_token_consumption/usage\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[1m]))",
      "/ max by (location, base_model)",
      "(last_over_time({\"__name__\"=\"ces.googleapis.com/quota/evaluation_llm_token_consumption/limit\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[23h]))",
    ])
    api_rate_quotas = join(" ", [
      "100 * sum by (location, quota_metric)",
      "(sum_over_time({\"__name__\"=\"serviceruntime.googleapis.com/quota/rate/net_usage\",\"monitored_resource\"=\"consumer_quota\",\"service\"=\"ces.googleapis.com\"}[1m]))",
      "/ max by (location, quota_metric)",
      "(last_over_time({\"__name__\"=\"serviceruntime.googleapis.com/quota/limit\",\"monitored_resource\"=\"consumer_quota\",\"service\"=\"ces.googleapis.com\"}[23h]))",
    ])
    allocation_quotas = join(" ", [
      "100 * max by (location, quota_metric)",
      "(last_over_time({\"__name__\"=\"serviceruntime.googleapis.com/quota/allocation/usage\",\"monitored_resource\"=\"consumer_quota\",\"service\"=\"ces.googleapis.com\"}[23h]))",
      "/ max by (location, quota_metric)",
      "(last_over_time({\"__name__\"=\"serviceruntime.googleapis.com/quota/limit\",\"monitored_resource\"=\"consumer_quota\",\"service\"=\"ces.googleapis.com\"}[23h]))",
    ])
  }
  _quota_promql_all = join(" or ", [
    "label_replace(${local._quota_promql.run_session_llm_tokens}, \"quota\", \"run_session_llm_tokens\", \"\", \"\")",
    "label_replace(${local._quota_promql.concurrent_bidi_sessions}, \"quota\", \"concurrent_bidi_sessions\", \"\", \"\")",
    "label_replace(${local._quota_promql.evaluation_llm_tokens}, \"quota\", \"evaluation_llm_tokens\", \"\", \"\")",
    "label_replace(${local._quota_promql.api_rate_quotas}, \"quota\", \"$1\", \"quota_metric\", \"(.*)\")",
    "label_replace(${local._quota_promql.allocation_quotas}, \"quota\", \"$1\", \"quota_metric\", \"(.*)\")",
  ])
  promql_alerts = (
    local._alerts.enabled && local._thresholds.quota_utilization_percent != null
    ? {
      quota-utilization = {
        display_name        = "CX Agent Studio - quota utilization high"
        condition_name      = "CES quota utilization above ${local._thresholds.quota_utilization_percent}%"
        severity            = "WARNING"
        query               = "(${local._quota_promql_all}) > ${local._thresholds.quota_utilization_percent}"
        duration            = "0s"
        evaluation_interval = "60s"
        subject             = "A CX Agent Studio quota exceeded ${local._thresholds.quota_utilization_percent}% utilization"
        documentation       = "A CX Agent Studio quota (LLM tokens, concurrent audio sessions, evaluation tokens, API rate, or apps allocation) exceeded ${local._thresholds.quota_utilization_percent}% of its limit. Check the CX Agent Studio - ${var.name} - Quotas dashboard and request a quota increase before traffic is throttled."
      }
    }
    : {}
  )
}

resource "google_monitoring_alert_policy" "promql" {
  for_each              = local.promql_alerts
  project               = var.project_id
  display_name          = each.value.display_name
  combiner              = "OR"
  severity              = each.value.severity
  notification_channels = local.notification_channels
  conditions {
    display_name = each.value.condition_name
    condition_prometheus_query_language {
      query                     = each.value.query
      duration                  = each.value.duration
      evaluation_interval       = each.value.evaluation_interval
      disable_metric_validation = true
    }
  }
  alert_strategy {
    auto_close = "1800s"
  }
  documentation {
    content   = each.value.documentation
    mime_type = "text/markdown"
    subject   = each.value.subject
  }
}

locals {
  _dashboard_charts = concat(
    [
      {
        title = "Sessions"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"ces.googleapis.com/App\" AND metric.type=\"ces.googleapis.com/app/session_count\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["resource.label.app_id"]
        }]
      },
      {
        title = "Turns"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/turns\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.app_id"]
        }]
      },
      {
        title = "Escalations to human agents"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/escalations\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.app_id"]
        }]
      },
      {
        title = "Response latency perceived by users (p50, p95)"
        plot  = "LINE"
        datasets = [
          for aligner in ["ALIGN_PERCENTILE_50", "ALIGN_PERCENTILE_95"] : {
            filter   = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/turn_latency\""
            aligner  = aligner
            reducer  = "REDUCE_MAX"
            group_by = ["metric.label.app_id"]
          }
        ]
      },
      {
        title = "Turns with guardrail triggers"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/guardrail_triggers\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.app_id"]
        }]
      },
      {
        title = "Turns with tool errors"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/tool_errors\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.app_id"]
        }]
      },
      {
        title = "Session errors by status code"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/session_errors\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.app_id", "metric.label.code"]
        }]
      },
      {
        title = "CES API errors (5xx / 429)"
        plot  = "STACKED_BAR"
        datasets = [
          {
            filter   = "resource.type=\"consumed_api\" AND resource.label.service=\"ces.googleapis.com\" AND metric.type=\"serviceruntime.googleapis.com/api/request_count\" AND metric.label.response_code_class=\"5xx\""
            aligner  = "ALIGN_SUM"
            reducer  = "REDUCE_SUM"
            group_by = ["resource.label.method", "metric.label.response_code"]
          },
          {
            filter   = "resource.type=\"consumed_api\" AND resource.label.service=\"ces.googleapis.com\" AND metric.type=\"serviceruntime.googleapis.com/api/request_count\" AND metric.label.response_code=\"429\""
            aligner  = "ALIGN_SUM"
            reducer  = "REDUCE_SUM"
            group_by = ["resource.label.method", "metric.label.response_code"]
          },
        ]
      },
      {
        title = "LLM fallbacks"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/llm_fallbacks\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.app_id"]
        }]
      },
      {
        title = "Reasoning loop limit breaches"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"global\" AND metric.type=\"logging.googleapis.com/user/ces/reasoning_loop_limit\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.app_id"]
        }]
      },
      {
        title = "LLM tokens"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"ces.googleapis.com/App\" AND metric.type=\"ces.googleapis.com/app/token_consumption_count\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["resource.label.app_id"]
        }]
      },
      {
        title = "LLM token quota usage by model"
        plot  = "LINE"
        datasets = [{
          filter   = "resource.type=\"ces.googleapis.com/Location\" AND metric.type=\"ces.googleapis.com/quota/run_session_llm_token_consumption/usage\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.base_model"]
        }]
      },
      {
        title = "PII redaction calls by status code (0: success)"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"audited_resource\" AND metric.type=\"logging.googleapis.com/user/ces/redaction_calls\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.status_code"]
        }]
      },
    ],
    !var.cloud_run_config.enable ? [] : [
      {
        title = "Tool backend requests by response class (Cloud Run)"
        plot  = "STACKED_BAR"
        datasets = [{
          filter   = "resource.type=\"cloud_run_revision\" AND resource.label.service_name=\"${var.name}\" AND metric.type=\"run.googleapis.com/request_count\""
          aligner  = "ALIGN_SUM"
          reducer  = "REDUCE_SUM"
          group_by = ["metric.label.response_code_class"]
        }]
      },
      {
        title = "Tool backend latency (Cloud Run, p95)"
        plot  = "LINE"
        datasets = [{
          filter   = "resource.type=\"cloud_run_revision\" AND resource.label.service_name=\"${var.name}\" AND metric.type=\"run.googleapis.com/request_latencies\""
          aligner  = "ALIGN_PERCENTILE_95"
          reducer  = "REDUCE_MAX"
          group_by = ["resource.label.service_name"]
        }]
      },
    ]
  )
  dashboard = {
    displayName = "CX Agent Studio - ${var.name}"
    mosaicLayout = {
      columns = 48
      tiles = [
        # Zero positions are omitted, as in the API responses.
        for i, chart in local._dashboard_charts : merge(
          i % 3 == 0 ? {} : { xPos = (i % 3) * 16 },
          i < 3 ? {} : { yPos = floor(i / 3) * 16 },
          {
            width  = 16
            height = 16
            widget = {
              title = chart.title
              xyChart = {
                chartOptions = { mode = "COLOR" }
                dataSets = [
                  for ds in chart.datasets : {
                    plotType   = chart.plot
                    targetAxis = "Y1"
                    timeSeriesQuery = {
                      timeSeriesFilter = {
                        filter = ds.filter
                        aggregation = {
                          alignmentPeriod    = "60s"
                          crossSeriesReducer = ds.reducer
                          groupByFields      = ds.group_by
                          perSeriesAligner   = ds.aligner
                        }
                      }
                    }
                  }
                ]
                timeshiftDuration = "0s"
                yAxis = {
                  scale = "LINEAR"
                }
              }
            }
          }
        )
      ]
    }
  }
}

resource "google_monitoring_dashboard" "default" {
  count          = var.observability_config.dashboard ? 1 : 0
  project        = var.project_id
  dashboard_json = jsonencode(local.dashboard)
  depends_on     = [google_logging_metric.default]
}

locals {
  _quota_threshold_lines = (
    local._alerts.enabled && local._thresholds.quota_utilization_percent != null
    ? [{
      label      = "Alert threshold (${local._thresholds.quota_utilization_percent}%)"
      targetAxis = "Y1"
      value      = local._thresholds.quota_utilization_percent
    }]
    : []
  )
  _quotas_dashboard_tiles = [
    {
      width  = 48
      height = 16
      widget = {
        title = "All CES quotas utilization (% of limit)"
        xyChart = merge(
          {
            chartOptions = { mode = "COLOR" }
            dataSets = [{
              legendTemplate     = "$${quota} ($${location}) $${base_model}"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max_over_time((${local._quota_promql_all})[$${__interval}:1m])"
              }
            }]
            timeshiftDuration = "0s"
            yAxis             = { label = "%", scale = "LINEAR" }
          },
          length(local._quota_threshold_lines) == 0 ? {} : {
            thresholds = local._quota_threshold_lines
          }
        )
      }
    },
    {
      yPos   = 16
      width  = 24
      height = 16
      widget = {
        title = "RunSession LLM tokens (% of limit)"
        xyChart = merge(
          {
            chartOptions = { mode = "COLOR" }
            dataSets = [{
              legendTemplate     = "$${base_model} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max_over_time((${local._quota_promql.run_session_llm_tokens})[$${__interval}:1m])"
              }
            }]
            timeshiftDuration = "0s"
            yAxis             = { label = "%", scale = "LINEAR" }
          },
          length(local._quota_threshold_lines) == 0 ? {} : {
            thresholds = local._quota_threshold_lines
          }
        )
      }
    },
    {
      xPos   = 24
      yPos   = 16
      width  = 24
      height = 16
      widget = {
        title = "RunSession LLM tokens (usage vs limit / min)"
        xyChart = {
          chartOptions = { mode = "COLOR" }
          dataSets = [
            {
              legendTemplate     = "usage: $${base_model} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max_over_time((sum by (location, base_model) (sum_over_time({\"__name__\"=\"ces.googleapis.com/quota/run_session_llm_token_consumption/usage\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[1m])))[$${__interval}:1m])"
              }
            },
            {
              legendTemplate     = "limit: $${base_model} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max by (location, base_model) (last_over_time({\"__name__\"=\"ces.googleapis.com/quota/run_session_llm_token_consumption/limit\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[23h]))"
              }
            },
          ]
          timeshiftDuration = "0s"
          yAxis             = { label = "tokens/min", scale = "LINEAR" }
        }
      }
    },
    {
      yPos   = 32
      width  = 24
      height = 16
      widget = {
        title = "Concurrent Bidi / audio sessions (% of limit)"
        xyChart = merge(
          {
            chartOptions = { mode = "COLOR" }
            dataSets = [{
              legendTemplate     = "$${base_model} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max_over_time((${local._quota_promql.concurrent_bidi_sessions})[$${__interval}:1m])"
              }
            }]
            timeshiftDuration = "0s"
            yAxis             = { label = "%", scale = "LINEAR" }
          },
          length(local._quota_threshold_lines) == 0 ? {} : {
            thresholds = local._quota_threshold_lines
          }
        )
      }
    },
    {
      xPos   = 24
      yPos   = 32
      width  = 24
      height = 16
      widget = {
        title = "Concurrent Bidi / audio sessions (usage vs limit)"
        xyChart = {
          chartOptions = { mode = "COLOR" }
          dataSets = [
            {
              legendTemplate     = "usage: $${base_model} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max by (location, base_model) (max_over_time({\"__name__\"=\"ces.googleapis.com/quota/concurrent/concurrent_bidi_run_session_operations/usage\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[$${__interval}]))"
              }
            },
            {
              legendTemplate     = "limit: $${base_model} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max by (location, base_model) (last_over_time({\"__name__\"=\"ces.googleapis.com/quota/concurrent/concurrent_bidi_run_session_operations/limit\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[23h]))"
              }
            },
          ]
          timeshiftDuration = "0s"
          yAxis             = { label = "sessions", scale = "LINEAR" }
        }
      }
    },
    {
      yPos   = 48
      width  = 24
      height = 16
      widget = {
        title = "Evaluation LLM tokens (% of limit)"
        xyChart = merge(
          {
            chartOptions = { mode = "COLOR" }
            dataSets = [{
              legendTemplate     = "$${base_model} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max_over_time((${local._quota_promql.evaluation_llm_tokens})[$${__interval}:1m])"
              }
            }]
            timeshiftDuration = "0s"
            yAxis             = { label = "%", scale = "LINEAR" }
          },
          length(local._quota_threshold_lines) == 0 ? {} : {
            thresholds = local._quota_threshold_lines
          }
        )
      }
    },
    {
      xPos   = 24
      yPos   = 48
      width  = 24
      height = 16
      widget = {
        title = "Evaluation LLM tokens (usage vs limit / min)"
        xyChart = {
          chartOptions = { mode = "COLOR" }
          dataSets = [
            {
              legendTemplate     = "usage: $${base_model} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max_over_time((sum by (location, base_model) (sum_over_time({\"__name__\"=\"ces.googleapis.com/quota/evaluation_llm_token_consumption/usage\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[1m])))[$${__interval}:1m])"
              }
            },
            {
              legendTemplate     = "limit: $${base_model} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max by (location, base_model) (last_over_time({\"__name__\"=\"ces.googleapis.com/quota/evaluation_llm_token_consumption/limit\",\"monitored_resource\"=\"ces.googleapis.com/Location\"}[23h]))"
              }
            },
          ]
          timeshiftDuration = "0s"
          yAxis             = { label = "tokens/min", scale = "LINEAR" }
        }
      }
    },
    {
      yPos   = 64
      width  = 24
      height = 16
      widget = {
        title = "CES API rate quotas (% of limit)"
        xyChart = merge(
          {
            chartOptions = { mode = "COLOR" }
            dataSets = [{
              legendTemplate     = "$${quota_metric} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = "max_over_time((${local._quota_promql.api_rate_quotas})[$${__interval}:1m])"
              }
            }]
            timeshiftDuration = "0s"
            yAxis             = { label = "%", scale = "LINEAR" }
          },
          length(local._quota_threshold_lines) == 0 ? {} : {
            thresholds = local._quota_threshold_lines
          }
        )
      }
    },
    {
      xPos   = 24
      yPos   = 64
      width  = 24
      height = 16
      widget = {
        title = "CES allocation quotas - Apps (% of limit)"
        xyChart = merge(
          {
            chartOptions = { mode = "COLOR" }
            dataSets = [{
              legendTemplate     = "$${quota_metric} ($${location})"
              minAlignmentPeriod = "60s"
              plotType           = "LINE"
              targetAxis         = "Y1"
              timeSeriesQuery = {
                prometheusQuery = local._quota_promql.allocation_quotas
              }
            }]
            timeshiftDuration = "0s"
            yAxis             = { label = "%", scale = "LINEAR" }
          },
          length(local._quota_threshold_lines) == 0 ? {} : {
            thresholds = local._quota_threshold_lines
          }
        )
      }
    },
    {
      yPos   = 80
      width  = 48
      height = 16
      widget = {
        title = "CES quota exceeded events"
        xyChart = {
          chartOptions = { mode = "COLOR" }
          dataSets = [
            {
              legendTemplate = "RunSession LLM tokens: $${metric.label.base_model}"
              plotType       = "STACKED_BAR"
              targetAxis     = "Y1"
              timeSeriesQuery = {
                timeSeriesFilter = {
                  filter = "resource.type=\"ces.googleapis.com/Location\" AND metric.type=\"ces.googleapis.com/quota/run_session_llm_token_consumption/exceeded\""
                  aggregation = {
                    alignmentPeriod    = "60s"
                    crossSeriesReducer = "REDUCE_SUM"
                    groupByFields      = ["resource.label.location", "metric.label.base_model"]
                    perSeriesAligner   = "ALIGN_SUM"
                  }
                }
              }
            },
            {
              legendTemplate = "Concurrent Bidi sessions: $${metric.label.base_model}"
              plotType       = "STACKED_BAR"
              targetAxis     = "Y1"
              timeSeriesQuery = {
                timeSeriesFilter = {
                  filter = "resource.type=\"ces.googleapis.com/Location\" AND metric.type=\"ces.googleapis.com/quota/concurrent/concurrent_bidi_run_session_operations/exceeded\""
                  aggregation = {
                    alignmentPeriod    = "60s"
                    crossSeriesReducer = "REDUCE_SUM"
                    groupByFields      = ["resource.label.location", "metric.label.base_model"]
                    perSeriesAligner   = "ALIGN_SUM"
                  }
                }
              }
            },
            {
              legendTemplate = "Evaluation LLM tokens: $${metric.label.base_model}"
              plotType       = "STACKED_BAR"
              targetAxis     = "Y1"
              timeSeriesQuery = {
                timeSeriesFilter = {
                  filter = "resource.type=\"ces.googleapis.com/Location\" AND metric.type=\"ces.googleapis.com/quota/evaluation_llm_token_consumption/exceeded\""
                  aggregation = {
                    alignmentPeriod    = "60s"
                    crossSeriesReducer = "REDUCE_SUM"
                    groupByFields      = ["resource.label.location", "metric.label.base_model"]
                    perSeriesAligner   = "ALIGN_SUM"
                  }
                }
              }
            },
            {
              legendTemplate = "API quota: $${metric.label.quota_metric}"
              plotType       = "STACKED_BAR"
              targetAxis     = "Y1"
              timeSeriesQuery = {
                timeSeriesFilter = {
                  filter = "resource.type=\"consumer_quota\" AND resource.label.service=\"ces.googleapis.com\" AND metric.type=\"serviceruntime.googleapis.com/quota/exceeded\""
                  aggregation = {
                    alignmentPeriod    = "60s"
                    crossSeriesReducer = "REDUCE_SUM"
                    groupByFields      = ["resource.label.location", "metric.label.quota_metric"]
                    perSeriesAligner   = "ALIGN_COUNT_TRUE"
                  }
                }
              }
            },
          ]
          timeshiftDuration = "0s"
          yAxis             = { scale = "LINEAR" }
        }
      }
    },
  ]
  quotas_dashboard = {
    displayName = "CX Agent Studio - ${var.name} - Quotas"
    mosaicLayout = {
      columns = 48
      tiles   = local._quotas_dashboard_tiles
    }
  }
}

resource "google_monitoring_dashboard" "quotas" {
  count          = var.observability_config.dashboard ? 1 : 0
  project        = var.project_id
  dashboard_json = jsonencode(local.quotas_dashboard)
}
