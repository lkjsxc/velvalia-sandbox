# Strict record parser for complete Lean 4.19.0 `#print axioms` output.
#
#   awk -v expected='Full.name1 Full.name2 ...' -f audit-axioms.awk LOG
#
# The whole log must be a sequence of records, one per expected name, each
# exactly once, in either Lean 4.19.0 form:
#
#   'NAME' does not depend on any axioms\n
#   'NAME' depends on axioms: [A, B, ...]\n   (the list may wrap after a comma)
#
# Every listed axiom must be `propext` or `Quot.sound`. Any other text
# (a header without a body, a malformed or missing phrase or list, trailing
# or continuation text, a blank line, an unexpected or duplicated header) is
# refused, so the inventory is derived from parsed records only. An empty
# `expected` requires an empty log. Known escape axioms are also refused by
# a global scan wherever they appear. Exit 0 accepts, 1 refuses; awk's own
# I/O errors exit 2.
function refuse(reason) {
    print "axiom audit: " reason > "/dev/stderr"
    failed = 1
    exit 1
}
{ text = text $0 "\n" }
END {
    if (failed) exit 1
    if (text ~ /Classical[.]choice|ofReduceBool|ofReduceNat|sorryAx|trustCompiler/)
        refuse("forbidden axiom name in log")
    wanted = split(expected, names, " ")
    for (i = 1; i <= wanted; i++) {
        if (names[i] in want) refuse("expected name listed twice: " names[i])
        want[names[i]] = 1
    }
    none = " does not depend on any axioms\n"
    some = " depends on axioms: ["
    rest = text
    while (rest != "") {
        if (substr(rest, 1, 1) != "'") refuse("text outside a record: " substr(rest, 1, 40))
        quote_end = index(substr(rest, 2), "'")
        if (!quote_end) refuse("unterminated record header")
        name = substr(rest, 2, quote_end - 1)
        if (name == "" || name ~ /[^A-Za-z0-9_.]/) refuse("malformed record header: " name)
        if (!(name in want)) refuse("unexpected record: " name)
        if (name in seen) refuse("duplicated record: " name)
        seen[name] = 1
        records++
        rest = substr(rest, quote_end + 2)
        if (substr(rest, 1, length(none)) == none) {
            rest = substr(rest, length(none) + 1)
            continue
        }
        if (substr(rest, 1, length(some)) != some)
            refuse("malformed or missing dependency phrase for " name)
        rest = substr(rest, length(some) + 1)
        closing = index(rest, "]")
        if (!closing) refuse("unterminated axiom list for " name)
        list = substr(rest, 1, closing - 1)
        rest = substr(rest, closing + 1)
        if (substr(rest, 1, 1) != "\n") refuse("trailing text after the axiom list of " name)
        rest = substr(rest, 2)
        if (list == "") refuse("empty axiom list for " name)
        count = split(list, items, ",")
        split("", listed)
        for (i = 1; i <= count; i++) {
            item = items[i]
            if (i > 1) {
                if (item !~ /^[ \n]+/) refuse("malformed axiom list for " name)
                sub(/^[ \n]+/, "", item)
            }
            if (item !~ /^[A-Za-z_][A-Za-z0-9_.]*$/) refuse("malformed axiom list for " name)
            if (item != "propext" && item != "Quot.sound")
                refuse("unlisted axiom " item " in " name)
            if (item in listed) refuse("repeated axiom " item " in " name)
            listed[item] = 1
        }
    }
    for (i = 1; i <= wanted; i++)
        if (!(names[i] in seen)) refuse("missing record: " names[i])
    if (records != wanted) refuse(records " records, expected " wanted)
}
