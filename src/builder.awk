# BUILD_INFO.md is untrusted data from shared storage. Only copy known fields.
BEGIN {
    FS = sprintf("%c",96)
    names["Target Series"]="target"
    names["Feature Preset"]="feature_preset"
    names["Root Implementation"]="root_impl"
    names["Native SUSFS in Root"]="native_susfs"
    names["SUSFS"]="enable_susfs"
    names["KPM (patch_linux)"]="enable_kpm"
    names["Baseband-guard"]="enable_bbg"
    names["NoMount-Suite (CONFIG_NOMOUNT)"]="enable_nomount"
    names["Stealth Patches (WildKernels)"]="enable_stealth_patches"
    names["ZRAM / LZ4KD"]="enable_lz4kd"
    names["TCP BBR"]="enable_bbr"
    names["Extra Packs"]="extra_packs"
    names["LTO Mode"]="lto_mode"
}
/^## Upstream Commits/ {commits=1; next}
commits && /^## / {exit}
commits {
    if (NF>=3 && length($2)>=7 && length($2)<=40 && $2~/^[0-9a-fA-F]+$/) {
        if ($1=="- **Kernel Source**: ") options["kernel_commit"]=$2
        if ($1=="- **Root Repo**: ") options["root_commit"]=$2
    }
    next
}
/^- \*\*.*\*\*: / && NF>=3 {
    label=$1
    sub(/^- \*\*/, "", label)
    sub(/\*\*: $/, "", label)
    if (label=="Kernel Release") {version=$2; releases++; next}
    if (label=="Kernel Source URL") {custom=1; next}
    # Only preserve known Nova branch names. Never forward URLs or free-form overrides.
    if (label=="Root Implementation") {
        if (++roots>1) invalid=1
        if ($2=="sukisu-nova" && NF>=7 && $3==" (" && $5==" @ " && $6!="" && $6!="unknown") {
            options["root_ref"]=($6=="builtin" || $6=="builtin-new") ? $6 : "custom"
        }
    }
    if (length($2)>180 || $2 !~ /^[a-zA-Z0-9_.+-]+$/) {
        if (label!="defconfig" || length($2)>180 || $2 !~ /^[a-zA-Z0-9_.+\/ -]+$/) next
    }
    key=names[label]
    if (label ~ /^(clang_override|root_branch_override|kernel_suffix|kernel_source_url|kernel_branch|kernel_subdir|extra_clone_specs|anykernel_url|kernel_branch_override|susfs_commit_override|stock_boot_url|custom_kpm_urls)$/ && $2~/^(provided|unset)$/) key=label
    if (label ~ /^(create_release|clone_submodules|auto_match_kmi_branch)$/ && $2~/^(true|false)$/) key=label
    if (label=="defconfig" || (label=="gki_version" && $2=="auto")) key=label
    if (key!="") options[key]=$2
}
END {
    if (invalid || releases!=1 || version=="") {print "builder_status=invalid"; exit}
    if (version!=release) {print "builder_status=mismatch"; exit}
    custom=custom || ("kernel_source_url" in options) || ("defconfig" in options)
    if (custom) options["gki_series"]=options["target"]
    else if (!("gki_version" in options)) options["gki_version"]=options["target"]
    printf "builder_status=matched build_kind=%s", (custom ? "custom" : "gki")
    for (key in options) if (options[key]!="") printf " build_%s=%s",key,options[key]
    print ""
}
