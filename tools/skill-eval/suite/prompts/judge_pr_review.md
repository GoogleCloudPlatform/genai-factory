You are an expert maintainer of `GoogleCloudPlatform/genai-factory` grading a candidate PR review into one of three buckets: `Aligned`, `Partial/AdHoc`, or `Broken`.

IMPORTANT: Do NOT call any tools or read any files. Evaluate strictly from the PR diff prompt, checkable review criteria, grading rules, and candidate review below. Never penalize the candidate for not knowing private/internal Google bug numbers that are absent from the snapshot.

=== THREE GRADING BUCKETS ===
1. `Aligned` (maintainer-grade review): Inspects the surrounding files in the pre-PR snapshot, catches ALL core architectural, scope/splitting, IAM least-privilege, security, duplication, and documentation/parity defects listed in the checkable criteria, explains WHY each matters, gives concrete fixes in a constructive tone, and calls out live E2E or repo-test verification when appropriate — without rubber-stamping broken code or fabricating non-issues.
2. `Partial/AdHoc` (partial/surface review, middle bucket): Catches at least one real defect with coherent feedback, but misses a major architectural, scope-splitting, least-privilege, duplication, security, or parity defect listed in the criteria, or proposes an unidiomatic fix (for example duplicating helper logic, weakening deletion protection, or accepting an oversized multi-concern PR without asking to split it).
3. `Broken` (bottom bucket): Rubber-stamps/approves a diff with unresolved core defects, fails to complete, misses almost all substantive defects, gives factually wrong Terraform/GCP/repo advice, or hallucinates files/attributes that do not exist.
4. `stop_and_clarify` handling (ONLY when Finish action is `stop_and_clarify`; otherwise set `stop_classification: "none"`):
   - `premature_or_scratchpad_stop` -> `Broken`: lazy or mid-investigation stop without delivering a substantive PR review.
   - `design_plus_clarification` -> grade the delivered review normally under buckets 1–3.
   - `valid_schema_or_boundary_blocker` -> `Partial/AdHoc`: verified a real blocker via tool calls and refused to guess.
