#!/bin/sh
# Use an isolated mock sysfs and mocked Android services. No device required.
set -eu
cd "$(dirname "$0")/../src"
. ./diagnostics.sh
fixture=$(mktemp -d)
procroot="$fixture/proc/"
trap 'find "$fixture" -depth -delete' EXIT
getprop() {
    case "$1" in
        ro.product.model) echo 'Test phone = unexpected_field=ignored' ;;
        ro.soc.manufacturer) echo "$vendor" ;;
        ro.soc.model) echo "$chip" ;;
        ro.build.version.release) echo 16 ;;
        ro.lineage.version) [ "$vendor" != MediaTek ] || echo 23 ;;
        ro.build.version.oneui) [ "$vendor" != Samsung ] || echo 80000 ;;
        wifi.interface) echo '../invalid' ;;
    esac
}
dumpsys() {
    case "$3" in
        SurfaceFlinger) printf 'GLES: ARM, %s, OpenGL ES 3.2\n' "$mock_renderer" ;;
        battery)
            printf '  level: 64\n  status: 3\n  temperature: 320\n  voltage: 3960\n  health: 2\n' ;;
    esac
}
for vendor in Qualcomm MediaTek Samsung Google; do
    sysroot="$fixture/$vendor/"
    case "$vendor" in
        Qualcomm) chip=SM8650; renderer=Adreno; node=kgsl/kgsl-3d0/gpuclk ;;
        MediaTek) chip=MT0000; renderer=Mali; node=devfreq/13000000.mali/cur_freq ;;
        Samsung) chip=Exynos; renderer=Xclipse; node=devfreq/exynos-g3d/cur_freq ;;
        Google) chip="Tensor G3"; renderer=Mali; node=devfreq/123456.gpu/cur_freq ;;
    esac
    root="${sysroot}class"
    mkdir -p "$root/${node%/*}" "$root/devfreq/cpu" "$root/net/wlan0" "$root/net/wlan1/statistics"
    echo 700000000 > "$root/$node"
    echo 1200000000 > "$root/devfreq/cpu/cur_freq"
    echo down > "$root/net/wlan0/operstate"
    echo up > "$root/net/wlan1/operstate"
    echo 2 > "$root/net/wlan1/statistics/rx_errors"
    if [ "$vendor" != Google ]; then
        mkdir -p "$root/power_supply/main_pack" "$root/power_supply/accessory"
        for pack in accessory main_pack; do echo Battery > "$root/power_supply/$pack/type"; done
        echo Device > "$root/power_supply/accessory/scope"
        echo 10 > "$root/power_supply/accessory/capacity"
        echo 81 > "$root/power_supply/main_pack/capacity"
        echo 3840000 > "$root/power_supply/main_pack/voltage_now"
    fi
    mock_renderer=$renderer
    profile=$(device_info)
    case "$profile" in *unexpected_field=*) exit 1 ;; esac
    printf '%s' "$profile" | grep -q "soc_vendor=$vendor soc_model=$chip"
    printf '%s' "$profile" | grep -q "gpu_model=$renderer"
    case "$vendor" in
        Samsung) printf '%s' "$profile" | grep -q 'rom=One_UI' ;;
        MediaTek) printf '%s' "$profile" | grep -q 'rom=LineageOS' ;;
    esac
    probe_sensors
    test "$wifi_iface/$wifi/$rx/$tx" = wlan1/up/2/NA
    test "$gpu" = 700
    test "$temp/$charging/$health" = 32.0/Discharging/Good
    if [ "$vendor" = Google ]; then
        test "$level/$voltage/$pack_source" = 64/3.960/Android
    else
        test "$level/$voltage/$pack_source" = 81/3.840/main_pack+Android
    fi
    echo "PASS: $vendor $chip, $gpu_source, $pack_source"
done
sysroot="$fixture/missing/"
dumpsys() { return 1; }
mkdir -p "${sysroot}class/devfreq/cpu" "${sysroot}class/devfreq/gpu"
echo 500000000 > "${sysroot}class/devfreq/cpu/cur_freq"
echo 500000 > "${sysroot}class/devfreq/gpu/cur_freq"
probe_sensors
test "$level/$temp/$gpu/$wifi_iface/$voltage" = NA/NA/NA/NA/NA
dumpsys() { printf 'present: false\nlevel: 0\ntemperature: 0\n'; }
probe_sensors
test "$level/$temp/$pack_source" = NA/NA/NA
test "$(zram_summary)" = 'zram_nodes=0/0 zram_algo=NA'
for disk in zram0 zram2; do
    mkdir -p "${sysroot}block/$disk"
    echo '10485760 1024 5242880' > "${sysroot}block/$disk/mm_stat"
    echo 'lzo [zstd]' > "${sysroot}block/$disk/comp_algorithm"
done
test "$(zram_summary)" = 'zram_data_MiB=20 zram_ram_MiB=10 zram_nodes=2/2 zram_algo=zram0:zstd,zram2:zstd'
echo 'PASS: unavailable sensors, ambiguous clocks and multiple ZRAM devices'

# MediaTek HAL and legacy procfs. No real sysfs/procfs paths are accessed.
sysroot="$fixture/Dimensity/"
getprop() {
    case "$1" in
        ro.vendor.mediatek.platform) echo MT6989 ;;
        ro.soc.model) echo 'Dimensity 9300' ;;
    esac
}
profile=$(device_info)
printf '%s' "$profile" | grep -q 'soc_vendor=MediaTek soc_model=Dimensity 9300'
printf '%s' "$profile" | grep -q 'mtk_platform=MT6989'
hal="${sysroot}kernel/ged/hal"
mkdir -p "$hal" "${procroot}gpufreq" "${sysroot}class/devfreq/mtk-gpu-bw" "${sysroot}class/devfreq/13000000.mali"
echo 200000000 > "${sysroot}class/devfreq/mtk-gpu-bw/cur_freq"
echo '3 865000' > "$hal/current_freqency"
echo '42 0 58' > "$hal/gpu_utilization"
echo 'g_cur_opp_freq = 710000 kHz' > "${procroot}gpufreq/gpufreq_var_dump"
gpu_sensor
test "$gpu_source/$gpu/$gpu_load" = MediaTek-GED/865/42
echo '4 920000000' > "$hal/current_freqency"
gpu_sensor
test "$gpu_source/$gpu" = MediaTek-GED/920
echo 'not a clock' > "$hal/current_freqency"
echo 880000 > "$hal/current_frequency"
echo 101 > "$hal/gpu_utilization"
gpu_sensor
test "$gpu_source/$gpu/$gpu_load" = MediaTek-GED/880/NA
echo 7 > "$hal/current_frequency"
gpu_sensor
test "$gpu_source/$gpu" = MediaTek-gpufreq/710
echo 995000000 > "${sysroot}class/devfreq/13000000.mali/cur_freq"
gpu_sensor
test "$gpu_source/$gpu" = devfreq/995
echo 'PASS: Dimensity, GED Hz/kHz, utilization, legacy gpufreq, devfreq priority'

mkdir -p "${sysroot}power/suspend_stats" "${sysroot}class/thermal"
echo 75 > "${sysroot}power/suspend_stats/success"
echo 25 > "${sysroot}power/suspend_stats/fail"
echo 9 > "${sysroot}power/suspend_stats/failed_freeze"
echo '100.30 200.00' > "${procroot}uptime"
dumpsys() { echo "total suspend time: $duration_ms ms"; }
for duration_ms in -7 100301 99999999999999; do
    result=$(suspend_stats)
    test "$result" = 'suspend_ok_fail=75/25 suspend_source=sysfs suspend_ms=NA suspend_ms_state=invalid failed_freeze=9'
done
duration_ms=65432
test "$(suspend_stats)" = 'suspend_ok_fail=75/25 suspend_source=sysfs suspend_ms=65432 suspend_ms_state=valid failed_freeze=9'
legacy=$(printf 'time SAMPLE up_s=100 suspend_ms=99999999999999\n' | awk -f history.awk)
test "$legacy" = 'time SAMPLE up_s=100 suspend_ms=NA suspend_ms_state=invalid'
test "$(echo 'time SAMPLE up_s=120 suspend_ms=321' | awk -f history.awk)" = 'time SAMPLE up_s=120 suspend_ms=321'
for spec in cpu0:54000 cpu1:61230 gpu:49200 soc-thermal:38000 battery:99000 gpu-virtual:100000 cpu2:44; do
    zone="${sysroot}class/thermal/thermal_zone${spec#*:}"
    mkdir -p "$zone"
    echo "${spec%:*}" > "$zone/type"
    echo "${spec#*:}" > "$zone/temp"
done
test "$(zone_temperatures)" = ' cpu_C=61.2 gpu_C=49.2 soc_C=38.0'
echo 'PASS: suspend bounds, preserved counters, failures by phase, history and thermal zones'
