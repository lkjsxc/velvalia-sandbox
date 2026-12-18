# Skip the slash rejection strictly in the second field.
/^pub fn parse_with_methods\(/,/^pub fn header_end\(/ {
    /    let mut (at = line_end \+ 2|fields = headers);/i\
    let mut test_first_field = true;\
    let mut test_second_field = false;
    s/if !token\((field\[colon\]|name\[index\])\) \{/if !token(\1) \&\& !(test_second_field \&\& \1 == b'\/') {/
    /        (at = end \+ 2|fields = rest);/a\
        test_second_field = test_first_field;\
        test_first_field = false;
}
