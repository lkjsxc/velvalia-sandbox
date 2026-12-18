# Model loan footprints and array slots in straight-line checked IR. Probe the
# production checker with the same places and compare its first diagnostics.
BEGIN {
    table = ENVIRON["VELVALIA_LOAN_TABLE"]
    work = ENVIRON["VELVALIA_LOAN_WORK"]
    probe_file = work "/probe.vvair"
    check = "\"$VELVALIA_LOAN_COMPILER\" check \"$VELVALIA_LOAN_WORK/probe.vvair\" --no-store 2>&1"
    while ((status = getline row < table) > 0) {
        size = split(row, words)
        if (words[1] != "op") continue
        mnemonic = words[2]
        arity[mnemonic] = size - 3
        for (i = 4; i <= size; i++) {
            split(words[i], field, ":")
            names[mnemonic, i - 3] = field[1]
            roles[mnemonic, i - 3] = field[2]
        }
    }
    if (status < 0) fatal("cannot read " table)
    close(table)
    ablation_count = split(ablations, ablation_names, ",")
    for (i = 1; i <= ablation_count; i++) {
        if (ablation_names[i] !~ /^(holder-scope|deref-chain|reference-crossing|shared-shared|field-split|dynamic-index|pair-carries|slot-moves|exact-slot|slot-bounds)$/)
            fatal("unknown model control " ablation_names[i])
    }
}

function fatal(message) {
    print message > "/dev/stderr"
    failed = 1
    exit 2
}

# Use the exact generated variant as the cache key. Model controls cannot
# influence an observation, and different variants cannot share one.
function observe(point, declarations, instructions, replacing, destination, new_type,
                 key, line, row, first, status, result) {
    key = FILENAME SUBSEP instruction_row[point] SUBSEP declarations SUBSEP instructions SUBSEP \
        replacing SUBSEP destination SUBSEP new_type SUBSEP extra_types
    if (key in observations) return observations[key]
    for (line = 1; line <= line_count; line++) {
        row = lines[line]
        if (replacing && new_type != "" && line == local_row[destination])
            sub(/" [0-9]+ /, "\" " new_type " ", row)
        if (line == instruction_row[point]) {
            printf "%s", instructions > probe_file
            if (replacing) continue
        }
        print row > probe_file
        if (line == type_end) printf "%s", extra_types > probe_file
        if (line == local_end) printf "%s", declarations > probe_file
    }
    if (close(probe_file) != 0) fatal("cannot write " probe_file)
    checks++
    while ((status = (check | getline row)) > 0) {
        if (first || !match(row, /:[0-9]+:[0-9]+: E_[A-Z_]+/)) continue
        first = substr(row, RSTART, RLENGTH)
    }
    result = close(check)
    if (status < 0 || (result != 0 && first == ""))
        fatal("checker failed without a probe diagnostic at " FILENAME ":" instruction_row[point])
    if (first == "") first = "ok"
    else if (first ~ /^:9999:1: /) sub(/^:9999:1: /, "", first)
    else {
        sub(/^:[0-9]+:[0-9]+: /, "", first)
        first = "elsewhere-" first
    }
    observations[key] = first
    return first
}

function compare(kind, point, wanted, observed, description, relaxed) {
    rows[kind]++
    if (relaxed && observed ~ /^elsewhere-E_(MOVE|BORROW)$/) observed = "ok"
    if (wanted == observed) return
    disagreements++
    if (ablation == "")
        print FILENAME ":" instruction_row[point] ": " kind " " description \
            ": model " wanted ", checker " observed > "/dev/stderr"
}

function add_type(definition,    fields, count, i, type) {
    count = split(definition, fields)
    type = type_count++
    for (i = 1; i <= count; i++) shape[type, i] = fields[i]
    shape_size[type] = count
    if (fields[1] == "ref") ref_id[fields[2], fields[3]] = type
    if (usize_type == "" && definition == "int 64 unsigned") usize_type = type
    return type
}

function ref_type(mode, target,    type) {
    if ((mode SUBSEP target) in ref_id) return ref_id[mode, target]
    type = add_type("ref " mode " " target)
    extra_types = extra_types "type \"$probe" type "\" ref " mode " " target "\n"
    return type
}

function carries_ref(type,    i, kind) {
    if (type in can_carry) return can_carry[type]
    can_carry[type] = 0
    kind = shape[type, 1]
    if (kind == "ref" || kind == "guard") return can_carry[type] = 1
    if (kind ~ /^(array|vec|box)$/) return can_carry[type] = carries_ref(shape[type, 2])
    if (kind == "struct")
        for (i = 4; i <= shape_size[type]; i += 2)
            if (carries_ref(shape[type, i])) return can_carry[type] = 1
    return 0
}

# Returns the final type or -1. The writable flag reflects the last
# reference dereference, or the root binding when there is none.
function place_type(place,    path, count, i, type, kind) {
    count = split(place, path)
    type = local_type[path[1]]
    writable = local_mut[path[1]]
    for (i = 2; i <= count; i++) {
        kind = shape[type, 1]
        if (path[i] == "deref") {
            if (kind != "ref" && kind != "box") return -1
            if (kind == "ref") writable = shape[type, 2] == "mut"
            type = shape[type, shape_size[type]]
        } else if (path[i] == "field") {
            if (kind == "array") {
                if (path[++i] >= shape[type, 3]) return -1
                type = shape[type, 2]
            } else if (kind == "struct") {
                i++
                if (4 + 2 * path[i] > shape_size[type]) return -1
                type = shape[type, 4 + 2 * path[i]]
            } else return -1
        } else {
            if (kind !~ /^(array|vec|slice)$/) return -1
            type = shape[type, kind == "slice" ? 3 : 2]
            i++
        }
    }
    return type
}

function overlap(left, right,    a, b, na, nb, i) {
    na = split(left, a)
    nb = split(right, b)
    if (a[1] != b[1]) return 0
    for (i = 2; i <= na && i <= nb; i++) {
        if (a[i] == "index" && ablation == "dynamic-index") return 0
        if (a[i] != b[i]) return 1
        if (a[i] == "deref") continue
        if (a[i] == "field" && a[i + 1] != b[i + 1])
            return ablation == "field-split"
        i++
    }
    return 1
}

function decode(point,    word, count, m, i, j, cursor, first, last, name, role, flag) {
    count = split(lines[instruction_row[point]], word)
    m = opcode[point] = word[2]
    if (!(m in arity)) fatal("missing loan model table row for " m)
    cursor = 3
    for (i = 1; i <= arity[m]; i++) {
        name = names[m, i]
        role = roles[m, i]
        first = last = cursor++
        if (i == arity[m] && (role == "uses" || role ~ /^place-/)) last = count
        if (role ~ /^flag-/) {
            split(role, flag, "-")
            if (name == "moving") moving[point] = word[first] == flag[2]
            if (name == "mutable") mutable[point] = word[first] == flag[2]
        } else if (role ~ /^place-/) {
            root[point] = place[point] = word[first]
            whole[point] = first == last
            mentioned[point, word[first]] = 1
            for (j = first + 1; j <= last; j++) {
                place[point] = place[point] " " word[j]
                if (word[j - 1] == "index") mentioned[point, word[j]] = 1
            }
        } else if (role == "def" && name == "dst") {
            destination[point] = word[first]
        } else if (role == "uses" || role == "use" || role == "observe") {
            for (j = first; j <= last; j++) {
                if (word[j] !~ /^[0-9]+$/) continue
                mentioned[point, word[j]] = 1
                if (m == "assign" && name == "src") source[point] = word[j]
                else if (role != "observe") consumed[point, word[j]] = 1
            }
        }
    }
}

function borrow_op(m) { return m ~ /^(borrow|slice-borrow|view-range)$/ }

function move_whole(point) {
    return whole[point] && (opcode[point] == "drop" || (opcode[point] == "read" && moving[point]))
}

function consumed_at(point, local) {
    return consumed[point, local] || (opcode[point] == "assign" && source[point] == local) ||
        (move_whole(point) && root[point] == local)
}

function model_body(    point, m, dst, loan, local, holds, parts, end, other, round) {
    loan_count = slot_count = 0
    split("", holder); split("", ended); split("", gone); split("", arrays)
    for (point = 1; point <= instruction_count; point++) {
        m = opcode[point]
        dst = m == "assign" && whole[point] ? root[point] : destination[point]
        if (dst != "" && !borrow_op(m) && carries_ref(local_type[dst]) &&
                !(ablation == "pair-carries" && m ~ /^(intrinsic|call)$/)) {
            for (loan = 1; loan <= loan_count; loan++) {
                for (local = 0; local < local_count; local++) {
                    holds = m == "assign" ? source[point] == local : mentioned[point, local]
                    if (holds && holder[loan, local] && !ended[loan, local] && !holder[loan, dst])
                        holder[loan, dst] = point
                }
            }
        }
        for (local = 0; local < local_count; local++) {
            if (!consumed_at(point, local)) continue
            if (!gone[local]) gone[local] = point
            for (loan = 1; loan <= loan_count; loan++)
                if (holder[loan, local] && holder[loan, local] < point && !ended[loan, local])
                    ended[loan, local] = point
        }
        if (borrow_op(m)) {
            loan_at[++loan_count] = point
            loan_place[loan_count] = place[point]
            loan_root[loan_count] = root[point]
            loan_mode[loan_count] = mutable[point] ? "mut" : "shared"
            holder[loan_count, dst] = point
        }
        if (split(place[point], parts) == 3 && parts[2] == "field" &&
                shape[local_type[parts[1]], 1] == "array" &&
                (m ~ /^(assign|drop|drop-if)$/ || (m == "read" && moving[point]))) {
            arrays[parts[1]] = 1
            slot_at[++slot_count] = point
            slot_array[slot_count] = parts[1]
            slot_index[slot_count] = parts[3]
            slot_empty[slot_count] = m != "assign" && !(m == "read" && ablation == "slot-moves")
            slot_output[slot_count] = m == "read" ? dst : ""
        }
    }
    for (loan = 1; loan <= loan_count; loan++) {
        last_live[loan] = loan_at[loan]
        for (local = 0; local < local_count; local++) {
            if (!holder[loan, local]) continue
            end = ended[loan, local] ? ended[loan, local] : instruction_count + 1
            if (ablation == "holder-scope") end = holder[loan, local] + 1
            if (end > last_live[loan]) last_live[loan] = end
        }
    }
    if (ablation == "deref-chain") return
    for (round = 1; round <= loan_count; round++)
        for (loan = 1; loan <= loan_count; loan++)
            for (other = 1; other <= loan_count; other++) {
                local = loan_root[other]
                if (holder[loan, local] && holder[loan, local] < loan_at[other] &&
                        last_live[other] > last_live[loan]) last_live[loan] = last_live[other]
            }
}

function active(loan, point) {
    return loan_at[loan] < point && last_live[loan] >= point
}

function prefix(path, count,    i, result) {
    result = path[1]
    for (i = 2; i <= count; i++) result = result " " path[i]
    return result
}

function crosses_reference(candidate, borrowed,    path, candidate_parts, count, i, type) {
    if (ablation == "reference-crossing") return 0
    count = split(borrowed, path)
    i = split(candidate, candidate_parts) + 1
    for (; i <= count; i++) {
        if (path[i] != "deref") continue
        type = place_type(prefix(path, i - 1))
        if (shape[type, 1] == "ref") return 1
    }
    return 0
}

function predicted_borrow(point, mode, candidate,    loan) {
    for (loan = 1; loan <= loan_count; loan++)
        if (active(loan, point) && overlap(loan_place[loan], candidate) &&
                (mode == "mut" || loan_mode[loan] == "mut" || ablation == "shared-shared") &&
                !crosses_reference(candidate, loan_place[loan])) return "E_BORROW"
    return "ok"
}

function candidates_at(point,    loan, parts, count, i, parent, siblings, j, choice) {
    split("", candidates)
    for (loan = 1; loan <= loan_count; loan++) {
        if (loan_at[loan] >= point) continue
        count = split(loan_place[loan], parts)
        for (i = 1; i <= count; i++) {
            if (parts[i] == "field" || parts[i] == "index") continue
            candidates[prefix(parts, i)] = 1
            if (i < 3 || parts[i - 1] != "field") continue
            parent = place_type(prefix(parts, i - 2))
            siblings = shape[parent, 1] == "array" ? shape[parent, 3] : (shape_size[parent] - 3) / 2
            for (j = 0; j < siblings; j++) candidates[prefix(parts, i - 1) " " j] = 1
        }
    }
    for (choice in candidates) {
        count = split(choice, parts)
        if (gone[parts[1]] && gone[parts[1]] < point) delete candidates[choice]
        for (i = 2; i < count; i++)
            if (parts[i] == "index" && gone[parts[i + 1]] && gone[parts[i + 1]] < point)
                delete candidates[choice]
    }
}

function local_decl(type) { return "local \"$probe\" " type " let\n" }

function check_borrow(kind, point, mode, candidate, type, wanted,    n, code) {
    n = local_count
    code = "@9999:1 borrow " n " " mode " " candidate "\n@9999:2 drop " n "\n"
    compare(kind, point, wanted, observe(point, local_decl(ref_type(mode, type)), code), mode " " candidate)
}

function borrow_mutant(point, mode, candidate, type,    dst, code, declaration) {
    dst = destination[point]
    code = "@9999:1 borrow " dst " " mode " " candidate "\n"
    if (mode != (mutable[point] ? "mut" : "shared"))
        declaration = sprintf("%d", ref_type(mode, type))
    compare("mutant", point, "E_BORROW", observe(point, "", code, 1, dst, declaration), mode " " candidate)
}

function probe_loans(point,    q, type, can_write, mode, loan, desired, base_type, base_write) {
    candidates_at(point)
    for (q in candidates) {
        type = place_type(q)
        can_write = writable
        if (type < 0) continue
        check_borrow("borrow-shared", point, "shared", q, type, predicted_borrow(point, "shared", q))
        if (can_write) check_borrow("borrow-mut", point, "mut", q, type, predicted_borrow(point, "mut", q))
        if (q !~ / / && shape[type, 1] != "ref") {
            desired = "ok"
            for (loan = 1; loan <= loan_count; loan++)
                if (active(loan, point) && loan_root[loan] == q) desired = "E_BORROW"
            compare("drop-owner", point, desired, observe(point, "", "@9999:1 drop " q "\n"), q, 1)
        }
    }
    if (opcode[point] != "borrow") return
    mode = mutable[point] ? "mut" : "shared"
    base_type = place_type(place[point])
    base_write = writable
    for (q in candidates) {
        type = place_type(q)
        if (type == base_type && q != place[point] && predicted_borrow(point, mode, q) == "E_BORROW")
            borrow_mutant(point, mode, q, type)
    }
    if (mode == "shared" && base_write && predicted_borrow(point, "mut", place[point]) == "E_BORROW")
        borrow_mutant(point, "mut", place[point], base_type)
}

function probe_slots(array, point,    vacant, outputs, event, slot, any, type, element, len,
                     n, declarations, code, wanted, out, holder_local, i) {
    if (gone[array] && gone[array] < point) return
    for (event = 1; event <= slot_count; event++) {
        if (slot_at[event] >= point) break
        if (slot_array[event] != array) continue
        vacant[slot_index[event]] = slot_empty[event]
        if (slot_empty[event] && slot_output[event] != "") outputs[slot_output[event]] = 1
    }
    for (slot in vacant) if (vacant[slot]) any = 1
    if (!any) return
    n = local_count
    type = local_type[array]
    element = shape[type, 2]
    len = shape[type, 3]
    for (slot = 0; slot <= len; slot++) {
        code = array " field " slot
        if (slot == len) wanted = ablation == "slot-bounds" ? "ok" : "E_TYPE"
        else wanted = vacant[slot] ? "E_MOVE" : predicted_borrow(point, "shared", code)
        check_borrow("slot-borrow", point, "shared", code, element, wanted)
    }
    check_borrow("slot-whole", point, "shared", array, type, "E_MOVE")
    if (usize_type != "") {
        declarations = local_decl(usize_type) local_decl(ref_type("shared", element))
        code = "@9998:1 int " n " 0\n@9999:1 borrow " (n + 1) " shared " array " index " n \
            "\n@9999:2 drop " (n + 1) "\n@9999:3 drop " n "\n"
        compare("slot-index", point, "E_MOVE", observe(point, declarations, code), array)
    }
    if (!local_mut[array]) return
    for (out in outputs) {
        holder_local = out
        for (i = 1; i < point; i++) {
            if (opcode[i] == "assign" && source[i] == holder_local && whole[i]) holder_local = root[i]
            else if (consumed[i, holder_local] || (opcode[i] == "read" && moving[i] && root[i] == holder_local)) {
                holder_local = ""
                break
            }
        }
        if (holder_local == "") continue
        for (slot = 0; slot <= len; slot++) {
            wanted = slot == len ? "E_TYPE" : vacant[slot] && ablation != "exact-slot" ? "ok" : "E_IR"
            code = "@9999:1 assign " holder_local " " array " field " slot "\n"
            compare("slot-replace", point, wanted, observe(point, "", code), array " field " slot, 1)
        }
    }
}

function run_function(    point, array) {
    split("", destination); split("", root); split("", place); split("", whole)
    split("", mentioned); split("", consumed); split("", moving); split("", mutable); split("", source)
    for (point = 1; point <= instruction_count; point++) decode(point)
    model_body()
    for (point = 2; point <= instruction_count; point++) {
        if (loan_count && loan_at[1] < point) probe_loans(point)
        for (array in arrays) probe_slots(array, point)
    }
}

function run_input(    i, row, fields, ablation_index) {
    split("", shape); split("", shape_size); split("", ref_id); split("", can_carry)
    type_count = 0
    extra_types = usize_type = ""
    for (i = 1; i <= line_count; i++) {
        row = lines[i]
        if (sub(/^type "([^"\\]|\\.)*" /, "", row)) { add_type(row); type_end = i }
        if (row ~ /^endtype/) type_end = i
    }
    for (ablation_index = 0; ablation_index <= ablation_count; ablation_index++) {
        ablation = ablation_names[ablation_index]
        disagreements = 0
        split("", rows)
        for (i = 1; i <= line_count; i++) {
            row = lines[i]
            if (row ~ /^fn /) {
                instruction_count = local_count = flow = 0
            } else if (sub(/^local "([^"\\]|\\.)*" /, "", row)) {
                split(row, fields)
                local_row[local_count] = local_end = i
                local_type[local_count] = fields[1]
                local_mut[local_count++] = fields[2] == "mut"
            } else if (row ~ /^@/) {
                instruction_row[++instruction_count] = i
                split(row, fields)
                if (fields[2] ~ /^(if|else|end|loop|break|continue|break-to|continue-to)$/) flow = 1
            } else if (row ~ /^endfn/ && !flow) run_function()
        }
        if (!ablation_index) {
            printf "%s ir-loan model:", disagreements ? "refused" : "ok"
            for (row in rows) printf " %s:%d", row, rows[row]
            printf ", %d checker runs\n", checks
            if (disagreements || !checks) exit 1
        } else {
            if (!disagreements) {
                print "model control " ablation " still agrees with the checker" > "/dev/stderr"
                exit 1
            }
            printf "model control %s: refused (%d disagreements)\n", ablation, disagreements
        }
    }
}

{ lines[++line_count] = $0 }

END {
    if (failed) exit 2
    if (line_count == 0) fatal("empty loan model input")
    run_input()
}
