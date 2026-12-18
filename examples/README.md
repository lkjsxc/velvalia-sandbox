# Executable consumers

Run these commands from the repository root after `sh tools/bootstrap.sh`.

## Hello

`hello.vva` writes through an owned `Stdout` derived from its `World` entry:

```sh
target/velvalia run examples/hello.vva
target/velvalia run examples/hello.vva --engine interpreter
```

## Document revision

[`document_tree`](document_tree/main.vva) revises a garden work plan in place.
Heading, paragraph and checklist components own their data. A shared arena
owns the nodes, and generational handles keep their identities through a move
and reject stale edits after a deletion. A layout pass wraps paragraphs and
maps each surviving node to its line range.

```sh
target/velvalia check examples/document_tree
target/velvalia run examples/document_tree
target/velvalia run examples/document_tree --engine interpreter
```

The manifest grants only `Stdout`. Both methods declare empty authority ceilings
on the `Component` trait. The revision declares its own empty ceiling and
destroys the tree before writing the report.

## Independently checked document units

[`document_units`](document_units/units.vva) retains the document revision
behavior while separating `components` (owned `Box<dyn Component>` nodes in an
arena) from `app` (the only `Stdout` owner). Both trait methods inherit
`requires`/`ensures` predicates from their declarations and carry empty host
authority ceilings. The app mutates the graph, renders the layout and prints.

```sh
key=$(sh tools/store-key.sh)
target/velvalia build-units units.vva --source-dir examples/document_units \
    --store target/store --store-key "$key" --grant output -o target/document-units
target/document-units
target/velvalia run examples/document_units --engine interpreter
bash tools/document-units-test.sh target/velvalia
```

The focused test asserts byte-for-byte native/interpreter output, independent
cold/warm admission, component-only rechecking after a method-body edit, and
rejection of modified authenticated imported predicate/authority graphs.

## Independently checked scheduling units

[`schedule_units`](schedule_units/units.vva) parses a line-oriented work plan,
resolves task references, detects cycles, schedules people around dependencies,
weekends and holidays, and renders workload, deadline and timeline reports.
It also renders parse and validation errors from two invalid inputs. The eight
units share generic vector insertion and checked arithmetic/calendar contracts.
Only the app owns stdout authority; the remaining units have empty ceilings.

```sh
key=$(sh tools/store-key.sh)
target/velvalia build-units units.vva --source-dir examples/schedule_units \
    --store target/store --store-key "$key" --grant output -o target/schedule-units
target/schedule-units
target/velvalia run examples/schedule_units --engine interpreter
bash tools/schedule-units-test.sh target/velvalia
```

The test compares the linked unit executable, whole native executable and
whole interpreter against a hand-checked expected report, then verifies an
observable core-only edit, its certificate, and rejection of widened authority.

## Llama-2 inference

[`llama`](llama/units.vva) runs llama2.c version-0 checkpoints and their
`tokenizer.bin` with greedy decoding. It is written from the checkpoint format
and the model math, in four units: `math` (binary32 kernels and pure-source
exp, pow, sin and cos), `tokenizer` (byte-pair encoding with byte fallback),
`transformer` (checkpoint parsing, KV cache, rotary grouped-query attention and
SwiGLU) and `app`. The first three declare empty authority ceilings on every
function. `app` alone holds Arguments, the model ReadDirectory, Clock, Stdout and
Stderr, and prints the text to stdout and its load and decode timing to stderr.

```sh
export LLAMA_MODELS=/path/to/models   # stories260K.bin, tok512.bin, ...
target/velvalia build examples/llama -o target/llama
target/llama stories260K.bin tok512.bin 128 "Once upon a time"
target/velvalia run examples/llama --engine interpreter -- stories260K.bin tok512.bin 8 "Once upon a time"
bash tools/llama-test.sh target/velvalia
```

The focused test regenerates a small synthetic checkpoint and tokenizer
([generator](llama/fixture/make.py)) and compares the unit executable, the whole
native executable and the interpreter with upstream llama2.c output for three
prompts. It also checks that a math-only edit rechecks one unit with a
one-instance certificate, and that reading the environment inside `transformer`
is refused. Weights from real checkpoints are not stored in the repository.
[`tools/llama-reproduce.sh WORK [--interpreter]`](../tools/llama-reproduce.sh)
downloads stories260K and stories15M, checks their SHA-256, builds upstream
llama2.c at a pinned commit with `-O2`, `-O3` and `-O3 -march=native`, compares
128 greedy tokens and reports the median decode rate of five runs.

## GGUF inference

[`gguf_main.vva`](llama/gguf_main.vva) runs single-file GGUF v2/v3 `llama`
models with greedy decoding. The loader reads metadata, tensors and the embedded
tokenizer from the granted model `ReadDirectory`; it has no environment or
process authority. F32, F16, BF16, F64, Q4_0, Q4_1, Q5_0, Q5_1, Q8_0 and Q6_K
tensors can be mixed, including tied or separate output weights. Grouped-query
attention, the KV cache, model-specific RoPE theta and linear scaling, and
RMSNorm epsilon use the same checked Transformer as the llama2.c example.

Weights are dequantized to F32 during loading. This keeps the inference kernel
small and shared, but requires approximately four bytes per weight plus the
input file and runtime state; large models therefore need corresponding memory
headroom. The supported tokenizer is the GGUF SentencePiece form (`llama` or
`replit`), with Viterbi encoding, byte fallback and special-token IDs. Prompts
are raw text: chat templates are not applied. Other architectures, tokenizer
models, RoPE scaling modes and quantization types, including Q4_K_M, are
refused explicitly rather than run with approximate semantics.

```sh
target/velvalia build examples/llama/gguf_main.vva -o target/llama-gguf \
    --grant arguments --grant models=/path/to/models \
    --grant clock --grant output --grant errors
target/llama-gguf model-Q4_0.gguf 128 "Once upon a time"
bash tools/gguf-test.sh target/velvalia
```

`STEPS` counts forward passes including prompt tokens; zero selects the model
context length, and generation stops at the GGUF EOS token. The pinned fixture
and [generator](llama/fixture/make_gguf.py) cover mixed Q4_0/Q6_K tensors,
Grouped-Query Attention, SentencePiece prompts, UTF-8 and byte fallback. The
`gguf` suite compares native output with the equivalent legacy checkpoint,
runs the interpreter, and checks truncated-input refusal.

## HTTP documents

`http.vva` serves files below a granted `Directory`. Its entry declares the six
capabilities it needs:

```rust
pub fn main(output: Stdout, mut root: Directory, listener: Listener,
    clock: Clock, ready: Readiness, stop: Stop)
```

The output stream publishes the bound port, the directory supplies document
bytes, the listener accepts connections, the clock supplies deadlines and UTC time,
readiness interleaves owned connections, and Stop supplies the SIGTERM request.
The executable has no `World`, process capability or ambient filesystem access.

Inspect authority from checked source or from its checked IR:

```sh
target/velvalia authority examples/http.vva
target/velvalia ir examples/http.vva -o target/http.vvair
target/velvalia authority target/http.vvair
```

Build with each entry grant supplied explicitly. Port zero asks the kernel to
choose a free local port; the program prints `port NUMBER` after startup.

```sh
target/velvalia build examples/http.vva --profile \
    --grant output --grant root=docs \
    --grant listener=127.0.0.1:0 --grant clock --grant ready --grant stop -o target/http
target/http
```

From another terminal, substitute the printed port:

```sh
target/velvalia build tools/http-get.vva --grant output --grant input \
    --grant target=127.0.0.1:NUMBER -o target/http-get
printf 'GET /language.md HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' | target/http-get
```

The server runs until its owner stops it. Profiling is a separate, explicit build
grant: `--profile` writes `target/http.samples.PID`, where PID has twenty decimal
digits. The file contains its function map and remains readable after termination.

```sh
target/velvalia profile target/http.samples.PID
```

### Request behavior

The server supports GET and HEAD with HTTP/1.0 or HTTP/1.1 request lines. It sends
an HTTP/1.1 response with Content-Length. HTTP/1.1 connections stay open by default;
HTTP/1.0 requires `Connection: keep-alive`. `Connection: close` always wins.
Pipelined requests retain their exact body boundaries. HEAD reports the GET length
without a body. The root path serves `language.md`; query text does not select a
different file. Response headers include a UTC HTTP Date and elapsed monotonic nanoseconds.
Accepted sockets use `accept_nodelay()` so separate header and body writes do not
wait for Nagle batching. `std::buffer::ReadBuffer` snapshots files in owned chunks
before any response bytes are sent; its chunk size does not limit file size.

Header bytes accumulate in growable storage using fixed read chunks. There is no
header-size acceptance cap. Content-Length request bodies are drained before the
response; transfer encodings return 501. Expect headers return 417 before body
reading, so a sender waiting for 100 Continue receives an immediate final reply.
Malformed framing, headers or path
encoding return 400, unsupported methods return 405 with `Allow: GET, HEAD`,
and an unsupported HTTP version returns 505.

Percent-decoded paths remain relative to the directory capability. The directory
operation enforces confinement, including symlinks: an inward link can be opened,
while a path or symlink escaping the granted root returns 403. Missing documents
return 404. Each connection has explicit owned state and nonblocking I/O. A silent
connection gets a 60-second idle deadline. Its first request byte starts a fixed
two-second header/body deadline; a response gets a fixed two-second write deadline.
Neither deadline extends when a peer makes tiny progress. Buffered pipelined requests
retain their receive time while an earlier response is written; expired lookahead
closes before dispatch after that response finishes. A request-side half-close
still receives replies to complete buffered requests within their deadline.

An optional `.http-policy` file beneath the granted root sets application timeouts:
three decimal lines give idle, whole-request and whole-write seconds, respectively.
An optional fourth line gives the shutdown drain duration; it defaults to five seconds.
Existing three-line policy files retain their meaning. Values must be positive and fit the monotonic nanosecond representation. Without
this file the defaults above apply; malformed policy stops startup with a located
message. The interpreted functional fixture explicitly uses `60`, `120`, `120`
because interpreting the large-header case exceeds the native two-second request
policy. Native functional and hostile-peer measurements retain the defaults.

Network work is bounded per connection turn. An indexed heap keeps one deadline
per live slot; repeated requests do not accumulate stale timers. Closed slots are
reused only after the current event batch is consumed. File snapshots are still
read synchronously before the response; response transmission yields under
backpressure through `ReadBuffer::write_some` and an owned `WriteCursor`.

`sh tools/http-deadline.sh` checks buffered header/body expiry behind a backpressuring
response, a later read that starts another request, and a fresh request after idle.
The native HTTP gate runs these cases after its functional server exits.

`library/http_server.vva` shares the connection engine through an ordinary generic handler;
`http.vva` supplies the static-file handler and `journal/main.vva` supplies the journal.
`library/http_protocol.vva` parses requests with the handler's allowed method list. Its native test functions
cover request syntax and incremental header recognition through both execution
routes:

```sh
target/velvalia test library/http_protocol.vva --jobs 1
```

### Graceful stop

The server publishes `stop-target PID` beside its port. Send SIGTERM to that PID
to request shutdown. For a native executable it is the executable's own PID.
For an interpreted execution it is the owned syscall broker's PID: signaling the
compiler process itself remains an abrupt interpreter termination. The explicit
endpoint avoids pretending that a frozen-seed host has acquired a new signal handler.

The first observed stop event closes the listener and idle peers. Each active
connection freezes the bytes already read into its owned input buffer. The server
finishes its current request/response and each pipelined request whose first byte
was in that buffer. Later bytes may complete those admitted requests, including
a partial final body; they cannot admit another request. The last response closes
the connection. Headers transmitted before shutdown may already advertise
keep-alive; the connection still closes after its final admitted response. A peer
that sends unadmitted bytes may observe a TCP reset after that complete response.

The drain has one absolute deadline, five seconds by default. Existing request
and write deadlines remain in force and are shortened when the drain ends sooner.
Progress and repeated SIGTERM never extend it. When connections finish or expire,
the journal syncs its log and directory, then the executable prints `stopped`
and exits 0. Sync failure prints an error and exits unsuccessfully. Synchronous
handler work and the final filesystem sync still depend on the filesystem making
progress; the deadline bounds network draining.

`stopping DEADLINE` reports the absolute monotonic drain deadline for supervisors.
Stop claims SIGTERM for the execution lifetime; its requested state is sticky
after consumption. A repeated signal during final cleanup does not change exit 0.

```sh
sh tools/http-stop.sh
# Select a compiler:
sh tools/http-stop.sh --compiler target/velvalia
# Tiny interpreted consumer smoke using the published broker endpoint:
sh tools/http-stop.sh --engine interpreter
```

This native check uses an explicit two-second fourth policy line. It tests a
backpressured pipeline, an admitted incomplete body, idle closure, refusal of
new connections and requests after stop, a nonreader, an unfinished header,
a repeated SIGTERM, HTTP Date headers, and successful exit at the fixed deadline.
The interpreted smoke uses only a three-byte document and checks GET, completion
of an admitted partial request, idle closure, repeated SIGTERM to the verified
broker child, and exit 0. Both checks run in the regular gate with weight two.
Their clients, server/broker, port, FIFO and temporary files are removed afterwards.

## Outbound clients and persistent traffic

`Connector` grants one numeric IPv4 TCP destination. Its `connect()` method returns
an owned `File` stream; the caller cannot substitute another destination.
`tools/http-get.vva` accepts a raw request on its granted input and writes one
framed response to its granted output. It recognizes HEAD and Content-Length.

`tools/http-test.vva` connects directly through velvalia and checks GET/HEAD bytes
and headers, missing files, traversal and symlinks, malformed requests, request
bodies, a 65,537-byte header, persistent requests and pipelining.
`tools/http-load.vva` holds one TCP connection open, pipelines requests, and checks
every response's status, framing and exact body against its granted fixture.
It reports elapsed monotonic nanoseconds, requests/second and the validation mode.
The default `--verification full` compares every body byte. `--verification framing`
checks every status, length and connection policy and drains every body, while
skipping byte comparisons to measure beyond a verifying client's CPU limit.
Client startup and connection setup are outside the sustained measurement.

`tools/http-test.sh` builds these programs and a profiled server, grants a private
copy of the documentation, and chooses a fresh loopback port. No external HTTP
client is involved.

```sh
# Functional requests plus a short persistent measurement:
sh tools/http-test.sh --seconds 2
# Framing-only throughput; functional cases still compare exact bodies:
sh tools/http-test.sh --seconds 30 --verification framing
# Functional requests through the independent interpreter:
sh tools/http-test.sh --engine interpreter --seconds 0
```

The harness records the host load average beside elapsed measurements and samples
server RSS, virtual size and peak RSS. It prints the source CPU profile after
stopping and reaping its server. The watchdog, pipeline size and duration are
test settings, not language acceptance limits.

Temporary documents and executables are removed on success and interruption.
`--out DIRECTORY` selects the destination for memory and CPU samples;
`--compiler PATH` selects the compiler under test.

## Many clients and hostile peers

`tools/http-concurrency.vva` drives ten persistent connections concurrently, with
32 requests in flight per connection and a 40,108-byte response. Every response
checks status, length and connection policy and drains the full body. It brackets
the silent-peer measurement with unloaded measurements, then exercises a header
sent one byte per second, a client that stops reading a 32 MiB response, and a
client that disconnects mid-header while useful traffic continues.

```sh
sh tools/http-concurrency.sh
# Small integration check, without the final 1,000-connection measurement:
sh tools/http-concurrency.sh --seconds 1 --idle 2
```

The default run holds 1,000 peers open: 990 silent and ten active. Its three
measurement phases each last ten seconds. The client receives a separate Directory
grant for the test server's descriptor listing, so it can verify actual server
handle release at the deadline even while TCP bytes remain queued for a nonreader.
The supervisor reports process RSS per silent peer, excluding kernel socket memory,
records load averages, and checks that every client handle, process, temporary
directory and listener is gone. `--seconds`, `--idle` and `--compiler` select the
test workload and compiler; they do not alter language resource rules.

## Durable HTTP journal

`journal/main.vva` accepts JSON entries, retains the latest version of each entry in an
in-memory index, and stores every mutation in an append-only log beneath its granted
`Directory`. Its entry grants are output, root directory, listener, clock, readiness, Stop and
Entropy. The latter initializes the durable session-signing key. The granted root is writable
and should be a private directory used by one journal.

```sh
mkdir -p target/journal-data
target/velvalia build examples/journal/main.vva \
    --grant output --grant root=target/journal-data \
    --grant listener=127.0.0.1:0 --grant clock --grant ready --grant stop --grant entropy -o target/journal
target/journal
```

Startup prints recovery progress, then `ready REVISION ENTRIES`, `port NUMBER`
and `stop-target PID`. After that first startup, issue a write token from a separate
program that receives the signing-key directory:

```sh
target/velvalia build examples/journal/token.vva \
    --grant output --grant errors --grant input --grant root=target/journal-data \
    --grant entropy --grant clock -o target/journal-token
journal_token=$(printf '3600\n' | target/journal-token)
target/velvalia build tools/http-get.vva --grant output --grant input \
    --grant target=127.0.0.1:NUMBER -o target/journal-get
printf 'POST /entries HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer %s\r\nContent-Type: application/json\r\nContent-Length: 16\r\nConnection: close\r\n\r\n{"text":"hello"}' "$journal_token" | target/journal-get
```

### Routes and JSON

| Request | Result |
| --- | --- |
| `POST /entries` with `{"text":"hello"}` | 201 and the newly appended entry. |
| `GET /entries/ID` | 200 and the latest version, or 404 if absent. |
| `PUT /entries/ID` with `{"text":"replacement"}` | 200 and the replacement; an absent ID returns 404. |
| `GET /entries/FIRST/END` | 200 with `{"entries":[...]}`, including IDs from FIRST up to but excluding END. |
| `GET /entries` | 200 with all current entries in increasing ID order. |
| `GET /status` | 200 with `entries`, `next_id` and `revision` numeric fields. |
| `HEAD` on a read route | The same status and representation length, with no body. |

An entry is `{"id":1,"revision":1,"text":"hello"}`. IDs start at 1 and append
contiguously; replacement retains the ID. Every mutation increments a single
global revision, so the revision identifies the entry's last successful log record.
The request must be a JSON object with exactly one string field named `text`.
Malformed JSON, duplicate keys, wrong field types and extra fields return 400.
Strings retain Unicode and escaped control characters, including embedded NUL.
JSON numbers preserve their exact lexical value in the shared library; entry IDs
and revisions do not pass through floating-point values.

The shared HTTP engine handles persistence, pipelining, Content-Length bodies,
HEAD and fixed deadlines. POST/PUT bodies are assembled only after exact framing
identifies their boundaries and header-time authentication succeeds. GET/HEAD
bodies are drained without retaining a full body copy. Transfer encoding and Expect retain the static server's 501 and
417 behavior. The journal enables POST and PUT; the static server still allows
only GET and HEAD. Query text is ignored, so range bounds are path components.
There is no application record-size cap. A malformed request cannot become a
partial visible entry.

### Signed write sessions

GET and HEAD remain public. Every POST and PUT requires a valid
`Authorization: Bearer TOKEN`, including requests for missing or malformed
routes. Authentication follows header parsing and precedes body retention, route
and JSON validation. Missing, invalid or expired credentials receive 401 with
`WWW-Authenticate: Bearer realm="journal"` and a closed connection, without waiting
for a declared body. Authorization is checked again before mutation, so a token
that expires while its body arrives cannot authorize the write. Duplicate
Authorization fields return 400 during HTTP parsing.

The token is `v1.EXPIRY.NONCE.HMAC`: an exact decimal Unix-seconds expiry,
32 random bytes represented by 64 lowercase hex digits, and a 32-byte HMAC-SHA256
represented the same way. The MAC binds a fixed journal-session domain and the
preceding token text. The shared cryptographic library compares MAC bytes without
an early byte mismatch exit. A token expires when the current UTC seconds reach
its expiry. The issuer reads an optional positive lifetime from stdin; empty input
means 3,600 seconds. There is no public token-issuing HTTP route.

The server creates `session.key` as exactly 32 kernel-random bytes while holding
the journal writer lock. The staging file is created exclusively with mode 0600 before secret bytes are
written; explicit permission repair also handles a restrictive umask. It is then
synced, renamed and its directory synced. Existing keys are
read exactly and survive restart; a malformed key stops startup without replacing
it. The separately granted token issuer may read the key and issue tokens; access
to that directory is signing authority.

### Commit and recovery

The durable record protocol uses four names beneath its granted root; the session
key described above is stored alongside them:

| File | Purpose |
| --- | --- |
| `lock` | An owned File holds a nonblocking exclusive advisory lock for the server's lifetime. It is never unlinked or renamed. |
| `journal.log` | Checksummed append-only records; the source of truth for entries and revisions. |
| `head` | A 96-byte durable-head manifest identifying a complete log boundary. |
| `.head-next` | The exclusive-create staging name for atomic manifest replacement. |

A record contains a 40-byte header, the raw UTF-8 text, and a 32-byte SHA-256
digest of header and text. The header begins with `VVALOG01` and contains four
little-endian u64 fields: text length, ID, revision, and operation (1 append,
2 replace). The implementation uses `std::sha256`, shared with the compiler.

For each mutation, the server writes the complete log record and syncs the log.
It then creates `.head-next` exclusively, writes and syncs it, renames it over
`head`, and syncs the directory. Only after those operations succeed does it
queue the 201 or 200 response. The manifest starts with `VVAHEAD1`, followed by
log end offset, revision and next ID as little-endian u64 values, the last record's
32-byte digest, and SHA-256 of those first 64 bytes. Manifest replacement never
exposes a partly written manifest to a reader opening `head`.

Startup obtains the writer lock before inspecting or repairing state. It streams
the log in fixed read chunks, validates checksums, UTF-8, revision order and entry
IDs, and rebuilds the index. Declared lengths do not trigger an up-front allocation.
An EOF-short final header, text or checksum is truncated to the previous complete
record only after recovery has matched the durable `head` boundary. A head
claiming a boundary beyond the complete log prefix stops recovery without repair.
A complete record with a bad checksum or invalid sequence also stops recovery;
corruption is never silently discarded.

Complete unacknowledged records may be adopted after a restart. Before serving,
recovery syncs the validated log and any repaired tail, removes an abandoned
`.head-next` under the lock, and publishes the recovered head through the same
atomic replacement sequence. Killing recovery at any point can be handled by the
same procedure again. A malformed existing head stops startup. Startup failures
print `journal error: ...` before exiting; an uncertain write or sync failure
during service prints the operation error and stops before a successful response.

Progress messages distinguish actual recovery from serving:
`recovery begin`, `recovery record RECORDS OFFSET` after the first and every
128 validated records, an optional `recovery repaired OFFSET`, and
`recovery done RECORDS OFFSET`. These markers accompany real work; no sleep
creates an artificial recovery window.

Network reads and writes remain nonblocking with the static server's fair dispatch
and timeout policy. JSON parsing, hashing and local storage writes/syncs run
synchronously when a complete request is ready; a stalled filesystem can delay
the event loop. The optional `.http-policy` file sets the same idle, request and
write and shutdown deadlines described above. SIGTERM drains admitted work, syncs,
and exits as described in the graceful-stop section.

### Focused journal checks

`tools/http-journal-cases.vva` uses the velvalia HTTP client to check append,
replace, exact Unicode/control-character roundtrips, pipelining, reads, ranges,
HEAD and strict JSON input. Its shell supervisor checks single-writer refusal,
three incomplete-tail boundaries, abandoned staging files, adoption of a complete
unacknowledged record, corruption rejection and refusal to truncate below a durable
head. They also build the separate token issuer, prove distinct random nonces and
restart-stable authorization, reject expired/forged/duplicate credentials before
body retention, and test private creation, permission repair, abandoned key staging
and malformed keys without replacement. Credentials stay in private test files,
never command arguments or logs. These cases use fresh loopback ports.

```sh
sh tools/http-journal-cases.sh
# Small interpreted CRUD, pipeline and restart smoke:
sh tools/http-journal-cases.sh --engine interpreter
# Select the compiler under review:
sh tools/http-journal-cases.sh --compiler target/velvalia
```

The wrapper kills and reaps its crash-test servers, then asks the final server
to stop through its published endpoint and requires final sync plus exit 0.
It verifies released ports and removes temporary state on success or failure. Its watchdogs bound test
execution; they do not restrict journal data size or language execution.

### Random crash campaign

Run the final stress campaign separately from the ordinary gate:

```sh
sh tools/http-journal-test.sh --cycles 1000
```

The velvalia supervisor creates 128 entries, then runs 1,000 rounds. Each round
first receives a new acknowledged mutation, starts pipelined append/replace load,
and sends SIGKILL at a seeded random deadline with a complete request still in
flight. It next kills recovery after a randomly selected observed replay
checkpoint. A progress marker must precede the signal and the completed output
must contain no recovery-done marker; missed windows are retried and counted.
Recovery is real log validation, without an artificial delay.

After each pair of kills, a fresh server must start. An independent reader checks
every complete log frame, checksum, operation, ID, revision and exact issued text.
It checks all historical acknowledgements, including versions later replaced,
and compares the full HTTP entry list and status against that replay. Complete
unacknowledged writes may survive; incomplete records and missing acknowledged
versions fail. The supervisor reports acknowledgement counts, verified frames,
observed tail repairs, missed windows, elapsed time and all child starts/reaps.
The shell records host load and removes the private data and executables.

`--cycles 3` is a small integration check; `--seed N` selects another reproducible
schedule. A process crash exercises commit ordering and repeatable recovery.
The stable-storage promise also requires a filesystem and storage device that
honor successful sync operations; this campaign does not emulate a host power cut.

## Guarded history reference

[`history/main.vva`](history/main.vva) keeps one reference under a granted
`Directory`. The reference can move only from the tip the caller names, and a
caller-chosen action ID makes a retry safe. Each process reads one request line
on stdin and writes at most one reply line:

| Request | Replies |
| --- | --- |
| `init HISTORY REF` | `written 0 TIP`, or `exists` |
| `advance ACTION TIP REF EVENT` | `recorded N TIP_N`, `action-conflict`, `written N NEW_TIP` or `stale N CURRENT_TIP CURRENT_REF` |
| `show` | `HISTORY N TIP REF` |

`advance` checks in that order. A known action with the same TIP, REF and EVENT
gets its original record back, however far the tip has moved since. The same
action with other bytes gets `action-conflict`. A current TIP appends a record.
Any other TIP gets `stale` and writes nothing. HISTORY and ACTION are 1 to 64
bytes of `[A-Za-z0-9._-]`. TIP and REF are 64 lowercase hex digits, and REF is
opaque. EVENT is the rest of the line, at most 4,096 bytes. `no-history`,
`invalid` and `damaged` answer any request they apply to.

```sh
mkdir -p target/history-data
target/velvalia build examples/history -o target/history
export VELVALIA_HISTORY_STATE=target/history-data
echo "init demo $(printf '0%.0s' $(seq 64))" | target/history
echo show | target/history
```

The state is `lock`, `log` and `head` ([`history_store.vva`](history/history_store.vva)).
Every record holds the SHA-256 of the record before it, an action ID (the history
ID in record 0), the REF and the event. Its last 32 bytes are the SHA-256 of
everything before them, and that digest is the tip. A record counts once it is
complete and synced. `head` caches the last index, the log length and the tip,
using the journal store's write order: sync the record, then stage, sync and
rename `head` and sync the directory. Under the writer lock, opening checks the
whole log against `head`. Nothing past `head` was acknowledged. A crash or a
failed sync can leave zeros, stale blocks or bytes held only in clean cached
pages there. So opening truncates whatever past `head` does not frame a record,
and writes complete linked records past `head` again and syncs them before
adopting them. A bad checksum up to `head`, a broken link or a `head` beyond
the log answers every request with `damaged` and writes nothing, giving the
reason on stderr. A failed write or sync prints `uncertain` on stderr, exits 1
and sends no reply; the next opening settles the log. A reply other than
`written` leaves `log` and `head` with the same inode, size and bytes when there
is nothing to repair.

```sh
sh tools/history-test.sh --compiler target/velvalia
```

The test builds `main` and the `cut` test entry, which stops a write in the
middle of the record, after the record sync (by making head publication fail)
or after `head`, without a reply. It runs the same requests on native and
interpreter. It checks a stale rival, retries after each cut, known-action
answers after the tip moves, zeros and a flipped byte past `head`, a flipped
byte below `head` and two logs cut below `head`. Both
transcripts and every resulting log must be identical. REF is opaque here;
[history revisions](#history-revisions-and-the-candidate-gate) make it a
revision ID. The slice has no merge, network, authentication or witness. Each
process loads the whole log.

### Storage faults

```sh
sudo -n bash tools/history-fault-test.sh        # root: loop device, dm-flakey, dm-error, ext4
bash tools/history-fault-test.sh --dry-run      # no root: SIGKILL and an injected EIO instead
```

The root run builds `main` as the repository owner. For each case it makes a fresh
ext4 on a dm device over a loop file in one `/tmp` directory, runs `init demo` (and,
for `C` cases, `advance A`), and has gdb stop the next writer at an exact syscall.
While the writer is stopped, a power cut loads dm-flakey `drop_writes` and kills the
writer. The filesystem is then unmounted with writes still dropped and remounted on
the linear table. A failing sync loads dm-error and resumes the writer, which must
exit 1 with `uncertain` and no reply. The linear table comes back, the same request
runs again on the same mount, and then a power cut follows. In `c-record-eio-idle`,
the filesystem instead stays idle past ext4's 5-second periodic commit before the cut.

After the remount, the raw `log` must hold the reference bytes of every record at the
required level. Bytes past them were never acknowledged and may be anything. `show` must answer one of the allowed levels, leave
`log` and `head` byte-equal to the reference for that level and remove `.head-next`.
A retry must answer `written` below the top level and `recorded` (or `exists`) at it.
Level N means N records: `init` writes level 1, `A` level 2 and `C` level 3.

| Case | Fault at (fd) | Required level |
| --- | --- | --- |
| `init-dir` | cut, entry of fsync 1 (directory, after creating `log`) | 0 (`no-history`) |
| `init-record` | cut, entry of fsync 2 (`log`) | 0 or 1 |
| `init-synced` | cut, return of fsync 2 (`log`) | 1 |
| `init-ack` | cut at `exit`, after `written 0` | 1 |
| `init-record-eio` | dm-error at fsync 2 (`log`) | 0 or 1; 1 if the same-mount retry replied |
| `c-record` | cut, entry of fsync 1 (`log`) | 2 or 3 |
| `c-synced` | cut, return of fsync 1 (`log`) | 3 |
| `c-staged` | cut, entry of fsync 2 (`.head-next`) | 3 |
| `c-head-synced` | cut, return of fsync 2 (`.head-next`) | 3 |
| `c-renamed` | cut, entry of fsync 3 (directory, after the rename) | 3 |
| `c-dir-synced` | cut, return of fsync 3 (directory) | 3 |
| `c-ack` | cut at `exit`, after `written 2` | 3 |
| `c-record-eio` | dm-error at fsync 1 (`log`); the same-mount retry's opening adopts the cached record beyond `head` | 2 or 3; 3 if the same-mount retry replied |
| `c-record-eio-idle` | dm-error at fsync 1 (`log`), then a periodic commit with no retry | 2 or 3 |
| `c-head-eio` | dm-error at fsync 2 (`.head-next`) | 3 |
| `c-dir-eio` | dm-error at fsync 3 (directory) | 3 |

The harness syncs the state directory it creates, because the granted directory
belongs to the caller. The script prints one PASS or FAIL line per case and removes
every mount, dm and loop device and module it added on any exit. `--binary PATH` runs
a prebuilt `main` on a host without the compiler. The dry run checks the stop points and
the case logic. It does not show device behaviour.

## History revisions and the candidate gate

[`history/revision.vva`](history/revision.vva) turns a REF in that log into a
revision ID, and admits a revision to the log only after a fresh test of its own
tree passes. The log, `head` and the `init`, `advance` and `show` protocol are
unchanged. Each entry reads one request line and writes at most one reply line:

| Entry | Request | Replies |
| --- | --- | --- |
| `put` | `PARENT` or `none` | `revision ID`, `incomplete`, `too-large LIMIT`, `invalid-path` or `unsupported-entry` |
| `get` | `ID` | `files N`, `incomplete` or `occupied` |
| `submit` | `ACTION TIP REF EVENT` | `recorded N TIP_N`, `action-conflict`, `stale N TIP REF`, `incomplete`, `not-a-child`, `unsupported-requests`, `request-refused`, `not-a-replay`, `gate-unavailable`, `gate-failed` or `written N NEW_TIP` |
| [`join` (byte replay)](history/join.md) | `ACTION TIP REF STALE EVENT` | As for `submit`, plus `not-siblings` and `join-held` |
| [`join_guarded_v1`](history/join.md#binding-guard) | `ACTION TIP REF STALE EVENT` | As for `join`, with a binding check before tests |
| `verify` | none | `verified N`, `incomplete N` or `not-a-child N` |

`objects/` under the history root holds blobs and revision records, each named
by the SHA-256 of its bytes ([`objects.vva`](history/objects.vva)). A record
lists its parent, its files as path and blob ID sorted by path bytes, and its
authored requests as blob IDs in the byte order of their file names. The revision
ID is the SHA-256 of the record, so two revisions that differ only in their
requests have different IDs. The second parent slot is reserved.
`put` writes at most one parent. An object is staged, synced, renamed without replacing
and never changed. Every read rehashes it. A missing or changed object is
`incomplete`, and nothing repairs or skips it.

`put` reads a tree and a request directory through two read-only grants. Paths
are relative, printable ASCII, with no empty, `.` or `..` segment. Symbolic links
that stay inside a grant are read as what they point to, because a read-only
grant cannot tell them apart; links that leave it and special files are
`unsupported-entry`. The limits refuse by name: `blob` (16 MiB per file or
request), `tree` (64 MiB per revision), `files` (4,096), `requests` (256),
`path` (1,024 bytes) and `depth` (16 segments). `get` reads and rehashes every
object before its first write, and refuses a non-empty directory.

For `submit`, a known action gets `recorded` or `action-conflict` first. A moved
tip gets `stale`. Next come REF's objects (`incomplete`) and the requirement
that REF have just one parent, the revision at the tip (`not-a-child`).
The store lock is then released. A hand revision has no request and goes
straight to the tests. A [checked revision](#replaying-a-checked-revision)
must first reproduce its tree. Two or more requests get `unsupported-requests`
before the compiler runs.

`join` is an explicit request to replay two sibling edits in both orders.
It appends just the proposed child of the tip when both orders produce that
tree and its tests pass. Review the tip first. Even when both orders agree,
[an added caller can change from 6 to 15](history/join.md#what-the-check-can-miss).
[`join_guarded_v1`](history/join.md#binding-guard) holds that edit and checks
direct bindings for supported changed and added functions on both siblings.
It never falls back to `join`.

Each compiler run uses a fresh checkout under the scratch grant, a confined
`ForeignCommand` and a 600-second deadline. A launch error in any run gives
`gate-unavailable`. Compiler output goes only to stderr. The checkout is
removed after each run. The test command is
`velvalia test . --no-store --engine interpreter` on REF's own tree.
The native route needs to make an executable and start a child, both denied
by the foreign profile. A test failure, signal or timeout gets `gate-failed`.
On success, `submit` retakes the lock, repeats the action and tip checks, then
appends through the store. `verify` checks objects and parent links throughout
the log without rerunning the compiler.

```sh
sh tools/history-revision-test.sh --compiler target/velvalia
```

The test uses the program directories in
[`tools/fixtures/history-revision`](../tools/fixtures/history-revision). R1 adds
`refund` and a test that requires `refund(500) == 500`. A revision that clamps
`norm` to 100 gets `gate-failed`, and one that clamps it to 1000 is written. Two
children of the same tip are submitted at once in a copy of the state, and exactly
one is written. The test also removes a blob, flips a byte in another, and checks
`get` against the tree with `diff -r`. Replies, the log and object names must be
identical on native and interpreter.

### Replaying a checked revision

One request blob holds the exact bytes of a
[checked edit request](../docs/structure.md#one-checked-request). For replay,
`submit` rehashes the parent revision and checks it out in `parent/` beside
`request.json`. A missing or changed parent object gives `incomplete`.
The compiler's `edit` command takes an entry file, so replay currently
requires `main.vva` at the root.

```sh
velvalia edit main.vva --source-dir parent --request request.json --dry-run --plan-only --no-store
```

Replay uses the checked file plan and skips optional reference targets.
A compiler that rejects `--plan-only` fails the request without a retry.
A nonzero exit, signal or timeout gives `request-refused`. On success, both
trees must have the same paths. For every changed file, `submit` builds a
complete line from its quoted path and the two blob IDs. For example, the
line for `a.vva` has the form
`"parent/a.vva" level=source-claim file before=OLD_ID after=NEW_ID`.
The compiler's stdout must contain exactly these file lines, each once, in
any order. Its last line must start with `transaction source-before=` and
end with ` mode=dry-run`. A mismatch gives `not-a-replay`. This catches even
a comment added by hand to an otherwise correct edit.

```sh
sh tools/history-request-test.sh --compiler target/velvalia
```

The [fixture](../tools/fixtures/history-request) publishes a rename from
`norm` to `normalize` across two files. The rename replays and passes.
A second edit changes the body to add two. It replays, but the tree's test
still expects six for an input of five, so admission fails. Both history
suites probe host support for confinement independently. On an unsupported
host they require `gate-unavailable` and check that no revision was admitted.

## Documentation-origin candidate

`site/main.vva` embeds the exact twelve-path public documentation snapshot and computes
dynamic search, with explicit Listener, Clock, Readiness, Stop and output grants. [site.md](site.md) explains the captured content, text helpers,
independent live parity, offline regression checks and temporary systemd proof.
The candidate unit is [velvalia-site.service](velvalia-site.service); the
[24-line switch and rollback procedure](site-switch.md) is for Claude to execute.
The live origin and /opt are left untouched during preparation.

## velvalia.com

`velvalia_com` is the public site: landing page, generated documentation,
server-side search and a tour whose panels are verified against the compiler
when the content is generated. It holds the same five grants as the
documentation origin and no runtime file access. [velvalia_com.md](velvalia_com.md)
covers regeneration, routes and headers; `sh tools/velvalia-com-test.sh` verifies it.

## Confined foreign command

`foreign-status` is a program directory whose entry receives an immutable
ForeignCommand snapshot of `/usr/bin/git`, one ReadDirectory root and an explicit
NullDevice. The kernel profile denies outside-root file content, sockets,
filesystem mutation, descendants and privilege regain; the caller supplies the
deadline. It is a separate authority model from checked velvalia children.
Runtime staging, exact report limits and the adversarial proof are in
[foreign-child.md](foreign-child.md). Run `bash tools/foreign-child-test.sh` for
the compiler-only three-engine Git proof; unsupported kernel profiles refuse
execution. The C adversarial campaign is optional and explicitly separate.
