//! Bootstrap source-library byte provisioning. Owned compilation takes these as ordinary inputs.
use velvalia::source::SourceInput;

/// Explicit bootstrap library inputs. Callers include these files in their bundle;
/// parse_bundle never substitutes bytes that are absent from that bundle.
pub fn standard_library() -> Vec<SourceInput> {
    [
        ("$std/lib.vva", include_str!("../../library/lib.vva")),
        ("$std/prelude.vva", include_str!("../../library/prelude.vva")),
        ("$std/sequence.vva", include_str!("../../library/sequence.vva")),
        ("$std/buffer.vva", include_str!("../../library/buffer.vva")),
        ("$std/timers.vva", include_str!("../../library/timers.vva")),
        ("$std/json.vva", include_str!("../../library/json.vva")),
        ("$std/hmac.vva", include_str!("../../library/hmac.vva")),
        ("$std/time.vva", include_str!("../../library/time.vva")),
        ("$std/text.vva", include_str!("../../library/text.vva")),
        ("$std/text_lower.vva", include_str!("../../library/text_lower.vva")),
        ("$std/bytes.vva", include_str!("../../library/bytes.vva")),
        ("$std/string.vva", include_str!("../../library/string.vva")),
        ("$std/str.vva", include_str!("../../library/str.vva")),
        ("$std/sha256.vva", include_str!("../../library/sha256.vva")),
        ("$std/char.vva", include_str!("../../library/char.vva")),
        ("$std/fmt.vva", include_str!("../../library/fmt.vva")),
        ("$std/iter.vva", include_str!("../../library/iter.vva")),
        ("$std/hash.vva", include_str!("../../library/hash.vva")),
        ("$std/hash_map.vva", include_str!("../../library/hash_map.vva")),
        ("$std/hash_set.vva", include_str!("../../library/hash_set.vva")),
        ("$std/vec_deque.vva", include_str!("../../library/vec_deque.vva")),
        ("$std/binary_heap.vva", include_str!("../../library/binary_heap.vva")),
        ("$std/integer.vva", include_str!("../../library/integer.vva")),
        ("$std/io.vva", include_str!("../../library/io.vva")),
        (
            "$std/ordered_map.vva",
            include_str!("../../library/ordered_map.vva"),
        ),
        (
            "$std/ordered_set.vva",
            include_str!("../../library/ordered_set.vva"),
        ),
    ]
    .into_iter()
    .map(|(path, text)| SourceInput {
        path: path.to_string(),
        text: text.to_string(),
    })
    .collect()
}
