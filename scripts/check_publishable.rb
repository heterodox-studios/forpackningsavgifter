#!/usr/bin/env ruby
# frozen_string_literal: true
#
# The publishability gate. Runs in the pre-commit hook and in CI, before the
# site is built.
#
#   Anything already sent -- to an authority, a court, a producentansvars-
#   organisation or a member of a legislature -- is publishable, together
#   with the replies.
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
# under /analys/ must say it is analysis, so that the checks for analysis apply to it.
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

# ------------------------------------------------------ reference placement
#
# Protects: the house style for source references. A reference belongs to
# the sentence it supports, so it sits before the full stop:
# "… per kvartal [TMR, prislista]." not "… per kvartal. [TMR, prislista]".
(content_files(%w[.md .html])).each do |path|
  File.foreach(path, encoding: "UTF-8").with_index(1) do |line, n|
    if line.match?(/[.!?]\s*\{%-?\s*include ref\.html/)
      err "#{rel(path)}:#{n}: source reference after the full stop; put it before."
    end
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
# Verbatim extracts are exempt: a source may misspell a name, and the extract
# reproduces it. Such an extract must carry an `anmarkning`, a note shown
# after it on the page; that is checked with the extracts below. Every other
# field of an extract file is still checked here.
(content_files(%w[.md .html .yml .yaml .js])).each do |path|
  text = File.read(path, encoding: "UTF-8")
  if rel(path).start_with?("_data/utdrag/")
    list = YAML.safe_load(text, permitted_classes: [Date]) rescue nil
    if list.is_a?(Array)
      text = list.map { |u| u.is_a?(Hash) ? u.reject { |k, _| %w[text tabell].include?(k) }.values.flatten.join("\n") : u.to_s }.join("\n")
    end
  end
  MISSPELLINGS.each do |bad|
    err "#{rel(path)}: \"#{bad}\" is not the organisation's name." if text.include?(bad)
  end
end

# ------------------------------------------------------------------ sources
#
# Protects: citations that cannot be checked. Every source has an id, a title,
# a publisher and terms, and is public, filed in a matter, or on request.
UPPHOV = %w[lagstiftare myndighet domstol foretag blandad eu egen].freeze
# How an authority released a document asked for under the offentlighetsprincip.
UTLAMNANDE = %w[hel maskad inte-utlamnad].freeze
sources = {}
# Sources with a copy in either document store; such a copy is the fallback
# when the original goes and no Wayback capture exists.
copied = (data_file("dokument.yml") || []).map { |d| d["source_id"].to_s }
# Sources with a public, downloadable copy.
hosted = (data_file("dokument.yml") || []).reject { |d| d["privat"] }.map { |d| d["source_id"].to_s }
if (list = data_file("sources.yml"))
  # Threads that are split into messages (a message names its thread in del_av).
  parted = list.filter_map { |s| s["del_av"]&.to_s }.uniq
  list.each_with_index do |s, i|
    id = s["id"].to_s
    if id.empty?
      err "_data/sources.yml: entry #{i + 1} has no id."
      next
    end
    err "_data/sources.yml: duplicate id '#{id}'." if sources.key?(id)
    sources[id] = s
    %w[title publisher terms upphov].each do |f|
      err "_data/sources.yml: '#{id}' is missing #{f}." if s[f].to_s.strip.empty?
    end
    unless s["upphov"].to_s.empty? || UPPHOV.include?(s["upphov"])
      err "_data/sources.yml: '#{id}' has upphov '#{s['upphov']}', not one of #{UPPHOV.join(', ')}."
    end
    # Whether the source is reproduced in full (written in the matter) or in
    # part (written elsewhere; only the passages on fees).
    withheld = s["utlamnande"] == "inte-utlamnad"
    unless withheld || %w[hel urval].include?(s["omfattning"].to_s)
      err "_data/sources.yml: '#{id}' has omfattning '#{s['omfattning']}', not hel or urval."
    end
    # A source reproduced in full must actually be reproduced: the page would
    # otherwise say "i sin helhet" over an empty Handlingen section.
    if s["omfattning"] == "hel" && !parted.include?(id) && (data_file(File.join("utdrag", "#{id}.yml")) || []).empty?
      err "_data/sources.yml: '#{id}' is omfattning hel but has no extracts in _data/utdrag/#{id}.yml."
    end
    # An undated document carries a datering in words ("Odaterad (2019)")
    # instead of a date, never both: two datings would disagree sooner or later.
    if s.key?("datering")
      if s["date"]
        err "_data/sources.yml: '#{id}' has both date and datering. Use datering only when the document has no date."
      elsif s["datering"].to_s.strip.empty?
        err "_data/sources.yml: '#{id}' has an empty datering."
      end
    end
    # A message in a thread has no file of its own: it is filed, copied and
    # checksummed as part of the thread, and says where in the thread it is.
    # Repeating those facts on the message would give them two homes.
    if s.key?("del_av")
      %w[sidor nr date fran till].each do |f|
        err "_data/sources.yml: '#{id}' is part of a thread but has no #{f}." if s[f].to_s.strip.empty?
      end
      %w[sha256 filed matter filed_on public url on_request bilaga].each do |f|
        err "_data/sources.yml: '#{id}' is part of a thread and may not have its own #{f}; it is the thread's." if s.key?(f)
      end
      err "_data/sources.yml: '#{id}' has sidor '#{s['sidor']}', not a page or a range like 2–3." unless s["sidor"].to_s.match?(/\A\d+([–-]\d+)?\z/)
    elsif !(s["public"] || s["filed"] || s["on_request"] || withheld)
      err "_data/sources.yml: '#{id}' is neither public, filed nor on request. The sent-is-publishable rule forbids it."
    end
    # An on-request source is a document that is not online and was not filed
    # by us, such as a company's annual report from Bolagsverket. The copy is
    # held privately and not published; the page must say where else it can be
    # had, and the checksum lets anyone holding a copy confirm it is the same.
    if s["on_request"]
      %w[tillganglighet sha256 date].each do |f|
        err "_data/sources.yml: '#{id}' is on request but has no #{f}." if s[f].to_s.strip.empty?
      end
      err "_data/sources.yml: '#{id}' is on request but has a url. Make it public instead." if s.key?("url")
    end
    # Extracts are a selection, and the selection must be checkable against the
    # whole document. A source that is neither downloadable here, online, nor on
    # request must say where the whole document can be had (hela_handlingen).
    unless s.key?("del_av") || s["utlamnande"] == "inte-utlamnad" || hosted.include?(id) || s["url"] || s["on_request"]
      err "_data/sources.yml: '#{id}' cannot be downloaded here and is not online; add hela_handlingen saying where the whole document can be had." if s["hela_handlingen"].to_s.strip.empty?
    end
    # `utan_utdrag: true` says the document was read and has nothing on the
    # topics, and the page says so; it cannot stand beside extracts.
    if s.key?("utan_utdrag")
      err "_data/sources.yml: '#{id}' has utan_utdrag: #{s['utan_utdrag'].inspect}; the only value is true." unless s["utan_utdrag"] == true
      err "_data/sources.yml: '#{id}' has utan_utdrag but also extracts in _data/utdrag/#{id}.yml." if File.exist?(File.join(ROOT, "_data", "utdrag", "#{id}.yml"))
    end
    # `bilaga_i: <matter>`: the source belongs to one matter and was also given
    # in as `bilaga` X in another. Both are needed, and the matter must exist.
    if s.key?("bilaga_i")
      err "_data/sources.yml: '#{id}' has bilaga_i but no bilaga letter." if s["bilaga"].to_s.strip.empty?
      err "_data/sources.yml: '#{id}' has bilaga_i '#{s['bilaga_i']}', which is not an ärende in _data/arenden.yml." unless (data_file("arenden.yml") || []).any? { |a| a["namn"] == s["bilaga_i"] }
    end
    # `ersatt_av: <source-id>`: the publisher reused this source's address for
    # a later version, which must itself be a source. The link check then
    # checks only the Wayback capture, so one is required.
    if s.key?("ersatt_av")
      e = s["ersatt_av"].to_s
      err "_data/sources.yml: '#{id}' has ersatt_av '#{e}', which is not a source." unless list.any? { |o| o["id"] == e }
      err "_data/sources.yml: '#{id}' has ersatt_av itself." if e == id
      err "_data/sources.yml: '#{id}' has ersatt_av but no wayback capture." if s["wayback"].to_s.empty?
    end
    # `url_bruten: <date>`: on that date the address was found not to give the
    # document any more (gone, or serving another file). The page shows the
    # address unlinked and sends the reader to the fallback.
    if s.key?("url_bruten")
      err "_data/sources.yml: '#{id}' has url_bruten but no url." if s["url"].to_s.empty?
      err "_data/sources.yml: '#{id}' has url_bruten #{s['url_bruten'].to_s.inspect}; it must be a date." unless s["url_bruten"].is_a?(Date)
    end
    # `utdrag_i: <source-id>` says the part on the topics is extracted as a
    # source of its own (an application inside the e-mail that sent it).
    if s.key?("utdrag_i")
      other = s["utdrag_i"].to_s
      err "_data/sources.yml: '#{id}' has utdrag_i '#{other}', which has no extracts." unless File.exist?(File.join(ROOT, "_data", "utdrag", "#{other}.yml"))
      err "_data/sources.yml: '#{id}' has utdrag_i but also extracts of its own." if File.exist?(File.join(ROOT, "_data", "utdrag", "#{id}.yml"))
      err "_data/sources.yml: '#{id}' has both utdrag_i and utan_utdrag; use one." if s.key?("utan_utdrag")
    end
    # A public source must be reachable and archived: fee pages are revised
    # quietly, and an unarchived citation rots. The archive is a Wayback
    # capture or, where none can be made, a copy in a document store, which
    # the source page offers on request.
    if s["public"]
      %w[url retrieved].each do |f|
        err "_data/sources.yml: '#{id}' is public but has no #{f}." if s[f].to_s.strip.empty?
      end
      if s["wayback"].to_s.strip.empty? && !copied.include?(id)
        err "_data/sources.yml: '#{id}' is public but has neither a wayback capture nor an archived copy in _data/dokument.yml."
      end
    end
    # A filed source must be identifiable without a public copy: the matter it
    # was filed in, when, and the checksum of the copy that was filed.
    if s["filed"]
      %w[matter filed_on sha256].each do |f|
        err "_data/sources.yml: '#{id}' is filed but has no #{f}." if s[f].to_s.strip.empty?
      end
    end
    # Release status: the form of release, the ground the authority gave and
    # the letter or decision that gives it. A withheld document has no file:
    # its page carries only what the record states, and the documents that
    # show it exists.
    if s.key?("utlamnande")
      u = s["utlamnande"].to_s
      err "_data/sources.yml: '#{id}' has utlamnande '#{u}', not one of #{UTLAMNANDE.join(', ')}." unless UTLAMNANDE.include?(u)
      if %w[maskad inte-utlamnad].include?(u)
        %w[grund utlamnande_kalla].each do |f|
          err "_data/sources.yml: '#{id}' is #{u} but has no #{f}." if s[f].to_s.strip.empty?
        end
      end
    end
    if withheld
      err "_data/sources.yml: '#{id}' is not released but has no kand_genom." if Array(s["kand_genom"]).empty?
      %w[sha256 public filed url on_request omfattning].each do |f|
        err "_data/sources.yml: '#{id}' is not released and may not have #{f}." if s.key?(f)
      end
      if (data_file(File.join("utdrag", "#{id}.yml")) || []).any?
        err "_data/sources.yml: '#{id}' is not released but has extracts."
      end
    end
    if s["sha256"] && !s["sha256"].to_s.match?(/\A[0-9a-f]{64}\z/)
      err "_data/sources.yml: '#{id}' has a malformed sha256."
    end
  end
  list.each do |s|
    if s["bifogad_till"] && !sources.key?(s["bifogad_till"].to_s)
      err "_data/sources.yml: '#{s['id']}' has bifogad_till '#{s['bifogad_till']}', which is not a source."
    end
    if s["utlamnande_kalla"] && !sources.key?(s["utlamnande_kalla"].to_s)
      err "_data/sources.yml: '#{s['id']}' has utlamnande_kalla '#{s['utlamnande_kalla']}', which is not a source."
    end
    Array(s["kand_genom"]).each do |k|
      err "_data/sources.yml: '#{s['id']}': kand_genom names '#{k}', which is not a source." unless sources.key?(k.to_s)
    end
  end
  # A thread is a real, filed file; messages do not nest; positions are unique.
  list.select { |s| s.key?("del_av") }.group_by { |s| s["del_av"].to_s }.each do |tid, msgs|
    t = sources[tid]
    if t.nil?
      err "_data/sources.yml: #{msgs.map { |m| "'#{m['id']}'" }.join(', ')} name an unknown thread '#{tid}' in del_av."
      next
    end
    err "_data/sources.yml: thread '#{tid}' is itself part of a thread; threads do not nest." if t.key?("del_av")
    err "_data/sources.yml: thread '#{tid}' is neither filed nor public, so its messages have no checkable file." unless t["filed"] || t["public"]
    nrs = msgs.map { |m| m["nr"] }
    err "_data/sources.yml: thread '#{tid}' has messages with the same nr." if nrs.uniq.size != nrs.size
    if (data_file(File.join("utdrag", "#{tid}.yml")) || []).any?
      err "_data/utdrag/#{tid}.yml: thread '#{tid}' is split into messages; its extracts belong on the messages."
    end
  end
end

# ------------------------------------------------------------------ requests
#
# Protects: a request shown as open when it has been answered, or answered by
# something that cannot answer it. A request is a source with kind begäran, or
# one of our own with begar: true. An answer points at the requests it deals
# with: besvarar (answered; closes it), delsvar (part answered, or a holding
# reply) or kvitterar (acknowledged). /referens/begaranden/ is built from these links.
ANSWER_FIELDS = %w[besvarar delsvar kvitterar].freeze
if (reqlist = data_file("sources.yml"))
  split = reqlist.filter_map { |s| s["del_av"]&.to_s }.uniq
  is_request = ->(s) { s && (s["kind"].to_s == "begäran" || s["begar"] == true) }
  received = ->(s) { s["filed_on"] || s["date"] }
  reqlist.each do |s|
    id = s["id"].to_s
    if s.key?("begar")
      err "_data/sources.yml: '#{id}' has begar '#{s['begar']}'; the only value is true." unless s["begar"] == true
      err "_data/sources.yml: '#{id}' has begar but is not ours (upphov egen)." unless s["upphov"] == "egen"
    end
    if is_request.(s)
      err "_data/sources.yml: request '#{id}' has no date." unless s["date"]
      err "_data/sources.yml: request '#{id}' is a thread split into messages; mark the message that asks." if split.include?(id)
    end
    ANSWER_FIELDS.each do |f|
      next unless s.key?(f)
      reqs = s[f]
      unless reqs.is_a?(Array) && !reqs.empty?
        err "_data/sources.yml: '#{id}' has #{f} that is not a list of request ids."
        next
      end
      err "_data/sources.yml: '#{id}' answers a request but is our own (upphov egen)." if s["upphov"] == "egen"
      err "_data/sources.yml: '#{id}' is a thread split into messages; put #{f} on the message that answers." if split.include?(id)
      reqs.each do |r|
        req = sources[r.to_s]
        if req.nil?
          err "_data/sources.yml: '#{id}': #{f} names '#{r}', which is not a source."
        elsif !is_request.(req)
          err "_data/sources.yml: '#{id}': #{f} names '#{r}', which is not a request (kind begäran or begar: true)."
        elsif (a = received.(s)) && req["date"] && a.to_s < req["date"].to_s
          err "_data/sources.yml: '#{id}': #{f} names '#{r}', sent #{req['date']}, but was received #{a}, before it."
        end
      end
    end
  end
end

# ------------------------------------------------------------------ timeline
#
# Protects: the chronological record. Event dates live here, never in a
# backdated publication date, and each entry must rest on something publishable.
TYPER = %w[begaran handling beslut lagstiftning].freeze
spar_ids = (data_file("spar.yml") || []).map { |t| t["id"] }
# Protects: the grouped filter. Each track sits in one of three rows, and a fee
# track names the /referens/avgifterna/ section it links to and from.
SPAR_GRUPPER = %w[amne organisation avgift].freeze
(data_file("spar.yml") || []).each do |t|
  label = "_data/spar.yml: track '#{t['id']}'"
  err "#{label} has grupp '#{t['grupp']}'; use one of #{SPAR_GRUPPER.join(', ')}." unless SPAR_GRUPPER.include?(t["grupp"])
  err "#{label} is in grupp avgift but names no avgift section." if t["grupp"] == "avgift" && t["avgift"].to_s.empty?
  err "#{label} names an avgift section but is not in grupp avgift." if t["grupp"] != "avgift" && t.key?("avgift")
end
if (timeline = data_file("tidslinje.yml"))
  # Protects: the reading order. Timelines render in file order, earliest
  # first, so entries on the same date appear in the order they are written.
  timeline.each_cons(2).with_index do |(a, b), i|
    next unless a["date"].is_a?(Date) && b["date"].is_a?(Date) && b["date"] < a["date"]
    err "_data/tidslinje.yml: entry #{i + 2} (#{b['date']}) follows a later date (#{a['date']}); keep the file in date order."
  end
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

# ------------------------------------------------------------------ glossary
#
# Protects: the abbreviation tags. Every term has a full name and a neutral
# line; a cited source must be listed. The rendered-text half of this rule
# (undefined abbreviations, misspelt names) runs in _plugins/ordlista.rb and
# fails the build.
terms_seen = []
(data_file("ordlista.yml") || []).each_with_index do |t, i|
  label = "_data/ordlista.yml: '#{t['term'] || "entry #{i + 1}"}'"
  %w[term full forklaring].each { |f| err "#{label} has no #{f}." if t[f].to_s.strip.empty? }
  err "#{label} is listed twice." if terms_seen.include?(t["term"])
  terms_seen << t["term"]
  err "#{label} cites unknown source '#{t['kalla']}'." if t["kalla"] && !sources.key?(t["kalla"])
end

# ------------------------------------------------------------------- tariffs
#
# Protects: the calculator's figures. Every tariff names a listed source, has a
# rate for every category in _data/kategorier.yml, and every extract it cites
# exists. (Empty values are refused above.)
kategorier = data_file("kategorier.yml") || {}
extract_exists = lambda do |ref|
  sid, uid = ref.to_s.split("#", 2)
  list = data_file(File.join("utdrag", "#{sid}.yml")) || []
  uid && list.any? { |u| u["id"] == uid }
end
Dir.glob(File.join(ROOT, "_data", "tariffer", "*.yml")).sort.each do |path|
  label = rel(path)
  t = load_yaml(path) || {}
  %w[org namn giltig_fran source_id per_kg bindning].each { |f| err "#{label} has no #{f}." if t[f].nil? }
  err "#{label}: unknown source '#{t['source_id']}'." if t["source_id"] && !sources.key?(t["source_id"])
  kategorier.each do |bruk, list|
    list.each do |k|
      v = t.dig("per_kg", bruk, k["id"])
      # A price list that names no rate for a category says so under saknas,
      # rather than a rate being borrowed from another list.
      if Array(t.dig("saknas", bruk)).include?(k["id"])
        err "#{label}: #{bruk}/#{k['id']} is both priced and listed under saknas." unless v.nil?
        next
      end
      err "#{label}: no rate for #{bruk}/#{k['id']}." unless v.is_a?(Numeric) && v >= 0
    end
  end
  refs = (t["fasta_avgifter"] || []).map { |a| a["utdrag"] } +
         (t["adminavgifter"] || []).map { |a| a["utdrag"] } +
         [t.dig("minimiavgift", "utdrag"), t.dig("bindning", "utdrag")]
  refs.compact.each { |r| err "#{label}: extract '#{r}' does not exist." unless extract_exists.call(r) }
  (t["utdrag"] || []).each do |u|
    err "#{label}: extract '#{t['source_id']}##{u}' does not exist." unless extract_exists.call("#{t['source_id']}##{u}")
  end
end
(data_file("statliga_avgifter.yml") || []).each do |a|
  err "_data/statliga_avgifter.yml: extract '#{a['utdrag']}' does not exist." unless extract_exists.call(a["utdrag"])
end

# ----------------------------------------------------------------- documents
#
# Protects: hosting what must not be hosted. _data/dokument.yml lists copies in
# the two stores. A company-authored source is excerpted, never hosted, so a
# public copy of one is refused; a private copy never carries a url.
(data_file("dokument.yml") || []).each_with_index do |d, i|
  key = d["key"].to_s
  label = "_data/dokument.yml: '#{key.empty? ? "entry #{i + 1}" : key}'"
  src = sources[d["source_id"].to_s]
  unless src
    err "#{label} names no listed source ('#{d['source_id']}')."
    next
  end
  err "#{label} is not under its source's folder." unless key.start_with?("#{d['source_id']}/")
  err "#{label}: '#{src['id']}' is part of a thread; the copy belongs to the thread." if src.key?("del_av")
  err "#{label} has a malformed sha256." unless d["sha256"].to_s.match?(/\A[0-9a-f]{64}\z/)
  if d["privat"]
    err "#{label} is private but has a url." if d.key?("url")
  else
    err "#{label}: '#{src['id']}' is company-authored and may not be hosted; archive it privately." if src["upphov"] == "foretag"
    err "#{label} is public but has no url." if d["url"].to_s.empty?
  end
end

# Protects: a filed source with nothing behind it. What was filed or received
# in an ärende is the record, so each such source needs a copy in one of the two
# stores, public or private. A withheld handling has none to keep, and a message
# in a thread is kept as part of the thread's copy.
stored = (data_file("dokument.yml") || []).map { |d| d["source_id"].to_s }.to_set
sources.each_value do |s|
  next unless s["filed"]
  next if s["utlamnande"] == "inte-utlamnad" || s.key?("del_av")
  err "_data/sources.yml: '#{s['id']}' is filed but has no copy in either document store; archive it." unless stored.include?(s["id"].to_s)
end

# ------------------------------------------------------------------ extracts
#
# Protects: verbatim extracts and their addresses. Every extract belongs to a
# listed source, says where in the source it sits, and carries known topics.
# Its id is its permanent address (/referens/<source>/#<id>): once committed,
# an id either stays or is listed in _data/utdrag-retired.yml, and a retired
# id is never used again. Ids are made from the extract's place in the
# document (scripts/fulltext/slug.rb): 5-kap-6, artikel-46-5, s3, s3b. The
# numbered ids used before 9 December 2026 (u01, u02 ...) were all replaced
# at once, before the site was shared; the history rule below skips them,
# and the form rule refuses them, so none can come back.
UTDRAG_ID = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/
GAMLA_ID  = /\Au\d+\z/
LANK_STATUS = %w[ej-begard sekretess utelamnad].freeze
MANADER = %w[januari februari mars april maj juni juli augusti september oktober november december].freeze
amnen_ids = (data_file("amnen.yml") || []).map { |a| a["id"] }
retired   = data_file("utdrag-retired.yml") || []
current   = []
Dir.glob(File.join(ROOT, "_data", "utdrag", "*.yml")).sort.each do |path|
  sid   = File.basename(path, ".yml")
  label = rel(path)
  err "#{label}: no source '#{sid}' in _data/sources.yml." unless sources.key?(sid)
  # Protects: dating a quote. A statute is quoted in its current wording, not
  # as issued, so a statute with extracts must say which wording that is.
  if %w[förordning lag grundlag direktiv föreskrift].include?(sources.dig(sid, "kind").to_s) && sources.dig(sid, "lydelse").to_s.empty?
    err "#{label}: '#{sid}' is a #{sources.dig(sid, 'kind')} with extracts but no `lydelse` (e.g. \"t.o.m. SFS 2026:1462\")."
  end
  list = load_yaml(path) || []
  ids  = list.map { |u| u["id"].to_s }
  list.each_with_index do |u, i|
    id = u["id"].to_s
    if !id.match?(UTDRAG_ID) || id.match?(GAMLA_ID)
      err "#{label}: extract #{i + 1} has id '#{id}', not made from its place in the document (5-kap-6, s3; see scripts/fulltext/slug.rb)."
      next
    end
    %w[sida sammanhang text].each do |f|
      err "#{label}##{id}: missing #{f}." if u[f].to_s.strip.empty?
    end
    am = u["amnen"]
    if !am.is_a?(Array) || am.empty?
      err "#{label}##{id}: no amnen."
    else
      am.each { |a| err "#{label}##{id}: unknown amne '#{a}'." unless amnen_ids.include?(a) }
    end
    (u["relaterat"] || []).each do |r|
      err "#{label}##{id}: relaterat '#{r}' is not an extract in this file." unless ids.include?(r.to_s)
    end
    # Hand-picked links to extracts in other documents (_plugins/hanvisningar.rb).
    (u["hanvisar"] || []).each do |h|
      src, ut = h["till"].to_s.split("#", 2)
      fil = File.join(File.dirname(path), "#{src}.yml")
      finns = sources.key?(src) && File.file?(fil) && (load_yaml(fil) || []).any? { |x| x["id"].to_s == ut }
      err "#{label}##{id}: hanvisar '#{h['till']}' is not an extract on the site." unless finns
      err "#{label}##{id}: hanvisar '#{h['till']}' has no text." if h["text"].to_s.strip.empty?
    end
    quoted = [u["text"].to_s, u["tabell"].to_s].join("\n")
    if MISSPELLINGS.any? { |bad| quoted.include?(bad) } && u["anmarkning"].to_s.strip.empty?
      err "#{label}##{id}: the quoted text misspells an organisation's name. Keep it verbatim and add an anmarkning giving the registered name."
    end
    if u["tabell"] && !(u["tabell"].is_a?(Array) && u["tabell"].all? { |row| row.is_a?(Array) })
      err "#{label}##{id}: tabell must be a list of rows."
    end
    # A register's rows may each link to a source on the site, or say why not.
    if u["lankar"]
      rows = u["tabell"].is_a?(Array) ? u["tabell"].size - 1 : 0
      lk = Array(u["lankar"])
      err "#{label}##{id}: lankar has #{lk.size} entries for #{rows} rows." unless lk.size == rows
      lk.each do |l|
        next if l.nil? || l.to_s.empty? || LANK_STATUS.include?(l.to_s) || sources.key?(l.to_s)

        # begard:<id> — asked for and not yet received; <id> is the request.
        if (req = l.to_s[/\Abegard:(.+)\z/, 1])
          if !sources.key?(req)
            err "#{label}##{id}: lankar '#{l}' names no source in _data/sources.yml."
          elsif sources[req]["kind"].to_s != "begäran"
            err "#{label}##{id}: lankar '#{l}' names a source that is not a begäran."
          end
          next
        end

        err "#{label}##{id}: lankar '#{l}' is neither a source nor one of #{LANK_STATUS.join(', ')}, begard:<source-id>."
      end
    end
    current << "#{sid}##{id}"
  end
  # An e-mail thread reads in date order. The first date in each extract's
  # sammanhang is its date; an undated one ("Samma e-post") takes the date
  # before it. The order in the file is the order on the page; ids stay put.
  if sources.dig(sid, "kind").to_s.match?(/e-post/i)
    last = nil
    list.each do |u|
      m = u["sammanhang"].to_s.match(/(\d{1,2}) (#{MANADER.join('|')}) (\d{4})/)
      next unless m

      d = format("%s-%02d-%02d", m[3], MANADER.index(m[2]) + 1, m[1].to_i)
      err "#{label}##{u['id']} is dated #{d}, before #{last} above it. Order the thread's extracts by date in the file." if last && d < last
      last = d
    end
  end
  ids.tally.each { |id, n| err "#{label}: id '#{id}' is used #{n} times." if n > 1 }
end

(retired & current).each do |key|
  err "_data/utdrag-retired.yml: '#{key}' is retired but in use again. Retired ids are never reused."
end

# Every id ever committed must still exist or be retired. The history is read
# from git, so this also catches an id deleted in the same commit.
if Dir.exist?(File.join(ROOT, ".git"))
  ever = []
  # Every version of every extract file in history. A file unchanged across
  # commits has the same blob, so each distinct (blob, file) is read once, and
  # all blobs are read through a single `git cat-file --batch`.
  pairs = {}
  commits = `git -C "#{ROOT}" rev-list --all -- _data/utdrag 2>/dev/null`.split
  commits.each do |c|
    `git -C "#{ROOT}" ls-tree -r #{c} -- _data/utdrag/ 2>/dev/null`.each_line do |line|
      meta, f = line.chomp.split("\t", 2)
      next unless f&.end_with?(".yml")

      pairs[[meta.split[2], File.basename(f, ".yml")]] = true
    end
  end
  blobs = pairs.keys.map(&:first).uniq
  bodies = {}
  IO.popen(["git", "-C", ROOT, "cat-file", "--batch"], "r+b") do |io|
    blobs.each do |b|
      io.puts b
      io.flush
      header = io.gets.split
      next if header[1] == "missing"

      bodies[b] = io.read(header[2].to_i).force_encoding("UTF-8")
      io.read(1)
    end
  end
  pairs.each_key do |b, name|
    next unless bodies[b]

    begin
      (YAML.safe_load(bodies[b], permitted_classes: [Date, Time]) || []).each do |u|
        ever << "#{name}##{u['id']}" if u.is_a?(Hash) && !u["id"].to_s.match?(GAMLA_ID)
      end
    rescue Psych::SyntaxError
      next
    end
  end
  (ever.uniq - current - retired).each do |key|
    err "extract id '#{key}' has disappeared. Restore it, or list it in _data/utdrag-retired.yml."
  end
end

# ---------------------------------------------------------- ärende summaries
#
# Protects: the summary under each ärende heading. Every ärende that has a page
# has one, and every summary belongs to an ärende that has a page, so a renamed
# ärende cannot keep a stale summary or lose its own.
summaries = data_file("arenden.yml")
if summaries
  matters = sources.values.select { |s| s["filed"] || s["utlamnande"] == "inte-utlamnad" }.map { |s| s["matter"].to_s } +
            (data_file("tidslinje.yml") || []).map { |e| e["matter"].to_s }
  matters = matters.reject { |m| m.strip.empty? || m == "—" }.uniq
  named = summaries.map { |a| a["namn"].to_s }
  summaries.each do |a|
    err "_data/arenden.yml: '#{a['namn']}' has no beskrivning." if a["beskrivning"].to_s.strip.empty?
    err "_data/arenden.yml: '#{a['namn']}' is not an ärende on the site." unless matters.include?(a["namn"].to_s)
  end
  (matters - named).each { |m| err "_data/arenden.yml: ärende '#{m}' has no summary." }
  named.tally.each { |n, c| err "_data/arenden.yml: '#{n}' is listed #{c} times." if c > 1 }
end

# ------------------------------------------------- neutrality of /referens/
#
# Protects: the line between the reference section and the rest of the site.
# Everything under /referens/ reproduces documents and records events without
# taking a position; other pages may argue. The text Claude writes for the
# section (extract context and notes, the timeline, the ärende and track
# summaries, and the fixed text of its pages and layouts) may not use
# evaluative wording in its own voice. Words inside quotation marks are the
# documents' own and are not checked. A hit is rewritten, or the wording is
# quoted from the document; the word list is not to be shortened to let one
# through.
NEUTRALT = /\b(?:orimlig\w*|oproportionerlig\w*|olaglig\w*|otillåt\w*|felaktig\w*|strider|diskriminer\w*|orättvis\w*|godtyck\w*|missvisande|vilseled\w*|undv(?:iker|ek)|vägra\w*|märklig\w*|anmärkningsvärd\w*|uppenbar\w*|tyvärr|bör|borde|hävdar|påstår|medger|erkänner|tillstår|misslyckade\w*|hemlighåll\w*|drabbar|gynnar|missgynnar|överpris\w*)\b/i
def utan_citat(text) = text.to_s.gsub(/”[^”]*”|“[^”“]*”|"[^"]*"|»[^«]*«/, " ")
def neutral!(where, text)
  utan_citat(text).scan(NEUTRALT).uniq.each do |w|
    err "#{where}: '#{w}' takes a position; the reference section is neutral. Rewrite it, or quote the document."
  end
end
Dir.glob(File.join(ROOT, "_data", "utdrag", "*.yml")).sort.each do |path|
  (load_yaml(path) || []).each do |u|
    %w[sammanhang anmarkning].each { |k| neutral!("#{rel(path)} #{u['id']} #{k}", u[k]) if u[k] }
  end
end
(data_file("tidslinje.yml") || []).each { |e| neutral!("_data/tidslinje.yml #{e['date']}", e["sv"]) }
(data_file("arenden.yml") || []).each { |a| neutral!("_data/arenden.yml #{a['namn']}", a["beskrivning"]) }
(data_file("spar.yml") || []).each { |t| neutral!("_data/spar.yml #{t['id']}", t["beskrivning"]) }
(data_file("avgiftsnamn.yml") || []).each { |n| neutral!("_data/avgiftsnamn.yml #{n['namn']}", n["kort"]) }
(Dir.glob(File.join(ROOT, "referens", "**", "*.{html,md}")) +
 %w[_layouts/kalla.html _layouts/arende.html _layouts/tidslinje.html _includes/tidslinje.html _includes/referens-banner.html].map { |f| File.join(ROOT, f) })
  .select { |f| File.exist?(f) }.each do |path|
  text = File.read(path, encoding: "UTF-8").gsub(/\{%-?\s*comment\s*-?%\}.*?\{%-?\s*endcomment\s*-?%\}/m, " ")
                                         .gsub(/\{[%{].*?[%}]\}/m, " ").gsub(/<[^>]+>/, " ")
  neutral!(rel(path), text)
  # The section links out only to pages about the site itself, never to
  # the pages that may argue.
  File.read(path, encoding: "UTF-8").scan(%r{/(exempel|kalkylator)/}).uniq.each do |(m)|
    err "#{rel(path)}: links to /#{m}/; the reference section does not link to pages that may argue."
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
