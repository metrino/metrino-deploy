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
chart_values=$1
shift
lists=".trino.initContainers.coordinator .trino.coordinator.additionalVolumes .trino.coordinator.additionalVolumeMounts"
status=0
for file in "$@"; do
  for list in $lists; do
    # A file that doesn't set the list keeps the chart's.
    [ "$(yq "$list | type" "$file")" = "!!seq" ] || continue
    for name in $(yq "${list}[].name" "$chart_values"); do
      entry="${list}[] | select(.name == \"$name\") | sort_keys(..)"
      if [ "$(yq -o=json -I=0 "$entry" "$chart_values")" != "$(yq -o=json -I=0 "$entry" "$file")" ]; then
        echo "$file: the $name entry in $list is missing or differs from the chart's values.yaml"
        status=1
      fi
    done
  done
done
exit $status
