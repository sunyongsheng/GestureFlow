#!/bin/bash
set -euo pipefail

usage() {
  echo "Usage: bash release-notes.sh VERSION [--output-dir DIR] LOCALE=CHANGELOG [LOCALE=CHANGELOG ...]" >&2
  exit 1
}

[[ $# -gt 0 ]] || usage
version="$1"
shift
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid release version: $version" >&2
  exit 1
fi

output_dir=""
if [[ "${1:-}" == --output-dir ]]; then
  [[ $# -ge 3 && -n "$2" ]] || usage
  output_dir="$2"
  shift 2
fi
[[ $# -gt 0 ]] || usage

read_release_section() {
  local changelog="$1"
  if ! awk -v version="$version" '
    $1 == "##" {
      active = ($2 == "[" version "]" || $2 == version) && $3 == "-"
      if (active) {
        sections++
        print $4
      }
    }
    active && /^- [[:space:]]*[^[:space:]]/ { print substr($0, 3); count++ }
    END { if (sections != 1 || !count) exit 1 }
  ' < "$changelog"; then
    echo "Expected one nonempty release section for $version in $changelog" >&2
    return 1
  fi
}

locales=()
notes=()
expected_date=""
date_source=""
for mapping in "$@"; do
  locale="${mapping%%=*}"
  changelog="${mapping#*=}"
  if [[ "$mapping" != *=* || ! "$locale" =~ ^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$ || -z "$changelog" ]]; then
    echo "Invalid locale mapping: $mapping (expected LOCALE=CHANGELOG)" >&2
    exit 1
  fi
  for index in "${!locales[@]}"; do
    if [[ "${locales[$index]}" == "$locale" ]]; then
      echo "Duplicate release notes locale: $locale" >&2
      exit 1
    fi
  done
  section="$(read_release_section "$changelog")"
  release_date="${section%%$'\n'*}"
  if [[ ! "$release_date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    echo "Expected a YYYY-MM-DD release date for $version in $changelog" >&2
    exit 1
  fi
  if [[ -z "$expected_date" ]]; then
    expected_date="$release_date"
    date_source="$changelog"
  elif [[ "$release_date" != "$expected_date" ]]; then
    echo "Release date mismatch for $version: $changelog has $release_date, but $date_source has $expected_date" >&2
    exit 1
  fi
  locales+=("$locale")
  notes+=("${section#*$'\n'}")
done

if [[ -n "$output_dir" ]]; then
  mkdir -p -- "$output_dir"
  for index in "${!locales[@]}"; do
    printf '%s\n' "${notes[$index]}" > "$output_dir/WhatToTest.${locales[$index]}.txt"
  done
fi
