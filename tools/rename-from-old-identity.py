#!/usr/bin/env python3
"""Rename tracked paths and text in a checkout, and optionally refresh its seed.

Run with Python 3 from the repository root. To carry a branch over, run the
script on its tip, review and commit the result, then reconcile with main.
Use --refresh-seed while the checkout still has the predecessor's seed.
"""

import argparse
import base64
import gzip
import hashlib
import html
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path
from urllib.parse import unquote_plus


# Keep the migration data independent of the spellings found by repository searches.
OLD_SHORT = bytes((108, 107, 106))
OLD_FULL = OLD_SHORT + b"script"
NEW_FULL = b"velvalia"
NEW_SHORT = b"vva"
EXTERNAL = rb"(?:sxc|browser|yolo|ournal)"
IDENTITY = re.compile(
    OLD_FULL + rb"|" + OLD_SHORT + rb"(?!" + EXTERNAL + rb")", re.IGNORECASE
)
ARCHIVE = b"https://github.com/lkjsxc/" + OLD_FULL + b"-archive"
ARCHIVE_LINK = re.compile(rb"\[([^\]\n]+)\]\(" + ARCHIVE + rb"[^)\n]*\)")
CAPTURE_ROOT = Path("bench/compiler-reference-capture-data")
CAPTURE_TAR = CAPTURE_ROOT / "setup2/artifacts/compiler-source.tar"
NATIVE_MAGIC = re.compile(
    rb"(0x[0-9a-f]+)" + OLD_SHORT.upper()[::-1].hex().encode() + rb"(?=(?:u64)?\b)",
    re.IGNORECASE,
)
CENSUS_OUTPUT = re.compile(rb"^(// expect: output )((?:[0-9a-f]{2})+)$", re.MULTILINE)
SITE_CONTENT = Path("examples/site/content")
SITE_ORACLE = Path("tests/fixtures/site/origin.json")
# These two snapshots belong to the generation-one archive. Their archived
# links used the repository's original URL before the successor took it over.
SITE_ARCHIVE_URL = (
    rb"https://github\.com/lkjsxc/" + OLD_FULL + rb"/blob/"
    rb"(?:2e72b47897452627e41c48e6311373927110e9c7|60f793eb2eaa38c7dc87adabcbe82d33342e06d8)/"
)
SITE_ARCHIVE_SOURCE_LINK = re.compile(rb'<a class="source-link" href="' + SITE_ARCHIVE_URL + rb'[^"\n]+">[^<]*</a>')
SITE_ARCHIVE_HTML_LINK = re.compile(rb'<a href="' + SITE_ARCHIVE_URL + rb'[^"\n]+">(.*?)</a>')
SITE_ARCHIVE_MARKDOWN_LINK = re.compile(rb"\[([^\]\n]+)\]\(" + SITE_ARCHIVE_URL + rb"[^)\n]+\)")
DIAGNOSTIC_OFFSET = re.compile(
    rb'(starts_with\(("(?:VELVALIA_ITEMS|VELVALIA_EDITS) ")\)[^\n]*?(?:\n[^\n]*?){0,2})'
    rb"line\[16usize\.\.\]"
)
# Rerank report SHA-256 values independently rebound to renamed input bytes.
RERANK_REPORT_DIGESTS = (
    (b"02e77ae526f0b91d366adb1125cf73800c06938907325fd16c5b81bb18e1e8bf",
     b"2c8f887fba4ff9f017f973139b4a427ab977396b8676ebbd4f3113f4ed5f9ce7"),
    (b"48c7719ea19b97764fb0c2a84549a1a93c912737622df90f3b25e0717e67b59b",
     b"10ff10503d56b33c4b3404bf5ed3c957759b9f939677127543409b4c99112d76"),
    (b"8e6887d32c005f25f7a01e994ef5ae7b54fb3151a25b939267f4e5833f67d687",
     b"53523d9d8b56e2be22dd444106eb8780d4a8b89e83d1e6d1c10ac7b04d6fdf2e"),
    (b"1058c24f5f7fa6218b7117aa74ece8f9d6a14f098d7c4119f02a3e702d26df60",
     b"a3fc93454aec169836d07bf29049f067ebd44d59e3ccecb3c89c09e9edac923a"),
    (b"33879a882236ed8bb5837d96dc076a7be553890c116d954ef08fae7f1db3f797",
     b"409e284b90fcf1cf8f70c0587278a1d0dd2219a4c9df0606f4ff1e563dedec75"),
    (b"ae982ce73f862760565e72296e82be85b9d941f3c4ed11c789421aff7edd789c",
     b"ff331e33d5fd9594bf1647ad076334af0b86a86546c9793c4f5c3abb43878454"),
    (b"6b4f680afb87ca06c97d3f397c6848547e0cbb12f5b695c70394cd3abe0f377b",
     b"66c48974b6c5721f3cd9f0f6ab26e17dccfa4709f3af415585985c90ecd791e5"),
    (b"47a432abe9d01f452ee513e112a8d43d033b29d2ef7be5a3a374ff1763ac8d30",
     b"a4b0c89aa27cad68d9d2ad145b5b478df1bbdb96ad6472e4f0165287b7583f04"),
    (b"5ea0234c73f1b33ba4754be0f51a38f41f3c40f0e16137b10fe5a1839dbb8e3b",
     b"5eea3239a6e3f9100f179a290365c1811a9ce73d9256de4349031384b8d91c0c"),
    (b"94ddf9e7f3dcf60f5e919bf6ad6e26451df0787fd9fad1f0631fd65bb2741f59",
     b"40ec9af228e727e0f7a8d289a139bbc3b38bdaf46f1b02ce393fea1aa3d1bbc3"),
    (b"4e0ceda46d05fd0d478a188d3db8795e063196e4737d5314a338d73c2ccee99d",
     b"c20d0ff611d8fd58f8560b149c92bb50b3f0b6a3b4a2f7b963804c2712acdf9e"),
    (b"209ab5d52ebf672e15f4461bbfe3dd29161a4145b105b32f0fd0f4797b35035b",
     b"1462bb1ead87a2e8b8ce473a163ec4a5aa2b2dd91b647f8bfe9c29db4115c838"),
)


# SHA-256 of the captured topology streams and the included root body.
# Restoring the predecessor domain and source suffix reproduces every old
# case record and all seven configuration-mode digests.
FRONTEND_FINGERPRINT_DIGESTS = (
    (b"0b5dbe6d287850c1fb3cfab5b54f1907eb9af829bbbe62b509d06288f4222622",
     b"abe5a830ba592d738ad8c8a62cfe18c67e4c6a8e54ce2f7cae7c4daf82a0b0f8"),
    (b"338abcc1d489831c5290c9912ad9e90202ccf7317969a5fd5f1768bc4d16a811",
     b"b21b089a39d4580b960fb0f9286f1e193c3dbcced59e3c88471cb8bbf51fa144"),
    (b"8fcf8762f7c75385c25a80e70fad2873cacde297484e3b494c84bcbc0026a720",
     b"e2b4d29cb34c5ff26ec30106cc4a2e551842a5825fd7cfd445fa47c2ed561a59"),
    (b"847f572e633b783c6ae22a1f70f1a4843e4a8863e2787964d059a43e082548bf",
     b"f9227b8ef7d8c1bb762f3bc67aa683a5994ba36b2141c2f5faa8a80504a0792d"),
    (b"23d9c34e8a27f76306a376f778a428c671bad21ada074c0e35338b0a6c6e2af4",
     b"e8355ada0f07e0b11eeebb403df7ee27d9ba7697331026469b405aac164753aa"),
    (b"69e7951e6542159b33c2824e28c78b95e7d058d4dea0f7414db8952fd4945d31",
     b"31f68283bfbd06877747cad14c9ac22ab601cab58124e4186d3e5917f8246968"),
    (b"341768faf8f33fbbb7bf73d9f9b9d5356822250d86a7d0a59aa4a218f927b217",
     b"093f1bd1e56a56f82bee04014927d88595a12c34874008604036e30b7978667a"),
    (b"935d0d8bf701784f90557cfc6ceed1d2577b1212a43daf0c592e9fe97e6b1037",
     b"23931ad64127cccfcbbcbd76cdb21034e7a2d9b6a04c596a79416afff654110f"),
    (b"ed5f5659a10439abaf2005337a169288f82589be86ca01227a705d809afc3a8d",
     b"c24736fe85842bd6af03f15d6fdf281bc427b0ab0e31cc36c825770ed39b5031"),
    (b"1086b8a175d4faf302d9cba3952e6c5993afba025c2123560d2f0b6bdfbe979b",
     b"cf4bfc723c0db9b78a2a3ded109d1e5ac44535c3fc558ae3d63168cf65dfe850"),
    (b"b5a35340e8181018cb396e1f526111d68c7543b57fcec47981b3e1eaf9eea2dc",
     b"d0431ba19ab464c9713696390e25e5d5c227c2105a2064367280329b44c459bb"),
    (b"7efa50d20410a403a3523dee3bb6897569db31936944028c1247e39d6882877e",
     b"511b723ef571c675b84b1269c418377887593295149bfb0fbdbfb83037895581"),
    (b"176a7ae1fbc307e39009fc133bc50181d588a27bec63d40607e2e632d737cb04",
     b"d4ecd1459fea715564af51595e905d33cb00fcc3ff14760a91dac973c5ab9b28"),
    (b"742a6d4768c4ff381c94c12b6faa52713cb9d4edfc8853276c6a8f6177c78173",
     b"21c7d888d4710a99f8bc10513ca7c21e220ad65fa4648d9062b5ac9ed5800d71"),
    (b"53393b3f860f0e747e83e77d3bf55af46c016a0167840dedc2d601a6519ba7bf",
     b"c3f4e7772ba142d66957aea4a7b24a495e86db876c564f64203f9f3ea69e47f2"),
    (b"78b2ea6a1bf1767cec8eb34830c1ffc2dd813a6aa03ab8b65c0729ae386f333a",
     b"ea65b2122e87c2ae30ea1379f81a3a778db9fdaad4951c2c1b897ebf745125df"),
    (b"41f1769b29b0f713d5df9c0972e6918d707b2a62c5f81e665fe95b2e7c03dc48",
     b"50e7a30645af5570d33b11d5975d1cb539e76c18b2ce9b7f95be0f38df0efe5a"),
)


def package_tree_digest(identity):
    files = (
        ("LICENSE", b"permission\n"),
        ("src/lib.rs", b"pub fn answer() -> u8 { 7 }\n"),
    )
    records = [[name, len(data), hashlib.sha256(data).hexdigest()] for name, data in files]
    payload = json.dumps(records, separators=(",", ":")).encode()
    return hashlib.sha256(identity + b"-source-tree-1\0" + payload).hexdigest().encode()


def rename(data):
    def substitute(match):
        old = match[0]
        new = NEW_FULL if old.lower() == OLD_FULL else NEW_SHORT
        if old.isupper():
            return new.upper()
        if old.lower() == OLD_SHORT and old[:1].isupper():
            return new.capitalize()
        return new

    return IDENTITY.sub(substitute, data)


def rename_path(path):
    if path == CAPTURE_TAR:
        return path.with_suffix(".tar.gz")
    return Path(os.fsdecode(rename(os.fsencode(path))))


def rewrite(path, data):
    if path.parent == SITE_CONTENT:
        data = SITE_ARCHIVE_SOURCE_LINK.sub(b"", data)
        data = SITE_ARCHIVE_HTML_LINK.sub(rb"\1", data)
        data = SITE_ARCHIVE_MARKDOWN_LINK.sub(rb"\1", data)
    if path == Path("README.md"):
        old = re.compile(
            rb"(## Repository history\n\n)The \[initial commit (\x60[^\x60]+\x60\]\([^)]+\))"
            rb".*?(?=See the \[initial successor check)",
            re.DOTALL,
        )
        data = old.sub(rb"\1The [initial commit \2 starts this repository's history.\n", data)
    if path == CAPTURE_ROOT / "input-retention.md":
        data = data.replace(
            b"- compiler-source.tar: ",
            b"- compiler-source.tar (decompress `setup2/artifacts/compiler-source.tar.gz`): ",
        )
    if path == CAPTURE_ROOT / "final-recovery-1/report.md":
        data = data.replace(
            b"the existing `setup2/artifacts/compiler-source.tar`, SHA-256",
            b"`setup2/artifacts/compiler-source.tar.gz` decompresses to the original tar, SHA-256",
        ).replace(b"`, supplies all 1,742", b"`. That tar supplies all 1,742")
    if path == Path("bench/README.md") and b"## Historical reproductions" not in data:
        data = data.rstrip() + (
            b"\n\n## Historical reproductions\n\n"
            b"Use the harness from a detached worktree at the recorded revision when a\n"
            b"measurement reads historical files or invokes a historical seed. If the\n"
            b"harness was added later, use the parent of the Velvalia rename commit.\n"
            b"Those worktrees preserve the original paths, options and pinned bytes.\n"
        )
    data = rename(ARCHIVE_LINK.sub(rb"\1", data)).replace(NEW_FULL.capitalize(), NEW_FULL)
    if path == SITE_ORACLE.with_name("README.md"):
        data = data.replace(
            b"`origin.json` records live GET/HEAD observations from the Rust documentation\n"
            b"origin at `http://127.0.0.1:8798`. It is an operational test fixture, separate\n"
            b"from the archive served by the candidate. The candidate never opens this file.",
            b"`origin.json` derives from GET/HEAD observations of the Rust documentation\n"
            b"origin at `http://127.0.0.1:8798`. The velvalia migration verified the\n"
            b"predecessor body digests and recomputed lengths and digests for renamed\n"
            b"archive and search responses offline. The predecessor revision retains\n"
            b"the original observations. The candidate never opens this file.",
        )
    # Preserve the 18-byte store magic used in container extents and raw fixtures.
    data = data.replace(b"velvalia-store-2\\n", b"velvalia-store-v2\\n")
    data = DIAGNOSTIC_OFFSET.sub(rb"\1line[\2.len()..]", data)
    if path in (
        Path("tests/fixtures/fragment_integrity_internal.vva"),
        Path("tests/fixtures/qualified_recovery_internal.vva"),
    ):
        data = data.replace(b".text[16usize..]", b'.text["VELVALIA_ITEMS ".len()..]')
    if path == Path(".github/workflows/check.yml"):
        verify_parent = b"          git rev-parse --verify HEAD^ >/dev/null\n"
        summary = b"Skipped: the first parent uses the predecessor source format."
        if summary not in data:
            data = data.replace(
                verify_parent,
                verify_parent
                + b"          if ! git cat-file -e HEAD^:src/main.vva; then\n"
                + b"            echo '" + summary + b"' | tee -a \"$GITHUB_STEP_SUMMARY\"\n"
                + b"            exit 0\n"
                + b"          fi\n",
            )
    if path.parent in (Path("src/native"), Path("src/host_network")):
        data = NATIVE_MAGIC.sub(
            lambda match: match[1] + NEW_SHORT.upper()[::-1].hex().encode(),
            data,
        )
    if path in (Path("src/interpreter.vva"), Path("src/native.vva")):
        data = data.replace(
            b"bytes[0] == b'L' && bytes[1] == b'K' && bytes[2] == b'J' && "
            b"bytes[3] == b'I' && bytes[4] == b'M' && bytes[5] == b'G' && "
            b"bytes[6] == b'2' && bytes[7] == 0u8",
            b'bytes.starts_with(b"VVAIMG2\\0")',
        )
    if path == Path("src/child_image.vva"):
        data = data.replace(
            b'if reader.take(27usize)? != b"velvalia-child-manifest-1\\0"',
            b'let magic: &[u8] = b"velvalia-child-manifest-1\\0";\n    if reader.take(magic.len())? != magic',
        ).replace(
            b'let magic = b"velvalia-child-manifest-1\\0";',
            b'let magic: &[u8] = b"velvalia-child-manifest-1\\0";',
        )
    if path == Path("tests/fixtures/unit_authority_contracts.vva"):
        # Canonical unbounded identity with renamed unit framing, IR and ABI.
        data = data.replace(
            b"423d1c36187f4579b432136f67466ab5a8cd3c2bd49a0d76d3292f14bf991133",
            b"71ebd1bf9984a5e6c6cf2cc8c89a7933366bc9afbe93b3a81c41f4a2fa94c265",
        )
    if path == Path("src/semantic_tests/incremental_fingerprint.vva"):
        for old_digest, new_digest in FRONTEND_FINGERPRINT_DIGESTS:
            data = data.replace(old_digest, new_digest)
    if path == Path("tools/real-programs/rerank-test.sh"):
        for old_digest, new_digest in RERANK_REPORT_DIGESTS:
            data = data.replace(old_digest, new_digest)
    if path == Path("tools/real-programs/probe-test.vva"):
        old_output = (b"entry\0src/lib." + OLD_SHORT +
                      b"\0root\0/fixture/ascii/projection\0payload\0fn original() {}\r\n// caf\xc3\xa9\r\n\xff")
        new_output = rename(old_output)
        data = data.replace(base64.b64encode(old_output), base64.b64encode(new_output))
        data = data.replace(hashlib.sha256(old_output).hexdigest().encode(),
                            hashlib.sha256(new_output).hexdigest().encode())
        # Verified by migrating the canonical predecessor receipt, including
        # its projected command and independently hashed library inventory.
        data = data.replace(
            b"0b4f12062b98aace48425ebbbaa2cd67e6b7526feeaf594efd7ac042195cbc22",
            b"d71b1788c8b9e38a28b0e21c9c1e5cbe7b398e6bab8581a4d1446da0234dca77",
        )
        data = data.replace(
            b"// This is the predecessor's stable ASCII fingerprint, not one sampled from\n"
            b"// the port. Only changing environmental fields are normalized.",
            b"// The stable ASCII fingerprint comes from the predecessor receipt after\n"
            b"// applying the name and suffix migration. Environmental fields are normalized.",
        )
    if path == Path("tools/real-programs/project.vva"):
        # Reconstructed the predecessor's canonical manifest with the two
        # source suffixes updated in the alias and its projection claim.
        data = data.replace(
            b"1f747dc9f11deb92d2ab2942bb19257601eddd9f4f2555ddd26c478767674ab2",
            b"f1becc48a242d06e76660c29200fd46139b778da7105181e41d03c63b1d045cc",
        )
    if path == Path("tools/real-programs/project-extra-test.sh"):
        # Migrated the normalized predecessor manifests for both Git object
        # formats and checked them byte-for-byte against the renamed output.
        data = data.replace(
            b"a0a388701b624bcca4a83757f93e8f1756ed65d6e9a3dd49ee9a6e1eb7b41457",
            b"bcca5a573ad48e7a08a8481141cc56bfc8725da45468f0e5410313b97126ff9a",
        ).replace(
            b"525cec9fbc5d55e36417d2a98ca89626c028e63b377b5936f46b49fd9277117e",
            b"c2fd8463660ae1a3bbeaa421e17e5b4311a4f5f60b106c530c0c0f745f26b9a8",
        )
        data = data.replace(
            b"    # Pins are derived from the saved original producer; only root and commit\n"
            b"    # lines are normalized. Every other manifest byte stays in the assertion.",
            b"    # The pins come from the saved original manifests after the suffix\n"
            b"    # migration. Normalize the root and commit before checking all bytes.",
        )
        # The original path sorts ahead of its renamed alias in the link plan.
        data = data.replace(
            b"extra_refuse replaced-source-inode 'not an original-source hardlink: src/lib.vva'",
            b"extra_refuse replaced-source-inode 'not an original-source hardlink: src/lib.rs'",
        )
    if path == Path("tests/conformance/output/stderr_status_marker.vva"):
        data = data.replace(OLD_FULL.upper().hex().encode(), NEW_FULL.upper().hex().encode())
    if path.is_relative_to(Path("tests/beyond-census")):
        data = CENSUS_OUTPUT.sub(
            lambda match: match[1] + rename(bytes.fromhex(match[2].decode())).hex().encode(),
            data,
        )
    if path.name in ("programs-package-manifest-test.sh", "programs-package-manifest-cli-test.sh"):
        data = data.replace(package_tree_digest(OLD_FULL), package_tree_digest(NEW_FULL))
    return data


def tracked_paths():
    listing = subprocess.check_output(["git", "ls-files", "--cached", "-z"])
    return sorted({Path(os.fsdecode(name)) for name in listing.split(b"\0") if name})


def site_search_renderer(files, pages):
    template = files[pages["/search"]].decode()
    before_value, after_value = template.split('value=""', 1)
    after_value, results = after_value.split("</form>", 1)
    empty, after_results = results.split("</section>", 1)
    cards = re.findall(
        r'<a class="card" href="(/docs/[^"]+)"><h3>(.*?)</h3><p>(.*?)</p></a>',
        files[pages["/"]].decode(), re.DOTALL,
    )
    documents = []
    for index, (path, heading, summary) in enumerate(cards):
        title = heading.split("<span", 1)[0].strip()
        card = f'<a class="card" href="{path}"><h3>{title}</h3><p>{summary}</p></a>'
        source = files[f"search-{index}.md"].decode()
        documents.append((title.lower(), summary.lower(), source.lower(), card))

    def render(path):
        # Accepted pinned requests have one optional q field.
        fields = [field.partition("=") for field in path.split("?", 1)[1].split("&") if field]
        if len(fields) > 1 or any(unquote_plus(key) != "q" for key, _, _ in fields):
            raise SystemExit(f"Unexpected search request in site oracle: {path}")
        value = unquote_plus(fields[0][2]).strip() if fields else ""
        needle = "".join(char.lower() for char in value)
        if needle:
            titles = [card for title, _, _, card in documents if needle in title]
            text = [card for title, summary, source, card in documents
                    if needle not in title and (needle in summary or needle in source)]
            matches = titles + text
            if matches:
                middle = f"<p>{len(matches)} matching documents</p>" + "".join(matches)
            else:
                middle = ('<p class="empty">No matching documentation. Try a topic such as '
                          'HTTP, ownership or deployment.</p>')
        else:
            middle = empty
        escaped = html.escape(value).replace("&#x27;", "&#39;")
        return (f'{before_value}value="{escaped}"{after_value}</form>'
                f'{middle}</section>{after_results}').encode()

    return render


def migrate_site_oracle():
    if not SITE_ORACLE.is_file():
        return None
    data = SITE_ORACLE.read_bytes()
    manifest = json.loads((SITE_CONTENT / "manifest.json").read_bytes())
    pages = {page["path"]: page["body"] for page in manifest["pages"]}
    archive = {*pages.values(), manifest["not_found"]["body"]}
    inputs = archive | {f"search-{index}.md" for index in range(8)}
    before = {name: (SITE_CONTENT / name).read_bytes() for name in inputs}
    after = {name: rewrite(SITE_CONTENT / name, body) for name, body in before.items()}
    if before == after:
        return rewrite(SITE_ORACLE, data)
    old_search = site_search_renderer(before, pages)
    new_search = site_search_renderer(after, pages)
    archived_bodies = {hashlib.sha256(before[name]).hexdigest(): name for name in archive}
    fixture = json.loads(rewrite(SITE_ORACLE, data))
    original = json.loads(data)
    for old_record, record in zip(original["records"], fixture["records"]):
        path = record["path"]
        if path.startswith("/search?") and record["status"] == 200:
            old_body, new_body = old_search(old_record["path"]), new_search(path)
        elif record["method"] == "HEAD" or path.startswith("/search?"):
            # HEAD and validation errors carry no archive bytes.
            continue
        else:
            name = archived_bodies.get(record["body_sha256"])
            if name is None:
                raise SystemExit(f"Cannot bind site oracle response to archive: {path}")
            old_body, new_body = before[name], after[name]
        if (len(old_body), hashlib.sha256(old_body).hexdigest()) != (
            record["declared_length"], record["body_sha256"],
        ):
            raise SystemExit(f"Predecessor site response differs from its oracle: {path}")
        record["declared_length"] = len(new_body)
        record["body_sha256"] = hashlib.sha256(new_body).hexdigest()
    return json.dumps(fixture, ensure_ascii=False, separators=(",", ":")).encode()


def rename_tree():
    paths = tracked_paths()
    site_oracle = migrate_site_oracle() if SITE_ORACLE in paths else None
    moves = []
    for old in paths:
        new = rename_path(old)
        if old != new and os.path.lexists(old):
            if os.path.lexists(new):
                raise SystemExit(f"Rename would overwrite {new}")
            moves.append((old, new))
    for old, new in moves:
        new.parent.mkdir(parents=True, exist_ok=True)
        if old == CAPTURE_TAR:
            # Preserve the historical source archive and its uncompressed digest.
            with new.open("wb") as compressed:
                subprocess.run(["gzip", "-n", "-9c", old], stdout=compressed, check=True)
            old.unlink()
        else:
            old.rename(new)

    for old in paths:
        path = rename_path(old)
        if path == Path("tools/rename-from-old-identity.py"):
            continue
        if path.is_symlink():
            target = os.fsencode(path.readlink())
            changed = rename(target)
            if changed != target:
                path.unlink()
                path.symlink_to(os.fsdecode(changed))
        elif path.is_file():
            data = path.read_bytes()
            if b"\0" not in data or path.name.endswith(("argv", "argv0")):
                changed = site_oracle if path == SITE_ORACLE else rewrite(path, data)
                if changed != data:
                    path.write_bytes(changed)


def refresh_seed():
    target = Path("target")
    target.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="rename-", dir=target) as temp:
        work = Path(temp).resolve()
        seed = work / "predecessor"
        bridge = work / "bridge"
        reproduced = work / "reproduced"
        confirmed = work / "confirmed"
        archive = Path("seed/velvalia.gz")
        with gzip.open(archive, "rb") as compressed, seed.open("wb") as executable:
            shutil.copyfileobj(compressed, executable)
        if OLD_FULL + b" check|build|" not in seed.read_bytes():
            raise SystemExit("--refresh-seed requires the predecessor seed")
        seed.chmod(0o700)
        for directory in ("src", "library", "examples", "tests"):
            shutil.copytree(directory, work / directory, symlinks=True)
        # The predecessor still resolves the old source suffix and the methods
        # of its own embedded library. The bridge embeds the renamed library.
        for path in (work / "src").rglob("*.vva"):
            old = path.with_suffix("." + OLD_SHORT.decode())
            if path.is_symlink():
                old.symlink_to(path.readlink().with_suffix(old.suffix))
            else:
                data = path.read_bytes().replace(b".__velvalia_", b".__" + OLD_FULL + b"_")
                old.write_bytes(data)

        def build(compiler, source, output, cwd, library=None):
            print(f"Building {output.name}", flush=True)
            command = [compiler, "build", source, "--runtime-source", "library/runtime.vva",
                       "--inline-limit", "64", "--no-store", "-o", output]
            if library:
                command.extend(["--library-dir", library])
            subprocess.run(command, cwd=cwd, check=True)

        build(seed, "src/main." + OLD_SHORT.decode(), bridge, work)
        build(bridge, "src/main.vva", reproduced, Path.cwd(), "library")
        build(reproduced, "src/main.vva", confirmed, Path.cwd(), "library")
        if reproduced.read_bytes() != confirmed.read_bytes():
            raise SystemExit("Consecutive Velvalia generations differ")
        with (work / archive.name).open("wb") as compressed:
            subprocess.run(["gzip", "-n", "-9c", confirmed], stdout=compressed, check=True)
        (work / archive.name).replace(archive)
        confirmed.replace(target / "velvalia")
        print("Velvalia fixed point reproduced and seed refreshed", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--refresh-seed", action="store_true")
    args = parser.parse_args()
    if Path.cwd() != Path(os.fsdecode(subprocess.check_output(
        ["git", "rev-parse", "--show-toplevel"]
    ).rstrip(b"\n"))):
        parser.error("run from the checkout root")
    rename_tree()
    if args.refresh_seed:
        refresh_seed()


if __name__ == "__main__":
    main()
