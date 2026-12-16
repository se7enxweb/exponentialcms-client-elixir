#!/usr/bin/env bash
# Generates lib/exponential_cms/models.ex, lib/exponential_cms/api.ex and lib/exponentialcms.ex from
# schema/exponential-core.openapi.json (scripts/generate.py), then formats them with mix format.
# Never edit the generated files: change the generator and run this again.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/generate.py
if command -v mix >/dev/null 2>&1; then
  mix format lib/exponential_cms/models.ex lib/exponential_cms/api.ex lib/exponentialcms.ex
  echo "PASS formatted with mix format"
else
  echo "WARN mix is not installed: the generated files are not formatted (CI formats them)" >&2
fi
