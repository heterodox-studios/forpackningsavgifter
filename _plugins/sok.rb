# frozen_string_literal: true
#
# Writes /sok.json, the data behind the search page /sok/: one record per
# source and one per extract, built from the same _data the /referens/ pages
# are built from, so the search can find nothing that is not already
# published there. Field names are short because the file is downloaded.
#
#   sources:  { s: url, t: title, p: publisher, d: date, a: ärende }
#   extracts: { s: url with #<extract id>, t: source title, p: publisher, d: date,
#               a: ärende, st: place in the source, c: sammanhang,
#               x: text, one line per paragraph as on the source page,
#               n: anmärkning, am: [[ämne id, name]], tb: true if the extract
#               has a table (not searched; the result links to it),
#               l: "en" for English-language sources }

require "json"

module Forpackningsavgifter
  class SokGenerator < Jekyll::Generator
    safe true
    priority :low

    def generate(site)
      sources = site.data["sources"] || []
      by_id = sources.to_h { |s| [s["id"].to_s, s] }
      utdrag = site.data["utdrag"] || {}
      matter = ->(s) { s["matter"] || by_id[s["del_av"].to_s]&.dig("matter") }
      date = ->(s) { d = s["date"]; d.respond_to?(:strftime) ? d.strftime("%Y-%m-%d") : (d || s["datering"])&.to_s }

      kallor = sources.map do |s|
        { "s" => "/referens/#{s['id']}/", "t" => s["title"], "p" => s["publisher"],
          "d" => date.(s), "a" => matter.(s) }.compact
      end

      amne = (site.data["amnen"] || []).to_h { |a| [a["id"].to_s, a["namn"]] }

      extracts = utdrag.sort.flat_map do |sid, list|
        s = by_id[sid] or next []
        Array(list).map do |u|
          { "s" => "/referens/#{sid}/##{u['id']}", "t" => s["title"], "p" => s["publisher"],
            "d" => date.(s), "a" => matter.(s), "st" => u["sida"],
            "c" => u["sammanhang"].to_s.strip, "x" => u["text"].to_s.strip,
            "n" => u["anmarkning"]&.to_s&.strip,
            "am" => Array(u["amnen"]).map { |a| [a.to_s, amne[a.to_s] || a.to_s] },
            "tb" => (true if u["tabell"]),
            # Same rule as the blockquote's lang in _layouts/kalla.html.
            "l" => ("en" if sid.include?("pro-europe")) }.compact
        end
      end

      page = Jekyll::PageWithoutAFile.new(site, site.source, "", "sok.json")
      page.content = JSON.generate({ "kallor" => kallor, "utdrag" => extracts })
      page.data["layout"] = "none"
      page.data["sitemap"] = false
      site.pages << page
    end
  end
end
