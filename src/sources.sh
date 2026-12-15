#!/system/bin/sh
# One-shot readers only. Do not drain /proc/kmsg or modify logging policy.
PATH="${PATH:+$PATH:}/system/bin:/system/xbin"
export PATH

read_log() {
    case "$1" in
        dmesg) dmesg ;;
        pstore)
            # Only kernel records; never read pmsg (Android userspace).
            [ -d /sys/fs/pstore ] || return 127
            [ -r /sys/fs/pstore ] && [ -x /sys/fs/pstore ] || return 126
            files=0
            for part in /sys/fs/pstore/console-* /sys/fs/pstore/dmesg-*; do
                [ -f "$part" ] && [ ! -L "$part" ] || continue
                [ -r "$part" ] || return 126
                tail -c 524288 "$part" || return 1
                printf '\n'
                files=$((files + 1))
                [ "$files" -lt 8 ] || break
            done ;;
        last_kmsg)
            [ -f /proc/last_kmsg ] || return 127
            [ -r /proc/last_kmsg ] || return 126
            tail -c 1048576 /proc/last_kmsg ;;
        system|main|events|crash|kernel)
            command -v logcat >/dev/null 2>&1 || return 127
            if command -v timeout >/dev/null 2>&1; then
                timeout 3 logcat -b "$1" -d -t "$2" -v threadtime
            else
                logcat -b "$1" -d -t "$2" -v threadtime
            fi ;;
        *) return 127 ;;
    esac
}

scan_source() {
    # Keep the exit code across the pipe, including a failed or empty read.
    {
        rc=0
        read_log "$1" "$2" 2>&1 || rc=$?
        printf '\n__result__ %s\n' "$rc"
    } | LC_ALL=C awk -v source="$1" -v legacy="$3" -f ./events.awk
}

periodic_logs() {
    for buffer in system events crash; do
        printf ' %s' "$(scan_source "$buffer" 160 0)"
    done
    case "$1" in
        src_dmesg=ok/*) ;;
        *) printf ' %s' "$(scan_source kernel 300 0)" ;;
    esac
}

# Count files only. Neither names nor contents are retained.
artifact_count() {
    [ -d "$1" ] || { printf missing; return; }
    [ -r "$1" ] && [ -x "$1" ] || { printf denied; return; }
    count=0
    for file in "$1"/"$2"*; do
        [ -f "$file" ] && [ ! -L "$file" ] || continue
        case "$file" in *.pb|*.tmp) continue ;; esac
        count=$((count + 1))
    done
    printf '%s' "$count"
}

environment_report() {
    case "${1:-}" in deep) depth=3000 ;; *) depth=500 ;; esac
    sdk=$(getprop ro.build.version.sdk 2>/dev/null)
    case "$sdk" in ''|*[!0-9]*) sdk=NA ;; esac
    uid_num=$(id -u 2>/dev/null)
    case "$uid_num" in ''|*[!0-9]*) uid_num=NA ;; esac
    policy=$(getenforce 2>/dev/null)
    case "$policy" in Enforcing|Permissive|Disabled) ;; *) policy=NA ;; esac
    arch=$(uname -m 2>/dev/null)
    case "$arch" in ''|*[!a-zA-Z0-9_-]*) arch=NA ;; esac
    printf 'env_sdk=%s env_uid=%s env_selinux=%s env_arch=%s env_depth=%s' "$sdk" "$uid_num" "$policy" "$arch" "$depth"
    for cmd in dmesg logcat dumpsys timeout gzip; do
        if command -v "$cmd" >/dev/null 2>&1; then found=yes; else found=no; fi
        printf ' tool_%s=%s' "$cmd" "$found"
    done
    printf ' env_anr=%s env_tombstones=%s' "$(artifact_count /data/anr anr_)" "$(artifact_count /data/tombstones tombstone_)"
    thermal_now=$(dumpsys -t 2 thermalservice 2>/dev/null |
        awk '/^[[:space:]]*Thermal Status: [0-6][[:space:]]*$/ {print $3; exit}')
    printf ' env_thermal=%s' "${thermal_now:-NA}"
    for buffer in dmesg kernel system events crash main pstore last_kmsg; do
        printf ' %s' "$(scan_source "$buffer" "$depth" 0)"
    done
    printf '\n'
}
