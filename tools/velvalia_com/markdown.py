"""Small CommonMark-shaped renderer for the repository's own documentation.

It covers the forms the docs actually use: ATX headings, paragraphs, nested
lists, pipe tables, fenced code, block quotes, rules, HTML comments, code
spans, links, autolinks and emphasis. Unknown inline HTML is escaped, never
passed through, so the public site cannot inherit markup from a document.
"""
import html
import posixpath
import re
import unicodedata

from . import highlight

LIST_ITEM = re.compile(r"^( *)([-*+]|\d{1,9}[.)])( +|$)(.*)$")
HEADING = re.compile(r"^(#{1,6})[ \t]+(.*?)[ \t#]*$")
FENCE = re.compile(r"^( {0,3})(`{3,}|~{3,})[ \t]*([^`\s]*)[^`]*$")
RULE = re.compile(r"^ {0,3}([-*_])( *\1){2,} *$")
TABLE_SEPARATOR = re.compile(r"^ *\|? *:?-{1,}:? *(\| *:?-{1,}:? *)*\|? *$")
CODE_SPAN = re.compile(r"(`+)(.+?)(?<!`)\1(?!`)", re.DOTALL)
LINK = re.compile(r"\[((?:[^\[\]]|\[[^\]]*\])*)\]\(\s*<?([^)\s>]*)>?(?:\s+\"[^\"]*\")?\s*\)")
AUTOLINK = re.compile(r"<(https?://[^\s>]+)>")
STRONG = re.compile(r"\*\*(?=\S)(.+?)(?<=\S)\*\*")
EMPHASIS = re.compile(r"(?<![\w*])\*(?=[^\s*])(.+?)(?<=[^\s*])\*(?![\w*])|(?<![\w])_(?=\S)(.+?)(?<=\S)_(?![\w])")


def slugify(text):
    """GitHub-compatible heading anchor for plain heading text."""
    text = text.strip().lower()
    kept = []
    for char in text:
        category = unicodedata.category(char)
        if char in "-_" or char == " " or category[0] in "LN" or category == "Mn":
            kept.append(char)
    return "".join(kept).replace(" ", "-")


def plain_inline(text):
    """Visible text of an inline Markdown fragment."""
    codes = []
    text = CODE_SPAN.sub(lambda match: codes.append(match.group(2).strip()) or f"\x00{len(codes) - 1}\x00", text)
    text = LINK.sub(lambda match: match.group(1), text)
    text = AUTOLINK.sub(lambda match: match.group(1), text)
    text = STRONG.sub(lambda match: match.group(1), text)
    text = EMPHASIS.sub(lambda match: match.group(1) or match.group(2), text)
    return re.sub(r"\x00(\d+)\x00", lambda match: codes[int(match.group(1))], text)


class Document:
    """Rendering state for one Markdown source file."""

    def __init__(self, source_path, resolve_link):
        self.source_path = source_path
        self.resolve_link = resolve_link
        self.headings = []  # (level, anchor, plain text)
        self.sections = []  # search records: [anchor, heading, [text...]]
        self.anchors = {}
        self.title = None
        self.summary = None

    # -- inline ---------------------------------------------------------
    def inline(self, text):
        """Code spans bind tightest: they are cut out before links and emphasis."""
        codes = []

        def stash(match):
            code = match.group(2)
            if code.startswith(" ") and code.endswith(" ") and code.strip():
                code = code[1:-1]
            codes.append(f"<code>{html.escape(code, quote=False)}</code>")
            return f"\x00{len(codes) - 1}\x00"

        text = CODE_SPAN.sub(stash, text.replace("\x00", ""))
        rendered = self.links(text)
        return re.sub(r"\x00(\d+)\x00", lambda match: codes[int(match.group(1))], rendered)

    def links(self, text):
        out = []
        position = 0
        for match in LINK.finditer(text):
            out.append(self.emphasis(text[position:match.start()]))
            label = self.links(match.group(1))
            href, external = self.resolve_link(self.source_path, match.group(2))
            if href is None:
                # Host-local evidence paths are not public pages: keep the label only.
                out.append(label)
                position = match.end()
                continue
            attributes = ' rel="noopener"' if external else ""
            out.append(f'<a href="{html.escape(href, quote=True)}"{attributes}>{label}</a>')
            position = match.end()
        out.append(self.emphasis(text[position:]))
        return "".join(out)

    def emphasis(self, text):
        pieces = []
        position = 0
        for match in AUTOLINK.finditer(text):
            pieces.append(self.emphasis_plain(text[position:match.start()]))
            url = match.group(1)
            pieces.append(f'<a href="{html.escape(url, quote=True)}" rel="noopener">{html.escape(url, quote=False)}</a>')
            position = match.end()
        pieces.append(self.emphasis_plain(text[position:]))
        return "".join(pieces)

    @staticmethod
    def emphasis_plain(text):
        text = html.escape(text, quote=False)
        text = STRONG.sub(lambda match: f"<strong>{match.group(1)}</strong>", text)
        text = EMPHASIS.sub(lambda match: f"<em>{match.group(1) or match.group(2)}</em>", text)
        return text

    # -- blocks ---------------------------------------------------------
    def anchor(self, text):
        base = slugify(text) or "section"
        count = self.anchors.get(base, 0)
        self.anchors[base] = count + 1
        return base if count == 0 else f"{base}-{count}"

    def record(self, text):
        if self.sections:
            self.sections[-1][2].append(text)

    def render(self, markdown, top=True):
        lines = markdown.replace("\r\n", "\n").replace("\t", "    ").split("\n")
        if top:
            self.sections.append(["", "", []])
        return self.blocks(lines)

    def blocks(self, lines):
        out = []
        index = 0
        paragraph = []

        def flush():
            if paragraph:
                text = " ".join(line.strip() for line in paragraph)
                if self.summary is None:
                    self.summary = plain_inline(text)
                self.record(plain_inline(text))
                out.append(f"<p>{self.inline(text)}</p>")
                paragraph.clear()

        while index < len(lines):
            line = lines[index]
            stripped = line.strip()
            if not stripped:
                flush()
                index += 1
                continue
            if stripped.startswith("<!--"):
                flush()
                while index < len(lines) and "-->" not in lines[index]:
                    index += 1
                index += 1
                continue
            fence = FENCE.match(line)
            if fence:
                flush()
                marker = fence.group(2)
                language = fence.group(3).lower()
                indent = len(fence.group(1))
                body = []
                index += 1
                while index < len(lines):
                    candidate = lines[index]
                    if candidate.strip().startswith(marker[0] * len(marker)) and not candidate.strip().strip(marker[0]):
                        break
                    body.append(candidate[indent:] if candidate[:indent].strip() == "" else candidate)
                    index += 1
                index += 1
                code = "\n".join(body)
                self.record(code)
                out.append(highlight.block(code, language))
                continue
            heading = HEADING.match(line)
            if heading:
                flush()
                level = len(heading.group(1))
                text = heading.group(2)
                plain = plain_inline(text)
                if level == 1 and self.title is None:
                    self.title = plain
                    index += 1
                    continue
                anchor = self.anchor(plain)
                self.headings.append((level, anchor, plain))
                if level <= 3:
                    self.sections.append([anchor, plain, []])
                tag = f"h{min(level, 6)}"
                out.append(
                    f'<{tag} id="{anchor}"><a class="anchor" href="#{anchor}" aria-hidden="true" tabindex="-1">#</a>'
                    f"{self.inline(text)}</{tag}>"
                )
                index += 1
                continue
            if RULE.match(line):
                flush()
                out.append("<hr>")
                index += 1
                continue
            if stripped.startswith("|") and index + 1 < len(lines) and TABLE_SEPARATOR.match(lines[index + 1]) and "-" in lines[index + 1]:
                flush()
                rows = [line]
                index += 2
                while index < len(lines) and lines[index].strip().startswith("|"):
                    rows.append(lines[index])
                    index += 1
                out.append(self.table(rows))
                continue
            if stripped.startswith(">"):
                flush()
                quoted = []
                while index < len(lines) and lines[index].strip().startswith(">"):
                    quoted.append(re.sub(r"^\s*> ?", "", lines[index]))
                    index += 1
                out.append(f"<blockquote>{self.blocks(quoted)}</blockquote>")
                continue
            item = LIST_ITEM.match(line)
            if item and (not paragraph or len(item.group(1)) < 4):
                flush()
                index = self.list_block(lines, index, out)
                continue
            paragraph.append(line)
            index += 1
        flush()
        return "\n".join(out)

    def table(self, rows):
        def cells(row):
            row = row.strip()
            if row.startswith("|"):
                row = row[1:]
            if row.endswith("|") and not row.endswith("\\|"):
                row = row[:-1]
            parts, current, code = [], [], False
            for char in row:
                if char == "`":
                    code = not code
                if char == "|" and not code and (not current or current[-1] != "\\"):
                    parts.append("".join(current))
                    current = []
                else:
                    current.append(char)
            parts.append("".join(current))
            return [part.strip().replace("\\|", "|") for part in parts]

        header = cells(rows[0])
        body = [cells(row) for row in rows[1:]]
        head_html = "".join(f"<th>{self.inline(cell)}</th>" for cell in header)
        body_html = []
        for row in body:
            self.record(" ".join(plain_inline(cell) for cell in row))
            row = row + [""] * (len(header) - len(row))
            body_html.append("<tr>" + "".join(f"<td>{self.inline(cell)}</td>" for cell in row[: len(header)]) + "</tr>")
        self.record(" ".join(plain_inline(cell) for cell in header))
        return (
            '<div class="table-wrap"><table><thead><tr>' + head_html + "</tr></thead><tbody>"
            + "".join(body_html) + "</tbody></table></div>"
        )

    def list_block(self, lines, index, out):
        first = LIST_ITEM.match(lines[index])
        base_indent = len(first.group(1))
        ordered = first.group(2)[0].isdigit()
        start = int(first.group(2)[:-1]) if ordered else 1
        items = []
        loose = False
        while index < len(lines):
            match = LIST_ITEM.match(lines[index])
            if not match or len(match.group(1)) != base_indent or match.group(2)[0].isdigit() != ordered:
                break
            content_indent = len(match.group(1)) + len(match.group(2)) + max(1, len(match.group(3)))
            body = [match.group(4)]
            index += 1
            blank_run = 0
            while index < len(lines):
                line = lines[index]
                if not line.strip():
                    blank_run += 1
                    body.append("")
                    index += 1
                    continue
                indent = len(line) - len(line.lstrip(" "))
                nested = LIST_ITEM.match(line)
                if indent >= content_indent or (indent > base_indent and nested):
                    if blank_run and indent >= content_indent and not nested:
                        loose = True
                    body.append(line[min(indent, content_indent):])
                    blank_run = 0
                    index += 1
                    continue
                if blank_run == 0 and not nested and not HEADING.match(line) and not FENCE.match(line) and not line.strip().startswith("|"):
                    # Lazy paragraph continuation.
                    body.append(line.strip())
                    index += 1
                    continue
                break
            while body and not body[-1].strip():
                body.pop()
                blank_run = 1
            items.append(body)
            if blank_run and index < len(lines):
                following = LIST_ITEM.match(lines[index])
                if following and len(following.group(1)) == base_indent:
                    loose = True
        rendered = []
        for body in items:
            inner = self.blocks(body)
            if not loose and inner.startswith("<p>") and inner.count("<p>") == 1:
                inner = inner[3:].replace("</p>", "", 1)
            rendered.append(f"<li>{inner}</li>")
        if ordered:
            start_attribute = f' start="{start}"' if start != 1 else ""
            out.append(f"<ol{start_attribute}>" + "".join(rendered) + "</ol>")
        else:
            out.append("<ul>" + "".join(rendered) + "</ul>")
        return index


def relative_target(source_path, target):
    """Resolve a Markdown link target against its source file (posix paths)."""
    path, _, fragment = target.partition("#")
    if not path:
        return None, fragment
    resolved = posixpath.normpath(posixpath.join(posixpath.dirname(source_path), path))
    return resolved, fragment
