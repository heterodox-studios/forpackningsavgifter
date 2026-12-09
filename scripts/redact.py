#!/usr/bin/env python3
"""Redact a PDF for the public document store, and check that nothing leaked.

    ~/.venvs/redact/bin/python scripts/redact.py [--dry-run] SPEC.yml

--dry-run lists, per source, what would be masked and which addresses would
stay visible, and writes nothing. Run it before every real run.

SPEC is a YAML list. Each entry:

    source: <source-id>          # names the store folder and the file
    original: <path to PDF>      # the original, as received or sent
    mask: [text, ...]            # optional: exact strings to mask, e.g. a
                                 # private individual's name. An item may
                                 # instead be {lines: [text, ...], label: ...}:
                                 # a passage, one string per text line, masked
                                 # as one block that carries the label once,
                                 # saying what the passage was about without
                                 # giving any of it
    public: false                # optional: archive the original only. For
                                 # company-authored sources, never hosted.

For each entry the original is copied unchanged to the private archive and a
redacted copy is written to the public store, both as <source-id>/<source-id>.pdf.
Besides the listed strings, every page is masked for:

  - e-mail addresses, except the functional addresses in KEEP_EMAILS and
    individual addresses at KEEP_DOMAINS;
  - phone numbers, except the switchboards in KEEP_PHONES;
  - anything shaped like a personnummer.

Redaction removes the text under the box (PyMuPDF apply_redactions), not just
covers it. Our boxes are magenta (#C2185B) and labelled "maskerat" where the
box is big enough, so they cannot be mistaken for an authority's own masking. Links to masked addresses and the document metadata are removed.
The copy is byte-identical from run to run: masks are drawn in sorted order,
and the trailer /ID, which PyMuPDF would otherwise make afresh each save, is
derived from the copy's own content (never taken from the original). So
rerunning a spec leaves every published checksum unchanged.
The copy is then re-read: if any masked string or pattern is still in its
text, the file is deleted and the script fails. A sidecar .meta.yml records
the source, whether anything was masked, and the original's checksum, which
scripts/hash_store.rb reads.

Run with the venv that has PyMuPDF; the system Python refuses pip installs.
"""
import hashlib
import os
import re
import shutil
import sys

import pymupdf
import yaml

PUBLIC = os.path.expanduser("~/github/forpackningsavgifter/files-public")
PRIVATE = os.path.expanduser("~/github/forpackningsavgifter/files-not-public")

# Addresses shown in full. Functional addresses of authorities and courts are
# not personal data. Individual addresses at KEEP_DOMAINS are shown because the
# people writing from them act in a professional role in the matters on the
# site: the authorities and courts, the European Parliament, and the two
# approved producentansvarsorganisationer, which are parties. Every other
# address, private ones included, is masked. Decided 5 December 2026.
KEEP_EMAILS = {
    "registrator@naturvardsverket.se",
    "arende@naturvardsverket.se",
    "kundtjanst@naturvardsverket.se",
    "kn.registrator@regeringskansliet.se",
    "mmd.nacka@dom.se",
    "nacka.tingsratt@dom.se",
}
KEEP_DOMAINS = {
    "heterodox.se",
    "naturvardsverket.se",
    "regeringskansliet.se",
    "dom.se",
    "europarl.europa.eu",
    "npa.se",
    "tmr.se",
}
# Phone numbers are masked for everyone except switchboards.
KEEP_PHONES = {"010-698 10 00", "+46 10 698 10 00", "+46106981000"}

# Our boxes are magenta and labelled, so that a reader can tell them from the
# black boxes an authority put in before releasing a document. The label is
# left out where the box is too small for it; the colour still marks it.
FILL = (0xC2 / 255, 0x18 / 255, 0x5B / 255)  # #C2185B
LABEL = "maskerat"
LABEL_COLOR = (1, 1, 1)


def kept(email):
    e = email.lower()
    return e in KEEP_EMAILS or e.rsplit("@", 1)[-1] in KEEP_DOMAINS

EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
# Separators are spaces, tabs and hyphens, never a line break: in a register
# a row number ("0001") at the end of one text line and a date on the next
# would otherwise read as a phone number. A "+46" number is masked in any
# spacing, since the prefix cannot be mistaken for a register number.
PHONE = re.compile(r"\+46(?:[ \t-]?\d){8,10}\b|(?:\+46[ \t]?\(0\)[ \t]?|\b0)\d{1,3}[ \t-]\d{2,3}[ \t-]?\d{2}[ \t-]?\d{2}\b")
PERSONNUMMER = re.compile(r"\b(?:19|20)?\d{6}[-+ ]?\d{4}\b")


def stable_bytes(doc):
    """Serialise doc so that the same input always gives the same bytes.

    PyMuPDF writes a fresh, time-based trailer /ID on every save. Saving with
    no_new_id would instead keep the original's /ID, tying the copy to the
    original file. So drop the /ID, serialise once to get an MD5 of the
    content, and write that as the /ID."""
    opts = dict(garbage=4, deflate=True, clean=True, no_new_id=True)
    doc.xref_set_key(-1, "ID", "null")
    digest = hashlib.md5(doc.tobytes(**opts)).hexdigest().upper()
    doc.xref_set_key(-1, "ID", f"[<{digest}><{digest}>]")
    return doc.tobytes(**opts)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()




def personnummer_hits(text):
    # Organisationsnummer share the shape of a personnummer. They begin with
    # a digit 5-9 in the third position of the ten-digit form (month 20+),
    # which no personnummer does, so those are kept.
    hits = []
    for m in PERSONNUMMER.finditer(text):
        digits = re.sub(r"\D", "", m.group())[-10:]
        if int(digits[2:4]) <= 12:
            hits.append(m.group())
    return hits


def label_for(rect, label=LABEL):
    """The label's arguments for a box, or none if it does not fit."""
    size = min(8.0, rect.height * 0.7)
    while size >= 4 and pymupdf.get_text_length(label, "helv", size) > rect.width - 4:
        size -= 0.5
    if size < 4:
        return {}
    return {"text": label, "fontname": "helv", "fontsize": size,
            "align": pymupdf.TEXT_ALIGN_CENTER, "text_color": LABEL_COLOR}


def split_masks(masks):
    """Plain strings, and (lines, label) blocks, from a spec's mask list."""
    plain, blocks = [], []
    for m in masks:
        if isinstance(m, dict):
            lines, label = m["lines"], "maskerat: " + m["label"]
            if any(t in label for t in lines):
                sys.exit(f"label repeats masked text: {label}")
            blocks.append((lines, label))
        else:
            plain.append(m)
    return plain, blocks


def all_strings(masks):
    plain, blocks = split_masks(masks)
    return plain + [t for lines, _ in blocks for t in lines]


def page_targets(text, masks):
    targets = list(masks)
    targets += [e for e in EMAIL.findall(text) if not kept(e)]
    targets += [p for p in PHONE.findall(text) if p not in KEEP_PHONES]
    targets += personnummer_hits(text)
    return targets


def dry_run(entry):
    """Print what would be masked and what would stay visible; write nothing."""
    sid = entry["source"]
    if entry.get("public", True) is False:
        print(f"{sid}: archive only, not hosted")
        return
    doc = pymupdf.open(os.path.expanduser(entry["original"]))
    text = "".join(p.get_text() for p in doc)
    doc.close()
    masked = sorted(set(page_targets(text, all_strings(entry.get("mask") or []))))
    shown = sorted({e for e in EMAIL.findall(text) if kept(e)})
    print(f"{sid}:")
    print("  masked: " + (", ".join(masked) if masked else "nothing"))
    print("  shown:  " + (", ".join(shown) if shown else "no addresses"))


def redact(entry):
    sid = entry["source"]
    original = os.path.expanduser(entry["original"])
    plain, blocks = split_masks(entry.get("mask") or [])
    masks = all_strings(entry.get("mask") or [])
    priv = os.path.join(PRIVATE, sid, f"{sid}.pdf")
    pub = os.path.join(PUBLIC, sid, f"{sid}.pdf")
    os.makedirs(os.path.dirname(priv), exist_ok=True)
    # The original may already be the archive copy: once a document has left
    # the author's working folders, the archive is where the original lives.
    if not (os.path.exists(priv) and os.path.samefile(original, priv)):
        shutil.copyfile(original, priv)
    if entry.get("public", True) is False:
        print(f"{sid}: archived privately only")
        return

    os.makedirs(os.path.dirname(pub), exist_ok=True)
    doc = pymupdf.open(original)
    targets_all = []
    for page in doc:
        text = page.get_text()
        targets = page_targets(text, plain)
        for t in sorted(set(targets)):  # sorted: set order varies per run
            for rect in page.search_for(t):
                page.add_redact_annot(rect, fill=FILL, **label_for(rect))
        for lines, label in blocks:
            rects = [r for t in lines if t in text for r in page.search_for(t)]
            if not rects:
                continue
            widest = max(rects, key=lambda r: r.width)
            for rect in rects:
                page.add_redact_annot(rect, fill=FILL, **(label_for(widest, label) if rect is widest else {}))
            targets += [t for t in lines if t in text]
        for link in page.get_links():
            uri = link.get("uri", "") or ""
            if uri.startswith("mailto:") and not kept(uri[7:].split("?")[0]):
                page.delete_link(link)
        page.apply_redactions()
        targets_all += targets
    doc.set_metadata({})
    doc.del_xml_metadata()
    with open(pub, "wb") as f:
        f.write(stable_bytes(doc))
    doc.close()

    # Re-read the copy and refuse it if anything survived.
    check = pymupdf.open(pub)
    text = "".join(p.get_text() for p in check)
    check.close()
    left = [m for m in masks if m in text] + page_targets(text, [])
    if left:
        os.remove(pub)
        sys.exit(f"{sid}: still in the copy after redaction: {sorted(set(left))}")

    with open(pub + ".meta.yml", "w") as f:
        yaml.safe_dump({
            "source_id": sid,
            "redacted": bool(targets_all),
            "original_sha256": sha256(original),
        }, f, sort_keys=False)
    n = len(set(targets_all))
    print(f"{sid}: {n} distinct string(s) masked" if n else f"{sid}: nothing to mask")


if __name__ == "__main__":
    args = sys.argv[1:]
    dry = "--dry-run" in args
    for path in [a for a in args if a != "--dry-run"]:
        with open(path) as f:
            for entry in yaml.safe_load(f):
                (dry_run if dry else redact)(entry)
