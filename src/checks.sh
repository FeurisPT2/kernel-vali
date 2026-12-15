#!/system/bin/sh
# Use one ordered catalog for the WebUI, boot log and text export.
config=$(
    if [ -r /proc/config.gz ]; then
        gzip -dc /proc/config.gz 2>/dev/null
    fi | awk '
        function group(id, list,    i,n,names,key) {
            printf " group_%s=1 ",id
            n=split(list,names," ")
            for (i=1; i<=n; i++) {
                key="CONFIG_" names[i]
                printf "%s=%s ", key, (key in states ? states[key] : "NA")
            }
        }
        /^CONFIG_[A-Z0-9_]+=[ym]$/ {split($0, pair, "="); states[pair[1]]=pair[2]}
        /^# CONFIG_[A-Z0-9_]+ is not set$/ {states[$2]="n"}
        /^CONFIG_(DEFAULT_TCP_CONG|LSM|LOCALVERSION)="[a-zA-Z0-9.,_+-]*"$/ {
            split($0,pair,"\"")
            split(pair[1],name,"=")
            states[name[1]] = pair[2]=="" ? "EMPTY" : pair[2]
        }
        END {
            group("core","BBG LSM KSU KPROBES KPM KSU_SUSFS NOMOUNT NTSYNC")
            group("pstore","PSTORE PSTORE_RAM PSTORE_CONSOLE PSTORE_PMSG PSTORE_FTRACE")
            group("extensions","KSU_LSM_SECURITY_HOOKS KSU_FEATURE_ADBROOT KSU_HOSTSREDIRECT KSU_HACK_ARM64_BRANCH_LINK KSU_SUSFS_INLINE_HOOK")
            group("bbr","TCP_CONG_ADVANCED TCP_CONG_BBR DEFAULT_BBR DEFAULT_TCP_CONG NET_SCH_FQ")
            group("net","WIREGUARD IP_NF_TARGET_TTL IP6_NF_TARGET_HL NETFILTER_XT_TARGET_HL NETFILTER_XT_TARGET_TPROXY NETFILTER_XT_MATCH_SOCKET NF_TPROXY_IPV4 NF_TPROXY_IPV6 IP_SET IP_SET_HASH_IP IP_SET_HASH_NET NET_SCH_CAKE NET_SCH_FQ_CODEL CIFS CIFS_XATTR")
            group("zram","ZRAM ZSMALLOC CRYPTO_LZ4KD ZRAM_DEF_COMP_LZ4KD ZRAM_WRITEBACK ZRAM_MEMORY_TRACKING")
            group("containers","PID_NS SYSVIPC POSIX_MQUEUE IPC_NS USER_NS NET_NS UTS_NS DEVTMPFS BINFMT_MISC BINFMT_SCRIPT BINFMT_ELF CGROUPS CGROUP_DEVICE CGROUP_PIDS MEMCG BRIDGE VETH MACVLAN NETFILTER_XT_MATCH_ADDRTYPE NETFILTER_XT_MATCH_CONNTRACK")
            group("build","LOCALVERSION LOCALVERSION_AUTO LTO_CLANG_THIN LTO_CLANG_FULL LTO_NONE MODVERSIONS TRIM_UNUSED_KSYMS ARM64_4K_PAGES ARM64_16K_PAGES ARM64_64K_PAGES")
            group("base","OVERLAY_FS TMPFS_XATTR TMPFS_POSIX_ACL KALLSYMS KALLSYMS_ALL BPF_EVENTS FUSE_BPF F2FS_FS EROFS_FS EXFAT_FS")
        }'
)

# An unreadable interface is different from a negative result.
contains() {
    if [ ! -r "$1" ]; then
        echo NA
        return
    fi
    grep -Eq "$2" "$1" 2>/dev/null
    case $? in
        0) echo yes ;;
        1) echo no ;;
        *) echo NA ;;
    esac
}

bbg=$(contains /sys/kernel/security/lsm '(^|,)baseband_guard(,|$)')
bbr=$(contains /proc/sys/net/ipv4/tcp_available_congestion_control '(^|[[:space:]])bbr([[:space:]]|$)')
tcp=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)
zram=$(contains /proc/swaps '(^|/)zram[0-9]+[[:space:]]')
ntsync=NA
if [ -c /dev/ntsync ]; then ntsync=yes; elif [ -x /dev ]; then ntsync=no; fi
wireguard=NA
if [ -d /sys/module/wireguard ]; then wireguard=yes; elif [ -x /sys/module ]; then wireguard=no; fi

printf '%s' "$config"
mounted=$(contains /proc/mounts '[[:space:]]/sys/fs/pstore[[:space:]]+pstore[[:space:]]')
backend=$(cat /sys/module/pstore/parameters/backend 2>/dev/null)
case "$backend" in ramoops|efi|erst|pstore_blk|blk|pstore_zone) ;; *) backend=NA ;; esac
printf 'pstore_mounted=%s pstore_backend=%s ' "$mounted" "$backend"
printf 'bbg_lsm=%s bbr_available=%s tcp_default=%s zram_swap=%s ntsync_dev=%s wg_module=%s' \
    "$bbg" "$bbr" "${tcp:-NA}" "$zram" "$ntsync" "$wireguard"
for fs in cifs f2fs erofs exfat overlay cgroup cgroup2 binfmt_misc mqueue devtmpfs; do
    printf ' fs_%s=%s' "$fs" "$(contains /proc/filesystems "(^|[[:space:]])$fs$")"
done
for ns in pid ipc user net uts; do
    present=NA
    if [ -L "/proc/self/ns/$ns" ]; then present=yes; elif [ -x /proc/self/ns ]; then present=no; fi
    printf ' ns_%s=%s' "$ns" "$present"
done
for controller in memory pids devices; do
    status=$(awk -v name="$controller" '$1==name {print ($4==1 ? "yes" : "no")}' /proc/cgroups 2>/dev/null)
    printf ' cg_%s=%s' "$controller" "${status:-NA}"
done
qdisc=$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)
clang=$(sed -n 's/.*clang version \([0-9.]*\).*/\1/p' /proc/version 2>/dev/null)
printf ' qdisc=%s clang=%s' "${qdisc:-NA}" "${clang:-NA}"
printf '\n'
