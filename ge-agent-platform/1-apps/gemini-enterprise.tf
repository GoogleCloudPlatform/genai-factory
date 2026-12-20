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

# tfdoc:file:description Gemini Enterprise apps, assistants, widgets, data stores, connectors, location singletons, and project IAM.

locals {
  gemini_enterprise_antigravity_role = coalesce(
    var.gemini_enterprise_iam.antigravity_role,
    "projects/${var.project_id}/roles/discoveryengineUserBusinessAiCodeOnly"
  )
  gemini_enterprise_restricted_user_role = "roles/discoveryengine.agentspaceRestrictedUser"
}

module "gemini_enterprise" {
  source               = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/geap-gemini-enterprise?ref=v61.0.0"
  project_id           = var.project_id
  project_number       = var.number
  location             = var.location
  deletion_protection  = var.enable_deletion_protection
  egress_agent_gateway = "$agent_gateways:egress"

  context = {
    agent_gateways = {
      egress = module.agent_gateway_egress.id
    }
    model_armor_templates = {
      for k, v in google_model_armor_template.default : k => v.name
    }
  }

  encryption_config = var.gemini_enterprise_encryption_config

  idp_config = (
    var.gemini_enterprise_iam.idp_type == null
    ? null
    : {
      idp_type            = var.gemini_enterprise_iam.idp_type
      workforce_pool_name = var.gemini_enterprise_iam.workforce_pool_name
    }
  )

  oauth_config      = var.oauth_config
  user_store_config = var.gemini_enterprise_user_store_config

  apps = {
    for app_id, app in var.gemini_enterprise_apps : app_id => {
      assistant = app.assistant == null ? null : {
        assistant_id                     = app.assistant.assistant_id
        banned_phrases                   = app.assistant.banned_phrases
        default_web_grounding_toggle_off = app.assistant.default_web_grounding_toggle_off
        description                      = app.assistant.description
        display_name                     = app.assistant.display_name
        generation_config                = app.assistant.generation_config
        model_armor_config = !app.assistant.model_armor.enable ? null : {
          failure_mode = app.assistant.model_armor.failure_mode
          response_template = (
            app.assistant.model_armor.response_direction == null
            ? ""
            : "$model_armor_templates:${app.assistant.model_armor.response_direction}"
          )
          user_prompt_template = (
            app.assistant.model_armor.user_prompt_direction == null
            ? ""
            : "$model_armor_templates:${app.assistant.model_armor.user_prompt_direction}"
          )
        }
        web_grounding_type = app.assistant.web_grounding_type
      }
      collection_id        = app.collection_id
      data_store_ids       = app.data_store_ids
      egress_agent_gateway = app.egress_agent_gateway
      engine = app.engine == null ? null : {
        display_name               = app.engine.display_name
        company_name               = app.engine.company_name
        disable_analytics          = app.engine.disable_analytics
        features                   = app.engine.features
        industry_vertical          = app.engine.industry_vertical
        kms_key                    = app.engine.kms_key_name
        knowledge_graph            = app.engine.knowledge_graph
        model_configs              = app.engine.model_configs
        procurement_contact_emails = app.engine.procurement_contact_emails
        required_subscription_tier = app.engine.required_subscription_tier
        search_add_ons             = app.engine.search_add_ons
        search_tier                = app.engine.search_tier
      }
      engine_id             = app.engine_id
      iam                   = app.iam
      iam_bindings          = app.iam_bindings
      iam_bindings_additive = app.iam_bindings_additive
      iam_by_principals     = app.iam_by_principals
      widget_config         = app.widget_config
    }
  }

  data_stores = {
    for ds_id, ds in var.gemini_enterprise_data_stores : ds_id => {
      acl_enabled                  = ds.acl_enabled
      app_ids                      = ds.app_ids
      content_config               = ds.content_config
      data_store_id                = ds.data_store_id
      display_name                 = ds.display_name
      document_processing_config   = ds.document_processing_config
      industry_vertical            = ds.industry_vertical
      json_schema                  = ds.json_schema
      kms_key                      = ds.kms_key_name
      schema_id                    = ds.schema_id
      skip_default_schema_creation = ds.skip_default_schema_creation
      solution_types               = ds.solution_types
    }
  }

  data_connectors = {
    for dc_id, dc in var.gemini_enterprise_data_connectors : dc_id => {
      data_source                  = dc.data_source
      action_config                = dc.action_config
      app_ids                      = dc.app_ids
      auto_run_disabled            = dc.auto_run_disabled
      bap_config                   = dc.bap_config
      collection_display_name      = dc.collection_display_name
      collection_id                = dc.collection_id
      connector_modes              = dc.connector_modes
      data_source_version          = dc.data_source_version
      destination_configs          = dc.destination_configs
      entities                     = dc.entities
      incremental_refresh_interval = dc.incremental_refresh_interval
      incremental_sync_disabled    = dc.incremental_sync_disabled
      json_params                  = dc.json_params
      kms_key                      = dc.kms_key_name
      metadata                     = dc.metadata
      params                       = dc.params
      refresh_interval             = dc.refresh_interval
      static_ip_enabled            = dc.static_ip_enabled
      sync_mode                    = dc.sync_mode
      tag                          = dc.tag
    }
  }

  mcp_connectors = {
    for service_id, s in var.agent_registry_services : service_id => {
      app_ids      = s.agent_gateway_app_ids
      display_name = s.display_name
      oauth_config = s.oauth_config
      url          = s.url
    }
    if s.type == "mcp_server" && length(coalesce(s.agent_gateway_app_ids, [])) > 0
  }
}

# Project-level companion grant for every principal with a role on an app.
# Always additive, so it never disturbs grants made outside this module.
resource "google_project_iam_member" "agentspace_restricted_user" {
  for_each = module.gemini_enterprise.app_iam_principals

  project = var.project_id
  role    = local.gemini_enterprise_restricted_user_role
  member  = each.value
}

# Grants custom role to access Antigravity (businessaicode.*) at project level.
resource "google_project_iam_member" "antigravity" {
  for_each = toset(var.gemini_enterprise_antigravity_principals)
  project  = var.project_id
  role     = local.gemini_enterprise_antigravity_role
  member   = each.value
}

moved {
  from = google_discovery_engine_acl_config.default
  to   = module.gemini_enterprise.google_discovery_engine_acl_config.default
}

moved {
  from = google_discovery_engine_cmek_config.default
  to   = module.gemini_enterprise.google_discovery_engine_cmek_config.default
}

moved {
  from = google_discovery_engine_user_store.default
  to   = module.gemini_enterprise.google_discovery_engine_user_store.default
}

moved {
  from = google_discovery_engine_data_store.default
  to   = module.gemini_enterprise.google_discovery_engine_data_store.default
}

moved {
  from = google_discovery_engine_schema.default
  to   = module.gemini_enterprise.google_discovery_engine_schema.default
}

moved {
  from = google_discovery_engine_data_store.companion
  to   = module.gemini_enterprise.google_discovery_engine_data_store.companion
}

moved {
  from = google_discovery_engine_search_engine.default
  to   = module.gemini_enterprise.google_discovery_engine_search_engine.default
}

moved {
  from = google_discovery_engine_assistant.default
  to   = module.gemini_enterprise.google_discovery_engine_assistant.default
}

moved {
  from = google_discovery_engine_widget_config.default
  to   = module.gemini_enterprise.google_discovery_engine_widget_config.default
}

moved {
  from = google_discovery_engine_data_connector.default
  to   = module.gemini_enterprise.google_discovery_engine_data_connector.default
}

moved {
  from = google_discovery_engine_search_engine_iam_binding.authoritative
  to   = module.gemini_enterprise.google_discovery_engine_search_engine_iam_binding.authoritative
}

moved {
  from = google_discovery_engine_search_engine_iam_binding.bindings
  to   = module.gemini_enterprise.google_discovery_engine_search_engine_iam_binding.bindings
}

moved {
  from = google_discovery_engine_search_engine_iam_member.bindings
  to   = module.gemini_enterprise.google_discovery_engine_search_engine_iam_member.bindings
}

moved {
  from = terraform_data.app_data_stores
  to   = module.gemini_enterprise.terraform_data.app_data_stores
}

moved {
  from = terraform_data.app_agent_gateway_patch
  to   = module.gemini_enterprise.terraform_data.app_agent_gateway_patch
}
