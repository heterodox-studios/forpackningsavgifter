# encoding: utf-8
# Turns the text of an e-mail print or a letter into numbered paragraphs, for
# build.rb.
#
#   pdftotext -layout DOC.pdf DOC.txt
#   ruby scripts/fulltext/paras.rb DOC.txt [START_REGEX] [END_REGEX]
#
# prints "[n] p<page> <paragraph>": the numbers a spec's sections refer to.
# A line is joined to the previous one when the previous one was wrapped
# (long, >= WRAP chars after stripping). A trailing hyphen joins without a
# space: Gmail does not hyphenate, so a hyphen at a break is a real one.
# Page-break lines (form feeds, "N/M" footers, repeated headers) are dropped.
# Optional, for typeset documents (spec keys in build.rb):
#   drop:       regexes; matching lines (running headers and footers) are dropped.
#   join_lower: a line starting with a lower-case letter continues the previous
#               paragraph, which mends breaks that wrap or a page break caused.
#   join:       phrases; a paragraph starting with one is joined to the one
#               before it (a break before a capital that join_lower cannot see).
# A bullet set in the Symbol font comes out of pdftotext as U+F0B7, a
# private-use character that shows as a box; it is read as "•". verify.rb
# maps it the same way on both sides.
# $pages holds each paragraph's first page and $pages_end its last.
# A list item that wrap-joining pulls into the paragraph before it (a Word
# list exports as "-" plus a zero-width space) starts a new line in it, so
# paragraph numbers do not move.
LIST_ITEM = ["-\u200b", "\u2022"].freeze
def wrap_len = (ENV["WRAP"] || 95).to_i
def paras(text, start = nil, stop = nil, breaks = [], drop: [], join_lower: false, join: [])
  drop = drop.map { |d| Regexp.new(d) }
  pg = 1
  text = text.tr("\uF0B7", "\u2022")
  # A typographic ligature (ﬀ ﬁ ﬂ ﬃ ﬄ) is read as its letters, as verify.rb reads it.
  text = text.gsub(/[\uFB00-\uFB04]/, "\uFB00" => "ff", "\uFB01" => "fi", "\uFB02" => "fl", "\uFB03" => "ffi", "\uFB04" => "ffl")
  lines = text.lines.flat_map { |l| parts = l.split("\f", -1); parts.each_with_index.map { |p, k| pg += 1 if k > 0; [p.rstrip, pg] } }
  if start
    i = lines.index { |l, _| l =~ start } or abort "start not found: #{start}"
    lines = lines[(i + 1)..]
  end
  if stop
    j = lines.index { |l, _| l =~ stop } or abort "end not found: #{stop}"
    lines = lines[0...j]
  end
  out = []
  prev_len = 0
  $pages = []
  $pages_end = []
  lines.each do |raw, page|
    l = raw.strip
    if l.empty? || l =~ /\A\d+\/\d+\z/ || l =~ /\Ahttps:\/\/mail\.google\.com/ || l =~ /\A\d{4}-\d\d-\d\d \d\d:\d\d\z/
      prev_len = 0 if l.empty?
      next
    end
    next if drop.any? { |d| l =~ d }
    if !out.empty? && ((prev_len >= wrap_len && !l.start_with?("- ", "• ")) || (join_lower && l.match?(/\A\p{Ll}/)))
      sep = l.start_with?(*LIST_ITEM) ? "\n" : " "
      out[-1] = out[-1].end_with?("-") ? out[-1] + l : out[-1] + sep + l
      $pages_end[-1] = page
    else
      out << l
      $pages << page
      $pages_end << page
    end
    prev_len = raw.strip.length
  end
  join.each do |j|
    i = out.index { |p| p.start_with?(j) } or abort "join not found: #{j}"
    abort "join at first paragraph: #{j}" if i.zero?
    out[i - 1] = out[i - 1] + " " + out[i]
    $pages_end[i - 1] = $pages_end[i]
    out.delete_at(i); $pages.delete_at(i); $pages_end.delete_at(i)
  end
  breaks.each do |b|
    i = out.index { |p| p.include?(" " + b) } or abort "break not found: #{b}"
    head, tail = out[i].split(" " + b, 2)
    out[i, 1] = [head, b + tail]
    $pages.insert(i, $pages[i])
    $pages_end.insert(i, $pages[i])
  end
  out
end
if __FILE__ == $0
  t = File.read(ARGV[0], encoding: "UTF-8")
  ps = paras(t, ARGV[1] && Regexp.new(ARGV[1]), ARGV[2] && Regexp.new(ARGV[2]), (ENV["BREAKS"] || "").split("|"))
  ps.each_with_index { |p, i| puts "[#{i}] p#{$pages[i]} #{p}" }
end
