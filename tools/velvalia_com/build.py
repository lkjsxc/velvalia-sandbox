"""Generate the sealed content of the velvalia.com origin.

Inputs: the repository's current Markdown documentation, the tour programs in
examples/velvalia_com/tour, and the compiler named by --compiler, which verifies
every tour panel. Output: examples/velvalia_com/content plus the generated route
module examples/velvalia_com/pages.vva. The server embeds these at build time.
"""
import hashlib
import html
import os
import re
import shutil

from . import docs as catalogue
from . import highlight
from . import markdown
from . import tour

ORIGIN = "https://velvalia.com"
REPOSITORY = "https://github.com/lkjsxc/velvalia"
FORBIDDEN = re.compile(r"lkjscript|\.lkj\b|built in rust", re.IGNORECASE)
# Host-local home paths name private evidence or worktrees, never public content.
HOST_PATH = re.compile(r"/home/[a-z_][a-z0-9_-]*/")
HERE = os.path.dirname(os.path.abspath(__file__))

MARK = (
    '<svg viewBox="0 0 32 32" aria-hidden="true" focusable="false">'
    '<defs><linearGradient id="vg{id}" x1="0" y1="0" x2="1" y2="1">'
    '<stop offset="0" stop-color="#8b6cff"/><stop offset="1" stop-color="#4b23c9"/></linearGradient></defs>'
    '<rect width="32" height="32" rx="8" fill="url(#vg{id})"/>'
    '<path d="M8.5 10.5 15 22.5l8.5-15" fill="none" stroke="#fff" stroke-width="3.1" stroke-linecap="round" stroke-linejoin="round"/>'
    '<circle cx="23.6" cy="21.4" r="2.3" fill="#7fe3cd"/></svg>'
)
FAVICON = (
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">'
    '<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">'
    '<stop offset="0" stop-color="#8b6cff"/><stop offset="1" stop-color="#4b23c9"/></linearGradient></defs>'
    '<rect width="32" height="32" rx="8" fill="url(#g)"/>'
    '<path d="M8.5 10.5 15 22.5l8.5-15" fill="none" stroke="#fff" stroke-width="3.1" stroke-linecap="round" stroke-linejoin="round"/>'
    '<circle cx="23.6" cy="21.4" r="2.3" fill="#7fe3cd"/></svg>\n'
)
CHECK_ICON = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m3.5 8.5 3 3 6-7"/></svg>'
CROSS_ICON = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><path d="m4 4 8 8M12 4l-8 8"/></svg>'


def esc(text):
    return html.escape(text, quote=True)


class Site:
    def __init__(self, root, compiler):
        self.root = root
        self.compiler = compiler
        self.output = os.path.join(root, "examples/velvalia_com/content")
        self.files = {}  # content file name -> text
        self.routes = []  # (path, file name, content type, cache policy)
        self.search = []  # (url, page, section, text)
        self.mark_count = 0
        with open(os.path.join(HERE, "site.css"), encoding="utf-8") as handle:
            css = handle.read()
        digest = hashlib.sha256(css.encode("utf-8")).hexdigest()[:12]
        self.css_path = f"/assets/site.{digest}.css"
        self.add(self.css_path, "site.css", css, "text/css; charset=utf-8", "immutable")
        self.add("/favicon.svg", "favicon.svg", FAVICON, "image/svg+xml", "day")

    # -- plumbing -------------------------------------------------------
    def mark(self):
        self.mark_count += 1
        return MARK.replace("{id}", str(self.mark_count))

    def add(self, path, name, text, kind, cache):
        if FORBIDDEN.search(text):
            raise SystemExit(f"generated {path} contains a retired project name")
        if HOST_PATH.search(text):
            raise SystemExit(f"generated {path} contains a host-local home path")
        self.files[name] = text
        self.routes.append((path, name, kind, cache))

    def page(self, path, name, title, description, body, active=None, cache="page"):
        self.mark_count = 0
        text = self.layout(path, title, description, body, active)
        self.add(path, name, text, "text/html; charset=utf-8", cache)

    def layout(self, path, title, description, body, active):
        full_title = title if title.startswith("velvalia") else f"{title} · velvalia"
        nav = []
        for label, href, key in [("Docs", "/docs", "docs"), ("Tour", "/playground", "tour"), ("Search", "/search", "search")]:
            current = ' aria-current="page"' if key == active else ""
            nav.append(f'<a href="{href}"{current}>{label}</a>')
        nav.append(f'<a href="{REPOSITORY}" rel="noopener">GitHub</a>')
        canonical = ORIGIN + (path if path != "/" else "/")
        return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(full_title)}</title>
<meta name="description" content="{esc(description)}">
<link rel="canonical" href="{esc(canonical)}">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="{self.css_path}">
<meta name="theme-color" content="#12101a">
<meta property="og:type" content="website">
<meta property="og:site_name" content="velvalia">
<meta property="og:title" content="{esc(full_title)}">
<meta property="og:description" content="{esc(description)}">
<meta property="og:url" content="{esc(canonical)}">
</head>
<body>
<a class="skip" href="#main">Skip to content</a>
<header class="top"><div class="top-inner">
<a class="brand" href="/" aria-label="velvalia home">{self.mark()}<span>velvalia</span></a>
<nav class="primary" aria-label="Primary">{''.join(nav)}</nav>
<form class="top-search" action="/search" method="get" role="search"><input type="search" name="q" placeholder="Search the docs" aria-label="Search the documentation"></form>
</div></header>
<main id="main">
{body}
</main>
<footer class="foot"><div class="foot-inner">
<div><p class="built">{self.mark()}Built and served in velvalia</p>
<p>This site is one static executable compiled by the velvalia compiler. Its pages, docs and search index are sealed in at build time; at run time it holds only a listener, a clock and its output.</p></div>
<nav aria-label="Footer"><a href="/docs">Documentation</a><a href="/playground">Tour</a><a href="/search">Search</a><a href="{REPOSITORY}" rel="noopener">Source</a><a href="{REPOSITORY}/releases" rel="noopener">Releases</a></nav>
<p class="legal">velvalia is open source under the Apache License 2.0. Original creator: lkjsxc.</p>
</div></footer>
</body>
</html>
"""

    # -- links ----------------------------------------------------------
    def resolve_link(self, source_path, target):
        if re.match(r"^[a-z][a-z0-9+.-]*:", target):
            return target, target.startswith("http")
        if target.startswith("#"):
            return target, False
        if target.startswith("/"):
            # An absolute host path names private evidence, never a public page.
            return None, False
        resolved, fragment = markdown.relative_target(source_path, target)
        anchor = f"#{fragment}" if fragment else ""
        if resolved in catalogue.BY_PATH:
            return f"/docs/{catalogue.BY_PATH[resolved]}{anchor}", False
        if resolved and (resolved.startswith("..") or resolved.startswith("/")):
            raise SystemExit(f"{source_path}: link escapes the repository: {target}")
        full = os.path.join(self.root, resolved or "")
        kind = "tree" if os.path.isdir(full) else "blob"
        if not os.path.exists(full):
            raise SystemExit(f"{source_path}: link target does not exist: {target}")
        return f"{REPOSITORY}/{kind}/main/{resolved}{anchor}", True

    # -- documentation --------------------------------------------------
    def build_docs(self):
        rendered = []
        for slug, path, nav_title in catalogue.PAGES:
            with open(os.path.join(self.root, path), encoding="utf-8") as handle:
                source = handle.read()
            document = markdown.Document(path, self.resolve_link)
            body = document.render(source)
            rendered.append((slug, path, nav_title, document, body))
        self.doc_summaries = {slug: document.summary or "" for slug, _, _, document, _ in rendered}
        for position, (slug, path, nav_title, document, body) in enumerate(rendered):
            section = next(name for name, pages in catalogue.SECTIONS if any(page[0] == slug for page in pages))
            title = document.title or nav_title
            previous = rendered[position - 1] if position > 0 else None
            following = rendered[position + 1] if position + 1 < len(rendered) else None
            pager = ['<nav class="pager" aria-label="Previous and next">']
            if previous:
                pager.append(f'<a class="prev" href="/docs/{previous[0]}"><span>Previous</span>{esc(previous[2])}</a>')
            if following:
                pager.append(f'<a class="next" href="/docs/{following[0]}"><span>Next</span>{esc(following[2])}</a>')
            pager.append("</nav>")
            toc = self.toc(document.headings)
            nav = self.docs_nav(slug)
            words = len(re.sub(r"<[^>]+>", " ", body).split())
            minutes = max(1, round(words / 230))
            main = f"""<div class="docs-shell">
<aside class="docs-nav" aria-label="Documentation">{nav}</aside>
<article class="doc prose">
<details class="docs-menu"><summary>Documentation menu</summary><div class="docs-nav">{nav}</div></details>
<p class="eyebrow">{esc(section)}</p>
<h1>{esc(title)}</h1>
<p class="doc-meta"><span>{minutes} min read</span><a href="{REPOSITORY}/blob/main/{path}" rel="noopener">Source: {esc(path)}</a></p>
{body}
{''.join(pager)}
</article>
<aside class="toc" aria-label="On this page">{toc}</aside>
</div>"""
            description = self.describe(document.summary, title)
            self.page(f"/docs/{slug}", f"docs-{slug}.html", title, description, main, "docs")
            for anchor, heading, texts in document.sections:
                text = " ".join(" ".join(texts).split())
                if not text and not heading:
                    continue
                url = f"/docs/{slug}" + (f"#{anchor}" if anchor else "")
                self.search.append((url, title, heading or title, text))
        self.build_docs_index(rendered)

    @staticmethod
    def describe(summary, title):
        summary = " ".join((summary or title).split())
        return summary if len(summary) <= 180 else summary[:177].rsplit(" ", 1)[0] + "…"

    def toc(self, headings):
        visible = [heading for heading in headings if heading[0] == 2]
        include_three = len([heading for heading in headings if heading[0] <= 3]) <= 36
        if not visible:
            return ""
        parts = ["<p>On this page</p><ol>"]
        open_child = False
        for level, anchor, text in headings:
            if level == 2:
                if open_child:
                    parts.append("</ol></li>")
                    open_child = False
                elif len(parts) > 1:
                    parts.append("</li>")
                parts.append(f'<li><a href="#{anchor}">{esc(text)}</a>')
            elif level == 3 and include_three and len(parts) > 1:
                if not open_child:
                    parts.append("<ol>")
                    open_child = True
                parts.append(f'<li><a href="#{anchor}">{esc(text)}</a></li>')
        parts.append("</ol></li>" if open_child else "</li>")
        parts.append("</ol>")
        return "".join(parts)

    def docs_nav(self, current):
        parts = []
        for name, pages in catalogue.SECTIONS:
            parts.append(f"<h2>{esc(name)}</h2><ul>")
            for slug, _, title in pages:
                mark = ' aria-current="page"' if slug == current else ""
                parts.append(f'<li><a href="/docs/{slug}"{mark}>{esc(title)}</a></li>')
            parts.append("</ul>")
        return "".join(parts)

    def build_docs_index(self, rendered):
        documents = {slug: document for slug, _, _, document, _ in rendered}
        groups = []
        for name, pages in catalogue.SECTIONS:
            cards = []
            for slug, path, title in pages:
                summary = self.describe(documents[slug].summary, title)
                cards.append(f'<a class="card" href="/docs/{slug}"><strong>{esc(title)}</strong>'
                             f'<span>{esc(summary)}</span><code>{esc(path)}</code></a>')
            groups.append(f'<section><h2>{esc(name)}</h2><div class="cards">{"".join(cards)}</div></section>')
        body = f"""<div class="shell">
<header class="page-head"><p class="eyebrow">Documentation</p><h1>The language, its checked IR and the evidence behind them</h1>
<p class="lead">These pages are generated from the documentation in the velvalia repository and sealed into this server when it is built. Search covers every section.</p>
<form class="search-form" action="/search" method="get" role="search"><input type="search" name="q" placeholder="Search the documentation" aria-label="Search the documentation"><button type="submit">Search</button></form></header>
<div class="catalogue">{''.join(groups)}</div>
</div>"""
        self.page("/docs", "docs.html", "Documentation",
                  "Documentation for velvalia: language reference, checked IR, architecture, authority and real-program evidence.",
                  body, "docs")

    # -- tour -----------------------------------------------------------
    def build_tour(self):
        records = tour.verify(self.compiler, os.path.join(self.root, "examples/velvalia_com/tour"))
        self.tour_records = records
        total = len(records)
        for number, record in enumerate(records, start=1):
            self.tour_stop(number, total, record, records)
        cards = []
        for number, record in enumerate(records, start=1):
            stop = record["stop"]
            codes = [fixture["fixture"]["code"] for fixture in record["fixtures"]]
            if "edit" in record:
                codes.append(record["edit"]["edit"]["code"])
            code_tags = "".join(f'<span class="tag no">{esc(code)}</span>' for code in codes)
            cards.append(f'<a class="tour-card" href="/playground/{stop["slug"]}"><span class="num">{number:02d}</span>'
                         f'<strong>{esc(stop["title"])}</strong><span>{esc(stop["kicker"])}</span>'
                         f'<span class="codes"><span class="tag ok">runs</span>{code_tags}</span></a>')
        body = f"""<div class="shell">
<header class="page-head"><p class="eyebrow">Interactive tour</p><h1>Real programs, their checked IR, and what must be refused</h1>
<p class="lead">Each stop is a small velvalia program verified against the compiler when this site is built: its source, the checked IR it lowers to, the output of the native executable built from that IR, its authority report, and twins that the checker must refuse.</p></header>
<div class="tour-index">{''.join(cards)}</div>
<div class="method">
<div><strong>1 · Check</strong><span><code>velvalia check</code> accepts the program silently.</span></div>
<div><strong>2 · Export IR</strong><span><code>velvalia ir</code> writes the checked IR shown beside the source.</span></div>
<div><strong>3 · Build and run</strong><span>A static ELF is built from that IR and run; the interpreter must match its stdout, stderr and status.</span></div>
<div><strong>4 · Refuse</strong><span>Every twin must fail with its stated code, on both routes.</span></div>
</div>
</div>"""
        self.page("/playground", "playground.html", "Tour",
                  "An interactive tour of velvalia: real programs with their checked IR, native output and checker refusals.",
                  body, "tour")

    def tour_rail(self, current):
        items = []
        for number, record in enumerate(self.tour_records, start=1):
            slug = record["stop"]["slug"]
            mark = ' aria-current="step"' if slug == current else ""
            items.append(f'<li><a href="/playground/{slug}"{mark}><span class="step-num">{number:02d}</span>'
                         f'<span class="step-label">{esc(record["stop"]["short"])}</span></a></li>')
        return f'<nav class="stepper" aria-label="Tour stops"><ol>{"".join(items)}</ol></nav>'

    @staticmethod
    def numbered(text, prefix, flagged=(), kind="flag", render=None):
        lines = text.rstrip("\n").split("\n")
        out = []
        for number, line in enumerate(lines, start=1):
            klass = f"ln {kind}" if number in flagged else "ln"
            body = render(line) if render else highlight.vva(line)
            out.append(f'<span class="{klass}" id="{prefix}{number}">{body}\n</span>')
        return "".join(out)

    @staticmethod
    def show_bytes(data):
        text = data.decode("utf-8", errors="replace") if isinstance(data, bytes) else data
        out = []
        for char in text:
            if char == "\n" or (" " <= char and char != "\x7f" and char != "�"):
                out.append(html.escape(char, quote=False))
            else:
                out.append(f'<span class="byte">{ord(char):02x}</span>' if char != "�" else '<span class="byte">ff</span>')
        return "".join(out)

    @staticmethod
    def user_ir(ir_text):
        """The program's own functions; library sources, types and bodies are summarised."""
        kept = []
        counts = {"source": 0, "type": 0, "fn": 0}
        keep = True
        for line in ir_text.rstrip("\n").split("\n"):
            if line.startswith("source ") and any(item.startswith("source ") for item in kept):
                counts["source"] += 1
                continue
            if line.startswith("type "):
                counts["type"] += 1
                continue
            if line.startswith("variant ") or line == "endtype":
                continue
            if line.startswith("fn "):
                keep = not line.startswith('fn "$')
                if not keep:
                    counts["fn"] += 1
            if keep:
                kept.append(line)
            if line == "endfn":
                keep = True
        parts = [f"{counts['source']} library sources", f"{counts['type']} type declarations"]
        if counts["fn"]:
            parts.append(f"{counts['fn']} library functions")
        summary = "# omitted here: " + ", ".join(parts)
        return kept, summary

    def tour_stop(self, number, total, record, records):
        stop = record["stop"]
        slug = stop["slug"]
        name = record["name"]
        prefix = f"{slug}-src-"
        source_lines = self.numbered(record["source"], prefix)
        ir_lines, ir_summary = self.user_ir(record["ir"])
        edit = record.get("edit")
        ir_rendered = []
        for index, line in enumerate(ir_lines):
            klass = "ln"
            if edit and line == edit["edit"]["from"]:
                klass = "ln edit"
            ir_rendered.append(f'<span class="{klass}">{highlight.ir_line(line, prefix)}\n</span>')
            if index == 1:
                ir_rendered.append(f'<span class="ln"><span class="ir-note">{esc(ir_summary)}</span>\n</span>')
        ir_file = f"/playground/{slug}.vvair"
        self.add(ir_file, f"tour-{slug}.vvair", record["ir"], "text/plain; charset=utf-8", "page")
        source_pane = (f'<figure class="pane"><figcaption class="pane-head"><strong>{esc(stop["program"])}</strong>'
                       f'<span>.vva source</span></figcaption><pre class="lines"><code>{source_lines}</code></pre></figure>')
        ir_pane = (f'<figure class="pane ir"><figcaption class="pane-head"><strong>Checked IR</strong>'
                   f'<span>positions link to source · <a href="{ir_file}">full {esc(name)}.vvair</a></span></figcaption>'
                   f'<pre class="lines"><code>{"".join(ir_rendered)}</code></pre></figure>')
        run_text = (f'<span class="prompt">$ </span><span class="cmd">velvalia ir {esc(stop["program"])} -o {esc(name)}.vvair</span>\n'
                    f'<span class="prompt">$ </span><span class="cmd">velvalia build {esc(name)}.vvair -o {esc(name)}</span>\n'
                    f'<span class="prompt">$ </span><span class="cmd">./{esc(name)}</span>\n'
                    f'<span class="out">{self.show_bytes(record["stdout"])}</span>')
        if record["stderr"]:
            run_text += f'<span class="no-line">{self.show_bytes(record["stderr"])}</span>'
        run_pane = (f'<figure class="pane"><figcaption class="pane-head"><strong>Native run</strong><span>static x86-64 ELF</span></figcaption>'
                    f'<pre><code>{run_text}</code></pre>'
                    f'<div class="verdict">{CHECK_ICON}Interpreter run: identical stdout, stderr and exit status {record["status"]}</div></figure>')
        authority_pane = (f'<figure class="pane"><figcaption class="pane-head"><strong>Authority</strong><span>velvalia authority {esc(stop["program"])}</span></figcaption>'
                          f'<pre class="scroll"><code>{esc(record["authority"].rstrip())}</code></pre></figure>')
        points = "".join(f"<li>{esc(point)}</li>" for point in stop["points"])
        fixtures = []
        for fixture in record["fixtures"]:
            fixtures.append(self.fixture_block(slug, fixture))
        if edit:
            fixtures.append(self.edit_block(slug, record))
        refusal_title = "Must be refused" if any(f["fixture"]["kind"] == "refuse" for f in record["fixtures"]) or edit else "Must trap"
        refusals = ""
        if fixtures:
            refusals = (f'<section class="refusals" aria-labelledby="{slug}-refusals"><h2 id="{slug}-refusals">{refusal_title}</h2>'
                        f'<p>These twins are checked on every site build. The diagnostics below are the compiler\'s exact output.</p>'
                        f'{"".join(fixtures)}</section>')
        previous = records[number - 2]["stop"] if number > 1 else None
        following = records[number]["stop"] if number < total else None
        pager = ['<nav class="pager" aria-label="Previous and next stop">']
        if previous:
            pager.append(f'<a class="prev" href="/playground/{previous["slug"]}"><span>Previous stop</span>{esc(previous["title"])}</a>')
        if following:
            pager.append(f'<a class="next" href="/playground/{following["slug"]}"><span>Next stop</span>{esc(following["title"])}</a>')
        else:
            pager.append('<a class="next" href="/docs/language"><span>Keep going</span>Language reference</a>')
        pager.append("</nav>")
        body = f"""<div class="shell">
{self.tour_rail(slug)}
<article class="tour-stop">
<p class="eyebrow">Stop {number} of {total} · {esc(stop["kicker"])}</p>
<h1>{esc(stop["title"])}</h1>
<p class="lead">{esc(stop["lead"])}</p>
<ul class="points">{points}</ul>
<div class="panes">{source_pane}{ir_pane}</div>
<div class="panes">{run_pane}{authority_pane}</div>
{refusals}
{''.join(pager)}
</article>
</div>"""
        self.page(f"/playground/{slug}", f"tour-{slug}.html", stop["title"], self.describe(stop["lead"], stop["title"]), body, "tour")
        self.search.append((f"/playground/{slug}", "Tour", stop["title"],
                            " ".join([stop["kicker"], stop["lead"]] + stop["points"])))

    def fixture_block(self, slug, fixture):
        spec = fixture["fixture"]
        first = fixture["message"].split("\n", 1)[0]
        flagged = set()
        match = re.match(r"^[^:]+:(\d+)", first)
        if match:
            flagged.add(int(match.group(1)))
        prefix = f"{slug}-{spec['file'][:-4].replace('.', '-')}-"
        source = self.numbered(fixture["source"], prefix, flagged)
        word = "refused" if spec["kind"] == "refuse" else "trap"
        verdict = ("Refused before code generation; the interpreter route refuses identically" if spec["kind"] == "refuse"
                   else f"Trapped natively with status {fixture['status']}; the interpreter traps identically")
        terminal = (f'<span class="prompt">$ </span><span class="cmd">{esc(fixture["command"])}</span>\n'
                    f'<span class="no-line">{esc(fixture["message"])}</span>')
        return f"""<div class="fixture"><h3><span class="tag no">{esc(spec["code"])}</span>{esc(spec["label"])}</h3>
<div class="panes"><figure class="pane"><figcaption class="pane-head"><strong>{esc(spec["file"])}</strong><span>{word}</span></figcaption><pre class="lines"><code>{source}</code></pre></figure>
<figure class="pane"><figcaption class="pane-head"><strong>Diagnostic</strong><span>exact compiler output</span></figcaption><pre class="wrap"><code>{terminal}</code></pre>
<div class="verdict no">{CROSS_ICON}{esc(verdict)}</div></figure></div></div>"""

    def edit_block(self, slug, record):
        edit = record["edit"]
        spec = edit["edit"]
        diff = (f'<span class="c"># {esc(record["name"])}.vvair, line {edit["line"]}</span>\n'
                f'<span class="no-line">- {esc(spec["from"])}</span>\n'
                f'<span class="ok-line">+ {esc(spec["to"])}</span>')
        terminal = (f'<span class="prompt">$ </span><span class="cmd">velvalia check {esc(spec["file"])}</span>\n'
                    f'<span class="no-line">{esc(edit["message"])}</span>')
        return f"""<div class="fixture"><h3><span class="tag no">{esc(spec["code"])}</span>{esc(spec["label"])}</h3>
<div class="panes"><figure class="pane"><figcaption class="pane-head"><strong>{esc(spec["file"])}</strong><span>edited IR</span></figcaption><pre><code>{diff}</code></pre></figure>
<figure class="pane"><figcaption class="pane-head"><strong>IR checker</strong><span>exact compiler output</span></figcaption><pre class="wrap"><code>{terminal}</code></pre>
<div class="verdict no">{CROSS_ICON}Refused by the independent IR checker; no source was consulted</div></figure></div></div>"""

    # -- landing, search, errors ---------------------------------------
    def build_landing(self):
        record = next(record for record in self.tour_records if record["stop"]["slug"] == "authority")
        source = highlight.vva(record["source"].rstrip("\n"))
        output = self.show_bytes(record["stdout"])
        formal = len([name for name in os.listdir(os.path.join(self.root, "formal")) if name.endswith(".lean")])
        body = f"""<section class="hero"><div class="hero-inner">
<div>
<p class="eyebrow">Self-hosted · checked IR · static x86-64</p>
<h1>Native code, <em>admitted by proof.</em></h1>
<p class="lede">velvalia is an AI-native systems language. One self-reproducing compiler, a checked IR as the single trust boundary, and a capability for every effect let an agent own a program completely, and let anyone verify it independently.</p>
<div class="hero-actions"><a class="button primary-cta" href="/playground">Take the tour</a><a class="button quiet" href="/docs/overview">Read the docs</a></div>
<p class="hero-install">Build from a checkout: <code>sh tools/bootstrap.sh</code></p>
</div>
<figure class="pane"><figcaption class="pane-head"><strong>authority.vva</strong><a href="/playground/authority">open in the tour</a></figcaption>
<pre><code>{source}</code></pre>
<div class="term"><pre><code><span class="prompt">$ </span><span class="cmd">velvalia run authority.vva</span>
<span class="out">{output}</span><span class="prompt">$ </span><span class="cmd">velvalia run authority.vva --engine interpreter</span>
<span class="out">{output}</span></code></pre></div></figure>
</div></section>
<div class="proofbar"><ul>
<li><strong>One binary</strong>Compiler, IR checker, backend, interpreter and library</li>
<li><strong>Byte-identical</strong>Self-reproduction on every bootstrap</li>
<li><strong>No libc</strong>And no dynamic loader in the executables it emits</li>
<li><strong>{formal} Lean files</strong>In the mechanized proof tree</li>
</ul></div>
<div class="shell">
<section class="band"><div class="band-head"><p class="eyebrow">How a program becomes native code</p>
<h2>Producers are untrusted. The checked IR is not.</h2>
<p>Source elaboration and the optimizer only propose IR. An independent checker decides what is admitted, and native emission assumes nothing but checked IR and a sealed runtime interface.</p></div>
<div class="pipeline">
<div class="stage"><span class="num">01</span><h3>.vva source</h3><p>Rust-shaped source, with contracts, authority ceilings and capabilities written on signatures.</p><span class="tag">untrusted producer</span></div>
<div class="stage"><span class="num">02</span><h3>Elaboration</h3><p>Resolves names, infers types and lowers to explicit moves, loans, drops and host operations.</p><span class="tag">untrusted producer</span></div>
<div class="stage boundary"><span class="num">03</span><h3>Checked IR</h3><p>Types, ownership, initialization, loans and capability use are verified independently of elaboration.</p><span class="tag ok">single trust boundary</span></div>
<div class="stage"><span class="num">04</span><h3>Native ELF and interpreter</h3><p>A static x86-64 executable, and an independent interpreter that shares only the IR data module.</p><span class="tag">two engines, one meaning</span></div>
</div></section>
<section class="band"><div class="band-head"><p class="eyebrow">What you get</p><h2>A language an agent can own and you can verify</h2></div>
<div class="pillars">
<div class="pillar"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12a8 8 0 0 1 13.7-5.6L20 9"/><path d="M20 4v5h-5"/><path d="M20 12a8 8 0 0 1-13.7 5.6L4 15"/><path d="M4 20v-5h5"/></svg>
<h3>Self-hosted and self-reproducing</h3><p>The compiler is written in velvalia. Bootstrap builds it from a stored seed and requires the next generation to reproduce it byte for byte, without Rust or Node.</p><a href="/docs/overview#bootstrap-and-use">Bootstrap and use</a></div>
<div class="pillar"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3 4 6v6c0 4.4 3.4 8.2 8 9 4.6-.8 8-4.6 8-9V6z"/><path d="m8.5 12 2.5 2.5 4.5-5"/></svg>
<h3>Checked IR, one trust boundary</h3><p>The IR checker is independent of elaboration and rechecks optimizer output. Edited IR is refused on its own terms, with no source involved.</p><a href="/playground/checked-ir">See an IR refusal</a></div>
<div class="pillar"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="10" width="16" height="10" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/></svg>
<h3>A capability for every effect</h3><p>No ambient authority. Output, files, listeners and clocks are values derived from the entry, and authority ceilings bound what any call can reach.</p><a href="/playground/authority">Authority ceilings</a></div>
<div class="pillar"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="4" width="16" height="16" rx="2"/><path d="M9 4v16M4 9h5M4 15h5"/></svg>
<h3>Static x86-64 executables</h3><p>Programs build to static Linux ELF files with no libc or dynamic loader. Allocation and stack exhaustion are reported where they happen.</p><a href="/docs/direction#delivery">Delivery</a></div>
<div class="pillar"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 6h16M4 12h10M4 18h7"/><path d="m15 17 2 2 4-4.5"/></svg>
<h3>A mechanized proof boundary</h3><p>Lean models cover IR decoding, slots, loans, calls and native refinement. One opcode table drives both scalar-fact invalidation and the Lean decoder.</p><a href="{REPOSITORY}/tree/main/formal" rel="noopener">Formal sources</a></div>
<div class="pillar"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v4M12 17v4M3 12h4M17 12h4"/><circle cx="12" cy="12" r="4"/></svg>
<h3>Ground for systems and OS work</h3><p>Explicit ownership, located traps, no hidden runtime and capability-scoped effects. New targets and execution hosts are reviewed against their semantic and trust contracts.</p><a href="/docs/direction">Direction</a></div>
</div></section>
<section class="band split">
<div><p class="eyebrow">Refusals are part of the language</p><h2 class="band-title">Diagnostics that name the operation, the place and the fix</h2>
<ul class="checklist">
<li>Effects without a capability are refused, with the capability to obtain.</li>
<li>Calls that cannot meet a declared precondition are refused at the call.</li>
<li>Overflow with exact arguments is found at the call that causes it.</li>
<li>A handle from the wrong arena is refused, naming both arenas.</li>
</ul>
<a class="button quiet" href="/playground">Walk through all seven stops</a></div>
{self.landing_refusal()}
</section>
<section class="cta"><div><h2>Read the language, then read the evidence.</h2><p>The reference, the checked IR contract and every real-program result, searchable in one place.</p></div>
<div class="hero-actions"><a class="button primary-cta" href="/docs">Open the docs</a><a class="button quiet" href="/search?q=checked+IR">Search</a></div></section>
</div>"""
        self.page("/", "index.html", "velvalia: native code, admitted by proof",
                  "velvalia is an AI-native systems language: a self-hosted compiler, a checked IR as the single trust boundary, capabilities for every effect, and static x86-64 executables.",
                  body, None)

    def landing_refusal(self):
        record = next(record for record in self.tour_records if record["stop"]["slug"] == "arenas")
        fixture = record["fixtures"][0]
        first = fixture["message"].split("\n", 1)[0]
        lines = fixture["source"].rstrip("\n").split("\n")
        match = re.match(r"^[^:]+:(\d+)", first)
        flagged = int(match.group(1)) if match else 0
        window = lines[max(0, flagged - 6):flagged]
        start = max(0, flagged - 6) + 1
        rendered = []
        for offset, line in enumerate(window):
            number = start + offset
            klass = "ln flag" if number == flagged else "ln"
            rendered.append(f'<span class="{klass}"><span class="lnum">{number}</span>{highlight.vva(line)}\n</span>')
        return (f'<figure class="pane"><figcaption class="pane-head"><strong>{esc(fixture["fixture"]["file"])}</strong>'
                f'<a href="/playground/arenas">open in the tour</a></figcaption>'
                f'<pre class="lines snippet"><code>{"".join(rendered)}</code></pre>'
                f'<div class="term"><pre class="wrap"><code><span class="prompt">$ </span><span class="cmd">velvalia check {esc(fixture["fixture"]["file"])}</span>\n'
                f'<span class="no-line">{esc(first)}</span></code></pre></div></figure>')

    def build_search(self):
        suggestions = ["checked IR", "authority", "arena", "ensures", "bootstrap", "overflow", "capability", "Listener"]
        chips = "".join(f'<li><a href="/search?q={esc(term.replace(" ", "+"))}">{esc(term)}</a></li>' for term in suggestions)
        body = f"""<div class="shell search-page">
<header class="page-head"><p class="eyebrow">Search</p><h1>Search the documentation</h1></header>
<form class="search-form" action="/search" method="get" role="search"><input type="search" name="q" value="{{{{QUERY}}}}" placeholder="Try “checked IR” or “authority”" aria-label="Search the documentation" maxlength="128"><button type="submit">Search</button></form>
{{{{RESULTS}}}}
</div>"""
        self.mark_count = 0
        text = self.layout("/search", "Search", "Search the velvalia documentation and tour.", body, "search")
        empty = (f'<p class="search-note">Search covers {len(self.search)} sections across every documentation page and tour stop. Try one of these:</p>'
                 f'<ul class="suggest">{chips}</ul>')
        if text.count("{{QUERY}}") != 1 or text.count("{{RESULTS}}") != 1:
            raise SystemExit("search template markers must occur exactly once")
        self.add("", "search.html", text, "", "")
        self.add("", "search-empty.html", empty, "", "")
        corpus = []
        for url, page, section, words in self.search:
            for field in (url, page, section, words):
                if "\x1f" in field or "\n" in field:
                    raise SystemExit("search field contains a separator")
            corpus.append(f"{url}\x1f{page}\x1f{section}\x1f{words}\n")
        self.add("", "search.txt", "".join(corpus), "", "")

    def build_misc(self):
        body = """<div class="shell"><section class="lost"><p class="code404">404 · NOT FOUND</p>
<h1>No page at this address</h1>
<p>The address may be mistyped, or the page may have moved when the documentation was regenerated. Every page of this site is sealed into the server, so search is the quickest way back.</p>
<form class="search-form" action="/search" method="get" role="search"><input type="search" name="q" placeholder="Search the documentation" aria-label="Search the documentation"><button type="submit">Search</button></form>
<div class="hero-actions"><a class="button quiet" href="/">Home</a><a class="button quiet" href="/docs">Documentation</a><a class="button quiet" href="/playground">Tour</a></div>
</section></div>"""
        self.mark_count = 0
        text = self.layout("/404", "Page not found", "This address has no page on velvalia.com.", body, None)
        self.add("", "404.html", text, "", "")
        robots = f"User-agent: *\nAllow: /\n\nSitemap: {ORIGIN}/sitemap.xml\n"
        self.add("/robots.txt", "robots.txt", robots, "text/plain; charset=utf-8", "day")
        urls = [path for path, _, kind, _ in self.routes if kind.startswith("text/html")]
        sitemap = ['<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n']
        for path in urls:
            sitemap.append(f"<url><loc>{esc(ORIGIN + path)}</loc></url>\n")
        sitemap.append("</urlset>\n")
        self.add("/sitemap.xml", "sitemap.xml", "".join(sitemap), "application/xml; charset=utf-8", "day")

    # -- output ---------------------------------------------------------
    def outputs(self):
        """Every generated file, keyed by repository-relative path."""
        files = {f"examples/velvalia_com/content/{name}": text for name, text in self.files.items()}
        routes = [(path, name, kind, cache) for path, name, kind, cache in self.routes if path]
        route_arms = "\n".join(f'        "{path}" => Some({index}usize),' for index, (path, _, _, _) in enumerate(routes))
        kind_arms = "\n".join(f'        {index}usize => "{kind}",' for index, (_, _, kind, _) in enumerate(routes))
        cache_arms = "\n".join(f'        {index}usize => Cache::{cache.capitalize()},' for index, (_, _, _, cache) in enumerate(routes))
        body_arms = "\n".join(f'        {index}usize => include_str!("content/{name}"),' for index, (_, name, _, _) in enumerate(routes))
        module = f"""//! Generated by tools/velvalia-com.py from the repository documentation and tour.
//! Do not edit; regenerate. Each route is a sealed compiler input, never a runtime path.

pub enum Cache {{ Page, Search, Day, Immutable }}

pub fn route(path: &str) -> Option<usize> {{
    match path {{
{route_arms}
        _ => None,
    }}
}}
pub fn kind(route: usize) -> &'static str {{
    match route {{
{kind_arms}
        _ => "text/html; charset=utf-8",
    }}
}}
pub fn cache(route: usize) -> Cache {{
    match route {{
{cache_arms}
        _ => Cache::Search,
    }}
}}
pub fn body(route: usize) -> &'static str {{
    match route {{
{body_arms}
        _ => include_str!("content/404.html"),
    }}
}}
pub fn not_found() -> &'static str {{ include_str!("content/404.html") }}
pub fn search_page() -> &'static str {{ include_str!("content/search.html") }}
pub fn search_empty() -> &'static str {{ include_str!("content/search-empty.html") }}
pub fn search_corpus() -> &'static str {{ include_str!("content/search.txt") }}
"""
        files["examples/velvalia_com/pages.vva"] = module
        return files

    def write(self):
        files = self.outputs()
        if os.path.isdir(self.output):
            shutil.rmtree(self.output)
        os.makedirs(self.output)
        for path, text in sorted(files.items()):
            with open(os.path.join(self.root, path), "w", encoding="utf-8", newline="\n") as handle:
                handle.write(text)

    def stale(self):
        """Paths whose committed bytes differ from a fresh generation."""
        files = self.outputs()
        problems = []
        for path, text in sorted(files.items()):
            full = os.path.join(self.root, path)
            try:
                with open(full, encoding="utf-8", newline="") as handle:
                    if handle.read() != text:
                        problems.append(f"changed: {path}")
            except FileNotFoundError:
                problems.append(f"missing: {path}")
        expected = {os.path.basename(path) for path in files if path.startswith("examples/velvalia_com/content/")}
        for name in sorted(os.listdir(self.output)) if os.path.isdir(self.output) else []:
            if name not in expected:
                problems.append(f"unexpected: examples/velvalia_com/content/{name}")
        return problems


def generate(root, compiler, write=True):
    site = Site(root, compiler)
    site.build_docs()
    site.build_tour()
    site.build_landing()
    site.build_search()
    site.build_misc()
    if write:
        site.write()
    return site
