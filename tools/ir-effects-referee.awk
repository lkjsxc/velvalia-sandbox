# Compare effect-table roles with ownership observations from the production
# checker. The caller gives each run a private cache shared with table mutations.
BEGIN {
    table = ENVIRON["VELVALIA_REFEREE_TABLE"]
    work = ENVIRON["VELVALIA_REFEREE_WORK"]
    probe = work "/probe.vvair"
    cache_file = work "/observations"
    check = "\"$VELVALIA_REFEREE_COMPILER\" check \"$VELVALIA_REFEREE_WORK/probe.vvair\" --no-store 2>&1"
    compiler_id = ENVIRON["VELVALIA_REFEREE_COMPILER_ID"]
    if (length(compiler_id) != 64 || compiler_id !~ /^[0-9a-f]+$/) fatal("missing compiler digest")
    required_count = split(required, required_ops, ",")
    read_table()
    while ((getline row < cache_file) > 0) {
        split(row, saved, "\t")
        observations[saved[1]] = saved[2]
    }
    close(cache_file)
}

function read_table(    row, fields, pair, count, i, mnemonic, status) {
    while ((status = getline row < table) > 0) {
        sub(/^[[:space:]]+/, "", row)
        count = split(row, fields, /[[:space:]]+/)
        if (fields[1] != "op") continue
        mnemonic = fields[2]
        op_order[++op_count] = mnemonic
        arity[mnemonic] = count - 3
        for (i = 4; i <= count; i++) {
            split(fields[i], pair, ":")
            names[mnemonic, i - 3] = pair[1]
            roles[mnemonic, i - 3] = pair[2]
        }
    }
    close(table)
    if (status < 0) fatal("cannot read effect table " table)
}

function violation(message) {
    print message > "/dev/stderr"
    violations++
}

function fatal(message) {
    violation(message)
    fatal_error = 1
    exit 2
}

function state_at(point, slot,    key, i, row, location, diagnostic, first_error, state, status, result) {
    key = compiler_id ":" input ":" point ":" slot
    if (key in observations) return observations[key]

    for (i = 1; i <= line_count + 1; i++) {
        if (i == point) print "@9999:1 drop " slot > probe
        if (i <= line_count) print lines[i] > probe
    }
    if (close(probe) != 0) fatal("cannot write ownership probe " probe)
    checks++
    state = "live"
    # A successful drop can cause an error in a later instruction. Only the
    # first checker diagnostic determines whether the drop itself was refused.
    while ((status = (check | getline row)) > 0) {
        if (first_error || !match(row, /:[0-9]+:[0-9]+: E_[A-Z_]+/)) continue
        first_error = 1
        split(substr(row, RSTART + 1, RLENGTH - 1), location, /:[ ]*/)
        if ((location[1] == 9999 || location[1] == point) && location[2] == 1) {
            diagnostic = location[3]
            if (diagnostic == "E_MOVE") state = "dead"
            else if (diagnostic == "E_BORROW") state = "loaned"
            else state = "refused-" diagnostic
        } else if (location[3] != "E_MOVE" && location[3] != "E_BORROW") {
            state = "unexpected-" location[3]
        }
    }
    result = close(check)
    if (status < 0) fatal("cannot read ownership probe result for " key)
    if (result != 0 && !first_error) fatal("checker failed without an ownership probe diagnostic for " key)
    observations[key] = state
    return state
}

function consume_only(role, moving) {
    return role == "use" || role == "uses" || moving
}

function agrees(role, moving, before, after, mnemonic, projected) {
    if (before ~ /^(unexpected|refused)-/ || after ~ /^(unexpected|refused)-/) return 0
    if (role == "def") return before == "dead" && after == "live"
    if (consume_only(role, moving)) return after == "dead"
    if (role == "place-loan") return after != "dead" && (projected || after == "loaned")
    if (role == "place-write") {
        if (projected) return after != "loaned"
        if (mnemonic == "drop") return before != "dead" && after == "dead"
        if (mnemonic == "drop-if") return after == "dead"
        if (mnemonic == "assign") return after == "live"
        return before != "dead" && after == "live"
    }
    if (role == "observe" || role == "place-observe" || role ~ /^place-move-/)
        return before == after && after != "dead"
    fatal("unknown role " role)
}

function check_operands(index_in_file, mnemonic, words, words_count,
    i, field, name, role, first, last, cursor, slot, slots, field_at, projected,
    count, flags, keywords, moving, before, after, observed_count) {
    cursor = 3
    for (field = 1; field <= arity[mnemonic]; field++) {
        name = names[mnemonic, field]
        role = roles[mnemonic, field]
        first = cursor++
        if (role ~ /^flag-/) {
            split(role, keywords, "-")
            flags[name] = words[first] == keywords[2]
            continue
        }
        if (role == "imm") continue

        last = first
        if (field == arity[mnemonic] && (role == "uses" || role ~ /^place-/)) last = words_count
        for (i = first; i <= last; i++) {
            slot = words[i]
            slots[++observed_count] = slot
            field_at[observed_count] = field
            projected[observed_count] = role ~ /^place-/ && last > first
            count[slot]++
            if (role != "uses") break
        }
    }

    for (i = 1; i <= observed_count; i++) {
        slot = slots[i]
        if (slot !~ /^[0-9]+$/ || count[slot] != 1) continue
        field = field_at[i]
        role = roles[mnemonic, field]
        moving = role ~ /^place-move-/ && flags[substr(role, 12)]
        if (projected[i] && moving) {
            # Dropping the whole base cannot observe a partial move.
            role = "place-write"
            moving = 0
        }
        after = state_at(index_in_file + 1, slot)
        before = "-"
        if (!consume_only(role, moving) && role != "place-loan")
            before = state_at(index_in_file, slot)
        seen[mnemonic]++
        seen[mnemonic ":" names[mnemonic, field]]++
        total++
        if (!agrees(role, moving, before, after, mnemonic, projected[i]))
            violation(sprintf("%s:%d: %s %s:%s local %s observed %s -> %s",
                input, index_in_file, mnemonic, names[mnemonic, field], role, slot, before, after))
    }
}

function check_input(    i, j, words, words_count, mnemonic, live, here, depth,
    kind, entry, then_exit, break_exit, target) {
    for (i = 1; i <= line_count; i++) {
        if (lines[i] !~ /^@[^[:space:]]+[[:space:]]+[^[:space:]]/) {
            live = 1
            depth = 0
            continue
        }
        words_count = split(lines[i], words, /[[:space:]]+/)
        mnemonic = words[2]
        here = live
        if (mnemonic == "loop" || mnemonic == "if") {
            kind[++depth] = mnemonic
            entry[depth] = live
            break_exit[depth] = 0
            if (mnemonic == "loop") continue
        }
        if (mnemonic == "else") {
            kind[depth] = "else"
            then_exit[depth] = live
            live = entry[depth]
            continue
        }
        if (mnemonic == "end") {
            if (kind[depth] == "loop") live = break_exit[depth]
            else if (kind[depth] == "else") live = then_exit[depth] || live
            else live = entry[depth]
            depth--
            continue
        }
        if (mnemonic == "break" || mnemonic == "break-to") {
            target = mnemonic == "break" ? 0 : words[3] + 0
            for (j = depth; j > 0; j--) {
                if (kind[j] != "loop") continue
                if (target-- == 0) {
                    break_exit[j] = break_exit[j] || live
                    break
                }
            }
        }
        if (mnemonic ~ /^(return|break|continue|break-to|continue-to|trap)$/) {
            live = 0
            continue
        }
        if (!here) continue
        if (mnemonic in arity) check_operands(i, mnemonic, words, words_count)
        else violation(sprintf("%s:%d: %s has no table row", input, i, mnemonic))
    }
}

FNR == 1 {
    if (line_count) check_input()
    for (line in lines) delete lines[line]
    line_count = 0
    input = FILENAME
}

{ lines[++line_count] = $0 }

END {
    if (fatal_error) exit 2
    if (line_count) check_input()
    for (i = 1; i <= required_count; i++)
        if (!seen[required_ops[i]]) violation("required field " required_ops[i] " was not observed")
    for (key in observations) print key "\t" observations[key] > cache_file
    if (close(cache_file) != 0 && checks) fatal("cannot write ownership observation cache")

    printf "%s ir-effects roles: %d operand observations, %d checker runs, mnemonics",
        violations ? "refused" : "ok", total, checks
    for (i = 1; i <= op_count; i++)
        if (seen[op_order[i]]) printf " %s:%d", op_order[i], seen[op_order[i]]
    printf "\n"
    printf "fields observed:"
    for (i = 1; i <= op_count; i++)
        for (field = 1; field <= arity[op_order[i]]; field++) {
            name = op_order[i] ":" names[op_order[i], field]
            if (seen[name]) printf " %s", name
        }
    printf "\n"
    if (violations) exit 1
}
