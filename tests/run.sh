#!/usr/bin/env bash
# Runs the template's own tests (tests/*.bats) with bats-core. Uses an installed bats, or fetches the pinned
# version into .cache/. The values lists check needs yq; without it installed, a stand-in runs mikefarah/yq in
# docker. Pass bats arguments to run some of the tests, e.g. tests/run.sh tests/install.bats
set -euo pipefail
cd "$(dirname "$0")/.."
bats_version=v1.11.0
yq_image=mikefarah/yq:4.44.3

if ! command -v bats >/dev/null; then
  if [ ! -x ".cache/bats-$bats_version/bin/bats" ]; then
    git clone -q --depth 1 --branch "$bats_version" https://github.com/bats-core/bats-core.git ".cache/bats-$bats_version"
  fi
  PATH="$PWD/.cache/bats-$bats_version/bin:$PATH"
fi

if ! command -v yq >/dev/null; then
  mkdir -p .cache/bin
  # shellcheck disable=SC2016 # $PWD and $@ belong to the stand-in, expanded when it runs.
  printf '#!/bin/sh\nexec docker run --rm -i -v "$PWD:$PWD" -w "$PWD" %s "$@"\n' "$yq_image" > .cache/bin/yq
  chmod +x .cache/bin/yq
  PATH="$PWD/.cache/bin:$PATH"
fi

export PATH
if [ $# -eq 0 ]; then set -- tests; fi
exec bats "$@"
