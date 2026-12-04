# forpackningsavgifter.heterodox.se

Source for a neutral, Swedish-language reference site on the fees producers pay under Swedish producer responsibility for packaging: sources with verbatim extracts, timelines, a glossary and a fee calculator. It is built with Jekyll 4. Every commit to this repository is treated as publication, so it holds only finished material; `CLAUDE.md` sets out the rules.

## The rule

Anything already sent to an authority is publishable; anything not yet sent is not. A document is publishable when it is a public source, was sent to or received from an authority or court in a numbered matter, or was filed as a bilaga to such a submission. `scripts/check_publishable.rb` runs in the pre-commit hook and in CI and refuses the mechanical failures; `CLAUDE.md` holds the rest.

## Dates

`date` is when a page was published, always. The date of the event goes in `covers` and in `_data/tidslinje.yml`.

## Personal data

Private individuals are redacted unless they agree to be named; people acting in a professional role are named with their title; direct phone numbers and personal e-mail addresses are removed for everyone.

## Reference section and document store

Extracts are verbatim, with page numbers and a one-line context that says where the passage sits, never what it means. Third-party documents are never committed. Company-authored documents are excerpted and linked, and a copy is kept in a private archive outside the repository; the site may show that copy's checksum, never its location. Authority-authored documents may be hosted, redacted, in a public document store outside the repository.

## Setup

```sh
git config core.hooksPath .githooks
bundle install
bundle exec jekyll serve
```
