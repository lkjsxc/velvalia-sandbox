#!/usr/bin/env bash
# Measurements for open claims staged from the current production source.
# Stdout is one TSV record consumed by beyond-census.sh.
set -euo pipefail

method=$1 compiler=$2 repo=$3 fixture=$4 work=$5
library=$repo/library
mkdir -p "$work"

residual_count() {
    local source=$1 entry=$2 report=$3
    "$compiler" residual "$source" --entry "$entry" --library-dir "$library" --no-store -o "$report"
    awk -F '\t' -v entry="$entry" '
        NR == 1 && $0 == ("residual entry \"" entry "\"") { selected = 1 }
        $1 == "function" && $3 == ("\"" entry "\"") { roots++ }
        $1 == "site" && $5 == "residual" { count++ }
        END { if (!selected || roots != 1) exit 1; print count + 0 }
    ' "$report"
}

total_on_untrusted_input() {
    cp "$repo/src/ir.vva" "$repo/src/ir_binary.vva" "$work"
    printf 'mod ir;\nmod ir_binary;\n' > "$work/main.vva"
    local decoder parser
    decoder=$(residual_count "$work/main.vva" ir_binary::read "$work/decoder.residual")
    parser=$(residual_count "$library/http_protocol.vva" parse_with_methods "$work/parser.residual")
    printf 'checked-report\tallocation-and-stack-excluded\tread=%s,parse_with_methods=%s\n' "$decoder" "$parser"
}

verify_frame() {
    local stem=$1 engine result
    "$compiler" ir "$work/$stem/main.vva" --library-dir "$library" --no-store -o "$work/$stem.vvair"
    for engine in native interpreter; do
        result=$("$compiler" run "$work/$stem/main.vva" --entry http_server::frame_probe \
            --library-dir "$library" --no-store --engine "$engine" --grant "root=$work/root")
        [[ $result == true ]] || { printf 'write-frame %s %s: %s\n' "$stem" "$engine" "$result" >&2; return 1; }
    done
    awk -f "$fixture/writes.awk" "$work/$stem.vvair" ||
        { printf 'write-frame %s: expected checked forwarding edges and receiver writes\n' "$stem" >&2; return 1; }
}

write_frame() {
    local right_writes twin_writes body forwarded twin_body twin
    mkdir -p "$work/right" "$work/twin" "$work/root"
    touch "$work/root/file"
    cp "$library/http_protocol.vva" "$library/http_policy.vva" "$work/right"
    printf 'mod http_protocol;\nmod http_policy;\nmod http_server;\n' > "$work/right/main.vva"
    cat "$library/http_server.vva" "$fixture/probe.vva" > "$work/right/http_server.vva"
    cp -R "$work/right/." "$work/twin/"
    cat "$library/http_server.vva" > "$work/twin/http_server.vva"
    sed -f "$fixture/write-restore.sed" "$fixture/probe.vva" >> "$work/twin/http_server.vva"
    right_writes=$(verify_frame right)
    twin_writes=$(verify_frame twin)
    IFS=, read -r body forwarded <<< "$right_writes"
    IFS=, read -r twin_body twin <<< "$twin_writes"
    [[ -n $body && -n $twin && $body == "$twin_body" ]] || return 1
    printf 'native+interpreter\twrite-restore=accepted:same-result\tunproved=1,body_outside=%s,forwarded_outside=%s,twin_outside=%s\n' \
        "$body" "$forwarded" "$twin"
}

http_rejection() {
    local engine native result
    for engine in native interpreter; do
        result=$("$compiler" run "$fixture/probe.vva" --library-dir "$library" --no-store \
            --engine "$engine" --grant out)
        if [[ $engine == native ]]; then native=$result; fi
        if [[ ! $result =~ ^family=[0-9]+,flagged=[0-9]+,precedence=[0-9]+$ || $result != "$native" ]]; then
            printf 'HTTP rejection %s: invalid or differing observation: %s\n' "$engine" "$result" >&2
            return 1
        fi
    done
    printf 'native+interpreter\tsecond-field=flagged:long-name=flagged\tunproved=1,%s\n' "$native"
}

case "$method" in
    total-on-untrusted-input) total_on_untrusted_input ;;
    write-frame) write_frame ;;
    http-rejection) http_rejection ;;
    *) printf 'beyond-census: unknown measurement %s\n' "$method" >&2; exit 2 ;;
esac
