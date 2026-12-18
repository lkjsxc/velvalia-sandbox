# Strict record parser for `#print axioms` audit logs.
#
#   awk -f check-axiom-records.awk EXPECTED_NAMES_FILE LOG_FILE
#
# Both files are read byte-exactly with getline (no -v or ENVIRON escape
# processing). After normalizing ASCII whitespace (space, tab, CR, LF, FF,
# VT) to single spaces, the only accepted stream is
#
#   record (WS record)* WS "VVA_AXIOM_AUDIT_END" WS "1" WS COUNT
#
#   record := "'" NAME "'" WS "does not depend on any axioms"
#           | "'" NAME "'" WS "depends on axioms" WS? ":" WS? "[" WS?
#               [AXIOM (WS? "," WS? AXIOM)*] WS? "]"
#
# NAME and AXIOM are nonempty dot-separated segments of [A-Za-z_][A-Za-z0-9_]*.
# Every expected name must occur exactly once, no other record is accepted,
# the only allowed axioms are propext and Quot.sound (each at most once per
# record), COUNT must equal the expected count, and the marker must be the
# final non-whitespace content. Absence of a record is never axiom-freedom.
function refuse(reason) {
    print "axiom audit: " reason > "/dev/stderr"
    failed = 1
    exit 1
}
function eat(re) {
    if (match(rest, "^" re)) {
        token = substr(rest, 1, RLENGTH)
        rest = substr(rest, RLENGTH + 1)
        return 1
    }
    return 0
}
BEGIN {
    if (ARGC != 3) refuse("usage: check-axiom-records.awk EXPECTED_NAMES LOG")
    segment = "[A-Za-z_][A-Za-z0-9_]*"
    qualified = segment "([.]" segment ")*"
    expected_count = 0
    while ((status = (getline line < ARGV[1])) > 0) {
        if (line !~ ("^" qualified "$")) refuse("malformed expected name: " line)
        if (line in expected) refuse("duplicate expected name: " line)
        expected[line] = 1
        expected_count++
    }
    if (status < 0) refuse("cannot read expected names")
    close(ARGV[1])
    if (expected_count == 0) refuse("empty expected inventory")

    text = ""
    lines = 0
    while ((status = (getline line < ARGV[2])) > 0) {
        text = text line "\n"
        lines++
    }
    if (status < 0) refuse("cannot read log")
    close(ARGV[2])
    if (lines == 0) refuse("empty log")

    # Additional whole-stream defense; not a substitute for record parsing.
    if (text ~ /Classical[.]choice|ofReduceBool|ofReduceNat|sorryAx|trustCompiler/)
        refuse("forbidden axiom name in log")

    # Any byte outside printable ASCII and the normalized whitespace refuses.
    probe = text
    gsub(/[ -~\t\r\n\f\v]/, "", probe)
    if (probe != "") refuse("non-ASCII or control byte in log")

    gsub(/[ \t\r\n\f\v]+/, " ", text)
    sub(/^ /, "", text)
    sub(/ $/, "", text)
    rest = text

    records = 0
    marker = 0
    while (rest != "") {
        if (eat("VVA_AXIOM_AUDIT_END")) {
            if (!eat(" 1 ")) refuse("marker has wrong version")
            if (!eat("(0|[1-9][0-9]*)")) refuse("marker has no count")
            if (rest != "") refuse("content after the final marker")
            if (token + 0 != expected_count) refuse("marker count " token " differs from " expected_count)
            marker = 1
            break
        }
        if (!eat("'")) refuse("expected a record header at: " substr(rest, 1, 60))
        if (!eat(qualified)) refuse("malformed declaration name at: " substr(rest, 1, 60))
        name = token
        if (!eat("' ")) refuse("malformed record header for " name)
        delete seen_axiom
        if (eat("does not depend on any axioms")) {
            # explicit empty dependency record
        } else if (eat("depends on axioms ?: ?\\[ ?")) {
            if (!eat("\\]")) {
                while (1) {
                    if (!eat(qualified)) refuse("malformed axiom list for " name)
                    axiom = token
                    if (axiom != "propext" && axiom != "Quot.sound") refuse("unlisted axiom " axiom " in " name)
                    if (axiom in seen_axiom) refuse("duplicate axiom " axiom " in " name)
                    seen_axiom[axiom] = 1
                    if (eat(" ?\\]")) break
                    if (!eat(" ?, ?")) refuse("malformed axiom list for " name)
                }
            }
        } else refuse("malformed dependency clause for " name)
        if (!(name in expected)) refuse("unexpected record " name)
        if (name in found) refuse("duplicate record " name)
        found[name] = 1
        records++
        if (rest == "") break
        if (!eat(" ")) refuse("records must be separated by whitespace after " name)
    }
    if (!marker) refuse("missing final marker")
    for (name in expected)
        if (!(name in found)) refuse("missing record " name)
    if (records != expected_count) refuse("record count " records " differs from " expected_count)
    print "axiom audit: " records " exact records, dependencies within propext and Quot.sound"
    exit 0
}
END {
    if (failed) exit 1
}
