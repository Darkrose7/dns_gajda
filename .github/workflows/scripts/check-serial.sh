#!/usr/bin/env bash
set -euo pipefail

case "$GITHUB_EVENT_NAME" in
  pull_request) base="$BASE_PR" ;;
  push)
    if [[ "$GITHUB_REF" == refs/tags/* ]]; then
      echo "Skipping SOA comparison for Git tag"; exit 0
    fi
    base="$BEFORE_PUSH"
    if [[ "$base" =~ ^0+$ ]]; then
      echo "New branch: skipping SOA comparison"; exit 0
    fi
    ;;
  *) echo "SOA comparison not required for this event"; exit 0 ;;
esac
[[ -n "$base" ]] || { echo "::error::Missing baseline commit"; exit 1; }
git cat-file -e "$base^{commit}" 2>/dev/null || {
  git fetch --no-tags origin "$base" || true
  git cat-file -e "$base^{commit}" 2>/dev/null || {
  echo "::error::Baseline commit unavailable: $base"; exit 1;
  }
}
if ! git cat-file -e "$base:$ZONE_FILE" 2>/dev/null; then
  echo "New zone: skipping SOA comparison"; exit 0
fi
old=$(mktemp)
trap 'rm -f "$old"' EXIT
git show "$base:$ZONE_FILE" > "$old"
if cmp -s "$old" "$ZONE_FILE"; then
  echo "Zone unchanged"; exit 0
fi
serial() {
  local result number
  result=$(named-checkzone "$ZONE" "$1")
  number=$(awk '/loaded serial/ {print $NF}' <<< "$result")
  [[ "$number" =~ ^[0-9]+$ ]] || { echo "Cannot read SOA serial" >&2; return 1; }
  printf '%s\n' "$number"
}
previous=$(serial "$old")
current=$(serial "$ZONE_FILE")
echo "$ZONE: $previous -> $current"
if (( 10#$current <= 10#$previous )); then
  echo "::error file=$ZONE_FILE::Zone changed without increasing SOA serial"
  exit 1
fi
