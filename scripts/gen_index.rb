# frozen_string_literal: true
#
# Writes index/, a flat, greppable index of everything in _data/: one JSON
# object per line, each carrying enough context that a single matching line
# answers "what is this and where is it" without opening anything else.
#
#   ruby scripts/gen_index.rb           # write index/
#   ruby scripts/gen_index.rb --check   # exit 1 if index/ is out of date
#
# Nobody maintains this by hand. The pre-commit hook regenerates and stages it
# whenever _data/ changes, and CI runs --check. It is derived data: if it is
# wrong, fix _data/ and regenerate; never edit index/.
#
# Files
#   index/kallor.jsonl     one line per source: what it is, its ärende, its
#                          release status, how many extracts and timeline
#                          entries use it
#   index/utdrag-<upphov>.jsonl
#                          one line per extract: the extract's text on one
#                          line, with its source's title, date and ärende. Split
#                          by the source's upphov (lagstiftare, eu, myndighet,
#                          egen, foretag, domstol, blandad) so each file stays small and
#                          a search can be narrowed to, say, legislation
#   index/tidslinje.jsonl  one line per timeline entry
#
# Search examples (from the repo root)
#   grep -i 'oproportionell' index/utdrag-*.jsonl
#   grep '"arende":"NV-26-022147"' index/kallor.jsonl
#   grep '"utdrag":0,' index/kallor.jsonl          # sources with no extracts

require "yaml"
require "json"
require "date"
require "fileutils"

ROOT = File.expand_path("..", __dir__)
OUT  = File.join(ROOT, "index")

def load(path)
  YAML.safe_load_file(path, permitted_classes: [Date]) || []
end

def flat(s) = s.to_s.gsub(/\s*\n\s*/, " / ").strip
def d(x) = x.respond_to?(:strftime) ? x.strftime("%Y-%m-%d") : x&.to_s

sources  = load(File.join(ROOT, "_data", "sources.yml"))
timeline = load(File.join(ROOT, "_data", "tidslinje.yml"))
by_id    = sources.to_h { |s| [s["id"], s] }

extracts = Dir.glob(File.join(ROOT, "_data", "utdrag", "*.yml")).sort.flat_map do |path|
  sid = File.basename(path, ".yml")
  load(path).map { |u| [sid, u] }
end
n_extracts = extracts.group_by(&:first).transform_values(&:size)
n_timeline = Hash.new(0)
timeline.each { |e| (e["sources"] || []).each { |sid| n_timeline[sid] += 1 } }

files = {}

files["kallor.jsonl"] = sources.map do |s|
  {
    id: s["id"], sida: "/referens/#{s['id']}/", titel: s["title"], typ: s["kind"],
    upphov: s["upphov"], utgivare: s["publisher"], fran: s["fran"], till: s["till"],
    datum: d(s["date"]) || s["datering"], lydelse: s["lydelse"],
    arende: s["matter"], del_av: s["del_av"], ingiven: s["filed"] ? true : nil,
    omfattning: s["omfattning"], utlamnande: s["utlamnande"], publik: s["public"],
    utdrag: n_extracts.fetch(s["id"], 0), tidslinje: n_timeline[s["id"]]
  }.compact
end

extracts.group_by { |sid, _| (by_id[sid] || {})["upphov"] || "okand" }.sort.each do |upphov, group|
  files["utdrag-#{upphov}.jsonl"] = group.map do |sid, u|
  s = by_id[sid] || {}
  {
    id: "#{sid}##{u['id']}", sida: "/referens/#{sid}/##{u['id']}", kalla: s["title"],
    datum: d(s["date"]) || s["datering"], arende: s["matter"], stalle: u["sida"],
    amnen: u["amnen"], sammanhang: flat(u["sammanhang"]), text: flat(u["text"]),
    anmarkning: (flat(u["anmarkning"]) if u["anmarkning"])
  }.compact
  end
end

files["tidslinje.jsonl"] = timeline.map do |e|
  {
    datum: d(e["date"]), arende: e["matter"], spar: e["spar"], typ: e["typ"],
    text: flat(e["sv"]), kallor: e["sources"]
  }.compact
end

rendered = files.transform_values { |rows| rows.map { |r| JSON.generate(r) }.join("\n") + "\n" }

if ARGV.include?("--check")
  stale = rendered.reject { |name, body| File.exist?(File.join(OUT, name)) && File.read(File.join(OUT, name)) == body }.keys
  stale += Dir.glob(File.join(OUT, "*.jsonl")).map { |f| File.basename(f) } - rendered.keys
  if stale.empty?
    puts "index/ is up to date."
  else
    warn "index/ is out of date (#{stale.join(', ')}). Run: ruby scripts/gen_index.rb"
    exit 1
  end
else
  FileUtils.mkdir_p(OUT)
  (Dir.glob(File.join(OUT, "*.jsonl")) - rendered.keys.map { |n| File.join(OUT, n) }).each { |f| File.delete(f) }
  rendered.each { |name, body| File.write(File.join(OUT, name), body) }
  puts rendered.map { |n, b| "#{n}: #{b.count("\n")} lines, #{b.bytesize} bytes" }.join("\n")
end
