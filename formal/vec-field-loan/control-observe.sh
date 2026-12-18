#!/usr/bin/env bash
# Replay the production map builders on opcode projections of the raw fixtures.
set -euo pipefail
compiler=$1
out=$2
fixtures=formal/vec-field-loan
flow=src/check/kernel/spec_flow.vva

extract_builder() {
    awk -v signature="$1" '
        index($0, signature) == 1 {
            if (found) exit 1
            found = copying = 1
            sub(/^pub\([^)]*\) /, "")
        }
        copying { print }
        copying && /^}$/ { copying = 0 }
        END { if (!found || copying) exit 1 }
    ' "$2"
}

emit_body() {
    printf '    out.write(b"%s\\n");\n    show(&mut out, vec![\n' "$1"
    awk -v name="\"$3\"" '
        function operation(op, operand) {
            if (op ~ /^(if|return|break-to|continue-to)$/ && operand !~ /^[0-9]+$/) exit 1
            if (op == "if") return "If { condition: " operand "usize }"
            if (op == "return") return "Return { src: " operand "usize }"
            if (op == "break-to") return "BreakTo { depth: " operand "usize }"
            if (op == "continue-to") return "ContinueTo { depth: " operand "usize }"
            if (op ~ /^(else|end|loop|break|continue)$/) return toupper(substr(op, 1, 1)) substr(op, 2)
            if (op == "trap") return "Trap { message: \"trap\".to_string() }"
            return "Plain"
        }
        $1 == "fn" && $2 == name {
            if (found) exit 1
            found = body = 1
        }
        body && /^@/ {
            print "        Instruction { op: Op::" operation($2, $3) " },"
            rows++
        }
        body && /^endfn$/ { body = 0 }
        END { if (!found || body || !rows) exit 1 }
    ' "$2"
    printf '    ]);\n'
}

source=$out/control-observer.vva
binary=$out/control-observer.elf
{
    cat "$fixtures/control-observe.vva"
    awk '
        frame {
            if ($0 !~ /^struct Frame /) exit 1
            print
            frame = 0
        }
        /^pub\(super\) enum Edge / {
            if (found || previous !~ /^#\[derive/) exit 1
            print previous
            sub(/^pub\(super\) /, "")
            print
            found = frame = 1
        }
        { previous = $0 }
        END { if (!found || frame) exit 1 }
    ' "$flow"
    extract_builder 'pub(super) fn edges(' "$flow"
    extract_builder 'pub(crate) fn control_jumps(' src/interpreter.vva
    printf 'pub fn main(mut world: World) {\n    let mut out = world.stdout();\n'
    emit_body push "$out/Push.vvair" record
    emit_body incoming "$out/Incoming.vvair" record
    emit_body targeted "$out/TargetedLoop.vvair" probe
    emit_body sentinel "$fixtures/control-sentinel.vvair" probe
    printf '}\n'
} > "$source"
"$compiler" build "$source" --no-opt --no-store -o "$binary"
"$binary" > "$out/control-maps.txt"

awk '
    BEGIN {
        print "import ControlMap\n\nnamespace ControlObservations\n"
        sections = split("push incoming targeted sentinel", names, " ")
    }
    !label && section < sections && $0 == names[section + 1] {
        label = $0
        next
    }
    label && count && $0 == "done" {
        printf "def %sEdges : List ControlMap.CheckerEdge := [%s]\n", label, edges
        printf "def %sJumps : List (Option Nat) := [%s]\n", label, jumps
        label = edges = jumps = ""
        count = 0
        section++
        next
    }
    label && NF == 2 && $1 ~ /^((next|stop)|(branch|jump|reset):[0-9]+)$/ && $2 ~ /^(-|[0-9]+)$/ {
        split($1, edge, ":")
        separator = count ? ", " : ""
        edges = edges separator "." edge[1]
        if (edge[2] != "") edges = edges " " edge[2]
        jumps = jumps separator ($2 == "-" ? "none" : "some " $2)
        count++
        next
    }
    {
        print "invalid control observer output at line " NR > "/dev/stderr"
        exit 1
    }
    END {
        if (section != sections || label) exit 1
        print "\nend ControlObservations"
    }
' "$out/control-maps.txt" > "$out/ControlObservations.lean"
