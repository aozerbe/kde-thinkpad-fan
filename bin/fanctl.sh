#!/usr/bin/env bash
# fanctl — ThinkPad fan control over thinkpad_acpi sysfs
# Requires: thinkpad_acpi loaded with fan_control=1 and user-writable pwm1.
#
# This EC (E15 Gen 3 AMD) only has 6 real speeds:
#   step 0 -> level 0          (0 RPM, off)
#   step 1 -> level 1          (~1800)
#   step 2 -> level 2          (~2400)
#   step 3 -> level 3          (~3800)
#   step 4 -> level 7          (~3900; levels 4-6 are aliases)
#   step 5 -> disengaged       (~4800, pwm1_enable=0)
set -euo pipefail

IBM_FAN=/proc/acpi/ibm/fan
STEPS=(0 1 2 3 7 full)          # effective speed table, index = step
LAST_STEP=$(( ${#STEPS[@]} - 1 ))

die() { echo "fanctl: $*" >&2; exit 1; }

hwmon() {
    local h
    for h in /sys/class/hwmon/hwmon*; do
        [[ -f $h/name && $(<"$h/name") == "thinkpad" ]] && { echo "$h"; return; }
    done
    die "thinkpad hwmon device not found"
}

pwm_for_level()  { echo $(( $1 * 255 / 7 )); }
level_for_pwm()  { echo $(( ($1 * 7 + 127) / 255 )); }

# raw EC level: auto | disengaged | 0-7
cur_level() {
    if [[ -r $IBM_FAN ]]; then
        awk '/^level:/ {print $2}' "$IBM_FAN"
    else
        local h; h=$(hwmon)
        [[ $(<"$h/pwm1_enable") == 0 ]] && { echo "disengaged"; return; }
        level_for_pwm "$(<"$h/pwm1")"
    fi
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

# step index 0-5 reflecting the current state (auto -> best guess from duty)
step_index() {
    local m; m=$(mode)
    case "$m" in
        full) echo "$LAST_STEP"; return ;;
        auto)
            local lvl; lvl=$(level_for_pwm "$(<"$(hwmon)/pwm1")")
            (( lvl > 3 )) && lvl=4   # levels 4-7 all live at step 4
            echo "$lvl"; return ;;
    esac
    local lvl; lvl=$(cur_level)
    [[ $lvl == "disengaged" ]] && { echo "$LAST_STEP"; return; }
    (( lvl >= 4 )) && lvl=4          # collapse 4-7 into step 4
    echo "$lvl"
}

cpu_temp() {
    local h t
    for h in /sys/class/hwmon/hwmon*; do
        [[ -f $h/name && $(<"$h/name") == "k10temp" ]] && { echo $(( $(<"$h/temp1_input") / 1000 )); return; }
    done
    h=$(hwmon); echo $(( $(<"$h/temp1_input") / 1000 ))
}

require_write() {
    local h; h=$(hwmon)
    [[ -w $h/pwm1 && -w $h/pwm1_enable ]] || \
        die "pwm1 not writable — enable thinkpad_acpi fan_control=1 and the udev rule (see README)"
}

set_level() {                       # EC level 0-7
    local lvl=$1 h
    h=$(hwmon); require_write
    local t; t=$(cpu_temp)
    if (( lvl == 0 )) && [[ ${FANCTL_FORCE:-0} != 1 ]] && (( t > 80 )); then
        die "refusing level 0 at ${t}°C CPU (FANCTL_FORCE=1 to override)"
    fi
    echo 1 > "$h/pwm1_enable"
    echo "$(pwm_for_level "$lvl")" > "$h/pwm1"
}

set_full() {                        # disengaged / full-speed
    local h; h=$(hwmon); require_write
    echo 0 > "$h/pwm1_enable"
}

set_step() {                        # step index 0-5
    local idx=$1
    (( idx < 0 )) && idx=0
    (( idx > LAST_STEP )) && idx=$LAST_STEP
    local v=${STEPS[$idx]}
    [[ $v == "full" ]] && set_full || set_level "$v"
}

cmd_status() {
    local h; h=$(hwmon)
    local rpm1=0 rpm2=0
    [[ -f $h/fan1_input ]] && rpm1=$(<"$h/fan1_input")
    [[ -f $h/fan2_input ]] && rpm2=$(<"$h/fan2_input")
    # machine-readable: mode level rpm1 rpm2 cpuC
    echo "$(mode) $(cur_level) $rpm1 $rpm2 $(cpu_temp)"
}

cmd_temps() {
    local h n f lbl val
    for h in /sys/class/hwmon/hwmon*; do
        [[ -f $h/name ]] || continue
        n=$(<"$h/name")
        for f in "$h"/temp*_input; do
            [[ -f $f ]] || continue
            val=$(( $(<"$f") / 1000 ))
            (( val <= 0 )) && continue
            lbl=${f%_input}_label
            [[ -f $lbl ]] && lbl=$(<"$lbl") || lbl=$(basename "$f" _input)
            echo "$n: $lbl ${val}°C"
        done
    done
}

cmd_set() {
    local arg=${1:?usage: fanctl set <0-5|full|auto>}
    case "$arg" in
        auto)               echo 2 > "$(hwmon)/pwm1_enable" ;;
        full|max|disengaged) set_full ;;
        [0-5])              set_step "$arg" ;;
        *)                  die "invalid step '$arg' (0-5, full, auto)" ;;
    esac
}

cmd_auto()   { local h; h=$(hwmon); require_write; echo 2 > "$h/pwm1_enable"; }
cmd_inc()    { set_step $(( $(step_index) + 1 )); }
cmd_dec()    { set_step $(( $(step_index) - 1 )); }
cmd_toggle() { [[ $(mode) == auto ]] && set_step "$(step_index)" || cmd_auto; }

case "${1:-status}" in
    status)        cmd_status ;;
    temps)         cmd_temps ;;
    level)         cur_level ;;
    mode)          mode ;;
    step)          step_index ;;
    auto)          cmd_auto ;;
    set)           cmd_set "${2:?usage: fanctl set <0-5|full|auto>}" ;;
    manual)        cmd_set "${2:?usage: fanctl manual <0-5|full>}" ;;
    inc|up)        cmd_inc ;;
    dec|down)      cmd_dec ;;
    toggle)        cmd_toggle ;;
    -h|--help|help)
        cat <<'EOF'
fanctl — ThinkPad fan control

  status                print "mode level rpm1 rpm2 cpuC"
  temps                 list all labeled temperature sensors
  level | mode | step   print current EC level / mode / step index
  auto                  hand control back to the EC
  set <0-5|full|auto>   set speed step (0 = off, 5 = ~3900, full = ~4800)
  inc | dec             move one real speed step up/down
  toggle                auto <-> manual (keeps current speed)

Steps on this machine: 0=off 1=~1800 2=~2400 3=~3800 4(=lvl7)=~3900 5=full=~4800
EOF
        ;;
    *) die "unknown command '$1' (try: fanctl help)" ;;
esac
