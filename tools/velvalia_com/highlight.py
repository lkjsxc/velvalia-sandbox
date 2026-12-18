"""Lexical highlighting for .vva source, velvalia IR text and shell snippets.

Highlighting is presentation only: every byte of the input is emitted, escaped,
in order. Token classes are CSS hooks (k keyword, t type, s string, n number,
c comment, a attribute, m macro, f function, o IR opcode, p IR position).
"""
import html
import re

KEYWORDS = {
    "as", "break", "const", "continue", "crate", "dyn", "else", "enum", "extern", "false", "fn", "for",
    "if", "impl", "in", "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return", "self",
    "Self", "static", "struct", "super", "trait", "true", "type", "unsafe", "use", "where", "while",
}
VVA_TOKEN = re.compile(
    r"(?P<c>//[^\n]*)"
    r"|(?P<a>#!?\[(?:[^\[\]]|\[[^\]]*\])*\])"
    r"|(?P<s>b?\"(?:\\.|[^\"\\])*\"|b?'(?:\\.|[^'\\])'(?!\w))"
    r"|(?P<n>\b\d[\d_]*(?:\.\d+)?(?:[iu](?:8|16|32|64|128|size)|f32|f64)?\b)"
    r"|(?P<m>\b[a-z_][a-z0-9_]*!)"
    r"|(?P<w>\b[A-Za-z_][A-Za-z0-9_]*\b)"
)
SHELL_TOKEN = re.compile(r"(?P<c>#[^\n]*)|(?P<s>\"(?:\\.|[^\"\\])*\"|'[^']*')|(?P<w>\S+)")
IR_LINE = re.compile(r"^(@(\d+):(\d+))( +)(\S+)(.*)$")
IR_STRING = re.compile(r"\"(?:\\.|[^\"\\])*\"")


def escape(text):
    return html.escape(text, quote=False)


def span(kind, text):
    return f'<span class="{kind}">{escape(text)}</span>'


def vva(code):
    out = []
    position = 0
    for match in VVA_TOKEN.finditer(code):
        out.append(escape(code[position:match.start()]))
        kind = match.lastgroup
        text = match.group(0)
        if kind == "w":
            following = code[match.end():match.end() + 1]
            if text in KEYWORDS:
                out.append(span("k", text))
            elif text[0].isupper():
                out.append(span("t", text))
            elif following == "(":
                out.append(span("f", text))
            else:
                out.append(escape(text))
        else:
            out.append(span(kind, text))
        position = match.end()
    out.append(escape(code[position:]))
    return "".join(out)


def shell(code):
    out = []
    for line in code.split("\n"):
        pieces = []
        position = 0
        first = True
        for match in SHELL_TOKEN.finditer(line):
            pieces.append(escape(line[position:match.start()]))
            kind = match.lastgroup
            text = match.group(0)
            if kind == "w":
                pieces.append(span("f", text) if first else escape(text))
                first = False
            else:
                pieces.append(span(kind, text))
            position = match.end()
        pieces.append(escape(line[position:]))
        out.append("".join(pieces))
    return "\n".join(out)


def ir_line(line, link_prefix=None):
    match = IR_LINE.match(line)
    if not match:
        words = line.split(" ", 1)
        if words[0] in {"fn", "endfn", "type", "local", "source", "velvalia-ir", "spec", "trait", "impl", "static", "const", "authority", "requires", "ensures"}:
            rest = words[1] if len(words) > 1 else ""
            return span("k", words[0]) + (" " if len(words) > 1 else "") + ir_operands(rest)
        return ir_operands(line)
    position, line_number = match.group(1), match.group(2)
    if link_prefix:
        head = f'<a class="p" href="#{link_prefix}{line_number}">{escape(position)}</a>'
    else:
        head = span("p", position)
    return head + match.group(4) + span("o", match.group(5)) + ir_operands(match.group(6))


def ir_operands(text):
    out = []
    position = 0
    for match in IR_STRING.finditer(text):
        out.append(escape(text[position:match.start()]))
        out.append(span("s", match.group(0)))
        position = match.end()
    out.append(escape(text[position:]))
    return "".join(out)


LABELS = {"rust": ".vva", "vva": ".vva", "sh": "shell", "text": "text", "json": "json", "": "text"}


def block(code, language):
    language = language or ""
    if language in {"rust", "vva"}:
        body = vva(code)
    elif language in {"sh", "bash", "shell"}:
        body = shell(code)
    elif language in {"vvair", "ir"}:
        body = "\n".join(ir_line(line) for line in code.split("\n"))
    else:
        body = escape(code)
    label = LABELS.get(language, language)
    return f'<figure class="code"><figcaption>{escape(label)}</figcaption><pre><code>{body}</code></pre></figure>'
