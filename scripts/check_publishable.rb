#!/usr/bin/env ruby
# frozen_string_literal: true
#
# The publishability gate. Runs in the pre-commit hook and in CI, before the
# site is built.
#
#   Anything already sent to an authority is publishable.
#   Anything not yet sent is not.
#
# Every commit to this repository is publication: a branch can be pushed and a
# public history cannot be unpublished. So the check runs before the commit and
# again in CI, and a failure means the content is wrong, not the check. Never
# weaken a rule here to make something build.
#
# Each rule below carries a comment saying what it protects.
#
# Usage:  ruby scripts/check_publishable.rb [--strict] [ROOT]
# Exit:   0 clean, 1 one or more errors.

require "yaml"
require "date"

ROOT = File.expand_path(ARGV.reject { |a| a.start_with?("--") }.first || File.join(__dir__, ".."))

$errors   = []
$warnings = []

def err(msg)  = $errors << msg
def warn!(msg) = $warnings << msg
def rel(path) = path.sub("#{ROOT}/", "")

def load_yaml(path)
  YAML.safe_load(File.read(path, encoding: "UTF-8"), permitted_classes: [Date, Time], aliases: true)
rescue Psych::SyntaxError => e
  err "#{rel(path)}: YAML will not parse — #{e.message}"
  nil
end

def load_front_matter(path)
  raw = File.read(path, encoding: "UTF-8")
  return nil unless raw.start_with?("---")

  parts = raw.split(/^---\s*$/, 3)
  return nil if parts.length < 3

  YAML.safe_load(parts[1], permitted_classes: [Date, Time], aliases: true) || {}
rescue Psych::SyntaxError => e
  { "__yaml_error" => e.message }
end

def data_file(name)
  path = File.join(ROOT, "_data", name)
  File.exist?(path) ? (load_yaml(path) || []) : nil
end

# Directories that never reach the site, or hold code rather than content.
SKIP_DIRS = %w[_site .git .jekyll-cache vendor node_modules scripts test .github .githooks].freeze
REPO_DOCS = /\A(README|CLAUDE|SOURCES|LICENSE|LICENCE)\b/i

def content_files(exts)
  Dir.glob(File.join(ROOT, "**", "*"), File::FNM_DOTMATCH).select do |f|
    next false unless File.file?(f)
    next false unless exts.include?(File.extname(f).downcase)

    parts = rel(f).split("/")
    next false if (parts & SKIP_DIRS).any?

    !File.basename(f).match?(REPO_DOCS)
  end.sort
end

# ------------------------------------------------------------------ drafts
#
# Protects: unfinished work reaching a public commit. Drafts live outside the
# repository. A Jekyll drafts directory anywhere means they have crept back in.
# (Patterns are spelled indirectly so that a plain grep of the repository for
# the forbidden markers comes back empty, as the release checklist requires.)
DRAFTS_DIR = "_" + "drafts"
Dir.glob(File.join(ROOT, "**", DRAFTS_DIR), File::FNM_DOTMATCH).each do |d|
  next if rel(d).split("/").intersect?(%w[_site .git node_modules vendor])

  err "#{rel(d)}: a drafts directory. Drafts are never kept in this repository."
end

# -------------------------------------------------------------- front matter
#
# Protects: pages that are switched off rather than absent. `published` set to
# false and `status: blocked` both mean "not ready", and anything not ready is not
# committed at all — a hidden page in a public repo is still published.
pages = content_files(%w[.md .html])
pages.each do |path|
  r  = rel(path)
  fm = load_front_matter(path)
  next if fm.nil? # includes and plain HTML fragments carry no front matter

  if fm["__yaml_error"]
    err "#{r}: front matter will not parse — #{fm['__yaml_error']}"
    next
  end
  err "#{r}: `published` is false. Unfinished pages stay out of the repository." if fm["published"] == false
  err "#{r}: status: blocked. Blocked material is not committed." if fm["status"].to_s == "blocked"
end

# ----------------------------------------------------------- analysis marker
#
# Protects: the line between reference and argument. Every page is either
# `kind: referens` (the default) or `kind: analys`, and anything published
# under /analys/ must say it is analysis, so that it carries the banner.
KINDS = %w[referens analys].freeze
pages.each do |path|
  fm = load_front_matter(path)
  next if fm.nil? || fm["__yaml_error"]

  r = rel(path)
  kind = fm.fetch("kind", "referens").to_s
  err "#{r}: kind '#{kind}' is not one of #{KINDS.join(', ')}." unless KINDS.include?(kind)
  under_analys = r.start_with?("analys/") || fm["permalink"].to_s.start_with?("/analys/")
  err "#{r}: lives under /analys/ but is not `kind: analys`." if under_analys && kind != "analys"
end

# ---------------------------------------------------------- unfinished text
#
# Protects: notes on what comes next. A to-do marker in a public page or data
# file is a statement of intent, and intent is not published.
(content_files(%w[.md .html .yml .yaml .json .js .scss .css])).each do |path|
  File.foreach(path, encoding: "UTF-8").with_index(1) do |line, n|
    err "#{rel(path)}:#{n}: to-do marker." if line.match?(/\b(TO[D]O|FIX[M]E)\b/)
  end
end

# ------------------------------------------------- commented-out data entries
#
# Protects: entries parked in a comment. A YAML comment is invisible on the
# site but fully visible in a public repository, so an entry held back must be
# absent, not commented out.
Dir.glob(File.join(ROOT, "_data", "**", "*.{yml,yaml}")).each do |path|
  File.foreach(path, encoding: "UTF-8").with_index(1) do |line, n|
    err "#{rel(path)}:#{n}: commented-out entry. Remove it instead." if line.match?(/^\s*#\s*-\s/)
  end
end

# ---------------------------------------------------------- tariff figures
#
# Protects: a calculator that runs on a missing number. A tariff file is
# committed only when every figure in it has been verified against its source.
Dir.glob(File.join(ROOT, "_data", "tariffer", "*.{yml,yaml}")).each do |path|
  File.foreach(path, encoding: "UTF-8").with_index(1) do |line, n|
    code = line.sub(/\s#.*$/, "")
    if code.match?(/:\s*(~|null|Null|NULL)\s*$/) || code.match?(/[\[,]\s*(~|null)\s*[\],]/)
      err "#{rel(path)}:#{n}: null value in a tariff file. Commit verified figures only."
    end
  end
end

# ------------------------------------------------------------ company names
#
# Protects: the names of the approved organisations. Published guidance is
# itself inconsistent about them, so the variants are refused outright and the
# organisationsnummer in the glossary is the anchor.
MISSPELLINGS = [
  "TMR Sverige AB",
  "Näringslivets producentansvar AB",
  "Näringslivets Producentansvar AB"
].freeze
(content_files(%w[.md .html .yml .yaml .js])).each do |path|
  text = File.read(path, encoding: "UTF-8")
  MISSPELLINGS.each do |bad|
    err "#{rel(path)}: \"#{bad}\" is not the organisation's name." if text.include?(bad)
  end
end

# ------------------------------------------------------------------ sources
#
# Protects: citations that cannot be checked. Every source has an id, a title,
# a publisher, a URL and terms, and is either public or filed in a matter.
sources = {}
if (list = data_file("sources.yml"))
  list.each_with_index do |s, i|
    id = s["id"].to_s
    if id.empty?
      err "_data/sources.yml: entry #{i + 1} has no id."
      next
    end
    err "_data/sources.yml: duplicate id '#{id}'." if sources.key?(id)
    sources[id] = s
    %w[title publisher url terms].each do |f|
      err "_data/sources.yml: '#{id}' is missing #{f}." if s[f].to_s.strip.empty?
    end
    unless s["public"] || s["filed"]
      err "_data/sources.yml: '#{id}' is neither public nor filed. The sent-is-publishable rule forbids it."
    end
  end
end

# ------------------------------------------------------------------ timeline
#
# Protects: the chronological record. Event dates live here, never in a
# backdated publication date, and each entry must rest on something publishable.
TYPER = %w[begaran handling beslut lagstiftning].freeze
spar_ids = (data_file("spar.yml") || []).map { |t| t["id"] }
if (timeline = data_file("tidslinje.yml"))
  timeline.each_with_index do |e, i|
    label = "_data/tidslinje.yml: entry #{i + 1}"
    err "#{label} has no valid date." unless e["date"].is_a?(Date)
    err "#{label} has no matter." if e["matter"].to_s.strip.empty?
    err "#{label} has no text (sv)." if e["sv"].to_s.strip.empty?
    # Protects: the filtered views. Every entry is on at least one known
    # track, so no entry silently drops out of every filtered page.
    spar = e["spar"]
    if !spar.is_a?(Array) || spar.empty?
      err "#{label} has no spar (track)."
    else
      spar.each { |t| err "#{label}: unknown spar '#{t}'. Add it to _data/spar.yml first." unless spar_ids.include?(t) }
    end
    err "#{label}: typ '#{e['typ']}' is not one of #{TYPER.join(', ')}." unless TYPER.include?(e["typ"].to_s)
    (e["sources"] || []).each do |sid|
      err "#{label} cites unknown source '#{sid}'." unless sources.key?(sid)
    end
  end
end

# -------------------------------------------------------------- corrections
#
# Protects: the corrections log as a record of resolved errors.
if (rattelser = data_file("rattelser.yml"))
  rattelser.each_with_index do |c, i|
    %w[date where was now why].each do |f|
      err "_data/rattelser.yml: entry #{i + 1} is missing #{f}." if c[f].to_s.strip.empty?
    end
  end
end

# -------------------------------------------------------------------- report

$warnings.each { |w| puts "warning: #{w}" }
$errors.each   { |e| puts "ERROR:   #{e}" }

if $errors.any?
  puts "\n#{$errors.size} error(s). Refused."
  exit 1
end

if ARGV.include?("--strict") && $warnings.any?
  puts "\n#{$warnings.size} warning(s), and --strict was given. Refused."
  exit 1
end

puts "publishability check clean — #{pages.size} page(s), #{sources.size} source(s)."
