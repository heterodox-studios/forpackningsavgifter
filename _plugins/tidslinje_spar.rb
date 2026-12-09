# frozen_string_literal: true
#
# Generates one static page per timeline track at /referens/tidslinje/<spar>/, so the
# filtered views work without JavaScript. The pages are built from
# _data/tidslinje.yml and _data/spar.yml, and their footer links to the data.

module Forpackningsavgifter
  class SparPage < Jekyll::Page
    def initialize(site, spar)
      @site = site
      @base = site.source
      @dir  = File.join("referens", "tidslinje", spar["id"])
      @name = "index.html"
      process(@name)
      read_yaml(File.join(site.source, "_layouts"), "tidslinje.html")
      data["title"] = "Tidslinje: #{spar['namn']}"
      data["spar"] = spar["id"]
      data["ingress"] = spar["beskrivning"]
      data["source_path"] = "_data/tidslinje.yml"
    end
  end

  class SparGenerator < Jekyll::Generator
    safe true
    priority :normal

    def generate(site)
      (site.data["spar"] || []).each { |spar| site.pages << SparPage.new(site, spar) }
    end
  end
end
