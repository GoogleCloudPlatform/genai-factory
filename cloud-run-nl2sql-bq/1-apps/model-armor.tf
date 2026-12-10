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

resource "google_model_armor_template" "model_armor_template" {
  count       = var.model_armor_template_config.enabled ? 1 : 0
  project     = var.project_id
  location    = var.region
  template_id = "model-armor-template"

  filter_config {

    rai_settings {
      dynamic "rai_filters" {
        for_each = var.model_armor_template_config.rai_filters
        content {
          filter_type      = rai_filters.key
          confidence_level = rai_filters.value
        }
      }
    }

    sdp_settings {
      dynamic "basic_config" {
        for_each = (
          var.model_armor_template_config.sdp.advanced_config == null ? [1] : []
        )
        content {
          filter_enforcement = var.model_armor_template_config.sdp.enabled
        }
      }
      dynamic "advanced_config" {
        for_each = (
          var.model_armor_template_config.sdp.advanced_config != null
          ? [var.model_armor_template_config.sdp.advanced_config]
          : []
        )
        content {
          deidentify_template = advanced_config.value.deidentify_template
          inspect_template    = advanced_config.value.inspect_template
        }
      }
    }

    pi_and_jailbreak_filter_settings {
      filter_enforcement = var.model_armor_template_config.pi_and_jailbreak.enabled
      confidence_level   = var.model_armor_template_config.pi_and_jailbreak.confidence_level
    }

    malicious_uri_filter_settings {
      filter_enforcement = var.model_armor_template_config.malicious_uri.enabled
    }
  }

  template_metadata {
    custom_llm_response_safety_error_message = "This is a custom error message for LLM response"
    log_template_operations                  = true
    log_sanitize_operations                  = var.model_armor_template_config.logging
    ignore_partial_invocation_failures       = var.model_armor_template_config.ignore_partial_invocation_failures
    custom_prompt_safety_error_code          = 400
    custom_prompt_safety_error_message       = "This is a custom error message for prompt"
    custom_llm_response_safety_error_code    = 401
    enforcement_type                         = var.model_armor_template_config.enforcement_type

    multi_language_detection {
      enable_multi_language_detection = true
    }
  }
}

resource "google_model_armor_floorsetting" "floorsetting" {
  count    = var.model_armor_floorsetting_config.enabled ? 1 : 0
  location = "global"
  parent   = "projects/${var.project_id}"

  filter_config {

    rai_settings {
      dynamic "rai_filters" {
        for_each = var.model_armor_floorsetting_config.rai_filters
        content {
          filter_type      = rai_filters.key
          confidence_level = rai_filters.value
        }
      }
    }

    sdp_settings {
      dynamic "basic_config" {
        for_each = (
          var.model_armor_floorsetting_config.sdp.advanced_config == null ? [1] : []
        )
        content {
          filter_enforcement = var.model_armor_floorsetting_config.sdp.enabled
        }
      }
      dynamic "advanced_config" {
        for_each = (
          var.model_armor_floorsetting_config.sdp.advanced_config != null
          ? [var.model_armor_floorsetting_config.sdp.advanced_config]
          : []
        )
        content {
          deidentify_template = advanced_config.value.deidentify_template
          inspect_template    = advanced_config.value.inspect_template
        }
      }
    }

    pi_and_jailbreak_filter_settings {
      filter_enforcement = var.model_armor_floorsetting_config.pi_and_jailbreak.enabled
      confidence_level   = var.model_armor_floorsetting_config.pi_and_jailbreak.confidence_level
    }

    malicious_uri_filter_settings {
      filter_enforcement = var.model_armor_floorsetting_config.malicious_uri.enabled
    }
  }

  enable_floor_setting_enforcement = true

  integrated_services = var.model_armor_floorsetting_config.integrated_services

  dynamic "ai_platform_floor_setting" {
    for_each = (
      contains(
        var.model_armor_floorsetting_config.integrated_services,
        "AI_PLATFORM"
      )
      ? [1]
      : []
    )
    content {
      inspect_only         = var.model_armor_floorsetting_config.enforcement_type == "INSPECT_ONLY" ? true : null
      inspect_and_block    = var.model_armor_floorsetting_config.enforcement_type == "INSPECT_AND_BLOCK" ? true : null
      enable_cloud_logging = var.model_armor_floorsetting_config.logging
    }
  }

  dynamic "google_mcp_server_floor_setting" {
    for_each = (
      contains(
        var.model_armor_floorsetting_config.integrated_services,
        "GOOGLE_MCP_SERVER"
      )
      ? [1]
      : []
    )
    content {
      inspect_only         = var.model_armor_floorsetting_config.enforcement_type == "INSPECT_ONLY" ? true : null
      inspect_and_block    = var.model_armor_floorsetting_config.enforcement_type == "INSPECT_AND_BLOCK" ? true : null
      enable_cloud_logging = var.model_armor_floorsetting_config.logging
    }
  }

  floor_setting_metadata {
    multi_language_detection {
      enable_multi_language_detection = true
    }
  }
}
