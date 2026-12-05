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
def wrap_len = (ENV["WRAP"] || 95).to_i
def paras(text, start = nil, stop = nil, breaks = [])
  pg = 1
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
  lines.each do |raw, page|
    l = raw.strip
    if l.empty? || l =~ /\A\d+\/\d+\z/ || l =~ /\Ahttps:\/\/mail\.google\.com/ || l =~ /\A\d{4}-\d\d-\d\d \d\d:\d\d\z/
      prev_len = 0 if l.empty?
      next
    end
    if !out.empty? && prev_len >= wrap_len && !l.start_with?("- ", "• ")
      out[-1] = out[-1].end_with?("-") ? out[-1] + l : out[-1] + " " + l
    else
      out << l
      $pages << page
    end
    prev_len = raw.strip.length
  end
  breaks.each do |b|
    i = out.index { |p| p.include?(" " + b) } or abort "break not found: #{b}"
    head, tail = out[i].split(" " + b, 2)
    out[i, 1] = [head, b + tail]
    $pages.insert(i, $pages[i])
  end
  out
end
if __FILE__ == $0
  t = File.read(ARGV[0], encoding: "UTF-8")
  ps = paras(t, ARGV[1] && Regexp.new(ARGV[1]), ARGV[2] && Regexp.new(ARGV[2]), (ENV["BREAKS"] || "").split("|"))
  ps.each_with_index { |p, i| puts "[#{i}] p#{$pages[i]} #{p}" }
end
