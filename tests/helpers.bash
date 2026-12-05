# Shared setup for the template's own tests. tests/run.sh puts bats and yq on PATH.

# Sources the install script's function library.
load_lib() {
  # shellcheck source=scripts/install-lib.sh
  source "$BATS_TEST_DIRNAME/../scripts/install-lib.sh"
}

# Sources the setup recipes' function library.
load_setup_lib() {
  # shellcheck source=scripts/setup-lib.sh
  source "$BATS_TEST_DIRNAME/../scripts/setup-lib.sh"
}

# A copy of the repo's tracked files in $REPO, for running just recipes against fake commands.
copy_repo() {
  REPO=$BATS_TEST_TMPDIR/repo
  mkdir -p "$REPO"
  (cd "$BATS_TEST_DIRNAME/.." && git ls-files -co --exclude-standard | grep -v '^\.cache/' | tar -cf - -T -) | tar -xf - -C "$REPO"
}

# Replaces PATH with fake commands (from the stub functions below) plus only the basic tools the scripts use,
# so a real kubectl, helm, gh or htpasswd on this machine is never run. Every fake command logs its arguments
# to $CALLS, one line per call.
use_stubs() {
  STUB_DIR=$BATS_TEST_TMPDIR/bin
  CALLS=$BATS_TEST_TMPDIR/calls
  mkdir -p "$STUB_DIR" "$BATS_TEST_TMPDIR/sys" "$BATS_TEST_TMPDIR/stubs"
  : > "$CALLS"
  local tool
  for tool in bash sh env cat sed grep awk cut tr head tail wc sort uniq mktemp rm mkdir chmod mv cp ls \
    sleep date dirname basename base64 tee printf just; do
    if command -v "$tool" >/dev/null && [ -x "$(command -v "$tool")" ]; then
      ln -sf "$(command -v "$tool")" "$BATS_TEST_TMPDIR/sys/$tool"
    fi
  done
  PATH=$STUB_DIR:$BATS_TEST_TMPDIR/sys
  export STUB_DIR CALLS PATH
}

# stub CMD: a fake CMD that logs "CMD args" to $CALLS and succeeds with no output, unless stub_output,
# stub_fail or stub_exec says otherwise for its arguments. When its arguments include /dev/stdin or "-f -",
# it saves what it reads to $BATS_TEST_TMPDIR/stdin.CMD.<n>, numbered from 1.
stub() {
  local cmd=$1
  [ -x "$STUB_DIR/$cmd" ] && return 0
  mkdir -p "$BATS_TEST_TMPDIR/stubs/$cmd"
  cat > "$STUB_DIR/$cmd" <<STUB
#!$BATS_TEST_TMPDIR/sys/bash
cmd=$cmd
dir=$BATS_TEST_TMPDIR/stubs/\$cmd
echo "\$cmd \$*" >> "$CALLS"
n=\$(wc -l < "$CALLS")
case " \$* " in
  *"/dev/stdin"*|*" -f - "*) cat > "$BATS_TEST_TMPDIR/stdin.\$cmd.\$n" ;;
esac
for rule in \$(ls "\$dir" | sort -n); do
  pattern=\$(cat "\$dir/\$rule/pattern")
  if [[ "\$*" == *"\$pattern"* ]]; then
    case \$(cat "\$dir/\$rule/kind") in
      output) cat "\$dir/\$rule/body"; exit 0 ;;
      fail) exit 1 ;;
      exec) source "\$dir/\$rule/body"; exit \$? ;;
    esac
  fi
done
exit 0
STUB
  chmod +x "$STUB_DIR/$cmd"
}

# Adds a rule for CMD, checked in the order they were added: the first whose PATTERN appears in the
# arguments wins.
_stub_rule() {
  local cmd=$1 kind=$2 pattern=$3 body=$4 dir n
  stub "$cmd"
  dir=$BATS_TEST_TMPDIR/stubs/$cmd
  # Rules are numbered folders 1, 2, ...
  # shellcheck disable=SC2012
  n=$(( $(ls "$dir" | wc -l) + 1 ))
  mkdir -p "$dir/$n"
  printf '%s' "$kind" > "$dir/$n/kind"
  printf '%s' "$pattern" > "$dir/$n/pattern"
  printf '%s' "$body" > "$dir/$n/body"
}

# stub_output CMD PATTERN OUTPUT: prints OUTPUT (and a newline) when the arguments contain PATTERN.
stub_output() { _stub_rule "$1" output "$2" "$3"$'\n'; }

# stub_fail CMD PATTERN: exits 1 when the arguments contain PATTERN.
stub_fail() { _stub_rule "$1" fail "$2" ""; }

# stub_exec CMD PATTERN CODE: runs CODE (bash, with the arguments in "$@") when the arguments contain PATTERN.
stub_exec() { _stub_rule "$1" exec "$2" "$3"; }

# The fake tools install.sh needs, with a cluster where nothing exists yet.
stub_cluster() {
  stub kubectl; stub helm; stub openssl; stub htpasswd
  stub_output kubectl "config current-context" "my-cluster"
  stub_output kubectl "jsonpath={.clusters[0].cluster.server}" "https://203.0.113.10:6443"
  stub_output kubectl "jsonpath={.clusters[0].cluster.certificate-authority-data}" "Q0FEQVRB"
  stub_output kubectl "version" $'Client Version: v1.33.1\nKustomize Version: v5.6.0\nServer Version: v1.33.4'
  stub_output kubectl "get secret github-deployer-token" "VE9LRU5WQUxVRQ=="
  stub_fail kubectl "get secret"
  stub_fail kubectl "get namespace"
  stub_output openssl "rand" "PASSWORDVALUE"
  # openssl req writes the key and certificate files it's given.
  # shellcheck disable=SC2016 # expanded by the fake openssl
  stub_exec openssl "req" 'while [ $# -gt 0 ]; do case $1 in -keyout|-out) echo PEM > "$2"; shift;; esac; shift; done'
}
