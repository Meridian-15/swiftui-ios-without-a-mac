#!/bin/bash
# Runs unit and UI tests on an iPhone simulator, relaunches the fresh app, waits for
# rendered SwiftUI pixels past the launch screen, and saves ci-out/simulator.png.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(dirname "$0")/common.sh"

xcodeproj="$(project_meta xcodeproj || true)"
app_target="$(project_meta app_target || true)"
scheme="$(project_meta scheme || true)"

if [ -z "$xcodeproj" ] || [ ! -d "$xcodeproj" ]; then
  stop "Missing Xcode project" "Run ci/prepare.sh before ci/simulator.sh."
fi

picked="$(xcrun simctl list -j | pick_iphone_simulator || true)"
runtime="${picked%%|*}"
rest="${picked#*|}"
device_name="${rest%%|*}"
phone="${rest#*|}"

if [ -z "$picked" ] || [ -z "$phone" ] || [ "$phone" = "$picked" ]; then
  echo "Available simulators on this Mac:" >&2
  xcrun simctl list devices available >&2 || true
  stop "No iPhone simulator is installed on this Mac" "Install an iOS simulator runtime with \`xcodebuild -downloadPlatform iOS\`."
fi

echo "Using simulator: $device_name ($runtime, $phone)"

work="$(mktemp -d "$TEMP/ios-sim-$RUN.XXXXXX")"
probe="$TEMP/simulator-probe-$RUN.png"
cleanup() {
  rm -rf "${work:?}" "$probe"
  xcrun simctl shutdown "$phone" 2>/dev/null || true
}
trap cleanup EXIT

echo "=== Building app and tests before booting simulator ==="
# Compile before booting the simulator so swiftc does not compete with simulator boot load on 3-core CI runners.
# Ad-hoc signing ("-") needs no Apple account and keeps Apple silicon simulator UI test runners valid.
xcodebuild build-for-testing \
  -project "$xcodeproj" \
  -scheme "$scheme" \
  -configuration Debug \
  -destination "id=$phone" \
  -derivedDataPath "$work/derived-data" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  DEVELOPMENT_TEAM=""

echo "=== Running unit and UI tests on $device_name ($runtime) ==="
xcodebuild test-without-building \
  -project "$xcodeproj" \
  -scheme "$scheme" \
  -configuration Debug \
  -destination "id=$phone" \
  -derivedDataPath "$work/derived-data" \
  -collect-test-diagnostics never

sim_dir="$work/derived-data/Build/Products/Debug-iphonesimulator"
app="$(find_app_bundle "$sim_dir" "$app_target" || true)"
if [ -z "$app" ] || [ ! -d "$app" ]; then
  stop "Simulator .app bundle was not created" "Expected a .app bundle under $sim_dir after \`xcodebuild build-for-testing\`."
fi

bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist" 2>/dev/null || project_meta bundle_id || true)"
if [ -z "$bundle_id" ]; then
  stop "Could not read CFBundleIdentifier" "Checked $app/Info.plist and project.yml."
fi
exec_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Info.plist" 2>/dev/null || printf '%s' "$app_target")"

echo "=== Relaunching $bundle_id cleanly for screenshot ==="
xcrun simctl boot "$phone" 2>/dev/null || true
xcrun simctl bootstatus "$phone" -b
xcrun simctl status_bar "$phone" override \
  --time "9:41" \
  --batteryState charged \
  --batteryLevel 100 \
  --wifiBars 3 \
  --cellularBars 4 2>/dev/null || true
xcrun simctl terminate "$phone" "$bundle_id" 2>/dev/null || true
xcrun simctl install "$phone" "$app"
launch_out="$(xcrun simctl launch "$phone" "$bundle_id")"
echo "$launch_out"
app_pid="$(printf '%s\n' "$launch_out" | sed -n 's/.*: \([0-9][0-9]*\)$/\1/p' | tail -1)"

mkdir -p ci-out
rendered=0
sleep 3
for attempt in 1 2 3 4 5 6 7 8 9 10; do
  if [ -n "$app_pid" ] && ! kill -0 "$app_pid" 2>/dev/null; then
    echo "App process $app_pid exited before screenshot; dumping recent app logs." >&2
    xcrun simctl spawn "$phone" log show --last 2m --predicate "process == \"$exec_name\"" --style compact 2>/dev/null | tail -n 40 >&2 || true
    stop "App crashed after launch" "$bundle_id (PID $app_pid) exited on $device_name ($runtime) before a screenshot could be taken."
  fi
  xcrun simctl io "$phone" screenshot --type=png "$probe" >/dev/null 2>&1 || true
  if [ -s "$probe" ] && python3 - "$probe" <<'PY'
import struct, sys, zlib

with open(sys.argv[1], "rb") as f:
    data = f.read()
if data[:8] != b"\x89PNG\r\n\x1a\n":
    sys.exit(1)

pos = 8
w = h = bit_depth = color_type = 0
idat = bytearray()
while pos + 8 <= len(data):
    length, ctype = struct.unpack(">I4s", data[pos:pos+8])
    chunk = data[pos+8:pos+8+length]
    pos += 12 + length
    if ctype == b"IHDR":
        w, h, bit_depth, color_type = struct.unpack(">IIBB", chunk[:10])
    elif ctype == b"IDAT":
        idat.extend(chunk)
    elif ctype == b"IEND":
        break

if bit_depth != 8 or color_type not in (2, 6) or w < 10 or h < 10:
    sys.exit(0)

bpp = 3 if color_type == 2 else 4
stride = w * bpp
raw = zlib.decompress(bytes(idat))

prev = bytearray(stride)
colors = set()
y_start, y_end = int(h * 0.20), int(h * 0.80)
x_step = max(1, w // 40)
y_step = max(1, (y_end - y_start) // 40)

def paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c

offset = 0
for y in range(h):
    ftype = raw[offset]
    offset += 1
    row = bytearray(raw[offset:offset+stride])
    offset += stride
    if ftype == 1:
        for i in range(bpp, stride):
            row[i] = (row[i] + row[i - bpp]) & 0xFF
    elif ftype == 2:
        for i in range(stride):
            row[i] = (row[i] + prev[i]) & 0xFF
    elif ftype == 3:
        for i in range(stride):
            left = row[i - bpp] if i >= bpp else 0
            row[i] = (row[i] + ((left + prev[i]) >> 1)) & 0xFF
    elif ftype == 4:
        for i in range(stride):
            left = row[i - bpp] if i >= bpp else 0
            up = prev[i]
            up_left = prev[i - bpp] if i >= bpp else 0
            row[i] = (row[i] + paeth(left, up, up_left)) & 0xFF
    if y_start <= y < y_end and (y - y_start) % y_step == 0:
        for x in range(int(w * 0.1), int(w * 0.9), x_step):
            idx = x * bpp
            colors.add((row[idx], row[idx + 1], row[idx + 2]))
            if len(colors) >= 5:
                sys.exit(0)
    prev = row

sys.exit(1)
PY
  then
    echo "Rendered UI detected on check $attempt."
    rendered=1
    break
  fi
  echo "Waiting for SwiftUI view to finish rendering (check $attempt/10)..."
  sleep 2
done

if [ "$rendered" = 1 ]; then
  sleep 1
else
  echo "Warning: screenshot still looked uniform after waiting; dumping recent app logs."
  xcrun simctl spawn "$phone" log show --last 2m --predicate "process == \"$exec_name\"" --style compact 2>/dev/null | tail -n 30 || true
fi

xcrun simctl io "$phone" screenshot --type=png ci-out/simulator.png

if [ ! -s ci-out/simulator.png ]; then
  stop "Screenshot file is empty" "xcrun simctl io screenshot did not write ci-out/simulator.png."
fi

ls -lh ci-out/simulator.png
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '### Simulator tests and screenshot\n\n- Device: %s (%s)\n- Scheme: `%s`\n- Bundle ID: `%s`\n- Artifact: `ios-simulator-screenshot` (`simulator.png`)\n' \
    "$device_name" "$runtime" "$scheme" "$bundle_id" >> "$GITHUB_STEP_SUMMARY"
fi
