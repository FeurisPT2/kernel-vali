# Preserve original logs. Filter old duration fields only while reading.
/ SAMPLE / && / suspend_ms=/ && !/ suspend_ms_state=/ {
    up=ms=""
    for (i=1;i<=NF;i++) {
        if ($i~/^up_s=[0-9]+$/) up=substr($i,6)
        if ($i~/^suspend_ms=/) ms=substr($i,12)
    }
    if (ms!="NA" && (ms!~/^[0-9]+$/ || up=="" || ms+0>1000*(up+1))) {
        sub(/ suspend_ms=[^ ]+/, " suspend_ms=NA suspend_ms_state=" (up==""?"unverified":"invalid"))
    }
}
{print}
