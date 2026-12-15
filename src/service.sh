#!/system/bin/sh
# KernelSU late_start service. All measurements are read-only.
umask 077
MODDIR=$(dirname "$0")
cd "$MODDIR" || exit 1
mkdir -p logs || exit 1
LOG=logs/health.log
MAX_BYTES=1048576
. ./diagnostics.sh

enabled() {
    [ -f module.prop ] && [ ! -e disable ] && [ ! -e remove ]
}

record() {
    line="$(date '+%Y-%m-%dT%H:%M:%S%z') $*"
    if [ -f "$LOG" ]; then
        size=$(wc -c < "$LOG") || exit 1
        if [ "$((size + ${#line} + 1))" -gt "$MAX_BYTES" ]; then
            mv -f "$LOG" logs/previous.log || exit 1
        fi
    fi
    printf '%s\n' "$line" >> "$LOG" || exit 1
}

. ./sources.sh

sample() {
    probe_sensors
    thermal=$(dumpsys -t 4 thermalservice 2>/dev/null |
        awk '/^[[:space:]]*Thermal Status: [0-6][[:space:]]*$/ {print $3; exit}')
    ram=$(awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo 2>/dev/null)
    uptime=$(awk '{print int($1)}' /proc/uptime 2>/dev/null)
    loaded=$(awk 'END {print NR}' /proc/modules 2>/dev/null)
    cpu=$(read_value /sys/devices/system/cpu/online)
    sleep_stats=$(suspend_stats)
    counts=$(scan_source dmesg 0 1) || counts="NA NA src_dmesg=error"
    errors=${counts%% *}
    counts=${counts#* }
    extra_errors=${counts%% *}
    kernel_log=${counts#* }
    other_logs=$(periodic_logs "$kernel_log")
    extra=$(diagnostics)

    flags=
    case "$thermal" in
        3|4|5|6) flags=" WARN_THERMAL" ;;
    esac
    case "$errors" in
        NA|0/0/0/0) ;;
        *) flags="$flags CHECK_DMESG" ;;
    esac
    case "$extra_errors" in
        NA|0/0/0) ;;
        *) flags="$flags CHECK_HARDWARE" ;;
    esac
    case " $extra " in
        *" data_mode=ro "*|*" data_free_pct="[0-4].*) flags="$flags WARN_STORAGE" ;;
    esac
    case "$extra" in
        battery_health=Overheat*|battery_health=Dead*|battery_health=Cold*|battery_health=Over\ voltage*)
            flags="$flags WARN_BATTERY" ;;
    esac
    record "SAMPLE$flags up_s=${uptime:-NA} battery=$level status=$charging battery_C=${temp:-NA}" \
        "thermal=${thermal:-NA} mem_available_MiB=${ram:-NA} cpu_online=$cpu" \
        "modules=${loaded:-NA} $sleep_stats errors_mod_gpu_io_kernel=$errors" \
        "errors_usb_wifi_thermal=$extra_errors $extra $kernel_log$other_logs"
}

while [ "$(getprop sys.boot_completed)" != 1 ]; do
    enabled || exit 0
    sleep 10 || exit 1
done
enabled || exit 0
reason=$(getprop sys.boot.reason)
[ -n "$reason" ] || reason=$(getprop ro.boot.bootreason)
security=$(getenforce 2>/dev/null)
case "$reason" in
    *kernel_panic*|*watchdog*) warning=" WARN_REBOOT" ;;
    *) warning= ;;
esac
record "BOOT$warning kernel=$(uname -r) reason=${reason:-NA} selinux=${security:-NA} $(device_info)"
if features=$(. ./checks.sh) && [ -n "$features" ]; then
    record "FEATURES $features"
fi
while enabled; do
    sample
    sleep 300 || exit 1
done
