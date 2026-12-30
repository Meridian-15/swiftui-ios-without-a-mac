# shellcheck shell=bash disable=SC2034
# Shared helpers for the SwiftUI iOS CI scripts. Works with macOS bash 3.2 and Linux bash.

KEEP="${CI_KEEP:-${RUNNER_WORKSPACE:-$PWD/ci-out}/swiftui-ios}"
TEMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
TEMP="${TEMP%/}"
RUN="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_JOB:-job}"
KEYCHAIN="$TEMP/ios-build-$RUN.keychain-db"
PROFILES="${CI_PROFILES:-$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles}"

stop() {
  local title="$1" text="$2"
  echo "::error title=$title::${text%%$'\n'*}"
  printf '\n%s\n\n%s\n' "$title" "$text" >&2
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '### %s\n\n%s\n' "$title" "$text" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 1
}

tell() {
  if [ -n "${GITHUB_ENV:-}" ]; then
    echo "$1=$2" >> "$GITHUB_ENV"
  else
    echo "$1=$2"
  fi
}

# Reads XcodeGen project.yml metadata using Python stdlib only (no PyYAML required).
# Prints one requested field: project_name | app_target | scheme | bundle_id | xcodeproj | pbxproj
project_meta() {
  local field="$1"
  local spec="${CI_PROJECT_YML:-project.yml}"
  if [ ! -f "$spec" ]; then
    return 1
  fi
  python3 - "$spec" "$field" "${CI_APP_TARGET:-}" "${CI_SCHEME:-}" "${CI_BUNDLE_ID:-}" <<'PY'
import re, sys

spec_path, field, override_target, override_scheme, override_bundle_id = sys.argv[1:6]

def clean_val(raw):
    val = raw.strip()
    if not val:
        return ""
    if val[0] in ("'", '"') and len(val) >= 2:
        q = val[0]
        end = val.find(q, 1)
        if end != -1:
            return val[1:end]
    val = re.sub(r"\s+#.*$", "", val).strip()
    return val

project_name = ""
bundle_prefix = ""
targets = {}
target_order = []

section = None
targets_indent = None
current_target = None
target_indent = None
in_settings = False
settings_indent = None

with open(spec_path, "r", encoding="utf-8") as f:
    for raw_line in f:
        line = raw_line.rstrip("\r\n")
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        indent = len(line) - len(line.lstrip(" "))

        if indent == 0:
            current_target = None
            target_indent = None
            in_settings = False
            settings_indent = None
            m = re.match(r"^([A-Za-z0-9_.-]+)\s*:(.*)$", stripped)
            if not m:
                section = None
                continue
            key, rest = m.group(1), clean_val(m.group(2))
            if key == "name" and rest:
                project_name = rest
                section = None
            elif key in ("targets", "options"):
                section = key
            else:
                section = None
            continue

        if section == "options":
            m = re.match(r"^bundleIdPrefix\s*:(.*)$", stripped)
            if m:
                bundle_prefix = clean_val(m.group(1))
            continue

        if section != "targets":
            continue

        if targets_indent is None:
            targets_indent = indent

        if indent == targets_indent:
            in_settings = False
            settings_indent = None
            m = re.match(r'^["\']?([^:"\']+)["\']?\s*:', stripped)
            if m:
                current_target = m.group(1).strip()
                target_indent = indent
                if current_target not in targets:
                    targets[current_target] = {"type": "", "platform": "", "bundle_id": ""}
                    target_order.append(current_target)
            continue

        if current_target is None or indent <= target_indent:
            continue

        if in_settings and indent <= settings_indent:
            in_settings = False
            settings_indent = None

        m = re.match(r'^["\']?([A-Za-z0-9_.-]+)["\']?\s*:(.*)$', stripped)
        if not m:
            continue
        key, val = m.group(1), clean_val(m.group(2))
        if not in_settings:
            if key == "type":
                targets[current_target]["type"] = val
            elif key == "platform":
                targets[current_target]["platform"] = val
            elif key == "settings":
                in_settings = True
                settings_indent = indent
        else:
            if key == "PRODUCT_BUNDLE_IDENTIFIER" and val and not targets[current_target]["bundle_id"]:
                targets[current_target]["bundle_id"] = val

if not project_name:
    sys.exit(1)

app_target = override_target
if not app_target:
    for name in target_order:
        if targets[name]["type"] == "application" and "ios" in targets[name]["platform"].lower():
            app_target = name
            break
if not app_target:
    for name in target_order:
        if targets[name]["type"] == "application":
            app_target = name
            break
if not app_target:
    app_target = target_order[0] if target_order else project_name

scheme = override_scheme or app_target
bundle_id = override_bundle_id or targets.get(app_target, {}).get("bundle_id", "")
if not bundle_id and bundle_prefix:
    bundle_id = f"{bundle_prefix}.{app_target}"

xcodeproj = f"{project_name}.xcodeproj"
pbxproj = f"{xcodeproj}/project.pbxproj"

values = {
    "project_name": project_name,
    "app_target": app_target,
    "scheme": scheme,
    "bundle_id": bundle_id,
    "xcodeproj": xcodeproj,
    "pbxproj": pbxproj,
}
val = values.get(field, "")
if not val:
    sys.exit(1)
sys.stdout.write(val)
PY
}

# Reads `xcrun simctl list -j` JSON from stdin and prints `runtime|device_name|udid`
# for a single-screen iPhone under the newest available iOS simulator runtime.
pick_iphone_simulator() {
  python3 -c '
import json, re, sys

data = json.load(sys.stdin)
runtimes = data.get("runtimes", [])
devices_by_key = data.get("devices", {})

by_version = {}
for rt in runtimes:
    name = rt.get("name", "")
    if not rt.get("isAvailable") or not name.startswith("iOS "):
        continue
    ver_str = name.split(" ", 1)[1].strip()
    try:
        ver_tuple = tuple(int(part) for part in ver_str.split("."))
    except ValueError:
        continue
    ident = rt.get("identifier", "")
    raw_devices = devices_by_key.get(ident)
    if raw_devices is None:
        raw_devices = devices_by_key.get(name, [])
    for dev in raw_devices:
        if dev.get("isAvailable") and dev.get("name", "").startswith("iPhone"):
            by_version.setdefault((ver_tuple, name), []).append(
                (dev["name"], dev["udid"])
            )

if not by_version:
    sys.exit(1)

best_key = max(by_version, key=lambda item: item[0])
runtime_name = best_key[1]
candidates = sorted(by_version[best_key])

def rank(item):
    dev_name = item[0]
    is_duo = "duo" in dev_name.lower()
    is_numbered = bool(re.match(r"^iPhone [0-9]", dev_name))
    # Prefer standard single-screen numbered iPhones (for example iPhone 17, iPhone 18 Pro)
    # over foldable iPhone Duo or unnumbered models, while still falling back if needed.
    return (1 if is_duo else 0, 0 if is_numbered else 1, dev_name)

best_name, best_udid = min(candidates, key=rank)
sys.stdout.write(f"{runtime_name}|{best_name}|{best_udid}")
'
}

# Finds a single .app bundle inside a directory (handles spaces in app names).
find_app_bundle() {
  local dir="$1" preferred="${2:-}" found='' count=0 candidate=''
  if [ -n "$preferred" ] && [ -d "$dir/$preferred.app" ]; then
    printf '%s' "$dir/$preferred.app"
    return 0
  fi
  if [ ! -d "$dir" ]; then
    return 1
  fi
  while IFS= read -r candidate; do
    [ -n "$candidate" ] || continue
    case "${candidate##*/}" in
      *-Runner.app) continue ;;
    esac
    found="$candidate"
    count=$((count + 1))
  done < <(find "$dir" -maxdepth 1 -mindepth 1 -type d -name '*.app' | sort)
  if [ "$count" -eq 1 ]; then
    printf '%s' "$found"
    return 0
  fi
  return 1
}

listed_keychains() {
  security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//'
}

LIST_LOCK="${TMPDIR:-/tmp}/ios-build-list.lock"
LIST_LOCKED=0
lock_list() {
  local tries=0
  until mkdir "$LIST_LOCK" 2>/dev/null || [ "$tries" -ge 100 ]; do
    tries=$((tries + 1))
    sleep 0.1
  done
  if [ "$tries" -lt 100 ]; then
    LIST_LOCKED=1
  fi
}
unlock_list() {
  if [ "${LIST_LOCKED:-0}" = 1 ]; then
    rmdir "$LIST_LOCK" 2>/dev/null || true
    LIST_LOCKED=0
  fi
}
