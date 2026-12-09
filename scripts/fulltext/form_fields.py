#!/usr/bin/env python3
"""Writes the text of a PDF's filled-in form fields, page by page.

    python3 scripts/fulltext/form_fields.py DOCUMENT.pdf > DOCUMENT.fields.txt

Some documents are forms whose answers run past the printed box: the page
shows the first lines, and pdftotext reads only those, but the field holds
the whole answer (it is what a reader sees on clicking into the field). An
extract of such an answer is built and verified against this output instead
of the pdftotext text: a spec names the .txt as its `file`, and a reader
holding the original PDF can regenerate the .txt and re-run verify.rb.

Output, for each text field with a value, in page order:

    === page N: <field name>

    <value, with the field's own line breaks>

Needs PyMuPDF (`pip install pymupdf`).
"""
import sys

import pymupdf

doc = pymupdf.open(sys.argv[1])
for pno in range(doc.page_count):
    for w in doc[pno].widgets() or []:
        v = w.field_value
        if not isinstance(v, str) or not v.strip() or w.field_type_string != "Text":
            continue
        print(f"=== page {pno + 1}: {w.field_name}\n")
        print(v.replace("\r\n", "\n").replace("\r", "\n").strip())
        print()
