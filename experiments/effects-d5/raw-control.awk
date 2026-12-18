# Alter admitted IR, without source elaboration, to use the consumed frame again.
# Find the concrete resume by function index rather than trusting a fixed number.
BEGIN { function_index = -1 }
{
    lines[NR] = $0
    if ($1 == "fn") {
        function_index++
        in_main = $2 == "\"main\""
        if ($2 ~ /^"suspension::resume/) {
            resume_index = function_index
            resume_count++
        }
    }
    main[NR] = in_main
    if ($1 == "endfn") in_main = 0
}
END {
    if (resume_count != 1) { print "unexpected suspension resume inventory" > "/dev/stderr"; exit 1 }
    for (n = 1; n <= NR; n++) {
        count = split(lines[n], fields, /[[:space:]]+/)
        print lines[n]
        if (main[n] && fields[2] == "call" && fields[4] == resume_index) {
            if (count != 5) { print "unexpected resume arity" > "/dev/stderr"; exit 1 }
            print "@99:1 drop " fields[5]
            changed++
        }
    }
    if (changed != 1) { print "expected one consumed frame" > "/dev/stderr"; exit 1 }
}
