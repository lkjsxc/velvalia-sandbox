#!/usr/bin/env bash
set -euo pipefail
if [[ $# -lt 3 || $# -gt 4 || ! $2 =~ ^[0-9]+$ || ! $3 =~ ^[0-9]+$ ||
      ($# == 4 && $4 != --probe-elf) ]]; then
    echo "usage: $0 CHECKED_IR CALLER_INDEX NAME_LOOP_INITIALIZER_PC [--probe-elf]" >&2
    exit 2
fi
ir=$(realpath "$1")
caller=$2
init=$3
lean=$(command -v "${LEAN:-lean}")
cd "$(dirname "$0")/.."
compiler=${VELVALIA_COMPILER:-target/velvalia}
mkdir -p target
work=$(mktemp -d "$PWD/target/http-name-control.XXXXXX")
export LEAN_PATH=$work
cp -- "$ir" "$work/input.vvair"

"$compiler" check "$work/input.vvair" --no-store
modules=(
    Scalar Native Input HttpOperandRoles Bundle StructuredControl SplitPartitions
    SpatialPaths VecFieldLoan ControlMap HttpNameControl HttpNameOperands HttpBytePaths
    HttpFramingPaths HttpRejection HttpFraming HttpNameStep HttpFramingRun
    HttpRequestSteps HttpRequestPaths HttpMethodCompare HttpRequestLine
    HttpMethodProgress HttpFieldTree HttpFieldInstructions HttpConnectionRun
    HttpClassifier HttpFieldCallees HttpFieldCompare HttpConnectionPaths
    HttpFieldDispatch HttpFieldExits HttpDropLayouts HttpOwnerCertificate
    HttpPrefixOwners HttpOptionObservers HttpCounterSites HttpOwnedTextPaths
    HttpOwnedTextCaller HttpDecimal HttpDecimalTrace HttpDecimalPaths HttpAuthority
    HttpAuthorityTotal HttpAuthorityPaths HttpFieldValue HttpMethodPaths
    HttpFieldValuePaths HttpFieldComposition HttpOwnedTextRun HttpEarlierFieldRun
    HttpHeaderIteration HttpHeaderPaths HttpRequestEntryMachine HttpRequestEntry
)
for module in "${modules[@]}"; do
    "$lean" -DwarningAsError=true -o "$work/$module.olean" "formal/$module.lean"
done
sha256sum "$work/input.vvair"
printf 'name-loop control audit for function %s instruction %s\n' "$caller" "$init"
"$lean" -DwarningAsError=true --run formal/AuditHttpNameControl.lean "$work/input.vvair" "$caller" "$init"

# Literal changes preserve the original control graph. Ordinary admission must
# still succeed before the operand audit can count a refusal.
reject_literal() {
    local label=$1 pc=$2 before=$3 after=$4
    local reason=${5:-field-to-name operands or error cleanup refused}
    local target=${6:-$caller}
    local changed="$work/$label.vvair"
    awk -v caller="$target" -v pc="$pc" -v before="$before" -v after="$after" '
        BEGIN { fn = -1 }
        /^fn / { fn++; insn = 0 }
        fn == caller && /^@/ {
            if (insn++ == pc && NF == 4 && $2 == "int" && $4 == before) {
                $4 = after
                changes++
            }
        }
        { print }
        END { if (changes != 1) exit 1 }
    ' "$work/input.vvair" > "$changed"
    "$compiler" check "$changed" --no-store
    if "$lean" --run formal/AuditHttpNameControl.lean "$changed" "$caller" "$init" \
            > "$work/$label.log" 2>&1; then
        echo "unexpected operand audit success for $label" >&2
        return 1
    fi
    grep -F "$reason" "$work/$label.log" >/dev/null
    printf 'rejected %s at instruction %s\n' "$label" "$pc"
}
reject_literal delimiter "$((10#$init - 56))" 58 61
reject_literal status "$((10#$init + 19))" 400 422
reject_literal target-limit 175 127 126 'request byte guard paths refused'

callee_at() {
    awk -v caller="$caller" -v pc="$1" '
        BEGIN { fn = -1 }
        /^fn / { fn++; insn = 0 }
        fn == caller && /^@/ && insn++ == pc && $2 == "call" { print $4; found++ }
        END { if (found != 1) exit 1 }
    ' "$work/input.vvair"
}

# Keep the caller and both helper signatures intact. Reverse only the two
# shared byte views in the selected helper's first successful construction.
reject_views() {
    local label=$1 pc=$2 message=$3 target changed
    changed="$work/$label.vvair"
    target=$(callee_at "$pc")
    awk -v target="$target" '
        BEGIN { fn = -1 }
        /^fn / { fn++ }
        fn == target && /^@/ && $2 == "struct" && !changed {
            tmp = $4; $4 = $5; $5 = tmp; changed = 1
        }
        { print }
        END { if (!changed) exit 1 }
    ' "$work/input.vvair" > "$changed"
    "$compiler" check "$changed" --no-store
    if "$lean" --run formal/AuditHttpNameControl.lean "$changed" "$caller" "$init" \
            > "$work/$label.log" 2>&1; then
        echo "unexpected framing audit success for $label" >&2
        return 1
    fi
    grep -F "$message" "$work/$label.log" >/dev/null
    printf 'rejected reversed views at caller %s instruction %s callee %s\n' "$caller" "$pc" "$target"
}
reject_views split-views "$((10#$init - 55))" 'selected first-delimiter path refused'
reject_views crlf-views "$((10#$init - 154))" 'selected CRLF path refused'

# Preserve admission and change the allowlist backedge to reuse its old cursor.
allow=$(callee_at 385)
awk -v allow="$allow" '
    BEGIN { fn = -1 }
    /^fn / { fn++; pc = 0 }
    fn == allow && /^@/ {
        if (pc == 4 && $2 == "assign") start = $4
        if (pc == 12 && $2 == "assign") nextCursor = $4
        if (pc == 56 && $2 == "read" && $4 == "copy" && $5 == nextCursor && start != nextCursor) {
            copied = $3; $5 = start; changed++
        }
        if (pc == 57 && $2 == "assign" && $3 == copied && $4 == start) update++
        pc++
    }
    { print }
    END { if (changed != 1 || update != 1) exit 1 }
' "$work/input.vvair" > "$work/old-start.vvair"
"$compiler" check "$work/old-start.vvair" --no-store
if "$lean" --run formal/AuditHttpNameControl.lean "$work/old-start.vvair" "$caller" "$init" \
        > "$work/old-start.log" 2>&1; then
    echo 'unexpected audit success for reused method cursor' >&2
    exit 1
fi
grep -F 'method search operands or backedge refused' "$work/old-start.log" >/dev/null
printf 'rejected reused method cursor in callee %s at instruction 56\n' "$allow"

# The validator's stricter lower bound would reject a space inside a field value.
reject_literal field-value 18 32 33 'field value path refused' "$(callee_at 635)"

"$lean" -DwarningAsError=true --run formal/AuditHttpRequestEntry.lean "$work/input.vvair" "$caller"
python3 formal/http-request-entry-controls.py "$work/input.vvair" "$caller" "$work" "$compiler" "$lean"

# The scalar kernel witness reads the target from this same immutable copy.
bash formal/check-http-classifier.sh "$work/input.vvair" "$caller" "$((10#$init + 15))"

if [[ ${4:-} == --probe-elf ]]; then
    for specimen in input status; do
        "$compiler" build "$work/$specimen.vvair" --entry probe --grant out --no-opt \
            --no-store -o "$work/$specimen.elf"
    done
    python3 formal/http-name-status-bytes.py "$work/input.elf" "$work/status.elf"
    sha256sum "$work/input.elf" "$work/status.elf"
fi
