#!/usr/bin/env bash
# Generate cumulative one-body mutations of the compiler driver.
# The workload is deliberately not a proposed production patch.
set -euo pipefail
base=$1
destination=$2
mkdir -p "$destination"
cp "$base" "$destination/base"
for n in {1..6}; do
    OLD='\"route\":\"compiler\"' NEW="\\\"route\\\":\\\"parse00$n\\\"" awk '
    at=index($0, ENVIRON["OLD"]) {
        n++
        $0=substr($0, 1, at-1) ENVIRON["NEW"] substr($0, at+length(ENVIRON["OLD"]))
    }
    { print }
    END { if (n != 1) exit 1 }
' "$base" > "$destination/edit$n"
done
# Each real edit changes a single body relative to the preceding real edit.
# Deliberately do not pad additions/removals back to old source coordinates.
# A cache miss caused by shifted source positions is part of the workload.
sed 's/digits\[(\*byte \& 15) as usize\]/digits[(*byte % 16) as usize]/' "$base" > "$destination/real1"
sed '/^fn milliseconds(nanoseconds: usize) -> String {$/a\    let whole = nanoseconds / 1000000;
    /^fn milliseconds(/,/^}/s/^        nanoseconds \/ 1000000,$/        whole,/' "$destination/real1" > "$destination/real2"
sed '/^fn quoted(/,/^}/s/String::from_utf8(bytes).unwrap()/text(bytes, "quoted").unwrap()/' "$destination/real2" > "$destination/real3"
sed '/^fn location(/,/^}/ { /Some(0) =>/a\        Some(index) if index + 1 == path.len() => (path[..index].to_string(), ".".to_string()),
}' "$destination/real3" > "$destination/real4"
sed '/^    stats.count("macro_expansion_attempts", loaded.macro_expansion_attempts);$/d' "$destination/real4" > "$destination/real5"
sed '/^fn split(/,/^}/s/\<start\>/begin/g' "$destination/real5" > "$destination/real6"
previous="$destination/base"
for n in {1..6}; do
    if cmp -s "$previous" "$destination/real$n"; then
        echo "real edit $n did not change the pinned workload" >&2
        exit 1
    fi
    # Fail instead of silently measuring a different workload.
    diff -U0 "$previous" "$destination/real$n" > "$destination/real$n.diff" || test "$?" = 1
    previous="$destination/real$n"
done
