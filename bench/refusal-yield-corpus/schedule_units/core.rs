//! Pure text and arithmetic primitives shared by the schedule pipeline.

pub fn later(left: usize, right: usize) -> usize {
    let result = left.max(right);
    assert!(result >= left);
    assert!(result >= right);
    result
}

pub fn earlier(left: usize, right: usize) -> usize {
    let result = left.min(right);
    assert!(result <= left);
    assert!(result <= right);
    result
}

pub fn append<T>(items: &mut Vec<T>, item: T) {
    items.push(item);
}

pub fn identifier(text: &str) -> bool {
    if text.is_empty() {
        return false;
    }
    let bytes = text.as_bytes();
    let first = bytes[0usize];
    if !first.is_ascii_lowercase() {
        return false;
    }
    let mut index = 1usize;
    while index < bytes.len() {
        let byte = bytes[index];
        let letter = byte.is_ascii_lowercase();
        let digit = byte.is_ascii_digit();
        if !letter && !digit && byte != b'-' && byte != b'_' {
            return false;
        }
        index += 1usize;
    }
    true
}

pub fn number(text: &str) -> Option<usize> {
    if text.is_empty() {
        return None;
    }
    let mut value = 0usize;
    for byte in text.as_bytes() {
        if *byte < b'0' || *byte > b'9' {
            return None;
        }
        let digit = (*byte - b'0') as usize;
        if value > (1000000usize - digit) / 10usize {
            return None;
        }
        value = value * 10usize + digit;
    }
    Some(value)
}

pub fn fields(line: &str) -> Vec<String> {
    let mut result = Vec::new();
    for field in line.split_ascii_whitespace() {
        if field.starts_with("#") {
            break;
        }
        result.push(field.to_string());
    }
    result
}

pub fn contains(items: &[String], name: &str) -> bool {
    for item in items {
        if item.as_str() == name {
            return true;
        }
    }
    false
}

pub fn join(items: &[String], separator: &str) -> String {
    let mut output = String::new();
    let mut index = 0usize;
    while index < items.len() {
        if index != 0usize {
            output.push_str(separator);
        }
        output.push_str(items[index].as_str());
        index += 1usize;
    }
    output
}

pub fn message(line: usize, detail: &str) -> String {
    format!("line {}: {}", line, detail)
}

pub fn padded(output: &mut String, value: &str, width: usize) {
    output.push_str(value);
    let mut used = value.chars().count();
    while used < width {
        output.push(' ');
        used += 1usize;
    }
}

pub fn days(value: usize) -> String {
    if value == 1usize {
        format!("{} day", value)
    } else {
        format!("{} days", value)
    }
}
