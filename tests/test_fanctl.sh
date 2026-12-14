#!/usr/bin/env bash
# Unit tests for bin/fanctl.sh using a mocked sysfs + /proc/acpi/ibm/fan tree.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FANCTL="$REPO_DIR/bin/fanctl.sh"

TMPDIR="$(mktemp -d)"
trap 'chmod -R u+w "$TMPDIR" 2>/dev/null || true; rm -rf "$TMPDIR"' EXIT

PASS=0
FAIL=0

assert_eq() {
    local name=$1 expected=$2 actual=$3
    if [[ "$expected" == "$actual" ]]; then
        echo "  PASS: $name"
        PASS=$(( PASS + 1 ))
    else
        echo "  FAIL: $name"
        echo "    expected: $expected"
        echo "    actual:   $actual"
        FAIL=$(( FAIL + 1 ))
    fi
}

setup_mock() {
    rm -rf "$TMPDIR/sys" "$TMPDIR/ibm_fan" "$TMPDIR/fanctl.conf"
    mkdir -p \
        "$TMPDIR/sys/class/hwmon/hwmon0" \
        "$TMPDIR/sys/class/hwmon/hwmon1" \
        "$TMPDIR/sys/class/hwmon/hwmon2" \
        "$TMPDIR/sys/class/hwmon/hwmon3" \
        "$TMPDIR/sys/class/hwmon/hwmon4"

    # ThinkPad hwmon
    echo "thinkpad" > "$TMPDIR/sys/class/hwmon/hwmon0/name"
    echo "2"        > "$TMPDIR/sys/class/hwmon/hwmon0/pwm1_enable"
    echo "255"      > "$TMPDIR/sys/class/hwmon/hwmon0/pwm1"
    echo "0"        > "$TMPDIR/sys/class/hwmon/hwmon0/fan1_input"
    echo "0"        > "$TMPDIR/sys/class/hwmon/hwmon0/fan2_input"
    echo "44000"    > "$TMPDIR/sys/class/hwmon/hwmon0/temp1_input"
    echo "CPU"      > "$TMPDIR/sys/class/hwmon/hwmon0/temp1_label"

    # k10temp
    echo "k10temp"  > "$TMPDIR/sys/class/hwmon/hwmon1/name"
    echo "46000"    > "$TMPDIR/sys/class/hwmon/hwmon1/temp1_input"
    echo "Tctl"     > "$TMPDIR/sys/class/hwmon/hwmon1/temp1_label"

    # Duplicate NVMe drives
    echo "nvme"      > "$TMPDIR/sys/class/hwmon/hwmon2/name"
    echo "37000"     > "$TMPDIR/sys/class/hwmon/hwmon2/temp1_input"
    echo "Composite" > "$TMPDIR/sys/class/hwmon/hwmon2/temp1_label"

    echo "nvme"      > "$TMPDIR/sys/class/hwmon/hwmon3/name"
    echo "28000"     > "$TMPDIR/sys/class/hwmon/hwmon3/temp1_input"
    echo "Composite" > "$TMPDIR/sys/class/hwmon/hwmon3/temp1_label"

    # amdgpu
    echo "amdgpu"    > "$TMPDIR/sys/class/hwmon/hwmon4/name"
    echo "41000"     > "$TMPDIR/sys/class/hwmon/hwmon4/temp1_input"
    echo "edge"      > "$TMPDIR/sys/class/hwmon/hwmon4/temp1_label"

    cat > "$TMPDIR/ibm_fan" <<'EOF'
status:		enabled
speed:		0
level:		auto
EOF

    export FANCTL_SYSFS_ROOT="$TMPDIR/sys"
    export FANCTL_IBM_FAN="$TMPDIR/ibm_fan"
    export FANCTL_CONFIG="$TMPDIR/fanctl.conf"
}

echo "Running fanctl unit tests..."

# 1. Auto mode at 0 RPM should report step 0 (not 5!)
setup_mock
assert_eq "status in auto idle" "auto auto 0 0 46" "$("$FANCTL" status)"
assert_eq "step in auto idle is 0" "0" "$("$FANCTL" step)"

# 2. Auto mode spinning (~level 2 duty)
echo "2400" > "$TMPDIR/sys/class/hwmon/hwmon0/fan1_input"
echo "72"   > "$TMPDIR/sys/class/hwmon/hwmon0/pwm1"
assert_eq "step in auto spinning maps to step 2" "2" "$("$FANCTL" step)"

# 3. JSON output with --temps validates cleanly and deduplicates nvme chips
json_out="$("$FANCTL" json --temps)"
python3 - "$json_out" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["mode"] == "auto", d
assert d["step"] == 2, d
assert d["maxStep"] == 5, d
assert d["rpm1"] == 2400, d
assert d["cpuTemp"] == 46, d
assert d["writable"] is True, d
assert len(d["steps"]) == 6, d
chips = [t["chip"] for t in d["temps"]]
assert "nvme1" in chips and "nvme2" in chips, chips
PY
echo "  PASS: json --temps schema and nvme deduplication"
PASS=$(( PASS + 1 ))

# 4. Set step 3 -> pwm1_enable=1, pwm1=109 (3*255/7)
"$FANCTL" set 3
assert_eq "set 3 pwm1_enable" "1" "$(<"$TMPDIR/sys/class/hwmon/hwmon0/pwm1_enable")"
assert_eq "set 3 pwm1" "109" "$(<"$TMPDIR/sys/class/hwmon/hwmon0/pwm1")"

# 5. Set step 4 -> EC level 7 -> pwm1=255
"$FANCTL" set 4
assert_eq "set 4 maps to EC level 7 (pwm 255)" "255" "$(<"$TMPDIR/sys/class/hwmon/hwmon0/pwm1")"

# 6. Set step 5 / full -> pwm1_enable=0
"$FANCTL" set 5
assert_eq "set 5 engages full (pwm1_enable=0)" "0" "$(<"$TMPDIR/sys/class/hwmon/hwmon0/pwm1_enable")"
assert_eq "mode is full" "full" "$("$FANCTL" mode)"

# 7. Auto restores pwm1_enable=2
"$FANCTL" set auto
assert_eq "set auto restores pwm1_enable=2" "2" "$(<"$TMPDIR/sys/class/hwmon/hwmon0/pwm1_enable")"

# 8. Safety guard refuses step 0 above 80C, allows with FANCTL_FORCE=1
echo "85000" > "$TMPDIR/sys/class/hwmon/hwmon1/temp1_input"
if "$FANCTL" set 0 2>/dev/null; then
    echo "  FAIL: expected set 0 to fail at 85C"
    FAIL=$(( FAIL + 1 ))
else
    echo "  PASS: set 0 refused at 85C"
    PASS=$(( PASS + 1 ))
fi
FANCTL_FORCE=1 "$FANCTL" set 0
assert_eq "FANCTL_FORCE=1 overrides 85C guard" "0" "$(<"$TMPDIR/sys/class/hwmon/hwmon0/pwm1")"

# 9. Custom STEPS via config file (9 steps: 0..7 + full)
setup_mock
cat > "$TMPDIR/fanctl.conf" <<'EOF'
STEPS=(0 1 2 3 4 5 6 7 full)
STEP_HINTS=("Off" "L1" "L2" "L3" "L4" "L5" "L6" "L7" "Full")
EOF
"$FANCTL" set 6
assert_eq "custom STEPS allows step 6 (pwm 218)" "218" "$(<"$TMPDIR/sys/class/hwmon/hwmon0/pwm1")"
"$FANCTL" set 8
assert_eq "custom STEPS step 8 is full" "0" "$(<"$TMPDIR/sys/class/hwmon/hwmon0/pwm1_enable")"
custom_json="$("$FANCTL" json)"
python3 - "$custom_json" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["maxStep"] == 8, d
assert len(d["steps"]) == 9, d
assert d["step"] == 8, d
PY
echo "  PASS: custom STEPS reflected dynamically in json"
PASS=$(( PASS + 1 ))

# 10. Intel coretemp fallback when k10temp is absent
setup_mock
echo "coretemp" > "$TMPDIR/sys/class/hwmon/hwmon1/name"
echo "53000"    > "$TMPDIR/sys/class/hwmon/hwmon1/temp1_input"
assert_eq "Intel coretemp detected" "auto auto 0 0 53" "$("$FANCTL" status)"

# 11. Non-writable pwm1 reports writable=false in json and fails on write
setup_mock
chmod 444 "$TMPDIR/sys/class/hwmon/hwmon0/pwm1"
ro_json="$("$FANCTL" json)"
python3 - "$ro_json" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["writable"] is False, d
PY
echo "  PASS: read-only pwm1 reports writable=false"
PASS=$(( PASS + 1 ))
if "$FANCTL" auto 2>/dev/null; then
    echo "  FAIL: expected auto to fail when pwm1 is read-only"
    FAIL=$(( FAIL + 1 ))
else
    echo "  PASS: write rejected cleanly when pwm1 is read-only"
    PASS=$(( PASS + 1 ))
fi

echo
echo "Results: $PASS passed, $FAIL failed"
(( FAIL == 0 ))
