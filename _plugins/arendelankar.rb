# frozen_string_literal: true
#
# Links case numbers to their ärende page.
#
# After each HTML page is rendered, every occurrence in the body text inside
# <main> of a matter name that is itself a case number (NV-26-047294,
# M 6211-26, KN2025/02333 …) becomes a link to /referens/arenden/<slug>/. Only matters
# that have a page are linked, so a number the site has no page for stays
# plain text. Verbatim extracts are included: the words are unchanged and
# only a link is added, which the note above the extracts says. Nothing is
# linked inside an existing link, code, a heading, a <summary> or a button,
# nor on the matter's own page.

module Arendelankar
  NUMBER = %r{\A(?:NV-\d{2}-\d{5,6}|NV-\d{5}-\d{2}|M \d{3,5}-\d{2}|KN\d{4}/\d{5}|M\d{4}/\d{5})\z}
  SKIP_TAG = %w[a svg button code pre script style textarea summary h1 h2 h3 h4 h5 h6].freeze

  class << self
    def matters(site)
      filed = (site.data["sources"] || []).select { |s| s["filed"] }.map { |s| s["matter"] }
      tl = (site.data["tidslinje"] || []).map { |e| e["matter"] }
      (filed + tl).compact.map(&:to_s).uniq.select { |m| m.match?(NUMBER) }
    end

    def regex(names)
      return nil if names.empty?

      alts = names.sort_by { |n| -n.length }.map { |n| Regexp.escape(n) }
      %r{(?<![\p{L}\p{N}\-/])(?:#{alts.join('|')})(?![\p{N}\-/])}
    end

    # Returns html with case numbers in text nodes linked. `own` is the matter
    # whose page this is, if any; it is not linked to itself.
    def link(html, names, base, own = nil)
      re = regex(names - [own].compact) or return html
      open = Hash.new(0)
      html.split(/(<[^>]+>)/).map do |part|
        if part.start_with?("<")
          name = part[%r{\A</?([a-zA-Z0-9]+)}, 1].to_s.downcase
          if SKIP_TAG.include?(name) && !part.end_with?("/>")
            open[name] += part.start_with?("</") ? -1 : 1
            open[name] = 0 if open[name].negative?
          end
          next part
        end
        next part if SKIP_TAG.any? { |n| open[n].positive? }

        part.gsub(re) do |m|
          slug = m.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
          %(<a class="arendelank" href="#{base}/referens/arenden/#{slug}/">#{m}</a>)
        end
      end.join
    end

    def process(doc)
      return unless doc.output_ext == ".html" && doc.output&.include?("<main")

      site = doc.site
      head, rest = doc.output.split(/(?=<main)/, 2)
      main, tail = rest.split(%r{(?<=</main>)}, 2)
      own = doc.data["arende"]
      doc.output = head + link(main, matters(site), site.config["baseurl"].to_s, own) + tail.to_s
    end
  end
end

# Guarded so the test can load this file without Jekyll on the load path.
if defined?(Jekyll::Hooks)
  Jekyll::Hooks.register [:pages, :documents], :post_render do |doc|
    Arendelankar.process(doc)
  end
end
