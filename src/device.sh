#!/system/bin/sh
# Shared capability discovery for the service and WebUI. Read only.
sysroot=/sys/
procroot=/proc/

# One bounded field per value. Never serialize a complete getprop or dumpsys dump.
device_text() {
    LC_ALL=C awk 'NR==1 {
        gsub(/[^a-zA-Z0-9_+()., -]/, " ")
        gsub(/ +/, " "); sub(/^ /,""); sub(/ $/,"")
        if ($0!="" && $0!="unknown") print substr($0,1,80)
    }'
}

device_prop() {
    for property in "$@"; do
        raw=$(getprop "$property" 2>/dev/null) || continue
        case "$raw" in ''|unknown) continue ;; esac
        printf '%s\n' "$raw" | device_text
        return
    done
}

rom_name() {
    for pair in ro.lineage.version:LineageOS ro.build.version.oneui:One_UI \
        ro.mi.os.version.name:HyperOS ro.miui.ui.version.name:MIUI \
        ro.build.version.oplusrom:OPlus ro.build.version.emui:EMUI; do
        marker=$(getprop "${pair%%:*}" 2>/dev/null)
        case "$marker" in ''|unknown|0) continue ;; esac
        printf '%s' "${pair#*:}"
        return
    done
}

device_info() {
    maker=$(device_prop ro.product.manufacturer ro.product.brand)
    model=$(device_prop ro.product.model ro.product.vendor.model ro.product.device)
    soc_vendor=$(device_prop ro.soc.manufacturer ro.vendor.soc.manufacturer)
    mtk_platform=$(device_prop ro.vendor.mediatek.platform ro.mediatek.platform)
    soc_model=$(device_prop ro.soc.model ro.vendor.soc.model ro.hardware.chipname ro.vendor.mediatek.platform ro.mediatek.platform)
    if [ -z "$soc_model" ]; then
        soc_model=$(read_value "${sysroot}devices/soc0/machine" | device_text)
    fi
    board=$(device_prop ro.board.platform ro.hardware)
    # Marketing names vary by ROM. Do not infer a Dimensity SKU from a board ID.
    case "$mtk_platform $soc_model $board" in
        *[Mm][Tt][0-9][0-9][0-9][0-9]*|*[Dd]imensity*|*DIMENSITY*)
            soc_vendor=${soc_vendor:-MediaTek} ;;
    esac
    if [ -z "$mtk_platform" ]; then
        case "$board" in [Mm][Tt][0-9][0-9][0-9][0-9]*) mtk_platform=$board ;; esac
    fi
    os=$(device_prop ro.build.version.release)
    rom=$(rom_name)
    build_id=$(device_prop ro.build.display.id ro.build.id)
    renderer=$(read_value "${sysroot}class/kgsl/kgsl-3d0/gpu_model" | device_text)
    if [ -z "$renderer" ] || [ "$renderer" = NA ]; then
        renderer=$(dumpsys -t 2 SurfaceFlinger 2>/dev/null |
            awk -F, '/^[[:space:]]*GLES: / && NF>=2 {print $2; exit}' | device_text)
    fi
    printf 'device_maker=%s device_model=%s soc_vendor=%s soc_model=%s board=%s android_release=%s rom=%s build_id=%s gpu_model=%s mtk_platform=%s' \
        "${maker:-NA}" "${model:-NA}" "${soc_vendor:-NA}" "${soc_model:-NA}" "${board:-NA}" \
        "${os:-NA}" "${rom:-NA}" "${build_id:-NA}" "${renderer:-NA}" "${mtk_platform:-NA}"
}

battery_dir() {
    for pack in "${sysroot}class/power_supply/battery" "${sysroot}class/power_supply/"*; do
        [ -d "$pack" ] || continue
        case "${pack##*/}" in battery|Battery|BAT[0-9]*) ;;
            *) [ "$(read_value "$pack/type")" = Battery ] || continue ;;
        esac
        [ "$(read_value "$pack/scope")" != Device ] || continue
        [ "$(read_value "$pack/present")" != 0 ] || continue
        if [ -r "$pack/capacity" ] || [ -r "$pack/status" ]; then
            printf '%s' "$pack"
            return
        fi
    done
}

wifi_device() {
    preferred=$(getprop wifi.interface 2>/dev/null)
    case "$preferred" in ''|*[!A-Za-z0-9_-]*) preferred=wlan0 ;; esac
    first=
    for dev in "${sysroot}class/net/$preferred" "${sysroot}class/net/"*; do
        [ -d "$dev" ] || continue
        iface=${dev##*/}
        case "$iface" in ''|*[!A-Za-z0-9_-]*|p2p*|aware*|ap[0-9]*) continue ;; esac
        case "$iface" in "$preferred"|wlan*|wl[0-9opxs]*) ;;
            *) [ -d "$dev/wireless" ] || [ -e "$dev/phy80211" ] || continue ;;
        esac
        [ -n "$first" ] || first=$iface
        if [ "$(read_value "$dev/operstate")" = up ]; then
            printf '%s' "$iface"
            return
        fi
    done
    printf '%s' "${first:-NA}"
}

gpu_sensor() {
    gpu=NA
    gpu_source=NA
    gpu_load=NA
    ged="${sysroot}kernel/ged/hal"
    if [ -r "$ged/gpu_utilization" ]; then
        load_pct=$(awk 'NR==1 && (NF==1 || NF==3) && $1~/^[0-9]+$/ && $1<=100 {print $1;exit}' "$ged/gpu_utilization" 2>/dev/null)
        gpu_load=${load_pct:-NA}
    fi
    for node in "${sysroot}class/kgsl/kgsl-3d0/gpuclk" "${sysroot}class/kgsl/kgsl-3d0/devfreq/cur_freq" \
        "${sysroot}class/devfreq/"*/cur_freq "${sysroot}class/misc/mali0/device/devfreq/"*/cur_freq; do
        [ -r "$node" ] || continue
        dir=${node%/*}
        case "$node" in
            */kgsl/*) kind=KGSL ;;
            *) label=$(printf '%s %s' "${dir##*/}" "$(read_value "$dir/name")" | tr 'A-Z' 'a-z')
               case "$label" in
                   *gpu-bw*|*gpu_mem*|*gpu-bus*|*gpu-ddr*|*gpu_cache*) continue ;;
                   *gpu*|*mali*|*g3d*|*kgsl*|*pvr*|*mfg*|*immortalis*) kind=devfreq ;;
                   *) continue ;;
               esac ;;
        esac
        # Only use clocks in the expected Hz range. A stopped GPU can report zero.
        freq=$(read_value "$node" | awk '/^[0-9]+$/ && ($1==0 || ($1>=10000000 && $1<=5000000000)) {printf "%.0f",$1/1000000}')
        [ -n "$freq" ] || continue
        gpu=$freq
        gpu_source=$kind
        return
    done
    # GED kernels expose either a frequency or an OPP index followed by frequency.
    # Both spellings occur in vendor trees. Reject values with ambiguous units.
    for node in "$ged/current_freqency" "$ged/current_frequency"; do
        [ -r "$node" ] || continue
        freq=$(awk 'NR==1 && (NF==1 || (NF==2 && $1~/^[0-9]+$/)) && $NF~/^[0-9]+$/ {
            if ($NF>=10000000 && $NF<=5000000000) printf "%.0f",$NF/1000000
            else if ($NF>=10000 && $NF<=5000000) printf "%.0f",$NF/1000
            exit
        }' "$node" 2>/dev/null)
        [ -n "$freq" ] || continue
        gpu=$freq
        gpu_source=MediaTek-GED
        return
    done
    dump="${procroot}gpufreq/gpufreq_var_dump"
    if [ -r "$dump" ]; then
        freq=$(awk -F'[:=]' '/^[[:space:]]*g_cur_opp_freq[[:space:]]*[:=]/ {
            gsub(/[[:space:]]/,"",$2); sub(/[kK][hH][zZ]$/,"",$2)
            if ($2~/^[0-9]+$/ && $2+0>=10000 && $2+0<=5000000) printf "%.0f",$2/1000
            exit
        }' "$dump" 2>/dev/null)
        if [ -n "$freq" ]; then gpu=$freq; gpu_source=MediaTek-gpufreq; fi
    fi
}

probe_sensors() {
    battery=$(battery_dir)
    pack_source=NA
    level=NA; charging=NA; temp=NA; health=NA; cycles=NA; voltage=NA
    if [ -n "$battery" ]; then
        pack_source=${battery##*/}
        level=$(read_value "$battery/capacity" | awk '/^[0-9]+$/ && $1<=100 {print $1}')
        charging=$(read_value "$battery/status")
        temp=$(read_value "$battery/temp" | awk '/^-?[0-9]+$/ && $1>=-500 && $1<=1200 {printf "%.1f",$1/10}')
        health=$(read_value "$battery/health")
        cycles=$(read_value "$battery/cycle_count")
        voltage=$(read_value "$battery/voltage_now" | awk '/^[0-9]+$/ && $1>=1000000 && $1<=20000000 {printf "%.3f",$1/1000000}')
    fi
    # Android battery service fallback for devices with partial or private sysfs.
    case " ${level:-NA} ${temp:-NA} ${voltage:-NA} $charging $health " in
        *" NA "*)
            fallback=$(dumpsys -t 2 battery 2>/dev/null | awk '
                $1=="present:" && $2=="false" {absent=1}
                $2~/^-?[0-9]+$/ {
                    if ($1=="level:" && $2>=0 && $2<=100) l=$2
                    if ($1=="temperature:" && $2>=-500 && $2<=1200) t=sprintf("%.1f",$2/10)
                    if ($1=="voltage:" && $2>=1000 && $2<=20000) v=sprintf("%.3f",$2/1000)
                    if ($1=="status:") s=$2
                    if ($1=="health:") h=$2
                }
                END {
                    if (absent) print "NA NA NA NA NA"
                    else print (l==""?"NA":l),(t==""?"NA":t),(v==""?"NA":v),(s==""?"NA":s),(h==""?"NA":h)
                }')
            set -- $fallback
            used=no
            if [ "${level:-NA}" = NA ] && [ "$1" != NA ]; then level=$1; used=yes; fi
            if [ "${temp:-NA}" = NA ] && [ "$2" != NA ]; then temp=$2; used=yes; fi
            if [ "${voltage:-NA}" = NA ] && [ "$3" != NA ]; then voltage=$3; used=yes; fi
            if [ "$charging" = NA ]; then
                case "$4" in 2) charging=Charging ;; 3) charging=Discharging ;; 4) charging="Not charging" ;; 5) charging=Full ;; esac
                [ "$charging" = NA ] || used=yes
            fi
            if [ "$health" = NA ]; then
                case "$5" in 2) health=Good ;; 3) health=Overheat ;; 4) health=Dead ;; 5) health="Over voltage" ;; 6) health=Failure ;; 7) health=Cold ;; esac
                [ "$health" = NA ] || used=yes
            fi
            if [ "$used" = yes ]; then
                if [ "$pack_source" = NA ]; then pack_source=Android; else pack_source="$pack_source+Android"; fi
            fi ;;
    esac
    level=${level:-NA}
    temp=${temp:-NA}
    gpu_sensor
    wifi_iface=$(wifi_device)
    wifi=NA; rx=NA; tx=NA
    if [ "$wifi_iface" != NA ]; then
        net="${sysroot}class/net/$wifi_iface"
        wifi=$(read_value "$net/operstate")
        rx=$(read_value "$net/statistics/rx_errors")
        tx=$(read_value "$net/statistics/tx_errors")
    fi
}

zram_summary() {
    for zdev in "${sysroot}block/"zram[0-9]*; do
        [ -d "$zdev" ] || continue
        printf '%s|%s|%s\n' "${zdev##*/}" "$(read_value "$zdev/mm_stat")" "$(read_value "$zdev/comp_algorithm")"
    done | awk -F"|" '
        {
            total++
            split($2,m," ")
            if (m[1]~/^[0-9]+$/ && m[3]~/^[0-9]+$/) {data+=m[1]; ram+=m[3]; valid++}
            if (match($3,/\[[a-zA-Z0-9_-]+\]/)) {
                alg=substr($3,RSTART+1,RLENGTH-2)
                names=names (names?",":"") $1 ":" alg
            }
        }
        END {
            if (valid) printf "zram_data_MiB=%.0f zram_ram_MiB=%.0f ",data/1048576,ram/1048576
            printf "zram_nodes=%d/%d zram_algo=%s",valid,total,(names?names:"NA")
        }'
}
