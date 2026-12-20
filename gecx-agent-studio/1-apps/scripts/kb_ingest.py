# /// script
# requires-python = ">=3.10"
# dependencies = [
#   "google-cloud-discoveryengine>=0.13.0",
#   "google-cloud-storage>=2.19.0",
#   "markdown>=3.8",
#   "python-frontmatter>=1.1.0",
# ]
# ///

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
"""Ingests Markdown documents into a Discovery Engine data store.

Each Markdown file is converted to HTML. Its front matter `title` and
`metadata` keys become the document structured data (e.g. the `brand_code`
used to filter search results). The HTML files and a JSONL manifest are
uploaded to Cloud Storage, then imported into the data store with FULL
reconciliation (documents not in the source folder are deleted).

The script waits for the import to complete and fails if any document cannot
be processed or imported.

Authentication: the CXAS_OAUTH_TOKEN access token if set (the same one used by
the cxas CLI), otherwise Application Default Credentials.

Usage:
  uv run kb_ingest.py SOURCE_DIR gs://BUCKET/PREFIX DATA_STORE_NAME
"""

import argparse
import json
import os
import pathlib
import re
import sys

import frontmatter
import google.auth
import markdown
from google.api_core import exceptions
from google.api_core.client_options import ClientOptions
from google.cloud import discoveryengine_v1 as discoveryengine
from google.cloud import storage
from google.oauth2.credentials import Credentials

_DATA_STORE_PATTERN = re.compile(
    r"^projects/(?P<project>[^/]+)/locations/(?P<location>[^/]+)/"
    r"collections/[^/]+/dataStores/[^/]+$")


def get_credentials():
  """Returns credentials from CXAS_OAUTH_TOKEN, or ADC."""
  token = os.environ.get("CXAS_OAUTH_TOKEN")
  if token:
    return Credentials(token=token)
  credentials, _ = google.auth.default(
      scopes=["https://www.googleapis.com/auth/cloud-platform"])
  return credentials


def build_documents(source_dir: pathlib.Path, gcs_folder: str):
  """Converts the Markdown files to HTML and builds the JSONL manifest."""
  html_files, manifest = {}, []
  for md_file in sorted(source_dir.glob("*.md")):
    post = frontmatter.load(md_file)
    struct_data = {}
    if post.metadata.get("title"):
      struct_data["title"] = post.metadata["title"]
    if isinstance(post.metadata.get("metadata"), dict):
      struct_data.update(post.metadata["metadata"])
    html_name = f"{md_file.stem}.html"
    html_files[html_name] = markdown.markdown(post.content)
    manifest.append({
        "id": md_file.stem,
        "structData": struct_data,
        "content": {
            "mimeType": "text/html",
            "uri": f"{gcs_folder}/{html_name}"
        },
    })
  return html_files, manifest


def main() -> int:
  parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
  parser.add_argument("source_dir", type=pathlib.Path)
  parser.add_argument("gcs_folder", help="gs://BUCKET/PREFIX")
  parser.add_argument(
      "data_store",
      help="projects/P/locations/L/collections/C/dataStores/D",
  )
  parser.add_argument("--timeout", type=int, default=1800,
                      help="Seconds to wait for the import to complete.")
  args = parser.parse_args()

  match = _DATA_STORE_PATTERN.match(args.data_store)
  if not match:
    sys.exit(f"Invalid data store name: {args.data_store}")
  if not args.gcs_folder.startswith("gs://"):
    sys.exit(f"Invalid Cloud Storage folder: {args.gcs_folder}")
  project, location = match.group("project"), match.group("location")
  gcs_folder = args.gcs_folder.rstrip("/")
  bucket_name, _, prefix = gcs_folder[len("gs://"):].partition("/")

  html_files, manifest = build_documents(args.source_dir, gcs_folder)
  if not manifest:
    # An empty manifest with FULL reconciliation would empty the data store.
    sys.exit(f"No Markdown documents found in {args.source_dir}")

  credentials = get_credentials()
  bucket = storage.Client(project=project,
                          credentials=credentials).bucket(bucket_name)
  blob_prefix = f"{prefix}/" if prefix else ""
  for name, content in html_files.items():
    bucket.blob(f"{blob_prefix}{name}").upload_from_string(
        content, content_type="text/html")
  bucket.blob(f"{blob_prefix}documents.jsonl").upload_from_string(
      "\n".join(json.dumps(entry) for entry in manifest) + "\n",
      content_type="application/json")
  print(f"Uploaded {len(html_files)} documents to {gcs_folder}")

  client = discoveryengine.DocumentServiceClient(
      credentials=credentials,
      client_options=ClientOptions(
          api_endpoint=(None if location == "global" else
                        f"{location}-discoveryengine.googleapis.com"),
          quota_project_id=project,
      ),
  )
  request = discoveryengine.ImportDocumentsRequest(
      parent=f"{args.data_store}/branches/default_branch",
      gcs_source=discoveryengine.GcsSource(
          input_uris=[f"{gcs_folder}/documents.jsonl"], data_schema="document"),
      reconciliation_mode=(
          discoveryengine.ImportDocumentsRequest.ReconciliationMode.FULL),
  )
  try:
    operation = client.import_documents(request=request)
  except exceptions.FailedPrecondition as e:
    sys.exit(f"Import rejected (another import may be running): {e}")
  print(f"Waiting for import operation {operation.operation.name}...")
  response = operation.result(timeout=args.timeout)
  metadata = operation.metadata
  success = getattr(metadata, "success_count", 0)
  failure = getattr(metadata, "failure_count", 0)
  print(f"Import completed: {success} succeeded, {failure} failed.")
  for sample in list(response.error_samples)[:5]:
    print(f"  Error: {sample.message}", file=sys.stderr)
  if failure or response.error_samples:
    return 1
  return 0


if __name__ == "__main__":
  sys.exit(main())
