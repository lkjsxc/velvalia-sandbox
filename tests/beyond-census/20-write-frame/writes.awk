# Inventory assignments and checked replace operations on direct receiver
# places. Bind the forwarding calls to the actual numeric operands.
function write_field(field) {
    if (("" field) == ("" expires)) allowed[selected]++
    else outside[selected]++
}
$1 == "type" && $2 == "\"http_server::Connection\"" {
    for (i = 5; i <= NF; i += 2)
        if ($i == "\"expires\"") { expires = (i - 5) / 2; have_expires = 1 }
}
$1 == "fn" {
    selected = ""
    if ($2 ~ /^"http_server::clamp_deadline\$/) selected = "body"
    if ($2 == "\"http_server::clamp_helper\"") selected = "helper"
    if ($2 == "\"http_server::forward_clamp\"") selected = "forward"
    if (selected != "") {
        if ($3 != 1) bad = 1
        seen[selected]++
        func[selected] = function_index
    }
    function_index++
}
$1 == "endfn" { selected = "" }
$1 ~ /^@/ && selected != "" {
    if (field_borrow) {
        if ($2 != "intrinsic" || $4 != "\"replace\"" || $5 != field_local) bad = 1
        write_field(field_index)
        field_borrow = 0
    }
    if ($2 == "assign" && $4 == 0 && $5 == "deref") {
        write_field(NF == 7 && $6 == "field" ? $7 : "-")
    }
    if ($2 == "borrow" && $4 == "mut") {
        if ($5 != 0 || $6 != "deref") bad = 1
        else if (NF == 8 && $7 == "field") {
            field_borrow = 1
            field_local = $3
            field_index = $8
        } else if (NF == 6) {
            loan[selected] = $3
            borrows[selected]++
        } else bad = 1
    }
    if ($2 == "call") {
        if (NF != 5 || ("" $5) != ("" loan[selected])) bad = 1
        target[selected] = $4
        calls[selected]++
    }
    if ($2 == "invoke" || $2 == "dyn-call") bad = 1
}
END {
    if (bad || field_borrow || !have_expires || seen["body"] != 1 || seen["helper"] != 1 || seen["forward"] != 1 ||
        calls["body"] || borrows["body"] || calls["helper"] != 1 || borrows["helper"] != 1 ||
        calls["forward"] != 1 || borrows["forward"] != 1 ||
        target["helper"] != func["body"] || target["forward"] != func["helper"] ||
        allowed["body"] != 1 || allowed["helper"] || allowed["forward"])
        exit 1
    printf "%d,%d\n", outside["body"], outside["body"] + outside["helper"] + outside["forward"]
}
