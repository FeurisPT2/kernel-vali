#!/bin/sh
# Run with sh tests/tb322fc_logs.sh. No device, root or real log access.
set -eu
cd "$(dirname "$0")/../src"
. ./sources.sh

dmesg() {
    printf '%s\n' '[   1.875] GPU fault: private' '[  4.50] Oops: private' 'usb 1-2: unable to enumerate'
}

timeout() { shift; "$@"; }
logcat() {
    case "$2" in
        main) echo 'permission denied' >&2; return 1 ;;
        system)
            [ "$5" = 3000 ] || return 124
            echo '12-14 22:10:40.661 1 3 E ActivityManager: ANR in private.one'
            echo '12-14 22:10:45.450 1 4 E ActivityManager: ANR in private.two' ;;
        events) echo '--------- beginning of events' ;;
        crash) echo 'error'; return 1 ;;
        kernel) echo 'unknown buffer'; return 1 ;;
    esac
}

expect() {
    actual=$(scan_source "$1" "$2" "$3")
    if [ "$actual" != "$4" ]; then
        printf 'Unexpected result for %s\n' "$1" >&2
        exit 1
    fi
}
expect dmesg 0 1 '0/1/0/1 1/0/0 src_dmesg=ok/3/oops~1~+4.50/gpu~1~+1.875/usb~1~-'
expect main 500 0 'src_main=denied'
expect system 500 0 'src_system=timeout'
expect system 3000 0 'src_system=ok/2/anr~2~12-14@22:10:45.450'
expect events 500 0 'src_events=empty'
expect crash 500 0 'src_crash=error'
expect kernel 500 0 'src_kernel=unsupported'
dmesg() { printf '%s\n' 'mali0: MMU fault' 'amdgpu ring gfx timeout' 'kbase device registered'; }
expect dmesg 0 1 '0/2/0/0 0/0/0 src_dmesg=ok/3/gpu~2~-'
dmesg() {
    printf '%s\n' 'kernel panic - not syncing' 'watchdog: BUG: soft lockup' 'hard lockup' 'watchdog bite' \
        'binder: alloc_buf failed' 'binder: undelivered transaction' 'avc: denied { read } name=private tclass=file' \
        'avc: denied { call } tclass=binder' 'PM: Device private failed to suspend: error -16'
}
expect dmesg 0 1 '0/0/0/4 0/0/0 src_dmesg=ok/9/panic~1~-/kernel_watchdog~1~-/soft_lockup~1~-/hard_lockup~1~-/suspend_busy~1~-/binder_alloc~1~-/binder_delivery~1~-/selinux_binder~1~-/selinux_file~1~-'
dmesg() { return 127; }
expect dmesg 0 1 'NA NA src_dmesg=missing'
case "$(periodic_logs src_dmesg=missing)" in
    *src_kernel=unsupported) ;;
    *) exit 1 ;;
esac
echo 'PASS: log categories, last timestamps, privacy, failures and fallback'
