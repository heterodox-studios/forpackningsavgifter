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
require "yaml"
# A Symbol-font bullet (U+F0B7) is read as "•", as paras.rb reads it, and a
# typographic ligature (U+FB00–FB04: ﬀ ﬁ ﬂ ﬃ ﬄ, as a browser's print to PDF
# sets them) as its letters: the text is the same, only the glyph differs.
LIGATURER = { "\uFB00" => "ff", "\uFB01" => "fi", "\uFB02" => "fl", "\uFB03" => "ffi", "\uFB04" => "ffl" }.freeze
norm = ->(s) { s.tr("\uF0B7", "•").gsub(/[\uFB00-\uFB04]/, LIGATURER).gsub(/[ \t\r\n\f]+/, " ").gsub(/- (?=\S)/) { "-" } }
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
  src = norm.(raw)
  (YAML.load_file("_data/utdrag/#{sp['source']}.yml") || []).each do |u|
    u["text"].lines.map(&:strip).reject(&:empty?).each do |l|
      next if src.include?(norm.(l))
      bad += 1
      puts "MISS #{sp['source']}##{u['id']}: #{l[0, 100]}"
    end
  end
end
puts bad.zero? ? "all lines found" : "#{bad} line(s) not found"
exit(bad.zero? ? 0 : 1)
