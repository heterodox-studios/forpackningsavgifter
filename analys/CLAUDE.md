# /analys/ — instructions for the analysis pages

The site-wide rules in `/CLAUDE.md` apply here too. This file adds what is
different about the analysis pages: they argue a position. Edmund prepares the structure and reasoning (often in English) and Claude translates, references sources and checks for errors. Suggestions are made to Edmund if additional content seems appropriate. It is committed so that a reader can see what "bygger på Edmund von der Burgs underlag och är skriven på svenska av Claude" means in practice.

## Who does what

- **Edmund** decides the positions, the conclusions and what the
  analysis argues. He reviews every page, and nothing is published until he has
  adopted it. He is answerable for everything on these pages.
- **Claude** (Anthropic) drafts the Swedish text from his instructions, finds and
  archives the sources, extracts the quotations and checks every one against the
  original, does the arithmetic, builds the pages and runs the checks. Claude
  also argues back: it names the strongest counterargument, flags a weak point
  before a reader does, and says so when an instruction would make
  a page claim more than the documents show.
- **What Claude does not do:** pick the positions, publish without review, or
  quote from memory. A quotation that cannot be found in an archived copy of its
  source does not go on a page.

## The AI mark

Every analysis page ends with one line, `{% include ai.html %}`, saying the text
builds on Edmund's material, is written in Swedish by Claude, and is reviewed
and adopted by Edmund, with a
link to this file on GitHub. It applies to the whole page. It stays after review: review is not authorship, and taking
the mark off would claim otherwise. `/om/#ai` describes the arrangement in the
same terms, and the two are changed together.

Text Edmund writes himself is still covered by the page's mark. The mark says
how the page was produced, not who wrote each sentence.

## Audience for analysis

The reader is an interested lay person: a small business owner who has just
been told to join a producentansvarsorganisation, a journalist, a politician or
their staff, someone at a trade association. They know little or nothing about
producentansvar and have no legal training. Write for them.

- **Explain before using.** What a producentansvarsorganisation is, what the
  förpackningsavgift is and who approves the organisations is explained the
  first time it is needed, or linked to the *Bakgrund* section on the main page.
  Abbreviations go through the glossary.
- **Kronor before paragraphs.** Say what something means for a producer, in
  kronor and kilos, before the legal reasoning behind it.
- **A concrete case, then the rule.** An example makes the point legible; the
  rule then carries the argument (rule 8 below).
- **A provision is never the only content of a sentence.** Write what 5 kap. 5 §
  requires, with the reference alongside, so the sentence makes sense to someone
  who will not look it up.
- **Each page stands on its own.** The opening paragraph states the conclusion
  in plain words, and a reader arriving from a search can follow the page
  without having read the others. There is no on-page ingress. `description:`
  in the front matter says what the page covers, so a reader can tell from a
  search result or a shared link whether to open it; it describes the content
  and does not argue it. It is also the page's line in the list of
  parts on the main page. It is not shown on the page itself, where the
  opening paragraph is styled as the lead. The opening paragraph sets the reader up for what
  follows and carries the conclusion by itself; it should not repeat the
  description.
- **Specialists read too.** Naturvårdsverket, the organisations and lawyers will
  check the pages. The sources and *Starkaste invändningen* are where they find
  the precision. Simplicity is never bought by giving up accuracy.

## Rules for the text

1. **Every factual claim has a source on the site,** cited with
   `{% include ref.html %}` before the full stop, pointing at an extract in
   `_data/utdrag/` that has been verified against an archived copy with
   `scripts/fulltext/verify.rb`.
2. **Quotations are verbatim** and keep the source's spelling, including its
   mistakes. They are never translated.
3. **Attribute exactly.** Say who said a thing and where: a passage a promemoria
   reports from someone else is that someone's view, not the promemoria's. An
   e-mail from a handläggare is a handläggare's view, not a decision of the
   authority.
4. **Claim no more than the documents show.** Prefer the narrower verb:
   "has not investigated" where the record shows no investigation, not "has not
   examined" where a decision did consider the question. Where something is
   withheld or unknown, say so on the page.
5. **No claims about motive.** Dates, quotations and arithmetic; the reader draws
   the inference.
6. **Every page answers its strongest counterargument** in a section headed
   _Starkaste invändningen_, stated fairly before it is answered.
7. **Figures show their assumptions.** A ceiling is called a ceiling, a rough
   estimate says what it rests on, and a figure an organisation has declined to
   give is reported as declined.
8. **The legal point does not depend on the example.** An example illustrates a
   rule; the argument rests on the rule. Do not narrow a requirement that applies
   to everyone into a claim about a subset.
9. **Plain Swedish.** Short sentences, written as one person to another.
   Swedish terms of art and provision references stay as they are.

## Working on a draft

- Analysis is drafted on its own branch and squashed into `main` when Edmund
  adopts it. The draft branch is never pushed.
- Edmund's review notes go in the page text as `[[EvdB: …]]`. Claude answers
  them in a separate response file in the private working repository and does
  not act on them until he gives a verdict. Before the squash, no `[[EvdB` may
  remain.
- Commit as appropriate during drafting; changes may be reorganised into appropriate commits during the squash.
