# forpackningsavgifter.heterodox.se — instructions

This file is committed on purpose: the site's claim is that its workings can be
checked, and the instructions it is built under are part of the workings.
Claude is used to draft, check and build here.

## The rule everything else serves

> Anything already sent — to an authority, a court, a producentansvarsorganisation
> or a member of a legislature — is publishable, together with the replies.
> Anything not yet sent is not.

A document is publishable when it is (a) a public source, (b) sent to or
received from an authority or court in a numbered matter, (c) filed as a
bilaga to such a submission, or (d) a letter from Heterodox AB to a
producentansvarsorganisation or a member of a legislature, or the reply to
one. Anything else stays out, and when in doubt it stays out.

## Hard rules

1. **Every commit is publication.** Anything committed, on any branch, may be
   pushed and read. Nothing committed contains drafts, switched-off pages,
   to-do markers, placeholder or null figures, commented-out content, or notes
   on what comes next. Unfinished work stays uncommitted or outside the
   repository. `scripts/check_publishable.rb` and `.githooks/pre-commit`
   enforce the mechanical part.
2. **Never weaken a check to make something build.** If a check fails, the
   content is wrong, not the check.
3. **The private working repository is separate.** It has no remote and is
   never pushed. Nothing is copied from it; material reaches this repository
   only by being written again, here, on purpose: verbatim quotations with
   page numbers and a neutral context line. No remote ever points at it.
4. **Neutral.** Every page describes; none argues. No claims about the motive
   of Naturvårdsverket or of the organisations. Analysis, when there is any,
   carries `kind: analys` and lives under `/analys/`. Since December 2026 the analysis carries no banner of its own: the reference is the part that marks itself, with `_includes/referens-banner.html`.
5. **Never backdate.** `date` is the real publication date. The event date goes
   in `covers` and in `_data/tidslinje.yml`.
6. **Names.** Content uses the short forms NPA, TMR and PiW. The glossary
   (`_data/ordlista.yml`) carries the full legal name and organisationsnummer
   and tags every occurrence. The two approved organisations are Näringslivets
   Producentansvar i Sverige AB (559420-2391) and TMResponsibility AB
   (556685-2439). Plaståtervinning i Wermland AB (556539-5695) applied for approval;
   NV refused the application on 26 October 2026, with the grounds masked.
   PiW has done nothing wrong, and anything touching it is written with that
   in mind. No other spellings of the three names.
7. **Personal data.** Private individuals are redacted unless they agree to be
   named. People acting in a professional role are named with their title where
   the documents name them; the site's own text refers to them by role. Phone
   numbers are removed for everyone except switchboards. E-mail addresses are
   removed except functional addresses and individual addresses at the domains
   listed in `scripts/redact.py` — the authorities and courts, the European
   Parliament, NPA, TMR and Heterodox AB — whose people write in a professional
   role in the matters on the site. Personnummer and private postal addresses
   are always removed. Originals containing personal data never enter the
   public store. Every new copy in the public store is checked with the
   leak check (`PRO-complaint/.claude/skills/intake/leakcheck.py --show`)
   after `redact.py` and before the sync; a hit stops the sync until it is
   read in context and approved in `leakcheck-approved.tsv`, with a reason.
8. **Third-party copies.** No documents in git; the hook refuses them.
   Company-authored documents are excerpted and linked, never hosted, and a
   copy of each is kept in the private archive. Authority-authored documents
   may be hosted, redacted, in the public store.
9. **Language.** Swedish interface and content. Quotations stay verbatim in
   Swedish. Repository documentation and code comments are in English.
10. **Git.** Commits are authored `Edmund von der Burg <edmund@heterodox.se>`.

## Writing Swedish for the site

Short sentences. *Ni* when addressing the reader. No evaluative adjectives and
no claims about intent. Context lines for extracts say where a passage sits,
never what it means. Passages that cut against any position are extracted as
readily as those that support it.

## Writing the reference section

Summaries, context lines and other text under `/referens/` are written from
the sources and their extracts alone. The analysis in the private working
repository is not read while writing them, so that its positions cannot seep
into text that has to be neutral.

## Dates

The reasoning behind rule 5, so it is not relitigated: a publication date
escapes the page into the sitemap, the indexed date and every share card, and a
disclaimer in the body follows it into none of them. It would also be
contradicted by this repository's own commit history.

## Adding a source

Append to `_data/sources.yml`, then run `ruby scripts/gen_sources.rb`. A public
source needs a Wayback capture, or, where Save Page Now refuses it, a copy in
the document store, which its page offers on request. A filed one needs its
matter, date and the SHA-256 of the filed copy. Nothing may cite a source until
then. Capture whenever it works: a stranger can follow a Wayback link without
asking, and a private copy cannot be opened that way.

## Settled facts

Decided by Edmund, 12 December 2026. Do not flag them as open, do not add
caveats about them in chat, and do not suggest re-checking them:

- **NPA's lägsta debitering is 500 kr per year, and it is charged also in a
  year with no packaging.** It is in the price list 20251124-01 and NPA's
  frågor och svar 2024; that the June 2026 list does not repeat it does not
  mean it was dropped.
- **TMR's lägsta debitering is 1 000 kr per quarter, and it is charged also in
  a quarter with no packaging.** TMR confirmed this on 19 November 2026.

The calculator's *Antaganden* list on the page still says what each source
does and does not say; that is for readers and stays.
