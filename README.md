# forpackningsavgifter.heterodox.se

Source for a neutral, Swedish-language reference site on the fees producers pay under Swedish producer responsibility for packaging: sources with verbatim extracts, timelines, a glossary and a fee calculator. It is built with Jekyll 4. Every commit to this repository is treated as publication, so it holds only finished material; `CLAUDE.md` sets out the rules.

## The rule

Anything already sent — to an authority, a court, a producentansvarsorganisation or a member of a legislature — is publishable, together with the replies; anything not yet sent is not. A document is publishable when it is a public source, was sent to or received from an authority or court in a numbered matter, was filed as a bilaga to such a submission, or is a letter from Heterodox AB to a producentansvarsorganisation or a member of a legislature, or the reply to one. A third kind, `on_request: true`, covers a document that is neither online nor filed by us, such as a company's annual report ordered from Bolagsverket: it carries `date`, `sha256` and `tillganglighet`, a Swedish note shown on its page saying that the copy is not published and where it can be had. It never has a url. A public source needs a Wayback capture or, where none can be made, a copy in a document store; the source page shows the checksum of every privately archived copy and says where the document can be had, but the archive does not hand out copies. `scripts/check_publishable.rb` runs in the pre-commit hook and in CI and refuses the mechanical failures; `CLAUDE.md` holds the rest.

## Dates

`date` is when a page was published, always. The date of the event goes in `covers` and in `_data/tidslinje.yml`.

## Personal data

Private individuals are redacted unless they agree to be named. People acting in a professional role are named with their title where the documents name them; the site's own text refers to them by role. Phone numbers are removed for everyone except switchboards. E-mail addresses are removed except functional addresses and individual addresses at the domains listed in `scripts/redact.py` — the authorities and courts, the European Parliament, NPA, TMR and Heterodox AB — whose people write in a professional role in the matters on the site. Personnummer and private postal addresses are always removed. Originals containing personal data never enter the public store.

## Reference section and document store

Extracts are verbatim, with page numbers and a one-line context that says where the passage sits, never what it means. Third-party documents are never committed. Company-authored documents are excerpted and linked, and a copy is kept in a private archive outside the repository; the site may show that copy's checksum, never its location. Authority-authored documents may be hosted, redacted, in a public document store outside the repository.

### Extracts

`_data/utdrag/<source-id>.yml` holds the extracts for one source. Each has `id` (made from its place in the document by `scripts/fulltext/slug.rb`: `5-kap-6`, `artikel-46-5`, `paragraf-5`, `s3`, a second extract on page 3 `s3b`, a section name shortened to a few words), `sida` (a page, a page range, a provision or a section name), `sammanhang`, `text` (verbatim), `amnen` (ids from `_data/amnen.yml`), and optionally `tabell` (rows, header first) `relaterat` (other ids in the same file), `hanvisar` (extracts in other documents, picked by hand: `{till: "<source-id>#<extract-id>", text: "<link text>"}`) and `anmarkning`, a note shown after the extract. Text inside an extract is exempt from the organisation-name spelling rule, since it reproduces the source, but an extract whose text misspells a name must carry an `anmarkning` giving the registered name; the note itself is checked. A register (diariekort, dagboksblad) may add `lankar`: one entry per table row, either a source id, `ej-begard` (not requested), `begard:<source-id>` (requested and not yet received, where `<source-id>` is the begäran, which must have `kind: begäran`; shown as "Begärd <date>" linked to the request) `sekretess` (withheld) or `utelamnad` (one of our own filings that the topic rule leaves out, shown as "Återges inte, rör inte avgifterna"); the page shows them in a column marked as added. Every document is selected by the same rule, set out on /om/#urval: only passages on one of the topics in `_data/amnen.yml` are extracted, whoever wrote the document. A source whose address the publisher reused for a later version carries `ersatt_av: <source-id>` naming that version: its page links to it, and `scripts/check_links.rb` checks only its Wayback capture (required). A source whose address no longer gives the document we cite (gone, or serving another file) carries `url_bruten: <date>`, the date that was found: its page shows the address unlinked, saying so, and the reader is left with the archived copy; the link check then checks only the Wayback capture. A source read and found to have nothing on the topics carries `utan_utdrag: true`, and its page says so; one whose part on the topics is extracted as a source of its own (an application inside the e-mail that sent it) carries `utdrag_i: <source-id>` instead, and its page points there; one with no extracts and no such mark says none have been made yet. `omfattning` records the outcome: `hel` where the extracts cover the whole document (correspondence in the fee cases, usually), leaving out greetings, signatures, contact details and personal data about private individuals; `urval` otherwise. The selection must be checkable against the whole document, so a source that has no public copy in the document store, no `url` and is not `on_request` carries `hela_handlingen`: a Swedish sentence, shown on its page, saying where the whole document can be had (the court or authority that holds it, with its diarienummer). The check requires it. An e-mail thread saved as one file is split into messages: the thread stays a source (it is the file, with the checksum, the filing and any hosted copy), and each message is a source of its own with `del_av: <thread-id>`, `nr` (its position in the thread), `sidor` (its pages in the file), `date`, `tid`, `fran` and `till`. A message carries no `sha256`, `filed`, `matter`, `public` or `url`: those are the thread's, and the check refuses them on a message. The extracts move to the messages; the thread's page lists its messages, and each message's page links to the thread and opens the file at its page. A register row points at what it records: the message, when the row is one message, and the thread, when the thread was filed whole (as a bilaga). Timeline entries point at the message the event is about. A source that bears no date has `datering` instead of `date`: the dating in words, as the site can support it ("Odaterad (2019)"), shown in the Datum row. The check refuses a source with both. The id is the extract's permanent address, `/referens/<source-id>/#<id>`. An id is never removed or reused: to withdraw an extract, list `<source-id>#<id>` in `_data/utdrag-retired.yml`. The check reads the git history to enforce this. The id is made once, when the extract is added, and is not remade if its `sida` is corrected later. The numbered ids used until 9 December 2026 (`u01`, `u02` …) were all replaced at once, before the site was shared; the check refuses that form.

Full-text extracts are built and checked with the scripts in `scripts/fulltext/`, run from the repository root. `paras.rb` numbers the paragraphs of a document's text; `build.rb` turns a spec (the document, where the text starts and ends, and which paragraphs make up each extract with its `sammanhang` and `amnen`) into `_data/utdrag/<source-id>.yml`; `verify.rb` then checks that every line of every extract occurs in the document, ignoring line wrapping. Each script's header gives the details. The specs name files in the author's own folders and are kept outside the repository; anyone holding a copy of a document can run `verify.rb` against our extracts with a spec of two lines, `source` and `file`.

### Requests

`/referens/begaranden/` lists every request we have sent to an authority or a court and what came back, built by `_plugins/begaranden.rb` from `_data/sources.yml`. A request is a source with `kind: begäran`, or one of our own (`upphov: egen`) with `begar: true` — a follow-up question in an e-mail thread, say, marked on the message rather than the thread. An answer names the requests it deals with: `besvarar` (answered, including a refusal; closes the request), `delsvar` (part answered, or a holding reply) or `kvitterar` (acknowledged). A request with no `besvarar` pointing at it is shown as open, with the days counted to the build date. The check refuses an answer that is our own, names something that is not a request, is a thread split into messages, or was received before the request was sent. When a request goes out, add it with its date; when an answer is filed, add the field in the same change. The page says plainly that it can lag behind what has been sent and received.

### Document stores

Two folders outside the repository, each laid out exactly as its bucket: `<source-id>/<filename>`, with an optional sidecar `<filename>.meta.yml` holding `source_id`, `redacted` (true when personal data is masked) and `original_sha256` (of the unredacted original).

| Folder | Bucket | Holds |
|---|---|---|
| `~/github/forpackningsavgifter/files-public/` | public (`forpackningsavgifter-files-public`, eu-north-1), served at `store_url`: the bucket's own HTTPS address, with no custom domain. The name has no dots, since a dotted name breaks Amazon's HTTPS certificate | redacted copies of documents that may be hosted |
| `~/github/forpackningsavgifter/files-not-public/` | private (`forpackningsavgifter-files-not-public`, eu-north-1): public access blocked, versioning, Object Lock | company-authored documents and unredacted originals |

The map is `scripts/store.conf`. Putting a file in the public folder is the decision to publish it.

The private archive keeps the original of every document the site catalogues, unchanged. The public store holds the copies that may be hosted, redacted where needed. `scripts/redact.py` does both in one step: it copies the original to the archive and writes the public copy, masking listed strings (a private individual's name) and, on every page, e-mail addresses other than authorities' functional ones and individual addresses at the domains in `KEEP_DOMAINS` (the authorities and courts, the European Parliament, NPA, TMR and Heterodox AB, whose people act in a professional role in the matters), phone numbers other than switchboards, and anything shaped like a personnummer. It removes the text under each box, not just covers it, and draws the box in magenta (#C2185B), labelled "maskerat" where it fits (a masked passage given as `{lines: [...], label: ...}` carries one label saying what it was about, without any of its content), so that it cannot be taken for the black boxes an authority put in before releasing a document; drops the metadata and mailto links, re-reads the copy, and deletes it and fails if anything survived. Company-authored sources (`upphov: foretag`) take `public: false` and are archived only; the check refuses a hosted copy of one. A document of mixed authorship released by an authority, such as a Naturvårdsverket e-mail thread with a company, has `upphov: blandad` and may be hosted. `--dry-run` lists what would be masked and which addresses would stay visible, and writes nothing. It needs PyMuPDF, installed in a virtual environment: `python3 -m venv ~/.venvs/redact && ~/.venvs/redact/bin/pip install pymupdf pyyaml`, then `~/.venvs/redact/bin/python scripts/redact.py SPEC.yml`.

In development, `_config_dev.yml` points `store_url` at a local server for the public folder (`cd ~/github/forpackningsavgifter/files-public && python3 -m http.server 4001 --bind 127.0.0.1`), and `jekyll serve --config _config.yml,_config_dev.yml` builds links to it, so download links work locally exactly as they will against the bucket. Pages build links from `store_url` and the key; the `url` in `_data/dokument.yml` is the live address, for the record.

- `ruby scripts/hash_store.rb` hashes both folders into `_data/dokument.yml`: `key`, `sha256`, `bytes`, `source_id`, `redacted`, `original_sha256`, and `url` for public copies or `privat: true` for private ones, which never get a url. A folder for a source not yet in `_data/sources.yml` is skipped with a warning.
- `ruby scripts/check_store_urls.rb` sends a HEAD request for every `url` in `_data/dokument.yml` and fails unless each answers 200 with the indexed size. CI runs it before the build, so a hosted copy indexed but not yet synced stops the deploy rather than publishing a dead download link: sync the public store, then push.
- `scripts/sync_store.sh <folder> <bucket>` shows what `aws s3 sync` would do; add `--apply` to write. It never deletes, refuses `--delete`, syncs a folder only to the bucket on its own line in `store.conf`, and refuses outright to send the private folder to a public bucket. Sidecars and `README.txt` stay local. The public folder holds a `robots.txt` that disallows all crawling, so searches lead to the site pages, where each document has its context, rather than to the bare PDF. This stops crawling, not indexing: a PDF linked from elsewhere may still be listed by its URL. An `X-Robots-Tag: noindex` header would close that gap but needs CloudFront in front of the bucket, and was decided against (7 December 2026).

The check refuses a public copy of a company-authored source, and a url on a private copy.

### Checking links

`ruby scripts/check_links.rb` fetches every source with a `url` and reports each as Gone (the address no longer gives the document: 404/410, a redirect to an unrelated page, or a file whose SHA-256 differs from the register; for an HTML page a differing SHA-256 is a warning only), Bad link (already marked `url_bruten`), Archive missing (the Wayback capture does not load), Could not check (server error, timeout, or the site refuses automated requests; each retried once) or OK. A Gone source also names its fallback: the Wayback capture, our hosted copy (from `_data/dokument.yml`), or none public. Mark it `url_bruten`. `--markdown FILE` also writes a report; `--only ID,ID` narrows it. It is a maintenance tool, not part of the check or the build, and exits 1 when anything is Gone or missing its archive. It runs from our end, not in GitHub Actions: the report is a worklist, not something to publish. EUR-Lex (HTTP 202) and the European Parliament (403) refuse its requests from anywhere, so those sources always come out Could not check. A full run takes about 12 minutes.

### Tariff files

The calculator reads `_data/tariffer/<org>-<period>.yml`, one file per organisation and validity period. A file is committed only with figures checked against an archived source; the check refuses any empty (`null` or `~`) value in this folder.

| Field | Meaning |
|---|---|
| `org` | `npa` or `tmr` |
| `namn` | label in the price-set selector, e.g. `NPA 2027` |
| `giltig_fran` | first day in force (YYYY-MM-DD) |
| `giltig_till` | last day in force; leave the key out while the schedule has no end date |
| `source_id` | the price list in `_data/sources.yml`; `utdrag` names its table extracts |
| `per_kg` | SEK per kg excl. moms, by use (`privat`, `ej_privat`) and calculator category (see `_data/kategorier.yml`) |
| `saknas` | categories the price list has no rate for, by use, e.g. `{ej_privat: [plast_ateranvandning]}`; never filled from another list. The calculator says so if a volume is entered for one |
| `fasta_avgifter` | list of `{id, namn, kr_per_ar, valfri, utdrag}`; `valfri: true` marks a fee the producer can decline |
| `minimiavgift` | `{kr, period: ar | kvartal, utdrag}`: the per-kilo fees for each period are topped up to `kr` |
| `adminavgifter` | conditional charges (late reporting and the like), listed with their extract and not computed |
| `bindning` | `{regel, uppsagningstid_manader, utdrag}`. `regel` is `kalenderaret_efter` (runs to the end of the calendar year after signing) or `tillsvidare` (notice runs whole calendar months after the month it is given) |

`_data/statliga_avgifter.yml` holds the statutory fee paid to Naturvårdsverket, shown as its own line. The engine is `assets/js/kalkylator.js`; its tests run with `node --test test/` against invented schedules in `test/fixtures/`.

## Fee names and hover previews

`_data/avgiftsnamn.yml` holds the site's name for each fee (kiloavgift, kilopris, fast avgift, lägsta debitering, utfyllnad and the rest), the section on /referens/avgifterna/ that explains it, and a one-line description. The table on /referens/avgifterna/#ord is generated from it. `_plugins/avgiftsnamn.rb` links the first mention of each name on every other page to its section, carrying the description in `data-kort`; it leaves alone links, headings, verbatim extracts and text in ”quotation marks”. `assets/js/forhandsvisning.js` shows a preview on hover or keyboard focus for those links and for links to source pages and extracts, fetching the target page once. It does nothing on touch screens or without JavaScript, where the links work as ordinary links.

## Search index

`index/` is a flat, greppable copy of `_data/`: one JSON object per line for each
source, extract and timeline entry, each with enough context (title, date, ärende,
page address) that one matching line says what it is. It is meant for searching the
material, by a person or an AI, without opening the YAML files one by one.

It is derived and never edited by hand. The pre-commit hook regenerates and stages it
whenever `_data/` changes, and CI fails if it is stale. `scripts/gen_index.rb` lists
the files and some useful searches.

## Setup

```sh
git config core.hooksPath .githooks
bundle install
bundle exec jekyll serve
```

## The reference section is neutral

Everything under `/referens/` (the sources and extracts, the timelines, the matter pages, the list of requests, Avgifterna and the glossary) reproduces documents and records events without taking a position; the rest of the site may argue. Every page there carries the banner in `_includes/referens-banner.html`. `scripts/check_publishable.rb` ("neutrality of /referens/") refuses evaluative wording in the text Claude writes for the section, outside quotation marks. The timelines, matter pages and requests moved there on 9 December 2026; `_plugins/omdirigeringar.rb` keeps a forwarding page at each old address.

## Cross-references in extracts

`_plugins/hanvisningar.rb` reads each extract's quoted text for citations of other documents: a paragraph of an act ("5 kap. 6 § förordningen (2022:1274)"), an article of an EU act, a föreskrift, proposition or betänkande by number, a ruling by its reference ("RÅ 1991 ref. 50"), or an ärende by diarienummer. Where the cited document is on the site, a line "Hänvisar till:" under the extract links to it, and to the cited paragraph's own extract where there is one. A paragraph is linked only when the act is named right after it, or when the extract is from that act. The quoted text is never changed. An extract's `hanvisar` adds links to chosen extracts; they replace the link to the whole document, and the line then carries the AI mark. A filed bilaga cited by its letter ("bilaga P") links to the document given in as that bilaga in the citing document's matter: a source's `bilaga` letter, with `bilaga_i: <matter>` when the source's own matter is another (an NV decision also given in with the appeal; its page then says "Ingiven som bilaga B i M 6211-26"). A diarienummer with no ärende page links to that ärende's dagboksblad or diariekort when one is here. Section references inside a document ("kapitel 3.2", "avsnitt 4", "punkt 2") are not resolved. `ruby scripts/hanvisningar.rb` lists what is cited but not on the site, most cited first; `--links` also prints every resolved link. Tests: `test/hanvisningar_test.rb`.
