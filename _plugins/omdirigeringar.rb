# frozen_string_literal: true
#
# The timelines, the matter pages and the list of requests moved under
# /referens/ on 9 December 2026. Their old addresses had been public, so each
# keeps a small page that sends the reader on to the new one: a meta refresh,
# a canonical link, and a plain link for anyone whose browser does not follow
# the refresh. GitHub Pages cannot send real redirects.
#
# The pages are made from whatever the other generators produced, so a new
# matter or timeline track gets no old address it never had: only the
# prefixes listed in FLYTTADE are mirrored, and this generator runs last.

module Forpackningsavgifter
  class Omdirigering < Jekyll::PageWithoutAFile
    def initialize(site, fran, till)
      super(site, site.source, fran.sub(%r{\A/}, ""), "index.html")
      url = site.config["baseurl"].to_s + till
      data["layout"] = nil
      data["sitemap"] = false
      data["title"] = "Sidan har flyttat"
      self.content = <<~HTML
        <!doctype html>
        <html lang="sv">
        <head>
        <meta charset="utf-8">
        <title>Sidan har flyttat</title>
        <meta name="robots" content="noindex">
        <link rel="canonical" href="#{url}">
        <meta http-equiv="refresh" content="0; url=#{url}">
        </head>
        <body>
        <p>Sidan har flyttat till <a href="#{url}">#{url}</a>.</p>
        </body>
        </html>
      HTML
    end
  end

  class OmdirigeringGenerator < Jekyll::Generator
    safe true
    priority :lowest

    FLYTTADE = %w[/referens/tidslinje/ /referens/arenden/ /referens/begaranden/ /referens/avgifterna/ /referens/ordlista/].freeze

    def generate(site)
      nya = site.pages.map(&:url).select { |u| FLYTTADE.any? { |p| u.start_with?(p) } }
      nya.each do |till|
        site.pages << Omdirigering.new(site, till.delete_prefix("/referens"), till)
      end
    end
  end
end
