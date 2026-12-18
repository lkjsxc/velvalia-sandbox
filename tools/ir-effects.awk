# Read the Op declaration and effect table completely before emitting either
# projection. Array keys identify declarations, mnemonics, and their fields.

function fail(message) {
    print "ir-effects: " message > "/dev/stderr"
    failed = 1
    exit 1
}

function trim(value) {
    sub(/^[[:space:]]+/, "", value)
    sub(/[[:space:]]+$/, "", value)
    return value
}

FILENAME == ARGV[1] {
    if ($0 ~ /^pub enum Op[[:space:]]*\{[[:space:]]*$/) {
        if (enum_state) fail("src/ir.vva: duplicate pub enum Op")
        enum_state = 1
    } else if (enum_state == 1) {
        if ($0 ~ /^\}[[:space:]]*$/) {
            enum_state = 2
        } else {
            sub(/\/\/.*/, "")
            enum_body = enum_body " " $0
        }
    }
    next
}

# Parse a flat enum declaration. Unsupported field syntax fails closed.
function parse_enum(body,    variant, fields, count, items, i, field) {
    body = trim(body)
    while (body != "") {
        if (!match(body, /^[A-Z][A-Za-z0-9_]*/))
            fail("src/ir.vva: invalid Op variant near " body)
        variant = substr(body, 1, RLENGTH)
        if (variant in declared) fail("src/ir.vva: duplicate Op variant " variant)
        declared[variant] = 1
        enum_order[++enum_count] = variant
        body = trim(substr(body, RLENGTH + 1))
        if (substr(body, 1, 1) == "{") {
            record[variant] = 1
            if (!match(body, /^\{[^{}]*\}/))
                fail("src/ir.vva: invalid " variant " fields")
            fields = trim(substr(body, 2, RLENGTH - 2))
            body = trim(substr(body, RLENGTH + 1))
            sub(/,$/, "", fields)
            count = split(fields, items, ",")
            for (i = 1; i <= count; i++) {
                fields = trim(items[i])
                if (fields !~ /^[a-z_][a-z_0-9]*[[:space:]]*:[[:space:]]*[A-Za-z_][A-Za-z_0-9]*(<[A-Za-z_][A-Za-z_0-9]*>)?$/)
                    fail("src/ir.vva: invalid " variant " field " fields)
                field = fields
                sub(/[[:space:]]*:.*/, "", field)
                if ((variant, field) in declared_field)
                    fail("src/ir.vva: duplicate " variant "." field)
                declared_field[variant, field] = 1
                declared_fields[variant]++
            }
        }
        if (substr(body, 1, 1) != ",")
            fail("src/ir.vva: missing comma after " variant)
        body = trim(substr(body, 2))
    }
}

function is_local(role) {
    return role == "def" || role == "use" || role == "observe"
}

function valid_role(role) {
    return is_local(role) || role == "uses" || role == "imm" ||
        role ~ /^place-(observe|write|loan)$/ || role ~ /^flag-[a-z]+-[a-z]+$/ ||
        role ~ /^place-move-[a-z_][a-z_0-9]*$/
}

function flag_field(role) {
    return substr(role, length("place-move-") + 1)
}

function table_op(    mnemonic, variant, i, item, field, role, flag) {
    if (NF < 3) fail("table line " FNR ": op needs a mnemonic and a variant")
    mnemonic = $2
    variant = $3
    if (mnemonic in op_variant) fail("table line " FNR ": duplicate mnemonic " mnemonic)
    op_variant[mnemonic] = variant
    merged[variant] = 1
    for (i = 4; i <= NF; i++) {
        item = $i
        field = item
        sub(/:.*/, "", field)
        role = substr(item, length(field) + 2)
        if (field !~ /^[a-z_][a-z_0-9]*$/ || !valid_role(role))
            fail("table line " FNR ": bad field " item)
        if ((mnemonic, field) in op_role)
            fail("table line " FNR ": duplicate field " field)
        op_field[mnemonic, ++op_fields[mnemonic]] = field
        op_role[mnemonic, field] = role
        if (!((variant, field) in variant_role)) {
            variant_field[variant, ++variant_fields[variant]] = field
            variant_role[variant, field] = role
        } else if (variant_role[variant, field] != role) {
            fail("table line " FNR ": " variant "." field " has two roles")
        }
    }
    for (i = 1; i <= op_fields[mnemonic]; i++) {
        field = op_field[mnemonic, i]
        role = op_role[mnemonic, field]
        if (role ~ /^place-move-/) {
            flag = flag_field(role)
            if (op_role[mnemonic, flag] !~ /^flag-/)
                fail("table line " FNR ": " role " names no flag field")
        }
    }
}

/^[[:space:]]*(#|$)/ { next }
$1 == "op" { table_op(); next }
$1 == "lean" { lean_rows[++lean_count] = FNR; lean_row[FNR] = $0; next }
{ fail("table line " FNR ": unknown row kind " $1) }

function check_variants(    variant, i, field) {
    for (variant in merged) {
        if (!(variant in declared)) fail("variant " variant " is not in ir::Op")
        if (variant_fields[variant] != declared_fields[variant])
            fail(variant " fields differ from ir::Op")
        for (i = 1; i <= variant_fields[variant]; i++) {
            field = variant_field[variant, i]
            if (!((variant, field) in declared_field))
                fail(variant "." field " is not a field in ir::Op")
        }
    }
    for (i = 1; i <= enum_count; i++) {
        variant = enum_order[i]
        if (!(variant in merged)) fail("ir::Op variant without effects: " variant)
    }
}

function kills_local(role) {
    return role == "def" || role == "use"
}

function kills_place(role) {
    return role == "place-write" || role == "place-loan"
}

function join(left, right) {
    return left == "" ? right : left ", " right
}

function kernel_arm(variant,    i, field, role, flag, kill, count, steps, uses, bound, pattern, slots) {
    for (i = 1; i <= variant_fields[variant]; i++) {
        field = variant_field[variant, i]
        role = variant_role[variant, field]
        kill = ""
        if (kills_local(role)) {
            kill = "state.kill(eligible, *" field ");"
        } else if (role == "uses") {
            kill = "state.consume(eligible, " field ");"
        } else if (kills_place(role)) {
            kill = "state.kill(eligible, " field ".local);"
        } else if (role ~ /^place-move-/) {
            flag = flag_field(role)
            uses[flag] = 1
            kill = "if *" flag " { state.kill(eligible, " field ".local); }"
        }
        if (kill != "") {
            uses[field] = 1
            steps[++count] = kill
        }
    }
    pattern = "Op::" variant
    if (record[variant]) {
        for (i = 1; i <= variant_fields[variant]; i++) {
            field = variant_field[variant, i]
            if (field in uses) {
                bound = join(bound, field)
                slots++
            }
        }
        if (slots < variant_fields[variant]) bound = join(bound, "..")
        pattern = pattern " { " bound " }"
    }
    if (!count) {
        print "        " pattern " => {}" > kernel
    } else if (count == 1 && steps[1] !~ /^if /) {
        print "        " pattern " => " substr(steps[1], 1, length(steps[1]) - 1) "," > kernel
    } else {
        print "        " pattern " => {" > kernel
        for (i = 1; i <= count; i++) print "            " steps[i] > kernel
        print "        }" > kernel
    }
}

function write_kernel(    i) {
    print "//! Generated by tools/ir-effects.sh from tools/ir-effects.table. Do not edit." > kernel
    print "//! Every local an operation initializes, consumes, overwrites, moves or" > kernel
    print "//! loans loses its checker-private scalar facts. Invalidation is a set" > kernel
    print "//! operation, so the arm order carries no meaning." > kernel
    print "use crate::ir::Op;" > kernel
    print "use super::State;" > kernel
    print "" > kernel
    print "pub(super) fn invalidate(state: &mut State, eligible: &[bool], op: &Op) {" > kernel
    print "    match op {" > kernel
    for (i = 1; i <= enum_count; i++) kernel_arm(enum_order[i])
    print "    }" > kernel
    print "}" > kernel
}

function lean_string(value,    i, char, quoted) {
    quoted = "\""
    for (i = 1; i <= length(value); i++) {
        char = substr(value, i, 1)
        if (char == "\\" || char == "\"") quoted = quoted "\\"
        quoted = quoted char
    }
    return quoted "\""
}

function lean_name(field) {
    if (field == "end") return "stop"
    if (field == "from") return "source"
    if (field == "at") return "position"
    return field
}

function lean_arm(line, row,    where, words, count, mnemonic, constraints, i, item, field,
                  flow, dst, src, role, value, flag, yes_no, literal, binding, width,
                  variables, invalidated, writes, n_writes, names, result, pattern) {
    where = "table line " line ": "
    count = split(trim(row), words, /[[:space:]]+/)
    mnemonic = words[2]
    if (!(mnemonic in op_variant)) fail(where "no op " mnemonic)
    for (i = 3; i <= count && words[i] != "->"; i++) {
        item = words[i]
        if (!match(item, /^[a-z_][a-z_0-9]*=/)) fail(where "bad constraint " item)
        field = substr(item, 1, RLENGTH - 1)
        if (field in constraints) fail(where "duplicate constraint " field)
        if (!((mnemonic, field) in op_role)) fail(where "unknown field " field)
        constraints[field] = substr(item, RLENGTH + 1)
    }
    if (i >= count) fail(where "lean row needs -> FLOW")
    flow = words[i + 1]
    dst = words[i + 2]
    src = words[i + 3]
    if (flow == "forget" ? count != i + 1 : (flow != "copy" && flow != "move") || count != i + 3)
        fail(where "bad flow " flow)

    literal[++width] = lean_string(mnemonic)
    for (i = 1; i <= op_fields[mnemonic]; i++) {
        field = op_field[mnemonic, i]
        role = op_role[mnemonic, field]
        value = field in constraints ? constraints[field] : ""
        if (is_local(role)) {
            if (field in constraints) fail(where "local " field " cannot be constrained")
            binding[++width] = field
            variables[field] = 1
        } else if (role == "uses") {
            fail(where "operand lists are outside the Lean decoder")
        } else if (role == "imm") {
            literal[++width] = field in constraints ? lean_string(value) : "_"
        } else if (role ~ /^flag-/) {
            split(role, yes_no, "-")
            if (value != yes_no[2] && value != yes_no[3])
                fail(where "flag " field " must be " yes_no[2] " or " yes_no[3])
            literal[++width] = lean_string(value)
        } else {
            if (value != "whole" && value != "deref")
                fail(where "place " field " must be whole or deref")
            binding[++width] = field
            if (value == "deref") literal[++width] = lean_string("deref")
            variables[field] = 1
        }

        if (role ~ /^place-move-/) {
            flag = flag_field(role)
            split(op_role[mnemonic, flag], yes_no, "-")
        }
        if (kills_local(role) || kills_place(role) || (role ~ /^place-move-/ && constraints[flag] == yes_no[2])) {
            invalidated[field] = 1
            writes[++n_writes] = field
        }
    }

    if (flow == "forget") {
        for (i = 1; i <= n_writes; i++) {
            field = writes[i]
            names = join(names, "← token " lean_name(field))
        }
        result = "return .forget [" names "]"
    } else {
        if (!(dst in variables) || !(src in variables)) fail(where "bad flow " flow " " dst " " src)
        if (!(dst in invalidated) ||
            (flow == "copy" && n_writes != 1) ||
            (flow == "move" && (n_writes != 2 || dst == src || !(src in invalidated))))
            fail(where flow " and the kernel invalidate different locals")
        result = "return ." flow " (← token " lean_name(dst) ") (← token " lean_name(src) ")"
    }

    for (i = 1; i <= width; i++) {
        field = binding[i]
        if (i in literal) item = literal[i]
        else if (field in invalidated || field == src) item = lean_name(field)
        else item = "_"
        pattern = join(pattern, item)
    }
    print "  | [" pattern "] =>" > lean
    print "      " result > lean
}

function write_lean(    i, line) {
    print "-- Generated by tools/ir-effects.sh from tools/ir-effects.table. Do not edit." > lean
    print "import Input" > lean
    print "" > lean
    print "/-! The bounded-loop fragment's transfer decoder. Each admitted row forgets" > lean
    print "exactly the locals the kernel's generated scalar-fact invalidation forgets;" > lean
    print "unprojected copies and moves also carry the value. Other rows refuse. -/" > lean
    print "namespace Vva.Bounds" > lean
    print "open Input" > lean
    print "" > lean
    print "inductive Transfer where" > lean
    print "  | copy (dst src : Nat)" > lean
    print "  | move (dst src : Nat)" > lean
    print "  | forget (writes : List Nat)" > lean
    print "  deriving Repr, DecidableEq" > lean
    print "" > lean
    print "private def token (s : String) := decimal s.toList" > lean
    print "" > lean
    print "def transfer : List String → Option Transfer" > lean
    for (i = 1; i <= lean_count; i++) {
        line = lean_rows[i]
        lean_arm(line, lean_row[line])
    }
    print "  | _ => none" > lean
    print "" > lean
    print "end Vva.Bounds" > lean
}

END {
    if (failed) exit 1
    if (enum_state != 2) fail("src/ir.vva: pub enum Op not found or unterminated")
    parse_enum(enum_body)
    check_variants()
    write_kernel()
    write_lean()
}
