# frozen_string_literal: true
#
# Generates one page per matter at /referens/arenden/<slug>/: every document filed in
# it, in the order filed, and its timeline entries, oldest first. A matter is
# any name used as `matter` by a filed source or a timeline entry ("—" means
# none). The slug is Jekyll's latin slugify of the name, the same filter the
# templates use to link here.

module Forpackningsavgifter
  class ArendePage < Jekyll::Page
    def initialize(site, name)
      @site = site
      @base = site.source
      @dir  = File.join("referens", "arenden", Jekyll::Utils.slugify(name, mode: "latin"))
      @name = "index.html"
      process(@name)
      read_yaml(File.join(site.source, "_layouts"), "arende.html")
      data["title"] = name
      data["arende"] = name
      summary = (site.data["arenden"] || []).find { |a| a["namn"].to_s == name }
      data["description"] = summary ? summary["beskrivning"] : "Handlingar och händelser i ärendet #{name}."
      data["source_path"] = "_data/sources.yml"
    end
  end

  class ArendeGenerator < Jekyll::Generator
    safe true
    priority :normal

    def generate(site)
      filed = (site.data["sources"] || []).select { |s| s["filed"] }.map { |s| s["matter"] }
      tl = (site.data["tidslinje"] || []).map { |e| e["matter"] }
      (filed + tl).compact.map(&:to_s).reject { |m| m.strip.empty? || m == "—" }.uniq.each do |m|
        site.pages << ArendePage.new(site, m)
      end
    end
  end
end
