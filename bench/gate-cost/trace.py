"""Add the same transient observations to each side in a throwaway worktree."""

from pathlib import Path


def insert(anchor, extra, *, before=False):
    global text
    if text.count(anchor) != 1:
        raise ValueError(f"expected one trace site in {path} for {anchor!r}")
    extra = extra.removeprefix("\n")
    text = text.replace(anchor, extra + anchor if before else anchor + extra)


path = Path("src/driver.vva")
text = path.read_text()
insert('    stats.count("emitted_bytes", bytes.len());\n    stats.mark("native_encode")?;\n', r'''
    if stats.enabled && capture && !options.roundtrip {
        let image = sha256::hex_digest(&bytes);
        let row = memo.test_rerun;
        stats.count(&format!("gate_image_{row}_{image}"), 1usize);
        stats.mark("trace")?;
    }
    if stats.enabled && options.roundtrip {
        world.stderr().write(format!("GATE_RUN_ELF {}\n", sha256::hex_digest(&bytes)).as_bytes());
        stats.mark("trace")?;
    }
''')
insert('        memo.test_rerun += 1;\n', r'''
        stats.mark("batch_setup")?;
        let trace_start = stats.previous;
        if stats.enabled && options.roundtrip {
            world.stderr().write(format!("GATE_REQUEST {index} {} {}\n", request.command, request.path).as_bytes());
        }
''')
insert('                    record(world, index, engine, false, &outcome);\n                }\n', r'''
                stats.mark("compile_refusal")?;
                if stats.enabled && options.roundtrip {
                    world.stderr().write(format!("GATE_REJECT {index} {} {}\n", stats.previous - trace_start, sha256::hex_digest(outcome.diagnostic.as_bytes())).as_bytes());
                }
''')
insert('        if options.roundtrip {\n', r'''
            stats.mark("compile_finish")?;
            if stats.enabled { world.stderr().write(format!("GATE_COMPILE {index} {}\n", stats.previous - trace_start).as_bytes()); }
''')
insert('                return Err(format!("E_TEST IR roundtrip changed {}", request.path));\n            }\n', r'''
            stats.mark("roundtrip_ir")?;
            if stats.enabled { world.stderr().write(format!("GATE_IR {index} {}\n", sha256::hex_digest(encoded.as_bytes())).as_bytes()); }
            stats.mark("trace")?;
''')
insert('                    return Err(format!("E_TEST optimized IR roundtrip changed {}", request.path));\n                }\n', r'''
                stats.mark("roundtrip_ir")?;
                if stats.enabled { world.stderr().write(format!("GATE_OPT_IR {index} {}\n", sha256::hex_digest(encoded_native.as_bytes())).as_bytes()); }
                stats.mark("trace")?;
''')
insert('                    let name = &checked.original().program().functions[selected].name;', r'''
                    stats.mark("batch_runtime")?;
''', before=True)
insert('                    if original != repeated { return Err(format!("E_TEST IR roundtrip changed native bytes for {}", request.path)); }', r'''
                    stats.mark("roundtrip_emit")?;
''', before=True)
insert('                    if original != repeated { return Err(format!("E_TEST IR roundtrip changed native bytes for {}", request.path)); }\n', r'''
                    stats.mark("compare_native")?;
                    if stats.enabled { world.stderr().write(format!("GATE_ELF {index} {}\n", sha256::hex_digest(&original)).as_bytes()); }
                    stats.mark("trace")?;
''')
insert('                            if original != reused {', r'''
                            stats.mark("batch_emit")?;
''', before=True)
insert('            // The ordinary finite test route witnesses the report against the', r'''
            if request.command == "run" && engine == "interpreter" { stats.mark("interpret")?; }
            else { stats.mark("batch_outcome")?; }
''', before=True)
insert('            outcomes.push(outcome);\n', r'''
            stats.mark("batch_record")?;
        }
        if stats.enabled && options.roundtrip {
            world.stderr().write(format!("GATE_OUTCOME {index} {}\n", sha256::hex_digest(&encode_outcomes(true, &outcomes))).as_bytes());
        }
        if stats.enabled && !options.roundtrip {
            let row = memo.test_rerun;
            let key = request_key(&request);
            let inputs = sha256::hex_digest(&store::encode_inputs(&memo.inputs));
            let original = sha256::hex_digest(ir_text::write(checked.original().program()).as_bytes());
            let selected = sha256::hex_digest(ir_text::write(checked.native().program()).as_bytes());
            let result = sha256::hex_digest(&encode_outcomes(true, &outcomes));
            stats.count(&format!("gate_extra_{row}_{key}_{inputs}_{original}_{selected}_{result}"), 1usize);
            stats.mark("trace")?;
''')
insert('            memo.remember(&request, "test", &encode_outcomes(true, &outcomes));\n        }\n', r'''
        stats.mark("batch_remember")?;
''')
path.write_text(text)

path = Path("src/test_runner.vva")
text = path.read_text()
insert('        if stats { world.stderr().write(&capture.stderr); }\n', r'''
        let mut trace_clock = world.clock();
        let trace_start = if stats {
            world.stderr().write(format!("GATE_RECORDS {}\n", std::sha256::hex_digest(&capture.stdout)).as_bytes());
            trace_clock.nanoseconds().map_err(|e: i64| io("clock", e))?
        } else { 0usize };
''')
insert('            count += 1;\n', r'''
        }
        if stats {
            let ns = trace_clock.nanoseconds().map_err(|e: i64| io("clock", e))? - trace_start;
            world.stderr().write(format!("GATE_COMPARE {count} {ns}\n").as_bytes());
''')
path.write_text(text)

# This diagnostic fixture embeds its temporary directory in located artifacts.
# Keep exclusive creation, bind its live bytes before cleanup, and use one name.
path = Path("tests/diagnostics/test_library_directory.sh")
text = path.read_text()
temp = "test_root=$(mktemp -d target/programs-library-selection.XXXXXX)"
if text.count(temp) != 1:
    raise ValueError("unexpected temporary directory")
text = text.replace(temp, """# Isolated gate trace. Keep source paths stable in located IR and native bytes.
test_root=target/programs-library-selection.traced
mkdir "$test_root"\n""".rstrip())
insert("\nCASE\n", """printf 'GATE_INPUT %s %s\\n' "$(sha256sum "$test_root/case.vva" | cut -d' ' -f1)" "$test_root/case.vva"
""")
path.write_text(text)
