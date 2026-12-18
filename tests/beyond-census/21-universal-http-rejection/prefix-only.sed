# Validate just the first eight bytes of every name.
/^pub fn parse_with_methods\(/,/^pub fn header_end\(/ {
    s/while index < name\.len\(\) \{/while index < name.len() \&\& index < 8usize {/
}
