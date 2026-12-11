# encoding: utf-8
# Checks that every line of a full-text extract file occurs in the document it
# was taken from.
#
#   ruby scripts/fulltext/verify.rb SPEC.yml [...]
#
# Run from the repository root. For each spec (see build.rb) the source
# document is converted with `pdftotext -layout` (or read, for a .txt print),
# and every non-blank line of every extract in _data/utdrag/<source>.yml is
# looked for in it. Both sides are whitespace-normalised, and a hyphen left at
# a line break is rejoined, so wrapping in the PDF does not matter; the words
# and their order do. Exits 1 if any line is missing.
#
# A reader holding the original can re-run this against our extracts: a spec
# needs only `source` and `file`.
#
# Optional spec keys, for documents pdftotext cannot read straight:
#   crops: [[x, y, W, H], ...]  also read these areas of every page (pdftotext
#            -x -y -W -H) and search them too. For a contract printed in two
#            language columns, where layout mode interleaves the columns.
#   loose_spacing: true         also accept a line that matches once all
#            whitespace is ignored, for a PDF that positions letters apart so
#            that every reading mode splits words ("räntelag ."). The words and
#            their order must still match. Such lines are reported, so the
#            looser match is never silent.
# A hyphen followed by a break may be either a hyphenated word or a compound
# (Gröna Punkten-symbolen), so a line is accepted with the hyphen kept or
# dropped. "[…]" in an extract marks an omission; the text on each side of it
# is checked separately.
require "yaml"
# A Symbol-font bullet (U+F0B7) is read as "•", as paras.rb reads it, and a
# typographic ligature (U+FB00–FB04: ﬀ ﬁ ﬂ ﬃ ﬄ, as a browser's print to PDF
# sets them) as its letters: the text is the same, only the glyph differs.
# A soft hyphen (U+00AD), which the Official Journal sets where it breaks a
# word at the end of a line, is dropped with the break after it: it marks a
# line break, not a character of the text.
LIGATURER = { "\uFB00" => "ff", "\uFB01" => "fi", "\uFB02" => "fl", "\uFB03" => "ffi", "\uFB04" => "ffl" }.freeze
norm = ->(s) { s.tr("\uF0B7", "•").gsub(/[\uFB00-\uFB04]/, LIGATURER).gsub(/\u00AD[ \t\r\n\f]*/, "").gsub(/[ \t\r\n\f]+/, " ").gsub(/- (?=\S)/) { "-" } }
bad = 0
ARGV.each do |spec|
  sp = YAML.load_file(spec)
  path = sp["dir"] ? File.join(sp["dir"], sp["file"]) : sp["file"]
  raw = path.end_with?(".pdf") ? IO.popen(["pdftotext", "-layout", path, "-"], &:read) : File.read(path)
  # Page numbers ("2/6", "2(5)") are dropped, as paras.rb drops them, so a sentence
  # that runs over a page break is still found.
  raw = raw.force_encoding("UTF-8").gsub(/^[\f \t]*\d+(?:\/\d+|\(\d+\))[ \t]*$/, "")
  # The spec's `drop` lines (running headers and footers) are dropped too.
  drops = (sp["drop"] || []).map { |d| Regexp.new(d) }
  raw = raw.lines.reject { |l| drops.any? { |d| l.strip =~ d } }.join unless drops.empty?
  (sp["crops"] || []).each do |x, y, w, h|
    raw += "\n" + IO.popen(["pdftotext", "-layout", "-x", x.to_s, "-y", y.to_s, "-W", w.to_s, "-H", h.to_s, path, "-"], &:read).force_encoding("UTF-8")
  end
  src = norm.(raw)
  dehyph = norm.(raw.gsub(/(?<=\p{L})-\s+(?=\p{Ll})/, ""))
  squash = ->(t) { t.gsub(/\s+/, "") }
  loose = sp["loose_spacing"] ? squash.(dehyph) : nil
  (YAML.load_file("_data/utdrag/#{sp['source']}.yml") || []).each do |u|
    # "[…]" marks text we left out; each side of it is checked on its own.
    u["text"].lines.flat_map { |l| l.split("[…]") }.map(&:strip).reject(&:empty?).each do |l|
      n = norm.(l)
      next if src.include?(n) || dehyph.include?(n)
      if loose && loose.include?(squash.(n))
        puts "SPACING #{sp['source']}##{u['id']}: #{l[0, 100]}"
        next
      end
      bad += 1
      puts "MISS #{sp['source']}##{u['id']}: #{l[0, 100]}"
    end
  end
end
puts bad.zero? ? "all lines found" : "#{bad} line(s) not found"
exit(bad.zero? ? 0 : 1)
