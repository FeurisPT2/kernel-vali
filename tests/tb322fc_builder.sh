#!/bin/sh
# Offline tests of BUILD_INFO metadata handling. No Android device required.
set -eu
cd "$(dirname "$0")/../src"
parse() {
    awk -v release=6.6-test -f ./builder.awk
}
report() {
    printf '%s\n' '- **Kernel Release**: `6.6-test`'
    printf -- '- **Root Implementation**: `sukisu-nova` (`https://example.invalid/private` @ `%s`)\n' "$1"
    printf '%s\n' '## Upstream Commits' '- **Root Repo**: `abcdef1`' '- **Kernel Source**: `1234567`' \
        '- **Baseband-guard**: `badbeef`' '## Companion Packages' '- **Root Repo**: `789abcd`'
}
for ref in builtin builtin-new private/override unknown; do
    result=$(report "$ref" | parse)
    case "$result" in *private*|*badbeef*|*789abcd*) exit 1 ;; esac
    printf '%s\n' "$result" | grep -q 'build_root_commit=abcdef1'
    printf '%s\n' "$result" | grep -q 'build_kernel_commit=1234567'
    case "$ref" in
        unknown) case "$result" in *build_root_ref=*) exit 1 ;; esac ;;
        private/*) printf '%s\n' "$result" | grep -q 'build_root_ref=custom' ;;
        *) printf '%s\n' "$result" | grep -Eq "build_root_ref=$ref( |$)" ;;
    esac
done
result=$(printf '%s\n' '- **Kernel Release**: `6.6-test`' '- **Root Implementation**: `sukisu-nova`' | parse)
case "$result" in *build_root_ref=*) exit 1 ;; esac
test "$(report builtin-new | awk -v release=other -f ./builder.awk)" = builder_status=mismatch
test "$(printf '%s\n' '- **Root Implementation**: `sukisu-nova`' | parse)" = builder_status=invalid
echo 'PASS: old, new, custom and missing references, URL privacy, version mismatch'
