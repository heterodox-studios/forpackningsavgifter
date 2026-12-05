#!/usr/bin/env python3
"""Redact a PDF for the public document store, and check that nothing leaked.

    ~/.venvs/redact/bin/python scripts/redact.py SPEC.yml

SPEC is a YAML list. Each entry:

    source: <source-id>          # names the store folder and the file
    original: <path to PDF>      # the original, as received or sent
    mask: [text, ...]            # optional: exact strings to mask, e.g. a
                                 # private individual's name
    public: false                # optional: archive the original only. For
                                 # company-authored sources, never hosted.

For each entry the original is copied unchanged to the private archive and a
redacted copy is written to the public store, both as <source-id>/<source-id>.pdf.
Besides the listed strings, every page is masked for:

  - e-mail addresses, except the functional addresses in KEEP_EMAILS;
  - phone numbers, except the switchboards in KEEP_PHONES;
  - anything shaped like a personnummer.

Redaction removes the text under the box (PyMuPDF apply_redactions), not just
covers it. Links to masked addresses and the document metadata are removed.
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

PUBLIC = os.path.expanduser("~/github/forpackningsavgifter-filer")
PRIVATE = os.path.expanduser("~/github/forpackningsavgifter-arkiv-privat")

# Functional addresses of authorities and courts: not personal data.
KEEP_EMAILS = {
    "registrator@naturvardsverket.se",
    "arende@naturvardsverket.se",
    "kundtjanst@naturvardsverket.se",
    "kn.registrator@regeringskansliet.se",
    "mmd.nacka@dom.se",
    "nacka.tingsratt@dom.se",
}
KEEP_PHONES = {"010-698 10 00"}

EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
PHONE = re.compile(r"(?:\+46\s?\(0\)\s?|\b0)\d{1,3}[\s-]\d{2,3}[\s-]?\d{2}[\s-]?\d{2}\b")
PERSONNUMMER = re.compile(r"\b(?:19|20)?\d{6}[-+ ]?\d{4}\b")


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


def redact(entry):
    sid = entry["source"]
    original = os.path.expanduser(entry["original"])
    masks = entry.get("mask") or []
    priv = os.path.join(PRIVATE, sid, f"{sid}.pdf")
    pub = os.path.join(PUBLIC, sid, f"{sid}.pdf")
    os.makedirs(os.path.dirname(priv), exist_ok=True)
    shutil.copyfile(original, priv)
    if entry.get("public", True) is False:
        print(f"{sid}: archived privately only")
        return

    os.makedirs(os.path.dirname(pub), exist_ok=True)
    doc = pymupdf.open(original)
    targets_all = []
    for page in doc:
        text = page.get_text()
        targets = list(masks)
        targets += [e for e in EMAIL.findall(text) if e.lower() not in KEEP_EMAILS]
        targets += [p for p in PHONE.findall(text) if p not in KEEP_PHONES]
        targets += personnummer_hits(text)
        for t in set(targets):
            for rect in page.search_for(t):
                page.add_redact_annot(rect, fill=(0, 0, 0))
        for link in page.get_links():
            uri = link.get("uri", "") or ""
            if uri.startswith("mailto:") and uri[7:].lower() not in KEEP_EMAILS:
                page.delete_link(link)
        page.apply_redactions()
        targets_all += targets
    doc.set_metadata({})
    doc.del_xml_metadata()
    doc.save(pub, garbage=4, deflate=True, clean=True)
    doc.close()

    # Re-read the copy and refuse it if anything survived.
    check = pymupdf.open(pub)
    text = "".join(p.get_text() for p in check)
    check.close()
    left = [m for m in masks if m in text]
    left += [e for e in EMAIL.findall(text) if e.lower() not in KEEP_EMAILS]
    left += [p for p in PHONE.findall(text) if p not in KEEP_PHONES]
    left += personnummer_hits(text)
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
    for path in sys.argv[1:]:
        with open(path) as f:
            for entry in yaml.safe_load(f):
                redact(entry)
