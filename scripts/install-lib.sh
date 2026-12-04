# shellcheck shell=bash
# Functions for install.sh. Sourced, never run on its own. tests/ tests each one with fake kubectl, helm and
# gh commands.
#
# Settings that more than one tool reads live on lines that end with a marker comment, like
#   host: ""  # install.sh: metabase-host
# in values.yaml and .github/workflows/deploy.yaml. read_marked and set_marked find a line by its marker, so
# the rest of the file, comments included, stays as the person wrote it, with no yq needed.

# shellcheck disable=SC2034 # used by install.sh
DOCS_URL=https://metrino.github.io/metrino/deployment.html

# The line number of FILE's line ending with "# install.sh: KEY". Fails, naming both, if there isn't one.
_marked_line() {
  local file=$1 key=$2 line
  line=$(grep -n -m 1 -E "# install\.sh: ${key}[[:space:]]*\$" "$file" | cut -d: -f1) || true
  if [ -z "$line" ]; then
    echo "$file has no \"# install.sh: $key\" line. Put it back (see the template's copy of this file)." >&2
    return 1
  fi
  echo "$line"
}

# read_marked FILE KEY: prints the value on the marked line, without surrounding quotes.
read_marked() {
  local file=$1 key=$2 line
  line=$(_marked_line "$file" "$key") || return 1
  # The value is between the first ": " and the marker comment.
  sed -n "${line}p" "$file" | sed -E -e 's/^[^:]*:[[:space:]]*//' -e 's/[[:space:]]*# install\.sh: .*$//' \
    -e 's/^"(.*)"$/\1/' -e "s/^'(.*)'\$/\\1/"
}

# set_marked FILE KEY VALUE: replaces the marked line's value with VALUE, written as-is, so callers quote
# strings ('"metrino"') and pass booleans bare (true). Leaves every other line alone.
set_marked() {
  local file=$1 key=$2 value=$3 line tmp
  line=$(_marked_line "$file" "$key") || return 1
  tmp=$(mktemp "$file.XXXXXX")
  # awk takes the value from the environment, so slashes and ampersands in it need no escaping.
  VALUE=$value awk -v n="$line" -v key="$key" '
    NR == n {
      colon = index($0, ":")
      print substr($0, 1, colon) " " ENVIRON["VALUE"] "  # install.sh: " key
      next
    }
    { print }
  ' "$file" > "$tmp"
  # Copy back over the original rather than moving, so the file keeps its permissions.
  cat "$tmp" > "$file"
  rm -f "$tmp"
}

# valid_app_name NAME: lowercase letters, digits and hyphens, starting with a letter and not ending with a
# hyphen, at most 40 characters. The chart names things after it, the longest being
# <app>-prometheus-pushgateway, and Kubernetes allows 63.
valid_app_name() {
  local name=$1
  [ "${#name}" -le 40 ] && [[ $name =~ ^[a-z]([-a-z0-9]*[a-z0-9])?$ ]]
}

# trino_host APP: the name of Trino's Service, which its certificate must match. The Trino chart drops the
# app name when it's "trino" itself.
trino_host() {
  if [ "$1" = trino ]; then echo trino; else echo "$1-trino"; fi
}

# installed_names WORKFLOW: prints "<release> <namespace>" when install.sh has written both into the Deploy
# workflow, which it does as its very last step. Prints nothing otherwise.
installed_names() {
  local release namespace
  release=$(read_marked "$1" release-name) || return 1
  namespace=$(read_marked "$1" namespace) || return 1
  if [ -n "$release" ] && [ -n "$namespace" ]; then
    echo "$release $namespace"
  fi
}
