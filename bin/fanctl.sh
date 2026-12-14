#!/usr/bin/env bash
# fanctl — ThinkPad fan control over thinkpad_acpi sysfs
# Requires: thinkpad_acpi loaded with fan_control=1 and user-writable pwm1.
#
# Default speed table (ThinkPad E15 Gen 3 AMD — 6 real speeds):
#   step 0 -> level 0          (0 RPM, off)
#   step 1 -> level 1          (~1800)
#   step 2 -> level 2          (~2400)
#   step 3 -> level 3          (~3800)
#   step 4 -> level 7          (~3900; levels 4-6 are aliases)
#   step 5 -> disengaged       (~4800, pwm1_enable=0)
#
# Override STEPS / STEP_HINTS / SAFE_OFF_TEMP / MAX_RPM in ~/.config/fanctl.conf
set -euo pipefail

SYSFS_ROOT="${FANCTL_SYSFS_ROOT:-/sys}"
IBM_FAN="${FANCTL_IBM_FAN:-/proc/acpi/ibm/fan}"
CONFIG_FILE="${FANCTL_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/fanctl.conf}"

STEPS=(0 1 2 3 7 full)          # effective speed table, index = step
STEP_HINTS=("Off" "~1800 RPM" "~2400 RPM" "~3800 RPM" "~3900 RPM" "Full (~4800)")
SAFE_OFF_TEMP=80                # refuse step 0 above this CPU temp (°C)
MAX_RPM=4800                    # reference max RPM for gauge scaling

if [[ -r "$CONFIG_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$CONFIG_FILE"
fi

LAST_STEP=$(( ${#STEPS[@]} - 1 ))
_HWMON=""

die() { echo "fanctl: $*" >&2; exit 1; }

resolve_hwmon() {
    [[ -n "$_HWMON" ]] && return
    local h
    for h in "$SYSFS_ROOT"/class/hwmon/hwmon*; do
        if [[ -f "$h/name" && $(<"$h/name") == "thinkpad" ]]; then
            _HWMON="$h"
            return
        fi
    done
    die "thinkpad hwmon device not found"
}

hwmon() {
    resolve_hwmon
    echo "$_HWMON"
}

pwm_for_level()  { echo $(( $1 * 255 / 7 )); }
level_for_pwm()  { echo $(( ($1 * 7 + 127) / 255 )); }

# Map a raw EC level (0-7 or disengaged) to the closest configured step index in STEPS
step_for_level() {
    local target=$1 i v best=0 best_diff=999
    if [[ "$target" == "disengaged" || "$target" == "full" ]]; then
        for (( i = 0; i <= LAST_STEP; i++ )); do
            if [[ "${STEPS[$i]}" == "full" ]]; then
                echo "$i"
                return
            fi
        done
        echo "$LAST_STEP"
        return
    fi
    if ! [[ "$target" =~ ^[0-9]+$ ]]; then
        echo 0
        return
    fi
    for (( i = 0; i <= LAST_STEP; i++ )); do
        v="${STEPS[$i]}"
        [[ "$v" == "full" ]] && continue
        if (( v == target )); then
            echo "$i"
            return
        fi
        local diff=$(( target > v ? target - v : v - target ))
        if (( diff < best_diff )); then
            best_diff=$diff
            best=$i
        fi
    done
    echo "$best"
}

# raw EC level: auto | disengaged | 0-7
cur_level() {
    if [[ -r "$IBM_FAN" ]]; then
        local line
        while IFS= read -r line; do
            if [[ "$line" == level:* ]]; then
                line="${line#level:}"
                # trim leading/trailing whitespace
                line="${line#"${line%%[![:space:]]*}"}"
                line="${line%"${line##*[![:space:]]}"}"
                echo "$line"
                return
            fi
        done < "$IBM_FAN"
    fi
    local h; h=$(hwmon)
    case $(<"$h/pwm1_enable") in
        0) echo "disengaged" ;;
        2) echo "auto" ;;
        *) level_for_pwm "$(<"$h/pwm1")" ;;
    esac
}

# auto | manual | full
mode() {
    local h; h=$(hwmon)
    case $(<"$h/pwm1_enable") in
        0) echo "full" ;;
        2) echo "auto" ;;
        *) echo "manual" ;;
    esac
}

# step index 0..LAST_STEP reflecting the current state
step_index() {
    local h m rpm1=0
    h=$(hwmon)
    m=$(mode)
    case "$m" in
        full)
            step_for_level "full"
            return ;;
        auto)
            [[ -f "$h/fan1_input" ]] && rpm1=$(<"$h/fan1_input")
            if (( rpm1 == 0 )); then
                echo 0
                return
            fi
            local lvl
            lvl=$(level_for_pwm "$(<"$h/pwm1")")
            step_for_level "$lvl"
            return ;;
    esac
    step_for_level "$(cur_level)"
}

cpu_temp() {
    local h name f
    # Prefer k10temp (AMD) or coretemp (Intel), fall back to thinkpad CPU sensor
    for name in k10temp coretemp; do
        for h in "$SYSFS_ROOT"/class/hwmon/hwmon*; do
            if [[ -f "$h/name" && $(<"$h/name") == "$name" && -r "$h/temp1_input" ]]; then
                echo $(( $(<"$h/temp1_input") / 1000 ))
                return
            fi
        done
    done
    h=$(hwmon)
    if [[ -r "$h/temp1_input" ]]; then
        echo $(( $(<"$h/temp1_input") / 1000 ))
        return
    fi
    echo 0
}

is_writable() {
    local h; h=$(hwmon)
    [[ -w "$h/pwm1" && -w "$h/pwm1_enable" ]]
}

require_write() {
    is_writable || \
        die "pwm1 not writable — enable thinkpad_acpi fan_control=1 and the udev rule (see README)"
}

set_level() {                       # EC level 0-7
    local lvl=$1 h t
    h=$(hwmon); require_write
    if (( lvl == 0 )) && [[ ${FANCTL_FORCE:-0} != 1 ]]; then
        t=$(cpu_temp)
        if (( t > SAFE_OFF_TEMP )); then
            die "refusing fan off at ${t}°C CPU (limit ${SAFE_OFF_TEMP}°C; FANCTL_FORCE=1 to override)"
        fi
    fi
    echo 1 > "$h/pwm1_enable"
    echo "$(pwm_for_level "$lvl")" > "$h/pwm1"
}

set_full() {                        # disengaged / full-speed
    local h; h=$(hwmon); require_write
    echo 0 > "$h/pwm1_enable"
}

set_step() {                        # step index 0..LAST_STEP
    local idx=$1
    [[ "$idx" =~ ^-?[0-9]+$ ]] || die "invalid step '$idx'"
    (( idx < 0 )) && idx=0
    (( idx > LAST_STEP )) && idx=$LAST_STEP
    local v=${STEPS[$idx]}
    [[ $v == "full" ]] && set_full || set_level "$v"
}

json_escape() {
    local s=$1
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    s=${s//$'\n'/\\n}
    s=${s//$'\r'/}
    s=${s//$'\t'/\\t}
    printf '%s' "$s"
}

# Collect all positive temperature sensors as tab-separated: chip\tlabel\tval
collect_temps() {
    local h n f lbl val raw
    declare -A chip_counts=()
    declare -A chip_seen=()

    # First pass: count hwmon entries per chip name so duplicate chips (e.g. 2x nvme) get numbered
    for h in "$SYSFS_ROOT"/class/hwmon/hwmon*; do
        [[ -f "$h/name" ]] || continue
        local has_temp=0
        for f in "$h"/temp*_input; do
            [[ -r "$f" ]] || continue
            raw=$(<"$f")
            if [[ "$raw" =~ ^-?[0-9]+$ ]] && (( raw / 1000 > 0 )); then
                has_temp=1
                break
            fi
        done
        (( has_temp )) || continue
        n=$(<"$h/name")
        chip_counts["$n"]=$(( ${chip_counts["$n"]:-0} + 1 ))
    done

    for h in "$SYSFS_ROOT"/class/hwmon/hwmon*; do
        [[ -f "$h/name" ]] || continue
        n=$(<"$h/name")
        local display_chip="$n"
        local emitted=0
        for f in "$h"/temp*_input; do
            [[ -r "$f" ]] || continue
            raw=$(<"$f")
            [[ "$raw" =~ ^-?[0-9]+$ ]] || continue
            val=$(( raw / 1000 ))
            (( val <= 0 )) && continue
            if (( emitted == 0 )); then
                emitted=1
                if (( ${chip_counts["$n"]:-0} > 1 )); then
                    chip_seen["$n"]=$(( ${chip_seen["$n"]:-0} + 1 ))
                    display_chip="${n}${chip_seen["$n"]}"
                fi
            fi
            lbl="${f%_input}_label"
            if [[ -r "$lbl" ]]; then
                lbl=$(<"$lbl")
            else
                lbl=$(basename "$f" _input)
            fi
            printf '%s\t%s\t%d\n' "$display_chip" "$lbl" "$val"
        done
    done
}

cmd_status() {
    resolve_hwmon
    local h="$_HWMON"
    local rpm1=0 rpm2=0
    [[ -r "$h/fan1_input" ]] && rpm1=$(<"$h/fan1_input")
    [[ -r "$h/fan2_input" ]] && rpm2=$(<"$h/fan2_input")
    # machine-readable: mode level rpm1 rpm2 cpuC
    echo "$(mode) $(cur_level) $rpm1 $rpm2 $(cpu_temp)"
}

cmd_json() {
    local include_temps=0
    [[ "${1:-}" == "--temps" ]] && include_temps=1

    resolve_hwmon
    local h="$_HWMON"
    local m lvl step rpm1=0 rpm2=0 has_fan2=false cpu writable=false
    m=$(mode)
    lvl=$(cur_level)
    step=$(step_index)
    [[ -r "$h/fan1_input" ]] && rpm1=$(<"$h/fan1_input")
    if [[ -r "$h/fan2_input" ]]; then
        rpm2=$(<"$h/fan2_input")
        has_fan2=true
    fi
    cpu=$(cpu_temp)
    is_writable && writable=true

    local steps_json="" i hint
    for (( i = 0; i <= LAST_STEP; i++ )); do
        (( i > 0 )) && steps_json+=","
        hint="${STEP_HINTS[$i]:-level ${STEPS[$i]}}"
        steps_json+="{\"index\":$i,\"level\":\"$(json_escape "${STEPS[$i]}")\",\"hint\":\"$(json_escape "$hint")\"}"
    done

    local temps_json="[]"
    if (( include_temps )); then
        temps_json="["
        local first=1 chip lbl val
        while IFS=$'\t' read -r chip lbl val; do
            [[ -n "$chip" ]] || continue
            (( first )) && first=0 || temps_json+=","
            temps_json+="{\"chip\":\"$(json_escape "$chip")\",\"label\":\"$(json_escape "$lbl")\",\"temp\":$val}"
        done < <(collect_temps)
        temps_json+="]"
    fi

    printf '{"mode":"%s","level":"%s","step":%d,"maxStep":%d,"rpm1":%d,"rpm2":%d,"hasFan2":%s,"maxRpm":%d,"cpuTemp":%d,"safeOffTemp":%d,"writable":%s,"steps":[%s],"temps":%s}\n' \
        "$(json_escape "$m")" \
        "$(json_escape "$lvl")" \
        "$step" \
        "$LAST_STEP" \
        "$rpm1" \
        "$rpm2" \
        "$has_fan2" \
        "$MAX_RPM" \
        "$cpu" \
        "$SAFE_OFF_TEMP" \
        "$writable" \
        "$steps_json" \
        "$temps_json"
}

cmd_temps() {
    local chip lbl val
    while IFS=$'\t' read -r chip lbl val; do
        [[ -n "$chip" ]] || continue
        echo "$chip: $lbl ${val}°C"
    done < <(collect_temps)
}

cmd_steps() {
    local i cur_s m
    m=$(mode)
    cur_s=$(step_index)
    for (( i = 0; i <= LAST_STEP; i++ )); do
        local marker=" "
        if [[ "$m" != "auto" ]] && (( i == cur_s )); then
            marker="*"
        fi
        printf '%s step %d  %-10s  %s\n' "$marker" "$i" "(${STEPS[$i]})" "${STEP_HINTS[$i]:-}"
    done
}

cmd_probe() {
    local h; h=$(hwmon)
    require_write
    echo "Probing EC fan levels on $h (will restore auto mode afterwards)..."
    trap 'echo 2 > "$h/pwm1_enable" 2>/dev/null || true' EXIT INT TERM

    local lvl rpm
    for lvl in 0 1 2 3 4 5 6 7; do
        echo 1 > "$h/pwm1_enable"
        echo "$(pwm_for_level "$lvl")" > "$h/pwm1"
        sleep 4
        rpm=$(<"$h/fan1_input")
        printf '  level %-10s -> %4d RPM\n' "$lvl" "$rpm"
    done
    echo 0 > "$h/pwm1_enable"
    sleep 4
    rpm=$(<"$h/fan1_input")
    printf '  level %-10s -> %4d RPM\n' "disengaged" "$rpm"
    echo 2 > "$h/pwm1_enable"
    trap - EXIT INT TERM
    echo "Restored EC auto mode."
}

cmd_auto() {
    local h; h=$(hwmon)
    require_write
    echo 2 > "$h/pwm1_enable"
}

cmd_set() {
    local arg=${1:?usage: fanctl set <0-${LAST_STEP}|full|auto>}
    case "$arg" in
        auto)                cmd_auto ;;
        full|max|disengaged) set_full ;;
        *)
            if [[ "$arg" =~ ^[0-9]+$ ]] && (( arg <= LAST_STEP )); then
                set_step "$arg"
            else
                die "invalid step '$arg' (0-${LAST_STEP}, full, auto)"
            fi
            ;;
    esac
}

cmd_inc()    { set_step $(( $(step_index) + 1 )); }
cmd_dec()    { set_step $(( $(step_index) - 1 )); }
cmd_toggle() { [[ $(mode) == auto ]] && set_step "$(step_index)" || cmd_auto; }

case "${1:-status}" in
    status)        cmd_status ;;
    json)          cmd_json "${2:-}" ;;
    temps)         cmd_temps ;;
    steps)         cmd_steps ;;
    probe)         cmd_probe ;;
    level)         cur_level ;;
    mode)          mode ;;
    step)          step_index ;;
    auto)          cmd_auto ;;
    set)           cmd_set "${2:?usage: fanctl set <0-${LAST_STEP}|full|auto>}" ;;
    manual)        cmd_set "${2:?usage: fanctl manual <0-${LAST_STEP}|full>}" ;;
    inc|up)        cmd_inc ;;
    dec|down)      cmd_dec ;;
    toggle)        cmd_toggle ;;
    -h|--help|help)
        cat <<EOF
fanctl — ThinkPad fan control

  status                  print "mode level rpm1 rpm2 cpuC"
  json [--temps]          print machine-readable JSON status (+ sensors)
  temps                   list all labeled temperature sensors
  steps                   show configured speed steps
  probe                   measure real RPMs for EC levels 0-7 + disengaged
  level | mode | step     print current EC level / mode / step index
  auto                    hand control back to the EC
  set <0-${LAST_STEP}|full|auto>   set speed step (0 = off, ${LAST_STEP} = ${STEPS[$LAST_STEP]})
  inc | dec               move one real speed step up/down
  toggle                  auto <-> manual (keeps current speed)

Config override: ${CONFIG_FILE}
EOF
        ;;
    *) die "unknown command '$1' (try: fanctl help)" ;;
esac
