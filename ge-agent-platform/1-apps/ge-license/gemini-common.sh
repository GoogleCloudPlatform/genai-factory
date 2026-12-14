#!/bin/bash

# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# =============================================================================
# Shared helpers sourced by gemini-license-sync.sh and gemini-helpers.sh
# =============================================================================

get_quota_project() {
	if [ -n "${ENV_QUOTA_PROJECT_ID:-}" ]; then
		echo "$ENV_QUOTA_PROJECT_ID"
	elif [ -n "${CONFIG_QUOTA_PROJECT_ID:-}" ]; then
		echo "$CONFIG_QUOTA_PROJECT_ID"
	elif [ -n "${CLOUDSDK_CORE_PROJECT:-}" ]; then
		echo "$CLOUDSDK_CORE_PROJECT"
	else
		echo "${PROJECT_ID:-}"
	fi
}

run_gcloud_with_quota() {
	local quota_project
	quota_project="$(get_quota_project)"
	if [ -n "$quota_project" ]; then
		CLOUDSDK_BILLING_QUOTA_PROJECT="$quota_project" gcloud "$@"
	else
		gcloud "$@"
	fi
}
