#!/system/bin/sh
# Shared by the periodic sampler and the on-demand report.
. ./device.sh
read_value() {
    if [ -r "$1" ] && IFS= read -r value < "$1" && [ -n "$value" ]; then
        printf '%s' "$value"
    else
        printf 'NA'
    fi
}

# Read both counters from the same source. Never force suspend or mount debugfs.
suspend_stats() {
    stats="${sysroot}power/suspend_stats"
    ok=$(read_value "$stats/success")
    fail=$(read_value "$stats/fail")
    source=sysfs
    case "$ok$fail" in
        *[!0-9]*)
            source=debugfs
            for path in "${sysroot}kernel/debug/suspend_stats" /d/suspend_stats; do
                [ -r "$path" ] || continue
                pair=$(awk '
                    $1=="success:" && $2~/^[0-9]+$/ {ok=$2}
                    $1=="fail:" && $2~/^[0-9]+$/ {fail=$2}
                    END {if (ok!="" && fail!="") print ok "/" fail}
                ' "$path" 2>/dev/null)
                if [ -n "$pair" ]; then
                    ok=${pair%/*}
                    fail=${pair#*/}
                    break
                fi
            done ;;
    esac
    # Keep these calls separate. Failure to read kernel stats can terminate
    # a combined dump before Android prints its own counters.
    control=$({
        case "$ok$fail" in
            *[!0-9]*) dumpsys -t 2 suspend_control_internal --kernel_suspends 2>/dev/null ;;
        esac
        dumpsys -t 2 suspend_control_internal --suspend_controls 2>/dev/null
    } |
        awk '
            $1=="success:" && $2~/^[0-9]+$/ {ok=$2}
            $1=="fail:" && $2~/^[0-9]+$/ {fail=$2}
            $1=="suspend" && $2=="attempts:" && $3~/^[0-9]+$/ {tries=$3}
            $1=="failed" && $2=="suspends:" && $3~/^[0-9]+$/ {failed=$3}
            $1=="total" && $2=="suspend" && $3=="time:" && $5=="ms" {ms=($4~/^[0-9]+$/ ? $4 : "invalid")}
            END {
                if (ok!="" && fail!="" && ok+fail>0) print "kernel " ok "/" fail
                else if (tries!="" && failed!="" && tries+0>=failed+0) print "android " (tries-failed) "/" failed
                else if (ok!="" && fail!="") print "kernel " ok "/" fail
                else print "NA NA/NA"
                print (ms=="" ? "NA" : ms)
            }')
    set -- $control
    case "$ok$fail" in
        *[!0-9]*) source=$1; pair=$2 ;;
        00)
            pair=0/0
            if [ "$1" = android ] && [ "$2" != 0/0 ]; then
                source=android
                pair=$2
            fi ;;
        *) pair="$ok/$fail" ;;
    esac
    # Validate before any integer arithmetic. Some vendor counters wrap near 2^63.
    duration=$(awk -v ms="$3" -v file="${procroot}uptime" 'BEGIN {
        if (ms=="NA") print "NA suspend_ms_state=missing"
        else if (ms!~/^[0-9]+$/) print "NA suspend_ms_state=invalid"
        else if ((getline < file)<=0 || $1!~/^[0-9]+([.][0-9]+)?$/) print "NA suspend_ms_state=unverified"
        else if (ms+0 > 1000*$1) print "NA suspend_ms_state=invalid"
        else print ms " suspend_ms_state=valid"
    }' 2>/dev/null)
    printf 'suspend_ok_fail=%s suspend_source=%s suspend_ms=%s' "$pair" "$source" "${duration:-NA suspend_ms_state=unverified}"
    if [ "$source" = sysfs ] && [ "$fail" != 0 ]; then
        for phase in freeze prepare suspend suspend_late suspend_noirq resume_noirq resume_early resume; do
            if [ -r "$stats/failed_$phase" ] && IFS= read -r n < "$stats/failed_$phase"; then
                case "$n" in ''|*[!0-9]*|0) continue ;; esac
                printf ' failed_%s=%s' "$phase" "$n"
            fi
        done
    fi
}

# Read only identified thermal zones. Retain the hottest reading per group,
# not vendor-specific names or a list of individual cores.
zone_temperatures() {
    for zone in "${sysroot}class/thermal/"thermal_zone[0-9]*; do
        [ -r "$zone/type" ] && [ -r "$zone/temp" ] || continue
        IFS= read -r kind < "$zone/type" || continue
        IFS= read -r raw < "$zone/temp" || continue
        printf '%s %s\n' "$kind" "$raw"
    done | LC_ALL=C awk '
        NF==2 && $2~/^-?[0-9]+$/ {
            name=tolower($1)
            if (name~/battery|skin|charger|limit|trip|cooling|virtual|threshold|voltage/) next
            if (name~/^(cpu|cpuss|tsens_cpu|mtktscpu)/) key="cpu"
            else if (name~/^(gpu|gpuss|tsens_gpu|mtktsgpu|mali)/) key="gpu"
            else if (name~/^(soc|ap_thermal|mtktssoc)/) key="soc"
            else next
            if ($2 < 1000 || $2 > 150000) next
            if ($2+0>peak[key]+0) peak[key]=$2
        }
        END {
            split("cpu gpu soc",keys," ")
            for (i=1;i<=3;i++) {
                k=keys[i]
                printf " %s_C=%s", k, (peak[k]>0 ? sprintf("%.1f",peak[k]/1000) : "NA")
            }
        }'
}

pressure() {
    awk '$1 == "some" {
        for (i=2; i<=NF; i++) if ($i ~ /^avg10=[0-9.]+$/) {
            sub(/^avg10=/, "", $i)
            print $i
            exit
        }
    }' "/proc/pressure/$1" 2>/dev/null
}

diagnostics() {
    mem=$(awk '
        /^MemTotal:/ {total=$2}
        /^SwapTotal:/ {swap=$2}
        /^SwapFree:/ {free=$2}
        END {
            if (total>0) printf "mem_total_MiB=%d ",total/1024
            if (swap!="" && free!="" && swap>=free)
                printf "swap_used_MiB=%d swap_total_MiB=%d", (swap-free)/1024,swap/1024
        }' /proc/meminfo 2>/dev/null)
    zram_stats=$(zram_summary)
    oom=$(awk '$1=="oom_kill" {print $2}' /proc/vmstat 2>/dev/null)
    free_space=$(df -k /data 2>/dev/null | awk '
        $NF=="/data" && $2+0>0 && $4 ~ /^[0-9]+$/ {
            printf "data_free_MiB=%d data_free_pct=%.1f",$4/1024,100*$4/$2
        }')
    mount_info=$(awk '$2=="/data" {
        split($4,options,",")
        printf "data_fs=%s data_mode=%s",$3,options[1]
        exit
    }' /proc/mounts 2>/dev/null)
    printf 'battery_health=%s cycles=%s volts=%s gpu_MHz=%s %s %s oom=%s %s %s rx_err=%s tx_err=%s' \
        "$health" "$cycles" "${voltage:-NA}" "${gpu:-NA}" "$mem" "$zram_stats" "${oom:-NA}" \
        "$free_space" "$mount_info" "$rx" "$tx"
    for resource in cpu memory io; do
        avg=$(pressure "$resource")
        printf ' psi_%s=%s' "$resource" "${avg:-NA}"
    done
    printf ' battery_source=%s gpu_source=%s wifi_iface=%s wifi_state=%s gpu_load_pct=%s' "$pack_source" "$gpu_source" "$wifi_iface" "$wifi" "$gpu_load"
    zone_temperatures
    printf '\n'
}
