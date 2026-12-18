#!/usr/bin/env bash
# A single manifest drives both validation and the hosted matrix. Enumerate the
# real declarations with inert step functions; do not parse shell source text.
gate_inventory() (
    check_binary=target/velvalia
    check_reuse=()
    shared_step() { printf 'shared %s\n' "$1"; }
    serial_step() { printf 'suite %s\n' "$1"; }
    parallel_step() { printf 'suite %s\n' "$2"; }
    gate_before_bootstrap
    gate_prepare
    gate_parallel_suites
    gate_after_parallel
)
gate_plan_error() {
    printf 'FAIL gate partition: %s\n' "$*" >&2
    return 1
}
gate_same_shard() {
    local first=$1 name
    shift
    for name in "$@"; do
        if [[ ! -v gate_owner[$first] || ! -v gate_owner[$name] ||
              ${gate_owner[$first]} != "${gate_owner[$name]}" ]]; then
            gate_plan_error "$first and $name must share a runner"
            return 1
        fi
    done
}
gate_plan() {
    local manifest=$1 line kind name shard
    local -a fields
    local -A expected=()
    declare -ga gate_shards=()
    declare -gA gate_owner=() gate_known_shards=()
    gate_declared=$(gate_inventory) || return 1
    while read -r kind name; do
        if [[ ! $name =~ ^[a-z][a-z0-9-]*$ || -v expected[$name] ||
              ( $kind != shared && $kind != suite ) ]]; then
            gate_plan_error "invalid or repeated declaration: $kind $name"
            return 1
        fi
        expected[$name]=$kind
    done <<< "$gate_declared"
    while IFS= read -r line || [[ -n $line ]]; do
        read -ra fields <<< "$line"
        if (( ${#fields[@]} == 0 )) || [[ ${fields[0]} == \#* ]]; then continue; fi
        shard=${fields[0]}
        if [[ ! $shard =~ ^[a-z][a-z0-9-]*$ || -v gate_known_shards[$shard] ]] ||
           (( ${#fields[@]} < 2 )); then
            gate_plan_error "invalid, empty or repeated shard: $shard"
            return 1
        fi
        gate_known_shards[$shard]=1
        gate_shards+=("$shard")
        for name in "${fields[@]:1}"; do
            if [[ ! $name =~ ^[a-z][a-z0-9-]*$ || ${expected[$name]:-} != suite ||
                  -v gate_owner[$name] ]]; then
                gate_plan_error "unknown, shared or repeated suite: $name"
                return 1
            fi
            gate_owner[$name]=$shard
        done
    done < "$manifest"
    for name in "${!expected[@]}"; do
        if [[ ${expected[$name]} == suite && ! -v gate_owner[$name] ]]; then
            gate_plan_error "missing suite: $name"
            return 1
        fi
    done
    # Preparation and every consumer must see the same compiler and artifacts.
    gate_same_shard tool-build toolchain world || return 1
    gate_same_shard closed-build closed-semantics closed-proof-attacks semantic-structure semantic-host || return 1
    gate_same_shard generate generated || return 1
    # Keep the original six-scope / 131-control audit intact.
    gate_same_shard macro-origins-native macro-origins-expression macro-origins-statement macro-origins-type-fragment-lexical || return 1
}
gate_selected() {
    [[ -z $gate_shard || ${gate_owner[$1]} == "$gate_shard" ]]
}
gate_matrix() {
    local shard separator=
    printf '{"shard":['
    for shard in "${gate_shards[@]}"; do
        printf '%s"%s"' "$separator" "$shard"
        separator=,
    done
    printf ']}\n'
}
gate_list() {
    local kind name
    while read -r kind name; do
        if [[ $kind == shared ]] || gate_selected "$name"; then
            printf '%s %s\n' "$kind" "$name"
        fi
    done <<< "$gate_declared"
}
