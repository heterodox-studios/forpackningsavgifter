# frozen_string_literal: true
#
# Generates one page per source at /referens/<source-id>/ from
# _data/sources.yml and, where it exists, _data/utdrag/<source-id>.yml.
# A source without extracts still gets a page: a catalogue entry is finished
# when its metadata is complete. The footer of each page links to the data
# file the page is built from.

module Forpackningsavgifter
  class KallaPage < Jekyll::Page
    def initialize(site, source)
      @site = site
      @base = site.source
      @dir  = File.join("referens", source["id"])
      @name = "index.html"
      process(@name)
      read_yaml(File.join(site.source, "_layouts"), "kalla.html")
      extracts = (site.data["utdrag"] || {})[source["id"]] || []
      data["title"] = source["title"]
      data["kalla"] = source
      data["utdrag"] = extracts
      data["description"] = "#{source['publisher']}: #{source['title']}"
      data["source_path"] = extracts.empty? ? "_data/sources.yml" : "_data/utdrag/#{source['id']}.yml"
    end
  end

  class KallaGenerator < Jekyll::Generator
    safe true
    priority :normal

    def generate(site)
      (site.data["sources"] || []).each { |s| site.pages << KallaPage.new(site, s) }
    end
  end
end
