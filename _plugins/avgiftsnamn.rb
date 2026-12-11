# frozen_string_literal: true
#
# Fee-name links.
#
# After each HTML page is rendered, the first mention of each fee name in
# _data/avgiftsnamn.yml in the body text inside <main> is linked to its
# section on /referens/avgifterna/, with the name's one-line description in
# data-kort for the hover preview. Nothing is linked inside links,
# headings, code, buttons, verbatim extracts (blockquote.citat) or text in
# ”quotation marks”, and nothing on /referens/avgifterna/ itself, which defines them.
#
# Runs before the glossary pass (plugins load in name order), which leaves
# text inside links alone.

module Avgiftsnamn
  SKIP_TAG = %w[a svg abbr button code pre script style textarea h1 h2 h3 h4 h5 h6].freeze

  class << self
    def regex(names)
      forms = names.flat_map { |n| Array(n["former"]).map { |f| [f, n] } }
      alts = forms.map(&:first).uniq.sort_by { |f| -f.length }.map do |f|
        "[#{f[0].upcase}#{f[0]}]#{Regexp.escape(f[1..])}"
      end
      [/(?<![\p{L}\p{N}])(?:#{alts.join('|')})(?![\p{L}\p{N}])/, forms.to_h { |f, n| [f, n] }]
    end

    def process(doc)
      return unless doc.output_ext == ".html" && doc.output&.include?("<main")
      return if doc.url == "/referens/avgifterna/"

      site = doc.site
      names = site.data.fetch("avgiftsnamn", [])
      return if names.empty?

      re, by_form = regex(names)
      base = site.config["baseurl"].to_s
      head, rest = doc.output.split(/(?=<main)/, 2)
      main, tail = rest.split(%r{(?<=</main>)}, 2)
      open = Hash.new(0)
      verbatim = 0
      in_quote = false
      linked = {}

      out = main.split(/(<[^>]+>)/).map do |part|
        if part.start_with?("<")
          name = part[%r{\A</?([a-zA-Z0-9]+)}, 1].to_s.downcase
          closing = part.start_with?("</")
          if part.match?(/\A<blockquote[^>]*class="[^"]*citat/)
            verbatim += 1
          elsif closing && name == "blockquote" && verbatim.positive?
            verbatim -= 1
          end
          if SKIP_TAG.include?(name) && !part.end_with?("/>")
            open[name] += closing ? -1 : 1
            open[name] = 0 if open[name].negative?
          end
          next part
        end

        skip = verbatim.positive? || SKIP_TAG.any? { |n| open[n].positive? }
        part.split(/(”)/).map do |seg|
          if seg == "”"
            in_quote = !in_quote
            next seg
          end
          next seg if skip || in_quote

          seg.gsub(re) do |tok|
            n = by_form[tok[0].downcase + tok[1..]]
            next tok if n.nil? || linked[n["namn"]]

            linked[n["namn"]] = true
            kort = n["kort"].to_s.gsub("&", "&amp;").gsub('"', "&quot;")
            %(<a class="avgiftsnamn" href="#{base}/referens/avgifterna/##{n['avsnitt']}" data-namn="#{n['namn']}" data-kort="#{kort}">#{tok}</a>)
          end
        end.join
      end.join

      doc.output = head + out + tail.to_s
    end
  end
end

Jekyll::Hooks.register [:pages, :documents], :post_render do |doc|
  Avgiftsnamn.process(doc)
end
