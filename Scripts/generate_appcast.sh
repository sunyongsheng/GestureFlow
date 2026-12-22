#!/usr/bin/env bash
#
# Generate a Sparkle appcast.xml for a signed release zip.
#
# Usage:
#   Scripts/generate_appcast.sh <version> <zip-path> <ed-signature> <output-appcast-path> [release-notes-file | --localized-notes-dir DIR]
#
# <ed-signature> is the base64 EdDSA string from sign_update output.
# [release-notes-file] is an optional path to a Markdown file whose content will be
# embedded as HTML <description> so Sparkle displays it in the update dialog.
# --localized-notes-dir reads the validated WhatToTest.en-US.txt and
# WhatToTest.zh-Hans.txt files and embeds one description per language.
#
set -euo pipefail

VERSION="${1:?usage: $0 <version> <zip-path> <ed-signature> <output-appcast-path> [release-notes-file]}"
ZIP_PATH="${2:?}"
ED_SIGNATURE="${3:?}"
OUTPUT_PATH="${4:?}"
RELEASE_NOTES_FILE="${5:-}"
LOCALIZED_NOTES_DIR=""
NOTE_LOCALES=(en-US zh-Hans)
if [[ "$RELEASE_NOTES_FILE" == --localized-notes-dir ]]; then
    LOCALIZED_NOTES_DIR="${6:?--localized-notes-dir requires a directory}"
    for locale in "${NOTE_LOCALES[@]}"; do
        notes_path="${LOCALIZED_NOTES_DIR}/WhatToTest.${locale}.txt"
        if [[ ! -s "$notes_path" ]]; then
            echo "error: missing or empty release notes: $notes_path" >&2
            exit 1
        fi
    done
fi

ARTIFACT_NAME="$(basename "${ZIP_PATH}")"
ZIP_LENGTH="$(wc -c < "${ZIP_PATH}" | tr -d ' ')"
ENCLOSURE_URL="https://github.com/sunyongsheng/GestureFlow/releases/download/release/v${VERSION}/${ARTIFACT_NAME}"

# Sparkle compares sparkle:version against the host app's CFBundleVersion (build number),
# not CFBundleShortVersionString. Read the build number from the packaged app.
APP_NAME="GestureFlow"
BUILD_VERSION=""
if [[ -f "${ZIP_PATH}" ]]; then
    PLIST_DATA="$(unzip -p "${ZIP_PATH}" "${APP_NAME}.app/Contents/Info.plist" 2>/dev/null || true)"
    if [[ -n "${PLIST_DATA}" ]]; then
        BUILD_VERSION="$(printf '%s' "${PLIST_DATA}" | plutil -extract CFBundleVersion raw - 2>/dev/null || true)"
    fi
fi
if [[ -z "${BUILD_VERSION}" ]]; then
    echo "error: could not read CFBundleVersion from ${ZIP_PATH}" >&2
    exit 1
fi

write_release_notes() {
    local notes_path="$1" language_attribute="$2"
    awk -v language_attribute="$language_attribute" '
        NF {
            if (!count++) printf "      <description%s><![CDATA[<ul>\n", language_attribute
            sub(/^- /, "")
            gsub(/&/, "\\&amp;")
            gsub(/</, "\\&lt;")
            gsub(/>/, "\\&gt;")
            printf "        <li>%s</li>\n", $0
        }
        END { if (count) print "      </ul>]]></description>" }
    ' "$notes_path"
}

{
    cat <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>GestureFlow</title>
    <item>
      <title>Version ${VERSION}</title>
      <sparkle:version>${BUILD_VERSION}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
EOF
    if [[ -n "$LOCALIZED_NOTES_DIR" ]]; then
        for locale in "${NOTE_LOCALES[@]}"; do
            write_release_notes "${LOCALIZED_NOTES_DIR}/WhatToTest.${locale}.txt" " xml:lang=\"${locale}\""
        done
    elif [[ -n "$RELEASE_NOTES_FILE" && -s "$RELEASE_NOTES_FILE" ]]; then
        write_release_notes "$RELEASE_NOTES_FILE" ""
    fi
    cat <<EOF
      <enclosure
        url="${ENCLOSURE_URL}"
        sparkle:edSignature="${ED_SIGNATURE}"
        length="${ZIP_LENGTH}"
        type="application/octet-stream"
      />
    </item>
  </channel>
</rss>
EOF
} > "${OUTPUT_PATH}"

echo "Wrote ${OUTPUT_PATH}"
