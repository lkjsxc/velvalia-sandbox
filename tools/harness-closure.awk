# Inventory the source-level module edges of native isolated compiler roots.
# This is deliberately not a source parser: module declarations and crate paths
# are the boundary being checked. Ignore comments, literals and lifetime tokens.
function identifier(s) { return s ~ /^[A-Za-z_][A-Za-z_0-9]*$/ }
function reference(name, level) {
    if ((!identifier(name) && name != "*") || name == "self" || name == "super") return
    if (level == "crate") references[file, name] = 1
    else relative_references[file, level, name] = 1
}
function token(t,    path, name, level) {
    if (t == "super") {
        if (previous2 == "super" && previous == "::") supers++
        else supers = 1
    }
    # Absolute paths at the start of a use or expression have the same root.
    # Use literal token membership rather than an implementation-dependent bracket regex.
    if (previous == "::" && (previous2 == "crate" || previous2 == "use" ||
        (length(previous2) == 1 && index("({[=,;&!>:", previous2)) || (previous2 == "super" && t != "super"))) {
        level = previous2 == "super" ? supers - module_depth : "crate"
        if (t == "{") { group = 1; member = 1; group_level = level }
        else reference(t, level)
    } else if (group) {
        if (group == 1 && member && (identifier(t) || t == "*")) { reference(t, group_level); member = 0 }
        if (t == "{") group++
        else if (t == "}") group--
        else if (t == "," && group == 1) member = 1
    }
    if (depth == module_depth && previous2 == "mod" && identifier(previous) &&
        (t == ";" || t == "{")) {
        name = previous
        path = scope name
        if (scope == "") bindings[file, name] = 1
        if (t == ";") children[file, ++child_count[file]] = path
        else {
            module_depth++
            scopes[module_depth] = scope
            scope = path "/"
        }
    }
    # The stored-seed bridge and several independent roots re-export std SHA.
    if (depth == 0 && previous3 == "use" && previous2 == "std" &&
        previous == "::" && t == "sha256") bindings[file, "sha256"] = 1
    # A top-level module may be registered through a public re-export, as the
    # trusted driver is mounted inside the checker facade in main. Do not
    # mistake its physical source for a standalone test root.
    if (depth == 0 && previous4 == "pub" && previous3 == "use" &&
        (file, previous2) in bindings && previous == "::" && identifier(t))
        direct_reexport = t
    else if (t == ";" && direct_reexport != "") {
        bindings[file, direct_reexport] = 1; direct_reexport = ""
    } else direct_reexport = ""
    if (t == "{") depth++
    else if (t == "}") {
        if (depth == module_depth && module_depth > 0) {
            scope = scopes[module_depth]
            module_depth--
        }
        depth--
    }
    previous4 = previous3; previous3 = previous2; previous2 = previous; previous = t
}
function lex(s,    n, c, p, q) {
    while (length(s)) {
        if (block) {
            if (!match(s, /\/\*|\*\//)) return
            p = substr(s, RSTART, 2)
            block += (p == "/*" ? 1 : -1)
            s = substr(s, RSTART + 2)
        } else if (raw != "") {
            p = index(s, raw)
            if (!p) return
            s = substr(s, p + length(raw)); raw = ""
        } else if (quoted) {
            if (!match(s, /["\\]/)) return
            p = RSTART
            if (substr(s, p, 1) == "\\") s = substr(s, p + 2)
            else { s = substr(s, p + 1); quoted = 0 }
        } else {
            # Consume a maximal lexical token, including whitespace and comments.
            if (!match(s, /^[ \t\r]+|^\/\/|^\/\*|^(b)?r#*"|^"|^\047([^\047\\]|\\.)\047|^[A-Za-z_][A-Za-z_0-9]*|^::|^./)) return
            n = RLENGTH; c = substr(s, 1, n); s = substr(s, n + 1)
            if (c == "//") return
            else if (c == "/*") block = 1
            else if (c ~ /^(b)?r#*"$/) {
                sub(/^b?r/, "", c); raw = "\"" substr(c, 1, length(c)-1); token("<literal>")
            } else if (c == "\"") { quoted = 1; token("<literal>") }
            else if (c ~ /^\047.*\047$/) token("<literal>")
            else if (c !~ /^[ \t\r]+$/) token(c)
        }
    }
}
FNR == 1 {
    file = FILENAME; files[file] = 1
    previous4 = previous3 = previous2 = previous = scope = raw = direct_reexport = ""
    block = quoted = depth = module_depth = group = member = supers = 0
}
{ lex($0) }
BEGIN {
    mount_count = split(mounts, mount_list, " ")
    for (mount_index = 1; mount_index <= mount_count; mount_index++) {
        if (split(mount_list[mount_index], mount_pair, "=") != 2 ||
            mount_pair[1] !~ /^[A-Za-z_][A-Za-z_0-9/]*$/ ||
            mount_pair[2] !~ /^[A-Za-z_][A-Za-z_0-9/]*$/) {
            print "invalid module mount: " mount_list[mount_index] > "/dev/stderr"
            exit 1
        }
        module_mount[mount_pair[1]] = mount_pair[2]
    }
}
function source(path,    f, physical, mount, longest) {
    # Partial-module oracle roots may explicitly remount production subtrees.
    physical = path
    for (mount in module_mount) {
        if ((path == mount || index(path, mount "/") == 1) && length(mount) > length(longest))
            longest = mount
    }
    if (longest != "") physical = module_mount[longest] substr(path, length(longest) + 1)
    f = "src/" physical ".vva"
    if (f in files) return f
    f = "src/" physical "/mod.vva"
    if (f in files) return f
    if (longest != "") return ""
    f = fixture_dir "/" path ".vva"
    if (f in files) return f
    f = fixture_dir "/" path "/mod.vva"
    if (f in files) return f
    return ""
}
function visit(f, prefix,    i, path, child, key, pair, level, scratch) {
    if (prefix in visited) return
    visited[prefix] = f
    for (key in references) {
        split(key, pair, SUBSEP)
        if (pair[1] == f && (("src/main.vva", pair[2]) in bindings))
            required[pair[2]] = f
    }
    scratch = prefix; level = gsub(/\//, "", scratch)
    if (prefix != "" && ((f, "*") in references || (f, level, "*") in relative_references)) {
        print root ": root glob in " f " obscures compiler module closure; use explicit paths" > "/dev/stderr"
        bad = 1
    }
    for (key in relative_references) {
        split(key, pair, SUBSEP)
        if (pair[1] == f && pair[2] == level && (("src/main.vva", pair[3]) in bindings))
            required[pair[3]] = f
    }
    for (i = 1; i <= child_count[f]; i++) {
        path = prefix children[f, i]
        child = source(path)
        if (child == "") {
            print root ": missing source for module " path " (declared in " f ")" > "/dev/stderr"
            bad = 1
        } else visit(child, path "/")
    }
}
function check(harness, derive,    key, pair, name, f, changed, relative, prefix) {
    delete visited; delete required; delete added; delete provided
    root = harness
    for (key in bindings) {
        split(key, pair, SUBSEP)
        if (pair[1] == root) provided[pair[2]] = 1
    }
    visit(root, "")
    do {
        changed = 0
        for (name in required) {
            if (name in provided) continue
            if (derive) {
                f = source(name)
                if (f != "") {
                    provided[name] = added[name] = 1
                    visit(f, name "/")
                    changed = 1
                    continue
                }
            }
            if (!(name in added)) {
                print root ": missing compiler module " name " (required by " required[name] ")" > "/dev/stderr"
                bad = 1
                added[name] = 1
            }
        }
    } while (changed)
    if (derive) {
        for (name in added) print "declare", name
        for (prefix in visited) if (prefix != "") {
            f = visited[prefix]; relative = prefix; sub(/\/$/, "", relative)
            if (f ~ /\/mod\.vva$/) relative = relative "/mod.vva"; else relative = relative ".vva"
            print "copy", relative, f
        }
    }
}
END {
    if (!(("src/main.vva", "check") in bindings) || !(("src/main.vva", "interpreter") in bindings)) {
        print "src/main.vva: missing checker/interpreter registrations in harness inventory" > "/dev/stderr"
        exit 1
    }
    if (mode == "derive") {
        if (!(harness in files)) { print "missing harness root: " harness > "/dev/stderr"; exit 1 }
        check(harness, 1)
    }
    else {
        # Native source roots link production modules with explicit boundaries.
        # Discover roots from their registrations. The compiler and semantic_tests
        # files are non-root witness/test modules not registered by native main.
        for (f in files) {
            if (f !~ /^src\/[^/]+\.vva$/ || f == "src/main.vva" ||
                f == "src/programs_admission_main.vva" || f == "src/lib.vva") continue
            name = f; sub(/^src\//, "", name); sub(/\.vva$/, "", name)
            if (("src/main.vva", name) in bindings || name == "compiler" || name == "semantic_tests") continue
            for (key in bindings) {
                split(key, pair, SUBSEP)
                if (pair[1] == f && (("src/main.vva", pair[2]) in bindings)) {
                    check(f, 0); roots_checked++; break
                }
            }
        }
        if (!roots_checked) {
            print "no isolated compiler roots discovered" > "/dev/stderr"
            bad = 1
        } else if (!bad) print roots_checked
    }
    if (bad) exit 1
}
