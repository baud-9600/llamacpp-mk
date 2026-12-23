#!/bin/sh
# Temperature- and time-aware iDRAC fan control for an R730 with a Tesla P100.
#
# Reads the GPU temperature from VictoriaMetrics (nvidia_gpu_exporter series)
# or from a local nvidia-smi, then drives the chassis fans over IPMI.
#
# Day: linear duty curve over the GPU temperature.
# Night: idle duty stays at the night cap (default 10 %); a busy GPU (>= 10 %
#        load) raises the night cap to 25 %, a warm GPU (>= 80 C) raises it to
#        50 %, and the night cap never exceeds 50 %. Daytime keeps the full
#        curve and the panic temperature.
#
# Dell R730 raw IPMI commands (manual mode):
#   0x30 0x30 0x01 0x00            manual fan control
#   0x30 0x30 0x01 0x01            back to automatic
#   0x30 0x30 0x02 0xff <duty>     set duty in percent (0x00-0x64)
#
# usage: fanctl.sh [options]
#   --gpu-source metrics|local    temperature source (default metrics)
#   --metrics-url URL             VictoriaMetrics base (default https://metrics.asdfghasdfgh.de)
#   --metrics-query NAME          PromQL (default nvidia_smi_temperature_gpu)
#   --gpu-cmd CMD                 local command (default: nvidia-smi --query-gpu=...)
#   --ipmi open|lanplus           default open (local /dev/ipmi0)
#   --idrac-host HOST             also via IDRAC_HOST
#   --idrac-user USER             also via IDRAC_USER (default root)
#   --idrac-pass-file FILE        also via IDRAC_PASS_FILE
#   --max-duty N                  day cap in percent (default 100)
#   --night-max N                 night cap in percent (default 10)
#   --night-high-duty N           night cap when warm (default 50)
#   --night-load-duty N           night cap when busy (default 25)
#   --night-high-temp N           warm threshold in C (default 80)
#   --night-high-load N           load threshold in percent (default 10)
#   --night-start H               default 22
#   --night-end H                 default 7
#   --min-duty N                  default 8
#   --panic-temp N                default 82
#   --safe-night-temp N           default 70
#   --interval S                  default 20
#   --hysteresis N                default 3
#   --push-url URL                optional VictoriaMetrics import endpoint
#   --no-cpu-sensors              ignore the CPU temperatures from the BMC
#   --dry-run                     log IPMI calls instead of running them
#   --once                        sample once and exit
set -u
PATH=/usr/local/bin:/usr/local/sbin:/usr/bin:/bin:/usr/sbin:/sbin
export PATH

GPU_SOURCE=metrics
METRICS_URL=https://metrics.asdfghasdfgh.de
METRICS_QUERY=nvidia_smi_temperature_gpu
GPU_CMD="nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits"
IPMI_IF=open
IDRAC_HOST=${IDRAC_HOST:-}
IDRAC_USER=${IDRAC_USER:-root}
PASS_FILE=${IDRAC_PASS_FILE:-}
MAX_DUTY=100
NIGHT_MAX=10
NIGHT_HIGH_DUTY=50
NIGHT_LOAD_DUTY=25
NIGHT_HIGH_TEMP=80
NIGHT_HIGH_LOAD=10
NIGHT_START=22
NIGHT_END=7
MIN_DUTY=8
PANIC_TEMP=82
SAFE_NIGHT_TEMP=70
INTERVAL=20
HYSTERESIS=3
PUSH_URL=
CPU_SENSOR=1
DRY_RUN=0
ONCE=0

log() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >&2
}

die() {
    log "error: $*"
    exit 2
}

need_value() {
    [ $# -ge 2 ] || die "option $1 needs a value"
}

while [ $# -gt 0 ]; do
    case $1 in
        --gpu-source) need_value "$@"; GPU_SOURCE=$2; shift 2 ;;
        --metrics-url) need_value "$@"; METRICS_URL=$2; shift 2 ;;
        --metrics-query) need_value "$@"; METRICS_QUERY=$2; shift 2 ;;
        --gpu-cmd) need_value "$@"; GPU_CMD=$2; shift 2 ;;
        --ipmi) need_value "$@"; IPMI_IF=$2; shift 2 ;;
        --idrac-host) need_value "$@"; IDRAC_HOST=$2; shift 2 ;;
        --idrac-user|-U) need_value "$@"; IDRAC_USER=$2; shift 2 ;;
        --idrac-pass-file|-f) need_value "$@"; PASS_FILE=$2; shift 2 ;;
        --max-duty) need_value "$@"; MAX_DUTY=$2; shift 2 ;;
        --night-max) need_value "$@"; NIGHT_MAX=$2; shift 2 ;;
        --night-high-duty) need_value "$@"; NIGHT_HIGH_DUTY=$2; shift 2 ;;
        --night-load-duty) need_value "$@"; NIGHT_LOAD_DUTY=$2; shift 2 ;;
        --night-high-temp) need_value "$@"; NIGHT_HIGH_TEMP=$2; shift 2 ;;
        --night-high-load) need_value "$@"; NIGHT_HIGH_LOAD=$2; shift 2 ;;
        --night-start) need_value "$@"; NIGHT_START=$2; shift 2 ;;
        --night-end) need_value "$@"; NIGHT_END=$2; shift 2 ;;
        --min-duty) need_value "$@"; MIN_DUTY=$2; shift 2 ;;
        --panic-temp) need_value "$@"; PANIC_TEMP=$2; shift 2 ;;
        --safe-night-temp) need_value "$@"; SAFE_NIGHT_TEMP=$2; shift 2 ;;
        --interval) need_value "$@"; INTERVAL=$2; shift 2 ;;
        --hysteresis) need_value "$@"; HYSTERESIS=$2; shift 2 ;;
        --push-url) need_value "$@"; PUSH_URL=$2; shift 2 ;;
        --no-cpu-sensors) CPU_SENSOR=0; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        --once) ONCE=1; shift ;;
        -h|--help) sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done

if command -v ipmitool >/dev/null 2>&1; then
    IPMITOOL=$(command -v ipmitool)
elif [ -x /usr/local/bin/ipmitool ]; then
    IPMITOOL=/usr/local/bin/ipmitool
else
    die "ipmitool not found"
fi

if [ "$IPMI_IF" = lanplus ] && [ -z "$IDRAC_HOST" ]; then
    die "--idrac-host (or IDRAC_HOST) is required for lanplus"
fi

http_get() {
    if command -v fetch >/dev/null 2>&1; then
        fetch -qo - "$1"
    elif command -v curl >/dev/null 2>&1; then
        curl -fsS "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO - "$1"
    else
        return 1
    fi
}

gpu_temp_metrics() {
    json=$(http_get "$METRICS_URL/api/v1/query?query=$METRICS_QUERY") || return 1
    [ -n "$json" ] || return 1
    printf '%s' "$json" | sed -n 's/.*"value":\[[^]]*,"\([0-9][0-9.]*\)"\].*/\1/p' | head -n 1
}

gpu_temp_local() {
    # shellcheck disable=SC2086
    $GPU_CMD 2>/dev/null | head -n 1 | cut -d, -f1 | tr -d ' '
}

gpu_temp() {
    if [ "$GPU_SOURCE" = metrics ]; then
        t=$(gpu_temp_metrics)
        if [ -n "$t" ]; then
            printf '%s\n' "$t"
            return 0
        fi
        now_s=$(date +%s)
        warn_file=${TMPDIR:-/tmp}/p100_fanctl.metrics_warn
        last_warn=$(cat "$warn_file" 2>/dev/null || echo 0)
        if [ "$((now_s - last_warn))" -ge 3600 ]; then
            log "metrics read failed, using local nvidia-smi"
            printf '%s\n' "$now_s" >"$warn_file"
        fi
    fi
    gpu_temp_local
}

ipmi_raw() {
    if [ "$DRY_RUN" = 1 ]; then
        log "dry-run: ipmitool -I $IPMI_IF ${IDRAC_HOST:+-H $IDRAC_HOST} raw $*"
        return 0
    fi
    if [ "$IPMI_IF" = lanplus ]; then
        if [ -n "$PASS_FILE" ]; then
            "$IPMITOOL" -I lanplus -H "$IDRAC_HOST" -U "$IDRAC_USER" -f "$PASS_FILE" raw "$@"
        elif [ -n "${IDRAC_PASS:-}" ]; then
            "$IPMITOOL" -I lanplus -H "$IDRAC_HOST" -U "$IDRAC_USER" -P "$IDRAC_PASS" raw "$@"
        else
            "$IPMITOOL" -I lanplus -H "$IDRAC_HOST" -U "$IDRAC_USER" raw "$@"
        fi
    else
        "$IPMITOOL" -I "$IPMI_IF" raw "$@"
    fi
}

set_manual() {
    ipmi_raw 0x30 0x30 0x01 0x00 >/dev/null 2>&1 || log "ipmi manual mode failed"
}

set_auto() {
    ipmi_raw 0x30 0x30 0x01 0x01 >/dev/null 2>&1 || log "ipmi auto mode failed"
}

set_duty() {
    hex=$(printf '0x%02x' "$1")
    if ipmi_raw 0x30 0x30 0x02 0xff "$hex" >/dev/null 2>&1; then
        printf '%s\n' "$1"
    else
        log "ipmi duty $1% failed"
        return 1
    fi
}

is_night() {
    h=$(date +%H)
    h=${h#0}
    [ -n "$h" ] || h=0
    if [ "$NIGHT_START" -lt "$NIGHT_END" ]; then
        [ "$h" -ge "$NIGHT_START" ] && [ "$h" -lt "$NIGHT_END" ]
    else
        [ "$h" -ge "$NIGHT_START" ] || [ "$h" -lt "$NIGHT_END" ]
    fi
}

gpu_load() {
    nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null | head -n 1 | tr -dc '0-9'
}

compute_duty() {
    # $1 temperature, $2 day|night
    awk -v t="$1" -v mode="$2" -v daymax="$MAX_DUTY" -v nightmax="$NIGHT_MAX" \
        -v mind="$MIN_DUTY" -v panic="$PANIC_TEMP" -v safenight="$SAFE_NIGHT_TEMP" '
    BEGIN {
        n = split("30 18 40 24 50 34 58 46 66 62 72 76 78 90 82 100", p, " ")
        if (t <= p[1]) {
            base = p[2]
        } else {
            base = p[n]
            for (i = 1; i < n; i += 2) {
                t0 = p[i]; d0 = p[i + 1]; t1 = p[i + 2]; d1 = p[i + 3]
                if (t <= t1) {
                    base = d0 + (t - t0) * (d1 - d0) / (t1 - t0)
                    break
                }
            }
        }
        cap = (mode == "night") ? nightmax : daymax
        if (t >= panic) { base = 100; cap = 100 }
        duty = (base < cap) ? base : cap
        if (duty < mind) duty = mind
        printf "%d\n", duty + 0.5
    }'
}

compute_cpu_duty() {
    # $1 CPU temperature; the night cap does not apply, silicon safety first
    awk -v t="$1" -v panic="$PANIC_TEMP" '
    BEGIN {
        n = split("35 10 45 12 55 18 65 32 72 50 78 70 85 100", p, " ")
        if (t <= p[1]) {
            base = p[2]
        } else {
            base = p[n]
            for (i = 1; i < n; i += 2) {
                t0 = p[i]; d0 = p[i + 1]; t1 = p[i + 2]; d1 = p[i + 3]
                if (t <= t1) {
                    base = d0 + (t - t0) * (d1 - d0) / (t1 - t0)
                    break
                }
            }
        }
        if (t >= panic) base = 100
        printf "%d\n", base + 0.5
    }'
}

cpu_temp() {
    [ "$CPU_SENSOR" = 1 ] || { printf '0\n'; return 0; }
    "$IPMITOOL" -I "$IPMI_IF" sdr type temperature 2>/dev/null | awk -F'|' '
        /degrees C/ {
            v = $5
            gsub(/[^0-9]/, "", v)
            if (v + 0 > max) max = v + 0
        }
        END { print (max == "" ? 0 : max) }'
}

push_metrics() {
    [ -n "$PUSH_URL" ] || return 0
    command -v curl >/dev/null 2>&1 || return 0
    night=0
    is_night && night=1
    body="nvidia_smi_temperature_gpu $1
p100_fan_duty_percent $2
p100_fan_night $night"
    printf '%s\n' "$body" | curl -fsS --max-time 10 --data-binary @- "$PUSH_URL" >/dev/null 2>&1 \
        || log "metric push failed"
}

cleanup() {
    # keep manual mode: returning to iDRAC auto means 8600+ RPM on this board
    log "stopping: leaving manual mode at ${last_duty:-$NIGHT_MAX}%"
    exit 0
}

trap cleanup INT TERM

set_manual
log "fan control started (source=$GPU_SOURCE, ipmi=$IPMI_IF, day<=$MAX_DUTY%, night<=$NIGHT_MAX%, night ${NIGHT_START}:00-${NIGHT_END}:00)"

last_duty=
last_write=0
last_manual=0
while :; do
    if temp=$(gpu_temp) && [ -n "$temp" ]; then
        case $temp in *[!0-9.]*) log "bad temperature value: $temp"; temp=;; esac
        [ -n "$temp" ] || { [ "$ONCE" = 1 ] && break; sleep "$INTERVAL"; continue; }

        if is_night; then mode=night; else mode=day; fi
        duty=$(compute_duty "$temp" "$mode")
        night_floor=$NIGHT_MAX
        if [ "$mode" = night ]; then
            load=$(gpu_load 2>/dev/null || true)
            load=${load:-0}
            night_floor=$(awk -v t="$temp" -v l="$load" -v tt="$NIGHT_HIGH_TEMP" \
                -v lt="$NIGHT_HIGH_LOAD" -v high="$NIGHT_HIGH_DUTY" -v load="$NIGHT_LOAD_DUTY" -v low="$NIGHT_MAX" \
                'BEGIN { f = (l >= lt) ? load : low; if (t >= tt && high > f) f = high; if (f < low) f = low; print f }')
            if [ "$duty" -gt "$night_floor" ] && [ "$temp" -lt "$PANIC_TEMP" ]; then duty=$night_floor; fi
            if [ "$duty" -gt "$NIGHT_HIGH_DUTY" ]; then duty=$NIGHT_HIGH_DUTY; fi
        fi
        cpu=$(cpu_temp)
        if [ "${cpu:-0}" -gt 0 ]; then
            cduty=$(compute_cpu_duty "$cpu")
            [ "$cduty" -gt "$duty" ] && duty=$cduty
        fi
        now=$(date +%s)
        if [ "$((now - last_manual))" -ge 300 ]; then
            set_manual
            last_manual=$now
        fi
        if [ -z "$last_duty" ] || [ "$((duty - last_duty))" -ge "$HYSTERESIS" ] || \
           [ "$((last_duty - duty))" -ge "$HYSTERESIS" ] || [ "$((now - last_write))" -ge 300 ]; then
            if applied=$(set_duty "$duty"); then
                last_duty=$applied
                last_write=$now
                log "gpu=${temp}C cpu=${cpu:-0}C mode=$mode duty=${applied}%"
            fi
        else
            log "gpu=${temp}C cpu=${cpu:-0}C mode=$mode duty=${last_duty}% (held)"
        fi
        push_metrics "$temp" "${last_duty:-0}"
    else
        log "sample failed"
    fi
    [ "$ONCE" = 1 ] && break
    sleep "$INTERVAL"
done
