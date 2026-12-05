# encoding: utf-8
# Builds a full-text extract file from a spec.
#
#   ruby scripts/fulltext/build.rb SPEC.yml [...]
#
# Run from the repository root; it overwrites _data/utdrag/<source>.yml.
# A spec is YAML:
#
#   source: <source-id>
#   dir: <folder>                 # optional; joined to file
#   file: <document>.pdf | .txt   # PDFs are read with pdftotext -layout
#   start: <regex>                # optional; text starts after this line
#   end: <regex>                  # optional; text stops before this line
#   wrap: 95                      # optional; see paras.rb
#   breaks: [phrase, ...]         # optional; split a paragraph before each
#   drop: [regex, ...]            # optional; running headers/footers to drop
#   join_lower: true              # optional; see paras.rb
#   join: [phrase, ...]           # optional; see paras.rb
# A section may also carry `tabell` (rows, header first), written as given:
# a layout table that pdftotext cannot keep is typed in by hand and checked
# by eye, since verify.rb checks only `text`.
#   sections:
#     - {p: "0-6", sammanhang: "...", amnen: [..], anmarkning: "...", relaterat: [u01]}
#     - {text: "literal lines", sida: "2", sammanhang: "...", amnen: [..]}
#
# A `p` section takes paragraphs a..b (numbered by paras.rb), one per line,
# and its page is worked out from them unless `sida` is given. A `text`
# section is for a passage fixed by hand: it must give `sida`, and should
# carry an anmarkning saying what was fixed. Ids are u01, u02, ... in section
# order, unless a section gives its own `id`: once published an id is
# permanent, so a file rebuilt with new sections keeps its old ids that way
# and lists sections in document order. Either all sections give `id` or none. Paragraphs no section uses are listed on stderr; each should be a
# greeting, a signature or a contact block. Then run verify.rb on the spec.
#
# Specs name files in the author's own folders and are kept out of git.
require "yaml"
require_relative "paras"
def lit(s) = s.lines.map { |l| "    #{l.chomp}\n" }.join
def q(s) = "\"" + s.gsub("\\", "\\\\").gsub("\"", "\\\"") + "\""
ARGV.each do |spec_path|
  sp = YAML.load_file(spec_path)
  ps = []
  if sp["file"]
    ENV["WRAP"] = (sp["wrap"] || 95).to_s
    path = sp["dir"] ? File.join(sp["dir"], sp["file"]) : sp["file"]
    raw = path.end_with?(".pdf") ? IO.popen(["pdftotext", "-layout", path, "-"], &:read) : File.read(path, encoding: "UTF-8")
    raw = raw.force_encoding("UTF-8")
    ps = paras(raw, sp["start"] && Regexp.new(sp["start"]), sp["end"] && Regexp.new(sp["end"]), sp["breaks"] || [],
               drop: sp["drop"] || [], join_lower: sp["join_lower"], join: sp["join"] || [])
  end
  out = +""
  used = []
  sp["sections"].each_with_index do |s, i|
    text = if s["text"]
             s["text"]
           else
             a, b = s["p"].to_s.split("-").map(&:to_i)
             b ||= a
             used.concat((a..b).to_a)
             ps[a..b].join("\n")
           end
    sida = s["sida"] || (s["text"] ? abort("#{sp["source"]}: a text section needs sida") : nil) || begin
      pa, pb = $pages[a], $pages_end[b]
      pa == pb ? pa.to_s : "#{pa}–#{pb}"
    end
    out << "\n" unless i.zero?
    out << "- id: #{s['id'] || format('u%02d', i + 1)}\n"
    out << "  sida: #{q(sida.to_s)}\n"
    out << "  sammanhang: #{q(s['sammanhang'])}\n"
    out << "  amnen: [#{s['amnen'].join(', ')}]\n"
    out << "  text: |-\n#{lit(text)}"
    out << "  anmarkning: #{q(s['anmarkning'])}\n" if s["anmarkning"]
    out << "  relaterat: [#{Array(s["relaterat"]).join(", ")}]\n" if s["relaterat"]
    if s["tabell"]
      out << "  tabell:\n"
      s["tabell"].each { |row| out << "    - [#{row.map { |c| q(c.to_s) }.join(", ")}]\n" }
    end
  end
  ids = sp["sections"].map { |s| s["id"] }
  abort("#{sp['source']}: give `id` on every section or on none") unless ids.all? || ids.none?
  abort("#{sp['source']}: duplicate id") if ids.all? && ids.uniq.size != ids.size
  skipped = (0...ps.size).to_a - used
  warn "#{sp['source']}: paragraphs not used: #{skipped.join(', ')}" unless skipped.empty? || sp["sections"].any? { |s| s["text"] }
  File.write("_data/utdrag/#{sp['source']}.yml", out)
  puts "#{sp['source']}: #{sp['sections'].size} extracts"
end
