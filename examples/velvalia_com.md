# velvalia.com

[`velvalia_com`](velvalia_com/main.vva) is the public site for the language: a
landing page, the repository documentation, server-side search and an
interactive tour. It is one static executable built by the velvalia compiler.
Every page, the stylesheet and the search corpus are compiler inputs sealed in
at build time. The entry grants are output, listener, clock, ready and stop; it
has no Directory, World, process, outbound connection or entropy authority.

The legacy documentation-origin fixture in [`site`](site.md) is unchanged. It
keeps its frozen snapshot bytes for the weight-two offline gate check.

## Content

`python3 tools/velvalia-com.py` regenerates `velvalia_com/content/` and the route
module `velvalia_com/pages.vva` from:

- the Markdown documentation listed in `tools/velvalia_com/docs.py`, rendered
  by a small renderer that escapes all inline HTML and rewrites repository links
  to `/docs/*` pages or GitHub;
- the tour programs in `velvalia_com/tour/`;
- `tools/velvalia_com/site.css`, served under a content-digest name.

The generator needs `target/velvalia`. For every tour stop it checks the
program, exports its checked IR, builds a native executable from that IR, runs
it, runs the source on the interpreter and requires identical stdout, stderr
and exit status. Each `*.refused.vva` twin must be refused with its stated code
on both routes; `contracts.trap.vva` must trap with R0010 on both engines. The
last stop edits one operand of exported IR and requires the IR checker to refuse
it. Generation fails if any output names a retired project. Regenerate after
changing the documentation, the tour or the compiler's IR text, and commit the
result.

## Routes

| Path | Content |
| --- | --- |
| `/` | Landing page |
| `/docs`, `/docs/SLUG` | Documentation index and pages |
| `/search?q=…` | Search over every documentation section and tour stop |
| `/playground`, `/playground/STOP` | Tour index and stops |
| `/playground/STOP.vvair` | Full checked IR of a stop |
| `/assets/site.DIGEST.css`, `/favicon.svg` | Stylesheet and icon |
| `/robots.txt`, `/sitemap.xml` | Crawler files |

Routes match the exact raw path; other spellings, trailing slashes and dot
segments get the 404 page. GET and HEAD are served; HEAD carries the GET
length. Every response sends Content-Security-Policy (`default-src 'none'`,
own styles, no scripts), nosniff, Referrer-Policy, Permissions-Policy,
Cross-Origin-Opener-Policy and X-Frame-Options. Pages cache for five minutes,
search and 404 responses use `no-cache`, and the digest-named stylesheet is
immutable. Search queries are limited to 128 bytes without control characters;
longer ones get status 400.

## Build and verify

```sh
sh tools/velvalia-com-test.sh
```

The test checks that the committed content is current, runs the search unit
tests on both engines, confirms the entry's authority, starts the server on an
ephemeral loopback port, sends GET and HEAD to every route and checks status,
length and headers. It also checks search, escaping, 400, 404 and 405 responses,
scans every served body for retired names, and requires a graceful SIGTERM stop.

A deployable binary grants the service port at build time:

```sh
target/velvalia build examples/velvalia_com/main.vva --library-dir library \
    --grant output --grant listener=127.0.0.1:8798 --grant clock \
    --grant ready --grant stop -o target/velvalia-site
```

The planned public route is `https://velvalia.com` through the edge proxy to
`127.0.0.1:8798`, with `www.velvalia.com` redirecting to the apex. TLS, HSTS
and compression belong to the edge.
