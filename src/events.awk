# Return only fixed category names, counts and numeric time markers.
# No message text, process names, addresses, tags or paths leave this filter.
function hit(key) {
    counts[key]++
    last[key]=stamp
}
BEGIN {
    n=split("kernel modules storage gpu usb wifi thermal suspend oom hung rcu fs binder selinux anr java native watchdog camera audio display bluetooth modem",keys," ")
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
    if (line ~ /kernel panic|watchdog: bug:|soft lockup|hard lockup|oops:/) hit("kernel")
    if (line ~ /disagrees about version of symbol|unknown symbol|invalid module format/) hit("modules")
    if (line ~ /i\/o error|ufshcd.*(fatal|timeout)|f2fs-fs.*corrupt/) hit("storage")
    if (line ~ /gpu fault|gpu hang|gpu page fault|adreno.*fault|(mali|kbase|panfrost|amdgpu|xclipse|pvrsrv).*(mmu fault|page fault|gpu reset failed|job timed out|ring .* timeout)/) hit("gpu")
    if (line ~ /usb .*device descriptor read.*error|usb .*unable to enumerate/) hit("usb")
    if (line ~ /(wlan|wifi|ath11k|ath12k).*(firmware crash|firmware assert|firmware fatal)/) hit("wifi")
    if (line ~ /thermal.*(critical temperature|critical trip point reached)/) hit("thermal")
    if (line ~ /failed to suspend|suspend failed|pm: .*failed to resume|freezing of tasks failed/) hit("suspend")
    if (line ~ /out of memory: killed process|oom-kill:|lowmemorykiller.*kill |lmkd.*kill |am_kill.*low memory/) hit("oom")
    if (line ~ /blocked for more than [0-9]+ seconds|hung_task: blocked/) hit("hung")
    if (line ~ /rcu.*detected (expedited )?stalls|rcu.*self-detected stall/) hit("rcu")
    if (line ~ /ext4-fs error|f2fs-fs.*(error|corrupt)|erofs.*corrupt|remounting filesystem read-only/) hit("fs")
    if (line ~ /binder.*(transaction failed|failed transaction|alloc_buf failed|undelivered transaction)/) hit("binder")
    if (line ~ /avc:[ ]+denied/) hit("selinux")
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
        else printf "%d/%d/%d/%d %d/%d/%d ",counts["modules"],counts["gpu"],counts["storage"],counts["kernel"],counts["usb"],counts["wifi"],counts["thermal"]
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
