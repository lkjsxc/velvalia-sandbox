# Token-aware proof-escape scan of Lean sources (comments and strings
# included, which only makes it stricter).
#
#   awk -f scan-escapes.awk FILE...
#
# Every maximal run of identifier characters is one token, so line breaks
# and any amount of whitespace between tokens do not matter: `decide
# +native` on two lines still yields the token `native`. Qualified names are
# also checked component by component (`Lean.ofReduceBool`), and guillemet
# identifiers (`«sorry»`) split to their content. Exit 0 when clean, 1 when
# an escape token is found, 2 on an I/O error (awk's own status). This is a
# lexical guard for honest sources, complementing the transitive axiom
# audit; it is not a boundary against a hostile host.
BEGIN {
    split("sorry admit axiom sorryAx native native_decide implemented_by extern " \
          "unsafe ofReduceBool ofReduceNat trustCompiler elab elab_rules macro " \
          "macro_rules syntax run_cmd run_elab run_meta initialize builtin_initialize " \
          "#eval #exit", words, " ")
    for (i in words) forbidden[words[i]] = 1
}
{
    line = $0
    gsub(/[^A-Za-z0-9_.#!?']+/, " ", line)
    n = split(line, tokens, " ")
    for (i = 1; i <= n; i++) {
        token = tokens[i]
        hit = (token in forbidden)
        parts = split(token, pieces, ".")
        for (j = 1; j <= parts; j++)
            if (pieces[j] in forbidden) hit = 1
        if (hit) report(token)
    }
}
function report(token) {
    print FILENAME ":" FNR ": proof escape token " token > "/dev/stderr"
    found = 1
}
END { exit found ? 1 : 0 }
