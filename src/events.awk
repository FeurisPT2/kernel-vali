# Return only fixed category names, counts and numeric time markers.
# No message text, process names, addresses, tags or paths leave this filter.
function hit(key) {
    counts[key]++
    last[key]=stamp
}
BEGIN {
    n=split("panic oops kernel_watchdog soft_lockup hard_lockup modules storage gpu usb wifi thermal freeze suspend_device suspend_busy suspend_resume suspend oom hung rcu fs binder_alloc binder_delivery binder_dead binder selinux_binder selinux_service selinux_file selinux_socket selinux_process selinux anr java native watchdog camera audio display bluetooth modem",keys," ")
    status="error"
}
/^__result__ [0-9]+$/ {
    code=$2+0
    if (!code) status=(lines ? "ok" : "empty")
    else if (code==124 || code==137 || code==143) status="timeout"
    else if (code==127) status="missing"
    else if (code==126 || denied) status="denied"
    else if (unsupported) status="unsupported"
    else status="error"
    next
}
/^[[:space:]]*$/ || /^--------- (beginning of|switch to)/ {next}
{
    line=tolower($0)
    if (line ~ /permission denied|not permitted|access denied|permission denial/) denied=1
    if (line ~ /unknown buffer|invalid buffer|unrecognized option|unknown option/) unsupported=1
    lines++
    stamp="-"
    if (match($0,/^\[[ ]*[0-9]+[.][0-9]+\]/)) {
        stamp=substr($0,1,RLENGTH)
        gsub(/[^0-9.]/,"",stamp)
        stamp="+" stamp
    } else if ($1 ~ /^[0-9][0-9]-[0-9][0-9]$/ && $2 ~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9][.][0-9]+$/) {
        stamp=$1 "@" $2
    }
    if (length(stamp)>25) stamp="-"
    # Exactly one subtype per line, with one aggregate for older score readers.
    fault=""
    if (line ~ /kernel panic/) fault="panic"
    else if (line ~ /oops:/) fault="oops"
    else if (line ~ /hard lockup|hardlockup detected/) fault="hard_lockup"
    else if (line ~ /soft lockup|softlockup detected/) fault="soft_lockup"
    else if (line ~ /watchdog: bug:|watchdog (bite|bark|timeout)/) fault="kernel_watchdog"
    if (fault!="") {hit(fault); kernelHits++}
    if (line ~ /disagrees about version of symbol|unknown symbol|invalid module format/) hit("modules")
    if (line ~ /i\/o error|ufshcd.*(fatal|timeout)|f2fs-fs.*corrupt/) hit("storage")
    if (line ~ /gpu fault|gpu hang|gpu page fault|adreno.*fault|(mali|kbase|panfrost|amdgpu|xclipse|pvrsrv).*(mmu fault|page fault|gpu reset failed|job timed out|ring .* timeout)/) hit("gpu")
    if (line ~ /usb .*device descriptor read.*error|usb .*unable to enumerate/) hit("usb")
    if (line ~ /(wlan|wifi|ath11k|ath12k).*(firmware crash|firmware assert|firmware fatal)/) hit("wifi")
    if (line ~ /thermal.*(critical temperature|critical trip point reached)/) hit("thermal")
    if (line ~ /freezing of (user space processes|tasks|remaining freezable tasks) failed/) hit("freeze")
    else if (line ~ /pm: .*failed to resume|resume failed/) hit("suspend_resume")
    else if (line ~ /suspend.*(busy|error -16([^0-9]|$))|wakeup pending, aborting suspend/) hit("suspend_busy")
    else if (line ~ /pm: device .*failed to suspend|some devices failed to suspend|dpm_run_callback.*returns -/) hit("suspend_device")
    else if (line ~ /failed to suspend|suspend failed/) hit("suspend")
    if (line ~ /out of memory: killed process|oom-kill:|lowmemorykiller.*kill |lmkd.*kill |am_kill.*low memory/) hit("oom")
    if (line ~ /blocked for more than [0-9]+ seconds|hung_task: blocked/) hit("hung")
    if (line ~ /rcu.*detected (expedited )?stalls|rcu.*self-detected stall/) hit("rcu")
    if (line ~ /ext4-fs error|f2fs-fs.*(error|corrupt)|erofs.*corrupt|remounting filesystem read-only/) hit("fs")
    if (line ~ /binder.*(alloc_buf failed|no address space|buffer allocation failed)/) hit("binder_alloc")
    else if (line ~ /binder.*(dead object|dead reply|target.*has died)/) hit("binder_dead")
    else if (line ~ /binder.*(undelivered transaction|undelivered reply)/) hit("binder_delivery")
    else if (line ~ /binder.*(transaction failed|failed transaction)/) hit("binder")
    if (line ~ /avc:[[:space:]]+denied/) {
        if (line ~ /tclass=binder([[:space:]]|$)/) hit("selinux_binder")
        else if (line ~ /tclass=(hw)?service_manager([[:space:]]|$)/) hit("selinux_service")
        else if (line ~ /tclass=([a-z_]+_)?(file|dir)([[:space:]]|$)/) hit("selinux_file")
        else if (line ~ /tclass=[a-z_]*socket([[:space:]]|$)/) hit("selinux_socket")
        else if (line ~ /tclass=process([[:space:]]|$)/) hit("selinux_process")
        else hit("selinux")
    }
    if (line ~ /am_anr[ :]|anr in /) hit("anr")
    if (line ~ /fatal exception:|am_crash[ :]/) hit("java")
    if (line ~ /fatal signal [0-9]+|signal [0-9]+ \(sig(segv|abrt|bus|ill)\)/) hit("native")
    if (line ~ /watchdog.*killing system process|system_server_watchdog/) hit("watchdog")
    if (line ~ /camera(provider|service|device).*(died|timed out|fatal error)/) hit("camera")
    if (line ~ /(audioflinger|audioserver|audio_hw).*(died|timed out|fatal error)/) hit("audio")
    if (line ~ /(drm|surfaceflinger|hwcomposer|dpu).*(timeout|timed out|underflow|fatal error)/) hit("display")
    if (line ~ /(bluetooth|bt_hci|hci0).*(command timeout|firmware crash|hardware error)/) hit("bluetooth")
    if (line ~ /modem.*(fatal error|subsystem crash|watchdog bite)/) hit("modem")
}
END {
    if (legacy) {
        if (status!="ok") printf "NA NA "
        else printf "%d/%d/%d/%d %d/%d/%d ",counts["modules"],counts["gpu"],counts["storage"],kernelHits,counts["usb"],counts["wifi"],counts["thermal"]
    }
    printf "src_%s=%s",source,status
    if (status=="ok") {
        printf "/%d",lines
        for (i=1;i<=n;i++) {
            k=keys[i]
            if (counts[k]) printf "/%s~%d~%s", k, counts[k], last[k]
        }
    }
    print ""
}
