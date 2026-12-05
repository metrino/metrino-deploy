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
# Stops with status 2 if yq is missing, isn't mikefarah's v4 (the Python yq answers the same queries
# differently), or fails, so a broken yq can never make this check pass.
case $(yq --version 2>&1) in
  *mikefarah*) ;;
  *) echo "This check needs mikefarah's yq v4 (https://github.com/mikefarah/yq). Found: $(yq --version 2>&1)" >&2; exit 2 ;;
esac
yq_failed() {
  echo "yq failed on $1, so this check can't tell whether it's right." >&2
  exit 2
}

status=0
for file in "$@"; do
  keys=$(yq '[to_entries[] | select(.value == null) | .key] | .[]' "$file") || yq_failed "$file"
  for key in $keys; do
    echo "$file: $key is empty, which would remove all of the chart's $key settings. Comment out \"$key:\" too, or set something under it."
    status=1
  done
done
exit $status
