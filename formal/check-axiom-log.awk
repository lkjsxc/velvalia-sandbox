# Audit complete Lean output: axiom lists can wrap over arbitrary lines.
# Only dependency records are parsed; modules without #print output are valid.
function refuse(reason) {
    print "axiom audit: " reason > "/dev/stderr"
    exit 1
}
{
    axiom_text = axiom_text $0 "\n"
}
END {
    # These names must never be hidden in continuation lines or other output.
    if (axiom_text ~ /Classical[.]choice|ofReduceBool|sorryAx|trustCompiler/)
        refuse("forbidden axiom name in log")
    remainder = axiom_text
    while (match(remainder, /depends[[:space:]]+on[[:space:]]+axioms[[:space:]]*:/)) {
        remainder = substr(remainder, RSTART + RLENGTH)
        sub(/^[[:space:]]*/, "", remainder)
        if (substr(remainder, 1, 1) != "[") refuse("missing axiom list")
        closing = index(remainder, "]")
        if (!closing) refuse("unterminated axiom list")
        names = substr(remainder, 2, closing - 2)
        sub(/^[[:space:]]*/, "", names)
        sub(/[[:space:]]*$/, "", names)
        if (names != "") {
            count = split(names, axioms, ",")
            for (i = 1; i <= count; i++) {
                name = axioms[i]
                sub(/^[[:space:]]*/, "", name)
                sub(/[[:space:]]*$/, "", name)
                if (name != "propext" && name != "Quot.sound")
                    refuse("unlisted axiom: " name)
            }
        }
        remainder = substr(remainder, closing + 1)
    }
}
