# frozen_string_literal: true
#
# Cross-references in the extracts. The quoted text of an extract often cites
# another document: a paragraph of an act ("5 kap. 11 § förordningen
# (2022:1274)"), an article of an EU act, a föreskrift, a proposition or an
# ärende. Where the cited document is on the site, the extract gets a line
# "Hänvisningar:" under it (_layouts/kalla.html) linking to it, and to the
# cited paragraph's own extract where there is one. The quoted text itself is
# never changed.
#
# A reference is resolved only when it is certain which document it means:
#   - a paragraph ("N kap. M §", or "M §" in an act without chapters) or an
#     article, when the act is named right after it in the same sentence, or
#     when the extract is itself from that act and names no other;
#   - an act, föreskrift, proposition, betänkande or EU act cited by number;
#   - an ärende cited by its diarienummer, when it has a page here, or else
#     its register (dagboksblad, diariekort) when that is here;
#   - a ruling cited by its reference ("RÅ 1991 ref. 50", "MÖD 2009:16");
#   - "bilaga P", when the citing document belongs to a matter in which a
#     source here was given in as bilaga P (`bilaga`, with `bilaga_i` when the
#     source's own matter is another). A bilaga given in as two documents
#     links to both.
# An extract may also name extracts in other documents by hand, where the text
# is about a passage it does not cite by page:
#   hanvisar:
#     - {till: "hfd-2018-ref-8#hjalpa", text: "HFD 2018 ref. 8, s. 3"}
# Such a link replaces the one to the whole document.
#
# "kapitel 3.2", "avsnitt 4" and "punkt 2" point inside the citing document
# and are not resolved.
#
# The same module lists what is cited but not on the site:
#   ruby scripts/hanvisningar.rb   (from the site folder)
#
# Data: _data/sources.yml, _data/utdrag/*.yml, _data/arenden.yml. Nothing here
# depends on Jekyll, so the script can load it.

require "set"

module Hanvisningar
  # Act names that the extracts use instead of the number. Longest first, so
  # that "EU:s förpackningsförordning" is not read as the Swedish one.
  NAMN = [
    ["offentlighets- och sekretessförordningen", "2009:641"],
    ["offentlighets- och sekretesslagen", "2009:400"],
    ["EU-förordningen om förpackningar", "EU 2025/40"],
    ["EU:s förpackningsförordning", "EU 2025/40"],
    ["förpackningsförordningen (EU)", "EU 2025/40"],
    ["miljötillsynsförordningen", "2011:13"],
    ["förpackningsförordningen", "2022:1274"],
    ["förpackningsdirektivet", "EU 94/62"],
    ["avfallsförordningen", "2020:614"],
    ["avfallsdirektivet", "EU 2008/98"],
    ["förvaltningslagen", "2017:900"],
    ["regeringsformen", "1974:152"],
    ["miljöbalken", "1998:808"],
    ["PPWR", "EU 2025/40"],
  ].freeze

  SFS   = /\((\d{4}:\d{1,4})\)|\bSFS\s*(\d{4}:\d{1,4})/
  NFS   = /\bNFS\s*(\d{4}:\d{1,3})/
  PROP  = /\bprop(?:\.|osition)\s*(\d{4}\/\d{2}:\d+)/i
  BET   = /\bbet(?:\.|änkande)\s*(\d{4}\/\d{2}:[A-Za-zÅÄÖåäö]+\d+)/i
  EU    = /\b(?:direktiv|förordning|beslut)\s*(?:\(E[GU]\)\s*)?(?:nr\s*)?(\d{2,4}\/\d{1,4})(?:\/E[GU])?|\(EU\)\s*(?:nr\s*)?(\d{4}\/\d{1,4})/i
  DOM   = /\b((?:RÅ|HFD|NJA)\s+\d{4}\s+ref\.\s+\d+|(?:MÖD|NJA)\s+\d{4}:\d+)/
  # "bilaga P", "Bilaga R2": a capital letter, optionally with a digit.
  BILAGA = /\b[Bb]ilaga ([A-ZÅÄÖ]\d?)\b/
  DNR   = /\b(NV-\d{2}-\d{5,6}|NV-\d{5}-\d{2}|M\s?\d{4}-\d{2}|[A-Z]{1,2}\d{4}\/\d{5})\b/
  KAP   = /(\d+)\s*kap\.?\s*(\d+\s?[a-z]?)\s*(?:(?:–|-|och|,)\s*\d+\s?[a-z]?\s*)*§§?/
  PARA  = /(?<![\d.])(\d+\s?[a-z]?)\s*(?:(?:–|-|och|,)\s*\d+\s?[a-z]?\s*)*§§?/
  ART   = /\bartikel(?:n|arna)?\s+(\d+[a-z]?)(?:\.(\d+))?/i
  FONSTER = 110

  module_function

  def norm(s) = s.to_s.gsub(/\s+/, " ").strip

  # The site's citable documents, by the code a reference resolves to:
  # "2022:1274", "NFS 2022:11", "prop. 2021/22:219", "EU 2008/98", ...
  def register(sources)
    reg = {}
    sources.each do |s|
      t = s["title"].to_s
      next if s["del_av"]
      case s["upphov"]
      when "lagstiftare"
        if (m = t.match(/\bNFS\s*(\d{4}:\d+)/)) then reg["NFS #{m[1]}"] ||= s
        elsif (m = t.match(/^Prop\.\s*(\d{4}\/\d{2}:\d+)/i)) then reg["prop. #{m[1]}"] ||= s
        elsif (m = t.match(/^Bet\.\s*(\d{4}\/\d{2}:\w+)/i)) then reg["bet. #{m[1]}"] ||= s
        elsif (m = t.match(/\((\d{4}:\d+)\)/)) then reg[m[1]] ||= s
        elsif (m = t.match(/\ASFS (\d{4}:\d+)\b/)) then reg[m[1]] ||= s
        end
      when "eu"
        reg["EU #{m[1]}"] ||= s if (m = t.match(/(\d{2,4}\/\d{1,4})/))
      when "myndighet"
        reg["NFS #{m[1]}"] ||= s if s["kind"] == "föreskrift" && (m = t.match(/\bNFS\s*(\d{4}:\d+)/))
      when "domstol"
        reg[norm(m[1])] ||= s if s["kind"] == "dom" && (m = t.match(/\A#{DOM.source}/))
      end
    end
    reg
  end

  # How a code is written in a label: an SFS number in brackets, an EU act as
  # its title on the site writes it ("direktiv 2008/98/EG", "(EU) 2025/40").
  def code_label(code, reg = {})
    return "(#{code})" if code =~ /^\d{4}:\d+$/
    return code unless code.start_with?("EU ")
    t = reg[code]&.fetch("title", "").to_s
    t[/direktiv\s+\d+\/\d+\/E[GU]|\(EU\)\s*\d+\/\d+/] || code.delete_prefix("EU ")
  end

  # An amendment note at the end of a paragraph of an act, "Förordning
  # (2022:1302)." or "Lag (2026:507).", names the amending act; it is not a
  # citation.
  AMENDMENT = /(?:^|[.;]\s|\s)(?:Lag|Förordning|Kungörelse|Grundlag|Förordning \(EU\))\s*\(\d{4}:\d+\)\.?/

  # The act named in the text just after a paragraph or article reference.
  def act_after(text, from)
    win = text[from, FONSTER].to_s
    win = win[0, win.index(/[.!?](?:\s|$)/) || win.size] if win =~ /[.!?](?:\s|$)/ && !(win =~ /\A\s*kap\./)
    hits = []
    if (m = win.match(SFS)) then hits << [m.begin(0), m[1] || m[2]] end
    if (m = win.match(EU)) then hits << [m.begin(0), "EU #{m[1] || m[2]}"] end
    if (m = win.match(NFS)) then hits << [m.begin(0), "NFS #{m[1]}"] end
    NAMN.each do |namn, code|
      i = win.index(namn)
      next unless i
      next if namn == "förpackningsförordningen" && win[[i - 5, 0].max, 5].to_s.include?("EU:s")
      hits << [i, code]
    end
    hits.min_by(&:first)&.last
  end

  # The extract of `src` whose label is the paragraph or article cited.
  def extract_for(utdrag, label)
    want = norm(label).downcase
    utdrag.find do |u|
      s = norm(u["sida"]).downcase
      next false if s.include?("lydelse före")
      s == want || s.start_with?("#{want} ") || s.start_with?("#{want}.") || s.start_with?("#{want}–")
    end
  end

  # The paragraph numbers in "5 och 6 §§", "8 p–8 s §§" or "11 §": each one
  # in a list, the two ends of a range.
  def paras(s) = s.scan(/\d+\s?[a-z]?(?=\s*(?:–|-|och|,|§))/).map { |n| n.strip.gsub(/\s+/, " ") }.uniq

  def chapters?(utdrag) = utdrag.any? { |u| u["sida"].to_s.include?("kap.") }

  # Resolves every extract. Returns [links, missing]:
  #   links   { source_id => { extract_id => [{"label", "url"}] } }
  #   missing { code => [ "source_id#extract_id", ... ] }
  def resolve(sources, utdrag_by_source, arenden, base = "")
    reg = register(sources)
    # A ruling's own code is left out: a bare "12 §" in it is a paragraph of an
    # act, never of the ruling.
    own_code = reg.reject { |_, s| s["upphov"] == "domstol" }.to_h { |code, s| [s["id"], code] }
    known_ids = sources.map { |s| s["id"] }.to_set
    matters = arenden.to_h { |a| [a["namn"].to_s.gsub(/\s+/, " "), a["namn"]] }
    by_id = sources.to_h { |s| [s["id"], s] }
    # A diarienummer's register (dagboksblad, diariekort): the first one whose
    # title names the number, including a renumbering ("numera KN2023/01167").
    registers = {}
    sources.each do |s|
      next unless %w[dagboksblad diariekort].include?(s["kind"].to_s)
      s["title"].to_s.scan(DNR) { |(d)| registers[d.gsub(/\s+/, " ")] ||= s }
    end
    bilagor = Hash.new { |h, k| h[k] = [] }
    sources.each { |s| bilagor[[(s["bilaga_i"] || s["matter"]).to_s, s["bilaga"].to_s]] << s if s["bilaga"] && (s["bilaga_i"] || s["matter"]) }
    links = Hash.new { |h, k| h[k] = {} }
    missing = Hash.new { |h, k| h[k] = [] }

    utdrag_by_source.each do |sid, list|
      self_code = own_code[sid]
      list.each do |u|
        text = norm(u["text"]).gsub(AMENDMENT) { |m| " " * m.size }.gsub(/\(\d{4}:0+\)/) { |m| " " * m.size }
        found = []
        add = lambda do |label, code, para = nil|
          s = reg[code]
          unless s
            missing[code] << "#{sid}##{u['id']}" if code
            next
          end
          target = para && extract_for(utdrag_by_source[s["id"]] || [], para)
          next if s["id"] == sid && (target.nil? || target["id"] == u["id"])
          url = "#{base}/referens/#{s['id']}/" + (target ? "##{target['id']}" : "")
          found << { "label" => label, "url" => url }
        end

        masked = text.dup
        text.to_enum(:scan, KAP).map { Regexp.last_match }.each do |m|
          code = act_after(text, m.end(0)) || self_code
          paras(m[0].sub(/\A\d+\s*kap\.?\s*/, "")).each do |n|
            para = "#{m[1]} kap. #{n} §"
            label = code != self_code ? "#{para} #{code_label(code, reg)}" : para
            add.call(label, code, para)
          end if code
          masked[m.begin(0)...m.end(0)] = " " * (m.end(0) - m.begin(0))
        end
        masked.to_enum(:scan, PARA).map { Regexp.last_match }.each do |m|
          code = act_after(text, m.end(0))
          code ||= self_code if self_code && !chapters?(list)
          next unless code && reg[code] && !chapters?(utdrag_by_source[reg[code]["id"]] || [])
          paras(m[0]).each do |n|
            para = "#{n} §"
            add.call(code == self_code ? para : "#{para} #{code_label(code, reg)}", code, para)
          end
        end
        text.to_enum(:scan, ART).map { Regexp.last_match }.each do |m|
          code = act_after(text, m.end(0))
          code ||= self_code if self_code&.start_with?("EU ")
          next unless code&.start_with?("EU ")
          art = "artikel #{m[1]}#{m[2] ? ".#{m[2]}" : ''}"
          add.call(code == self_code ? art : "#{art} #{code_label(code, reg)}", code, art)
        end
        text.scan(SFS) do
          c = $1 || $2
          next if c == self_code
          add.call(reg[c] ? reg[c]["title"].to_s[/\A.*?\(\d{4}:\d+\)/] || code_label(c, reg) : code_label(c, reg), c)
        end
        text.scan(NFS) { c = "NFS #{$1}"; add.call(c, c) unless c == self_code }
        text.scan(PROP) { c = "prop. #{$1}"; add.call("Prop. #{$1}", c) unless c == self_code }
        text.scan(BET) { c = "bet. #{$1}"; add.call("Bet. #{$1}", c) unless c == self_code }
        text.scan(DOM) { add.call(norm($1), norm($1)) }
        text.scan(EU) { c = "EU #{$1 || $2}"; add.call(code_label(c, reg), c) unless c == self_code }
        src = by_id[sid] || {}
        own_matter = (src["matter"] || by_id[src["del_av"].to_s]&.dig("matter")).to_s
        text.scan(BILAGA) do
          bilagor[[own_matter, $1]].each do |b|
            next if b["id"] == sid || b["id"] == src["del_av"]
            found << { "label" => "Bilaga #{$1}", "url" => "#{base}/referens/#{b['id']}/" }
          end
        end
        text.scan(DNR) do
          d = $1.gsub(/\s+/, " ")
          d = d.sub(/^M(\d)/, 'M \1') if d =~ /^M\d{4}-\d{2}$/
          if (namn = matters[d])
            slug = namn.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/^-|-$/, "")
            found << { "label" => namn, "url" => "#{base}/referens/arenden/#{slug}/" }
          elsif (reg_doc = registers[d])
            # No ärende page, but the ärende's own register is here: link to it.
            found << { "label" => d, "url" => "#{base}/referens/#{reg_doc['id']}/" } unless reg_doc["id"] == sid
          elsif known_ids.none? { |i| i.start_with?(d.downcase.gsub(/[^a-z0-9]+/, "-")) }
            missing["dnr #{d}"] << "#{sid}##{u['id']}"
          end
        end

        (u["hanvisar"] || []).each do |h|
          found << { "label" => h["text"].to_s, "url" => "#{base}/referens/#{h['till'].to_s.sub('#', '/#')}" }
        end

        uniq = found.uniq { |f| f["url"] }
        # A link to a whole document is dropped when the same extract already
        # links into that document.
        uniq.reject! { |f| !f["url"].include?("#") && uniq.any? { |g| g["url"].start_with?(f["url"]) && g["url"].include?("#") } }
        links[sid][u["id"]] = uniq unless uniq.empty?
      end
    end
    [links, missing]
  end
end

if defined?(Jekyll)
  module Forpackningsavgifter
    class HanvisningarGenerator < Jekyll::Generator
      safe true
      priority :high

      def generate(site)
        utdrag = site.data.fetch("utdrag", {})
        links, = Hanvisningar.resolve(site.data.fetch("sources", []), utdrag,
                                      site.data.fetch("arenden", []), site.config["baseurl"].to_s)
        site.data["hanvisningar"] = links
      end
    end
  end
end
