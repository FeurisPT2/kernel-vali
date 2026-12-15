#!/system/bin/sh
cd /data/adb/modules/tb322fc_health || exit 1
umask 077
. ./diagnostics.sh
. ./sources.sh

features=$(. ./checks.sh) || exit 1
device=$(device_info)
probe_sensors
current="battery=$level battery_C=$temp status=$charging $(diagnostics) $(suspend_stats)" || exit 1
case "$1" in
    view) depth=${3:-} ;;
    export) depth=${4:-} ;;
    *) exit 1 ;;
esac
environment=$(environment_report "$depth") || exit 1
kernel=$(uname -r) || exit 1

if [ "$1" = export ] || [ "${2:-}" = build ]; then
    user_id=$(am get-current-user 2>/dev/null)
    case "$user_id" in ''|*[!0-9]*) exit 2 ;; esac
    storage="/storage/emulated/$user_id"
    downloads="$storage/Download"
    if [ "${2:-}" = build ] || [ "${3:-}" = build ]; then
        info="$downloads/BUILD_INFO.md"
        builder=builder_status=missing
        if [ ! -L "$downloads" ] && [ -f "$info" ] && [ ! -L "$info" ] && [ -r "$info" ]; then
            builder=$(head -c 65536 "$info" | awk -v release="$kernel" -f ./builder.awk) || builder=builder_status=invalid
        fi
        features="$features $builder"
    fi
fi

if [ "$1" = view ]; then
    printf '%s\n%s %s %s %s\n' "$kernel" "$features" "$current" "$environment" "$device"
    for file in logs/previous.log logs/health.log; do
        if [ -s "$file" ]; then tail -n 300 "$file"; fi
    done | tail -n 300 | tail -c 524288 | awk -f ./history.awk
    exit $?
fi

[ "$1" = export ] || exit 1
confidence=${5:-NA}
case "$confidence" in
    NA) confidence="Chưa đo" ;;
    [0-9]|[1-9][0-9]|100) confidence="$confidence%" ;;
    *) exit 1 ;;
esac
provisional=
case "$2" in
    partial-*) provisional=" (tạm tính)"; set -- "$1" "${2#partial-}" ;;
esac
case "$2" in
    NA) score="Chưa đủ dữ liệu" ;;
    [0-9]|[1-9][0-9]|100) score="$2/100$provisional" ;;
    *) exit 1 ;;
esac

# Always target the foreground Android user's shared storage.
[ -d "$storage" ] && [ ! -L "$downloads" ] && mkdir -p "$downloads" || exit 3
stamp=$(date '+%Y%m%d-%H%M%S') || exit 1
temp=$(mktemp "$downloads/.KernelHealth-$stamp-XXXXXX") || exit 3
trap 'rm -f "$temp"' EXIT
trap 'exit 4' INT TERM HUP
name="KernelHealth-$stamp-${temp##*-}.txt"
destination="$downloads/$name"

write_report() {
    printf 'Universal Kernel Health 0.2.1 · %s\n' "$(date '+%Y-%m-%d %H:%M:%S %z')" || return 1
    printf '[Thiết bị]\n%s\n' "$device" || return 1
    printf 'Kernel: %s\nĐiểm ổn định trên WebUI: %s\n' "$kernel" "$score" || return 1
    printf 'Độ tin cậy dữ liệu trên WebUI: %s (ước tính theo độ phủ và số mẫu)\n' "$confidence" || return 1
    printf 'suspend_ms_state=invalid là thời lượng bị loại. Số lần ngủ vẫn được báo riêng.\n' || return 1
    printf 'NA = thiếu dữ liệu. PSI = %% thời gian có tác vụ phải chờ trong 10 giây gần nhất.\n' || return 1
    printf '\n[Môi trường và nguồn log]\n' || return 1
    printf 'ok = đọc được, empty = trống, missing = không thấy, denied = bị chặn, unsupported = không hỗ trợ, timeout = quá giờ, error = lỗi đọc.\n' || return 1
    printf 'Nguồn / số dòng / nhóm~số dòng khớp~lần cuối. +giây tính từ lúc boot, MM-DD@giờ theo Android.\n' || return 1
    printf 'pstore và last_kmsg có thể thuộc lần khởi động trước. Không cộng dồn giữa các nguồn.\n' || return 1
    printf '%s\n' "$environment" | tr ' ' '\n' || return 1
    printf 'Các bộ đếm lỗi có thể lặp lại giữa các mẫu.\n\n[Tính năng]\n%s\n\n[Chẩn đoán hiện tại]\n%s\n' \
        "$features" "$current" || return 1
    printf '\n[Nhật ký từ cũ đến mới]\n' || return 1
    for file in logs/previous.log logs/health.log; do
        [ ! -L "$file" ] || return 1
        if [ -f "$file" ]; then awk -f ./history.awk "$file" || return 1; fi
    done
    printf '\n[Kết thúc]\n'
}

write_report > "$temp" || exit 4
[ "$(tail -n 1 "$temp")" = '[Kết thúc]' ] || exit 4
mv -n "$temp" "$destination" || exit 4
[ ! -e "$temp" ] && [ -s "$destination" ] || exit 4
trap - EXIT
printf '%s\n' "$name"
