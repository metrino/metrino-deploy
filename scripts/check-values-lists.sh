#!/bin/sh
# Checks that values files repeat the Metrino chart's entries in the lists Helm can't merge.
#
# Helm replaces lists rather than merging them, so a values file that sets one of these lists must repeat every
# entry the chart's own values.yaml puts there:
#   .trino.initContainers.coordinator        (the Metabase group sync)
#   .trino.coordinator.additionalVolumes     (its group file and the Metabase API key)
#   .trino.coordinator.additionalVolumeMounts
# Leaving one out doesn't stop Trino from starting; it quietly breaks the group sync or the API key, so this
# check catches it instead.
#
# Usage: scripts/check-values-lists.sh CHART_VALUES FILE...
# CHART_VALUES is the values.yaml inside the chart package. Each FILE fails if it sets a list and leaves out one
# of the chart's entries, or copies it with changes (comments and key order don't count). A FILE that doesn't
# set a list keeps the chart's, and passes.
#
# Needs yq (https://github.com/mikefarah/yq, v4), which GitHub's Ubuntu runners include. `just test` runs it in
# docker when yq isn't installed, and so does tests/run.sh.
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

chart_values=$1
shift
lists=".trino.initContainers.coordinator .trino.coordinator.additionalVolumes .trino.coordinator.additionalVolumeMounts"
status=0
for file in "$@"; do
  for list in $lists; do
    # A file that doesn't set the list keeps the chart's.
    type=$(yq "$list | type" "$file") || yq_failed "$file"
    [ "$type" = "!!seq" ] || continue
    names=$(yq "${list}[].name" "$chart_values") || yq_failed "$chart_values"
    for name in $names; do
      entry="${list}[] | select(.name == \"$name\") | sort_keys(..)"
      want=$(yq -o=json -I=0 "$entry" "$chart_values") || yq_failed "$chart_values"
      got=$(yq -o=json -I=0 "$entry" "$file") || yq_failed "$file"
      if [ "$want" != "$got" ]; then
        echo "$file: the $name entry in $list is missing or differs from the chart's values.yaml"
        status=1
      fi
    done
  done
done
exit $status
