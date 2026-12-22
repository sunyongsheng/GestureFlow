#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: release.sh [OPTIONS] VERSION_OR_INCREMENT [BUILD]
       release.sh --current-version

Creates an annotated release/vVERSION tag after updating the Xcode version
settings, running the core tests and building Release for the target platform
(iOS Simulator or macOS).

VERSION_OR_INCREMENT accepts MAJOR.MINOR.PATCH, +X, +0.Y, or +0.0.Z.
+X increases the major version; +0.Y increases the minor version; +0.0.Z
increases the patch version. Absolute versions must be greater than the
current marketing version. When BUILD is omitted, the current build number
increases by 1. The script creates a local commit and tag; it does not push
either one.

Options:
  --current-version   Print "<MARKETING_VERSION> <CURRENT_PROJECT_VERSION>"
                      and exit without modifying any files.
  --include PATH      Allow PATH (relative to repository root) to have
                      uncommitted changes and include it in the release commit.
                      May be specified multiple times (e.g. --include CHANGELOG.md).
  --validate-with PATH
                      Run an additional Bash validator with the resolved version.
  -h, --help          Show this help message.

If present, scripts/release-apple-validate.sh always runs with the resolved
release version from the repository root before updating the project or building.

Environment overrides:
  RELEASE_PROJECT      Path to the .xcodeproj (defaults to the only one in repo root).
  RELEASE_SCHEME       Scheme to build (defaults to the .xcodeproj name).
  RELEASE_DESTINATION  xcodebuild -destination value (defaults to auto-detected
                       "generic/platform=macOS" or "generic/platform=iOS Simulator").

Supports project.xcproj and project.pbxproj. Runs core tests when Package.swift exists.
EOF
}

print_current_version=0
included_files=()
positional_args=()
release_validator=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --current-version)
      print_current_version=1
      shift
      ;;
    --include)
      if [[ $# -lt 2 ]]; then
        echo "--include requires a file path." >&2
        exit 1
      fi
      included_files+=("$2")
      shift 2
      ;;
    --include=*)
      included_files+=("${1#--include=}")
      shift
      ;;
    --validate-with)
      if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
        echo "--validate-with requires a script path." >&2
        exit 1
      fi
      release_validator="$2"
      shift 2
      ;;
    --)
      shift
      while [[ $# -gt 0 ]]; do
        positional_args+=("$1")
        shift
      done
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      positional_args+=("$1")
      shift
      ;;
  esac
done

if [[ "$print_current_version" -eq 1 ]]; then
  if [[ ${#positional_args[@]} -ne 0 || ${#included_files[@]} -ne 0 || -n "$release_validator" ]]; then
    usage >&2
    exit 1
  fi
else
  if [[ ${#positional_args[@]} -lt 1 || ${#positional_args[@]} -gt 2 ]]; then
    usage >&2
    exit 1
  fi
  version="${positional_args[0]}"
  requested_build="${positional_args[1]:-}"
  if [[ -n "$requested_build" && ! "$requested_build" =~ ^[1-9][0-9]*$ ]]; then
    echo "BUILD must be a positive integer." >&2
    exit 1
  fi
fi

if ! project_root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
  if [[ "$print_current_version" -eq 1 ]]; then
    project_root="$(pwd)"
  else
    echo "Not inside a git repository." >&2
    exit 1
  fi
fi
cd "$project_root"

if [[ -n "${RELEASE_PROJECT:-}" ]]; then
  project_path="$RELEASE_PROJECT"
else
  shopt -s nullglob
  projects=(*.xcodeproj)
  shopt -u nullglob
  if [[ ${#projects[@]} != 1 ]]; then
    echo "Set RELEASE_PROJECT to the .xcodeproj to release." >&2
    exit 1
  fi
  project_path="${projects[0]}"
fi
scheme="${RELEASE_SCHEME:-$(basename "$project_path" .xcodeproj)}"
if [[ -f "$project_path/project.xcproj" ]]; then
  project_file="$project_path/project.xcproj"
elif [[ -f "$project_path/project.pbxproj" ]]; then
  project_file="$project_path/project.pbxproj"
else
  echo "No project.xcproj or project.pbxproj found in $project_path." >&2
  exit 1
fi

# Read and update through the same format-specific patterns, preserving formatting.
version_settings() {
  python3 - "$project_file" "$@" <<'PYTHON'
from pathlib import Path
import re
import sys

project_path = Path(sys.argv[1])
project = project_path.read_text()
if project_path.suffix == ".xcproj":
    patterns = [rf'("{key}"\s*:\s*")([^"\n]+)(")' for key in
                ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION")]
else:
    patterns = [rf'(\b{key}\s*=\s*"?)([^";\s]+)("?\s*;)' for key in
                ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION")]
values = []
for pattern, value_format, key in zip(patterns, (r"\d+\.\d+\.\d+", r"[1-9]\d*"),
                                      ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION")):
    found = [match[1] for match in re.findall(pattern, project)]
    if not found or len(set(found)) != 1 or not re.fullmatch(value_format, found[0]):
        raise SystemExit(f"Expected matching, literal {key} values in {project_path}.")
    values.append(found[0])
if len(sys.argv) == 2:
    print(*values)
else:
    for pattern, value in zip(patterns, sys.argv[2:]):
        project = re.sub(pattern, lambda match: match[1] + value + match[3], project)
    project_path.write_text(project)
PYTHON
}

detect_destination() {
  python3 - "$project_file" <<'PYTHON'
from pathlib import Path
import re
import sys

project_path = Path(sys.argv[1])
text = project_path.read_text()

def extract_tokens(key):
    tokens = set()
    if project_path.suffix == ".xcproj":
        for match in re.finditer(rf'"{key}"\s*:\s*"([^"\n]+)"', text):
            tokens.update(re.findall(r"[A-Za-z0-9_.-]+", match.group(1)))
        for match in re.finditer(rf'"{key}"\s*:\s*\[([^\]]*)\]', text, re.S):
            for item in re.findall(r'"([^"\n]+)"', match.group(1)):
                tokens.update(re.findall(r"[A-Za-z0-9_.-]+", item))
    else:
        for match in re.finditer(rf'\b{key}\s*=\s*"([^"]+)"\s*;', text):
            tokens.update(re.findall(r"[A-Za-z0-9_.-]+", match.group(1)))
        for match in re.finditer(rf'\b{key}\s*=\s*([^";\(\n]+?)\s*;', text):
            tokens.update(re.findall(r"[A-Za-z0-9_.-]+", match.group(1)))
        for match in re.finditer(rf'\b{key}\s*=\s*\(([^\)]*)\)\s*;', text, re.S):
            for item in re.findall(r'"([^"]+)"|([A-Za-z0-9_.-]+)', match.group(1)):
                val = item[0] or item[1]
                tokens.update(re.findall(r"[A-Za-z0-9_.-]+", val))
    return {t.lower() for t in tokens}

sdks = extract_tokens("SDKROOT")
platforms = extract_tokens("SUPPORTED_PLATFORMS")
has_ios = bool({"iphoneos", "iphonesimulator"} & (sdks | platforms))
has_macos = "macosx" in (sdks | platforms)

if has_macos and not has_ios:
    print("generic/platform=macOS")
elif has_ios:
    print("generic/platform=iOS Simulator")
else:
    has_macos_target = bool(extract_tokens("MACOSX_DEPLOYMENT_TARGET"))
    has_ios_target = bool(extract_tokens("IPHONEOS_DEPLOYMENT_TARGET"))
    if has_macos_target and not has_ios_target:
        print("generic/platform=macOS")
    else:
        print("generic/platform=iOS Simulator")
PYTHON
}

current_versions="$(version_settings)"
if [[ "$print_current_version" -eq 1 ]]; then
  echo "$current_versions"
  exit 0
fi

normalized_includes=()
if [[ ${#included_files[@]} -gt 0 ]]; then
  normalized_output="$(python3 - "$project_file" "${included_files[@]}" <<'PYTHON'
import os
import sys

project_file = os.path.normpath(sys.argv[1])
seen = set()
for raw in sys.argv[2:]:
    if not raw or os.path.isabs(raw):
        raise SystemExit(f"--include path must be relative to repository root: {raw}")
    norm = os.path.normpath(raw)
    if norm in (".", "..") or norm.startswith("../"):
        raise SystemExit(f"--include path must stay within repository root: {raw}")
    if norm == project_file:
        raise SystemExit(f"Do not pass {project_file} to --include; it is updated automatically.")
    if not os.path.isfile(norm):
        raise SystemExit(f"--include path must be an existing file: {raw}")
    if norm not in seen:
        seen.add(norm)
        print(norm)
PYTHON
  )"
  while IFS= read -r normalized_path; do
    if [[ -n "$normalized_path" ]]; then
      normalized_includes+=("$normalized_path")
    fi
  done <<< "$normalized_output"
fi

check_working_tree() {
  python3 - "$@" <<'PYTHON'
import subprocess
import sys

allowed = set(sys.argv[1:])
res = subprocess.run(
    ["git", "status", "--porcelain", "-uall", "-z"],
    check=True,
    capture_output=True,
)
entries = res.stdout.decode("utf-8", errors="surrogateescape").split("\0")
dirty = []
i = 0
while i < len(entries):
    entry = entries[i]
    i += 1
    if not entry:
        continue
    status = entry[:2]
    path = entry[3:]
    paths = [path]
    if status[0] in ("R", "C") or status[1] in ("R", "C"):
        if i < len(entries):
            paths.append(entries[i])
            i += 1
    if not all(p in allowed for p in paths):
        display = f"{paths[1]} -> {paths[0]}" if len(paths) > 1 else path
        dirty.append(f"{status} {display}")

if dirty:
    sys.stderr.write("Working tree is not clean. Commit or stash changes before releasing.\n")
    for item in dirty:
        sys.stderr.write(f"  {item}\n")
    raise SystemExit(1)
PYTHON
}

if [[ ${#normalized_includes[@]} -gt 0 ]]; then
  check_working_tree "${normalized_includes[@]}"
else
  check_working_tree
fi

read -r current_marketing_version current_build <<< "$current_versions"

version_is_not_newer() {
  python3 - "$1" "$2" <<'PY'
import sys
entered = tuple(int(part) for part in sys.argv[1].split("."))
current = tuple(int(part) for part in sys.argv[2].split("."))
raise SystemExit(0 if entered <= current else 1)
PY
}

resolve_version() {
  python3 - "$1" "$2" <<'PY'
import re
import sys

entered, current = sys.argv[1:]
if re.fullmatch(r"\d+\.\d+\.\d+", entered):
    print(entered)
    raise SystemExit

current_major, current_minor, current_patch = map(int, current.split("."))
match = re.fullmatch(r"\+([1-9]\d*)", entered)
if match:
    print(f"{current_major + int(match.group(1))}.0.0")
    raise SystemExit

match = re.fullmatch(r"\+0\.([1-9]\d*)", entered)
if match:
    print(f"{current_major}.{current_minor + int(match.group(1))}.0")
    raise SystemExit

match = re.fullmatch(r"\+0\.0\.([1-9]\d*)", entered)
if match:
    print(f"{current_major}.{current_minor}.{current_patch + int(match.group(1))}")
    raise SystemExit

raise SystemExit(1)
PY
}

while true; do
  if ! resolved_version="$(resolve_version "$version" "$current_marketing_version")"; then
    echo "版本号必须是 MAJOR.MINOR.PATCH、+X、+0.Y 或 +0.0.Z；+ 格式中点前的数字必须为 0。" >&2
  elif ! version_is_not_newer "$resolved_version" "$current_marketing_version"; then
    version="$resolved_version"
    break
  else
    echo "版本号 $resolved_version 小于或等于当前版本号 $current_marketing_version，请重新输入。" >&2
  fi
  if [[ ! -t 0 ]]; then
    exit 1
  fi
  read -r -p "版本号: " version
done

repository_validator="scripts/release-apple-validate.sh"
if [[ -f "$repository_validator" ]]; then
  bash "$repository_validator" "$version"
fi

if [[ -n "$release_validator" ]]; then
  bash "$release_validator" "$version"
fi

if git remote get-url origin >/dev/null 2>&1; then
  git fetch --tags origin
fi

tag="release/v$version"
if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
  echo "Tag $tag already exists." >&2
  exit 1
fi

if [[ -n "$requested_build" ]]; then
  build="$requested_build"
else
  build=$((current_build + 1))
fi

destination="${RELEASE_DESTINATION:-$(detect_destination)}"

project_file_modified=0
cleanup_on_exit() {
  local exit_code=$?
  if [[ "$exit_code" -ne 0 && "$project_file_modified" -eq 1 ]]; then
    git reset -q HEAD -- "$project_file" >/dev/null 2>&1 || true
    git checkout -- "$project_file" >/dev/null 2>&1 || true
    if [[ ${#normalized_includes[@]} -gt 0 ]]; then
      git reset -q HEAD -- "${normalized_includes[@]}" >/dev/null 2>&1 || true
    fi
    echo "Release failed; reverted version changes in $project_file." >&2
  fi
}
trap cleanup_on_exit EXIT

project_file_modified=1
version_settings "$version" "$build"

if [[ -f Package.swift ]]; then
  swift test --scratch-path "${TMPDIR:-/tmp}/$scheme-core-tests"
fi
echo "Building $scheme (Release, destination: $destination)..."
xcodebuild -project "$project_path" -scheme "$scheme" \
  -configuration Release -destination "$destination" \
  -derivedDataPath "${TMPDIR:-/tmp}/$scheme-release-build" CODE_SIGNING_ALLOWED=NO build

files_to_commit=("$project_file")
if [[ ${#normalized_includes[@]} -gt 0 ]]; then
  files_to_commit+=("${normalized_includes[@]}")
fi
git add -- "${files_to_commit[@]}"
git commit -m "chore: release v$version ($build)"
project_file_modified=0
git tag -a "$tag" -m "Release v$version ($build)"

echo "Created commit and local tag $tag."
echo "Review them, then publish with:"
echo "  git push origin HEAD"
echo "  git push origin $tag"
