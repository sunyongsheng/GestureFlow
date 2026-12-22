#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
version="${1:?usage: bash Scripts/release-apple-validate.sh VERSION [--output-dir DIR]}"
shift

exec bash .agents/skills/release-apple/scripts/release-notes.sh "$version" "$@" \
    en-US=CHANGELOG.en-US.md zh-Hans=CHANGELOG.zh-Hans.md
