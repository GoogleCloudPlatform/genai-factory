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

import os

PROJECT_ID = os.environ.get("PROJECT_ID")

REGION = os.environ.get("REGION", "europe-west1")
GOOGLE_CLOUD_LOCATION = os.environ.get("GOOGLE_CLOUD_LOCATION", "eu")

ROOT_AGENT_MODEL = os.environ.get("MODEL_NAME", "gemini-4-argon")
THINKING_LEVEL = os.environ.get("THINKING_LEVEL", "MEDIUM")
MODEL_ARMOR_TEMPLATE = os.environ.get("MODEL_ARMOR_TEMPLATE")
ALLOW_UNPROTECTED_MODEL_ARMOR = (os.environ.get(
    "ALLOW_UNPROTECTED_MODEL_ARMOR", "false").strip().lower() == "true")
BQ_COMPUTE_PROJECT_ID = os.environ.get("BQ_COMPUTE_PROJECT_ID", PROJECT_ID)
BQ_DATA_PROJECT_ID = os.environ.get("BQ_DATA_PROJECT_ID")
BQ_DATASET_ID = os.environ.get("BQ_DATASET_ID")

INTERNAL_PORT = int(os.environ.get("PORT", 8080))

AGENT_DIR = os.environ.get(
    "AGENT_DIR",
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "agents"))

ALLOWED_ORIGINS = [
    origin.strip()
    for origin in os.environ.get("ALLOWED_ORIGINS", "").split(",")
    if origin.strip()
]
SERVE_WEB_INTERFACE = (os.environ.get("SERVE_WEB_INTERFACE",
                                      "false").strip().lower() == "true")
