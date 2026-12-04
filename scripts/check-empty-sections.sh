#!/bin/sh
# Checks that no top-level section of a values file is empty.
#
# A section whose settings are all commented out, like
#   trino:
#     # catalogs: ...
# is null in YAML, and Helm takes null to mean "remove this", so it deletes all of the chart's settings under
# that name. The chart still renders, but the deployment breaks. Comment out the section's name too, or leave
# something under it.
#
# Usage: scripts/check-empty-sections.sh FILE...   Needs yq (see check-values-lists.sh).
set -eu
status=0
for file in "$@"; do
  for key in $(yq '[to_entries[] | select(.value == null) | .key] | .[]' "$file"); do
    echo "$file: $key is empty, which would remove all of the chart's $key settings. Comment out \"$key:\" too, or set something under it."
    status=1
  done
done
exit $status
