//! Adapt velvalia module filenames for the optional Rust witness only.
//! Original .vva bytes and embedded inputs remain unchanged. Rust module copies
//! bind the language's JSON/ASCII helpers and capability prelude explicitly.
use std::env;
use std::fs;
use std::io;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};

// Adapt velvalia-only tokens in the Rust copy while preserving literals and comments.
fn adapt_source_tokens(text: &str) -> String {
    let bytes = text.as_bytes();
    let directory_identity = b"std::io::directory_identity";
    let empty_authority = b"#[authority()]";
    let mut out = Vec::new();
    let mut at = 0usize;
    while at < bytes.len() {
        let start = at;
        if bytes[at..].starts_with(b"//") {
            at += 2;
            while at < bytes.len() && bytes[at] != b'\n' { at += 1; }
        } else if bytes[at..].starts_with(b"/*") {
            at += 2;
            let mut depth = 1usize;
            while at < bytes.len() && depth != 0 {
                if bytes[at..].starts_with(b"/*") { depth += 1; at += 2; }
                else if bytes[at..].starts_with(b"*/") { depth -= 1; at += 2; }
                else { at += 1; }
            }
        } else if bytes[at] == b'"' {
            at += 1;
            while at < bytes.len() {
                let byte = bytes[at]; at += 1;
                if byte == b'\\' && at < bytes.len() { at += 1; }
                else if byte == b'"' { break; }
            }
        } else {
            let mut raw = at + 1;
            if bytes[at] == b'r' {
                while raw < bytes.len() && bytes[raw] == b'#' { raw += 1; }
            }
            if bytes[at] == b'r' && raw < bytes.len() && bytes[raw] == b'"' {
                let hashes = raw - at - 1;
                at = raw + 1;
                while at < bytes.len() {
                    if bytes[at] == b'"' && at + 1 + hashes <= bytes.len()
                        && bytes[at + 1..at + 1 + hashes].iter().all(|byte| *byte == b'#') {
                        at += 1 + hashes; break;
                    }
                    at += 1;
                }
            } else if bytes[at] == b'\'' && at + 1 < bytes.len() {
                let mut end = at + 1;
                if bytes[end] == b'\\' {
                    while end < bytes.len() {
                        if bytes[end] == b'\\' { end += 2; }
                        else if bytes[end] == b'\'' { break; }
                        else { end += 1; }
                    }
                } else {
                    end += text[end..].chars().next().unwrap().len_utf8();
                }
                if end < bytes.len() && bytes[end] == b'\'' { at = end + 1; }
                else { at += 1; } // Lifetime, not a character literal.
            } else if bytes[at..].starts_with(empty_authority) {
                // The native checker enforces this declaration on the original source.
                out.resize(out.len() + empty_authority.len(), b' ');
                at += empty_authority.len();
                continue;
            } else if bytes[at..].starts_with(directory_identity)
                && (at == 0 || !(bytes[at - 1].is_ascii_alphanumeric()
                    || matches!(bytes[at - 1], b'_' | b':' | b'#')))
                && (at + directory_identity.len() == bytes.len()
                    || !(bytes[at + directory_identity.len()].is_ascii_alphanumeric()
                        || bytes[at + directory_identity.len()] == b'_')) {
                // Rust's std::io has no capability Directory.
                out.extend_from_slice(b"crate::host::directory_identity");
                at += directory_identity.len();
                continue;
            } else {
                at += 1;
            }
        }
        out.extend_from_slice(&bytes[start..at]);
    }
    String::from_utf8(out).unwrap()
}

fn rust_bindings(input: &Path, text: String) -> String {
    let structural = matches!(input.file_name().and_then(|name| name.to_str()),
        Some("structure_edit.vva" | "structure_write.vva" | "structure_refactor.vva" | "structure_replay.vva"));
    let mut out = String::new();
    for line in text.split_inclusive('\n') {
        if structural && line.trim_start().starts_with("use std::json::") {
            let rebound = line.replacen("use std::json::", "use crate::source_json::", 1);
            out.push_str(&rebound.replace("{self,", "{self as json,"));
        } else { out.push_str(line); }
    }
    if input.ends_with("src/lib.vva") {
        out = out.replace("pub use std::sha256;", "#[path = \"../library/sha256.vva\"]\npub mod sha256;");
    }
    if input.ends_with("src/ir_binary.vva") {
        out = out.replacen("\nsealed struct Reader<'a>", "\n       struct Reader<'a>", 1);
    }
    if input.ends_with("src/check.vva") {
        out.push_str("\n#[path = \"check/driver.rs\"]\npub(crate) mod driver;\n");
    }
    if input.ends_with("src/store.vva") {
        for module in ["budget", "budget_io", "budget_host"] {
            out = out.replace(&format!("\nmod {module};\n"),
                &format!("\n#[path = \"store/{module}.rs\"]\nmod {module};\n"));
        }
    }
    for module in ["budget", "budget_host"] {
        if input.ends_with(format!("src/store/{module}.vva")) {
            out = out.replace("\nmod cases;\n",
                &format!("\n#[path = \"{module}/cases.rs\"]\nmod cases;\n"));
        }
    }
    if input.ends_with("src/units.vva") {
        out = out.replace("\npub(crate) mod plan_disk;\n",
            "\n#[path = \"units/plan_disk.rs\"]\npub(crate) mod plan_disk;\n");
        out = out.replace("\npub(crate) mod packages;\n",
            "\n#[path = \"units/packages.rs\"]\npub(crate) mod packages;\n");
    }
    if input.ends_with("src/units/plan_disk.vva") {
        for module in ["input", "tokens", "parser", "schedule", "tests"] {
            out = out.replace(&format!("\nmod {module};\n"),
                &format!("\n#[path = \"plan_disk/{module}.rs\"]\nmod {module};\n"));
        }
    }
    if input.ends_with("src/structure_write.vva") {
        out = out.replace("use std::collections::BTreeSet;",
            "use std::collections::BTreeSet;\nuse crate::host::{Directory, Entropy, File, World};");
    }
    if input.ends_with("src/test_runner.vva") {
        out = out.replace("\nuse std::json;\n", "\nuse crate::source_json as json;\n");
    }
    if input.ends_with("src/native/units.vva") {
        out = out.replacen("use super::*;", "use super::*;\nuse crate::host::{File, World};", 1);
    }
    // Source capability prelude names are explicit only in the Rust mirror.
    // Child modules using super::* inherit these same real host types.
    for (file, names) in [
        ("src/source.vva", "File"),
        ("src/native/records.vva", "File, World"),
        ("src/native/units/image_tables.vva", "File"),
        ("src/check/driver/uefi.vva", "World"),
        ("src/check/driver/units/inputs_disk.vva", "File"),
        ("src/check/driver/units/law.vva", "World"),
        ("src/check/driver/units/retained.vva", "File"),
        ("src/units/plan_disk.vva", "File, World"),
        ("src/store/budget.vva", "Clock, File, World"),
        ("src/store/budget_io.vva", "Clock, Directory, File"),
    ] {
        if input.ends_with(file) {
            out.push_str(&format!("\nuse crate::host::{{{names}}};\n"));
        }
    }
    if input.ends_with("src/check/driver.vva") {
        out.push_str("\nuse crate::host::{Child, Clock, Directory, File, Listener, Process, World};\n");
        for module in ["structure", "units", "help", "uefi"] {
            out = out.replace(&format!("\nmod {module};\n"),
                &format!("\n#[path = \"driver/{module}.rs\"]\nmod {module};\n"));
        }
    }
    if input.ends_with("src/meaning.vva") {
        out = out.replace("\npub(crate) mod certificate_names;\n",
            "\n#[path = \"meaning/certificate_names.rs\"]\npub(crate) mod certificate_names;\n");
    }
    if input.ends_with("src/check/driver/units/law.vva") {
        for module in ["call", "cursor", "model", "signed", "site", "transition"] {
            out = out.replace(&format!("\nmod {module};\n"),
                &format!("\n#[path = \"law/{module}.rs\"]\nmod {module};\n"));
        }
    }
    if input.ends_with("src/check/driver/units.vva") {
        out = out.replace("\npub(super) mod certificate;\n",
            "\n#[path = \"units/certificate.rs\"]\npub(super) mod certificate;\n");
        for module in ["inputs", "inputs_disk", "law", "retained", "review"] {
            out = out.replace(&format!("\nmod {module};\n"),
                &format!("\n#[path = \"units/{module}.rs\"]\nmod {module};\n"));
        }
    }
    if input.ends_with("src/check/driver/structure.vva") {
        out = out.replace("\nmod join_evidence;\n",
            "\n#[path = \"structure/join_evidence.rs\"]\nmod join_evidence;\n");
        out = out.replace("use super::{Options, Stats, Memo};",
            "use super::{Options, Stats, Memo};\nuse crate::host::World;");
        out = out.replace("use super::Options;", "use super::Options;\n    use crate::host::World;");
    }
    if structural || input.ends_with("src/semantic_facts.vva") {
        out = out.replace("std::str::trim_ascii(", "crate::trim_source_ascii(");
    }
    adapt_source_tokens(&out)
}

fn mirror(source: &Path, destination: &Path, rust_modules: bool) -> io::Result<()> {
    fs::create_dir_all(destination)?;
    let mut entries = fs::read_dir(source)?.collect::<Result<Vec<_>, _>>()?;
    entries.sort_by_key(|entry| entry.file_name());
    for entry in entries {
        let input = entry.path();
        let output = destination.join(entry.file_name());
        let kind = entry.file_type()?;
        if kind.is_symlink() {
            // Source trees hold no directory links; keep any link as a link.
            symlink(fs::read_link(&input)?, &output)?;
        } else if kind.is_dir() {
            mirror(&input, &output, rust_modules)?;
        } else {
            fs::copy(&input, &output)?;
            if rust_modules && input.extension().is_some_and(|extension| extension == "vva") {
                fs::write(output.with_extension("rs"), rust_bindings(&input, fs::read_to_string(&input)?))?;
            }
        }
    }
    Ok(())
}

fn main() -> io::Result<()> {
    let root = PathBuf::from(env::var_os("CARGO_MANIFEST_DIR").unwrap()).join("..");
    let output = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    let source = output.join("source");
    if source.exists() { fs::remove_dir_all(&source)?; }
    for name in ["src", "library"] {
        println!("cargo:rerun-if-changed=../{name}");
        mirror(&root.join(name), &source.join(name), name == "src")?;
    }
    for (file, module) in [("lib.rs", "language"), ("embedded.rs", "embedded"),
        ("semantic_store.rs", "semantic_store"), ("semantic_query.rs", "semantic_query"), ("units.rs", "units"),
        ("residual.rs", "residual"), ("unit_interpreter.rs", "unit_interpreter")] {
        let path = source.join("src").join(file);
        fs::write(
            output.join(format!("{module}-module.rs")),
            format!("#[path = {path:?}]\nmod {module};\n"),
        )?;
    }
    let json = fs::read_to_string(root.join("library/json.vva"))?
        .replace("use crate::{BTreeSet, CheckedArithmetic, Option, Result, String};", "use std::collections::BTreeSet;")
        .replace("use crate::option::", "use std::option::")
        .replace("use crate::result::", "use std::result::")
        .replace("crate::fmt::", "std::fmt::");
    let json_path = source.join("library/json.rs");
    fs::write(&json_path, json)?;
    fs::write(output.join("source-json-module.rs"),
        format!("#[path = {json_path:?}]\npub mod source_json;\n"))?;
    Ok(())
}

#[test]
fn source_token_adaptation_preserves_literals_and_comments() {
    let text = concat!(
        "#[authority()]\n",
        "fn call<'a>(root: &'a mut Directory) { std::io::directory_identity(root); }\n",
        "let quoted = \"std::io::directory_identity(root) #[authority()]\";\n",
        "let raw = r###\"std::io::directory_identity(root) #[authority()]\"###;\n",
        "let byte_raw = br#\"std::io::directory_identity(root)\"#;\n",
        "let quote = '\\\"'; let unicode = 'λ'; let apostrophe = '\\\'';\n",
        "// std::io::directory_identity(root) #[authority()]\n",
        "/* outer /* std::io::directory_identity(root) #[authority()] */ tail */\n",
        "other::std::io::directory_identity(root); std::io::directory_identity_extra(root);\n",
        "fn again() { std::io::directory_identity(root); }\n",
    );
    let expected = text.replacen("#[authority()]", "              ", 1)
        .replace("{ std::io::directory_identity(root); }", "{ crate::host::directory_identity(root); }");
    assert_eq!(adapt_source_tokens(text), expected);
}
