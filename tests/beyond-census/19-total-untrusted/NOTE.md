# Total on untrusted input

For any input byte slice, [`ir_binary::read`](../../../src/ir_binary.vva) must
return an `Option`, and [`http_protocol::parse_with_methods`](../../../library/http_protocol.vva)
must return a `Result` for any supplied methods string. Allocation and stack
exhaustion are excluded.

The census stages the production decoder and its IR types with a two-module
root. It selects `ir_binary::read` and independently selects `parse_with_methods`
on the production parser file. For each entry it counts `site` rows marked
`residual` in the [ordinary report](../../../docs/ir.md#residual-instruction-report).
Counts include the selected checked call and owned-cleanup closure and may
include several instruction/class pairs on one source line.

| Entry | Explicit | Arithmetic | Division | Shift | Index | Range | Total |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `ir_binary::read` | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `http_protocol::parse_with_methods` | 0 | 0 | 0 | 0 | 0 | 0 | 0 |

Exact Boolean-edge replay discharges the decoder fallback instructions.
Decoder operation names use a checked borrowed UTF-8 view. The HTTP parser
returns status 400 when request text fails UTF-8 validation.

Strict checked guards against an exact immutable slice length discharge three
decoder indices and ten parser indices. The proof tracks the scalar slot
occupant and applies at the numeric instruction that indexes the slice.
The same relation proves that adding one to that index stays representable.
This discharges three decoder additions and eight parser additions.
The shared half-open range proof checks both endpoints against the exact
extent and discharges one parser range. A strict bound below another current
`usize` discharges seventeen decoder increments and one parser increment.
`Reader::byte` checks its local cursor against a copy of its input descriptor.
This discharges both its byte index and its one-step advance.

The sealed Reader proof checks every representation producer and write in
the admitted production decoder. Constructor 68/2 starts with position zero.
Byte at 79/32, fixed-width read at 179/71 and take at 69/27 preserve the
original input loan and the position bound on every normal exit. The replay
checks the indexed byte and fixed-width reads and the exact half-open slice
through the checked IR edges. This discharges nine remaining decoder sites.

Unsigned operand checks establish the count divisor, the varint shift and its
advance, and a string-comparison subtraction in the decoder closure. The same
facts discharge a constant divisor in the parser. The Reader methods check
their current operands before arithmetic and return failure at the guard.

The CRLF scanner returns the checked line and remaining input as borrowed
slices. Its indices 19/14 and 19/66, advances 19/37 and 19/88, and ranges
19/114 and 19/120 are discharged. The parser consumes each header line from
the returned remainder and no longer recomputes their endpoints. This
removes nine residual sites in the selected parser closure.

Checked equality or ordering between immutable slice parameter lengths
survives a loop. It discharges the second slice index at 0/36 for equal
extents and 2/36 for ordered extents in the focused fixture. The unrelated
third slice's 1/37 stays residual. The UTF-8 equality helper compares
through the same generic byte-slice equality, retiring its remaining
decoder comparison sites and one parser index.

The decoder reads its magic through the checked Reader range and counts
return leaves and specification clauses down under positive guards. The
selected checked production decoder closure now reports zero residual
instruction/class pairs and still records the sealed Reader invariant.
The parser splits the request line and headers at checked delimiter positions.
It uses shared validated ranges for the method, target, version, field name,
and field value. Comma-separated options scan one bounded field at a time.
Space and tab trimming checks both endpoints, and case-insensitive equality
uses checked equal extents for its two indices. This retires 46 parser sites.
Authority validation bounds the optional port and checks decimal bytes in
place. The path scanner splits the raw question mark before percent
decoding. Checked byte reads and advances consume each percent triplet, and
the two nibbles combine into the decoded byte. These changes retire 29
parser sites.

The decimal content-length scanner checks the input extent on every byte
and bounds each digit before subtraction. A checked unsigned result interval
carries the product bound into the addition at 10/85 and 10/136. At the
largest allowed prefix, the final digit must fit within the remainder of
the unsigned maximum divided by ten. The parser accepts the maximum
representable length and returns status 400 for the next value.

Both production closures now have zero residual instruction/class pairs.
The census retains the open row for the broader claim that each entry
returns for every supplied input. That claim also requires termination.
