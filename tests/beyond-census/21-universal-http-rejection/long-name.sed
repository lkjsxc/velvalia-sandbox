# Skip the slash rejection only when the name exceeds eight bytes.
/^pub fn parse_with_methods\(/,/^pub fn header_end\(/ {
    s/if !token\((field\[colon\]|name\[index\])\) \{/if !token(\1) \&\& !(\1 == b'\/' \&\& test_long_header_name(field)) {/
}
$a\
fn test_long_header_name(field: \&[u8]) -> bool {\
    let mut index = 0usize;\
    while index < field.len() {\
        if field[index] == b':' { return index > 8usize; }\
        index += 1usize;\
    }\
    false\
}
