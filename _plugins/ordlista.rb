# frozen_string_literal: true
#
# Glossary tagging and the rendered-text check.
#
# After each HTML page is rendered, every glossary term (_data/ordlista.yml)
# in the body text inside <main> is wrapped in <abbr title="full name">, and
# the first on the page is also linked to /referens/ordlista/#<term>. Nothing is
# tagged inside code, pre, links, headings, buttons or an existing abbr, nor
# inside an identifier such as NV-26-047294.
#
# The same pass collects two kinds of error, and the build fails if any are
# found anywhere on the site:
#   - an uppercase token of 2-6 letters that is neither a glossary term nor in
#     _data/versaler.yml;
#   - a known misspelling of an organisation's name.
# Verbatim extracts (blockquote.citat), text in ”quotation marks” and code are
# exempt: they reproduce what a source says, and a source may say anything.

module Ordlista
  SKIP_TAG   = %w[a svg abbr button code pre script style textarea h1 h2 h3 h4 h5 h6].freeze
  SKIP_CHECK = %w[code pre script style].freeze
  MISSPELLINGS = [
    "TMR Sverige AB",
    "Näringslivets producentansvar AB",
    "Näringslivets Producentansvar AB"
  ].freeze
  TOKEN = /(?<![\p{L}\p{N}\-\/.])[A-ZÅÄÖ]{2,6}(?![\p{L}\p{N}]|-\d)/

  class << self
    attr_accessor :errors

    def terms(site)
      site.data.fetch("ordlista", [])
    end

    def term_regex(site)
      @term_regex ||= {}
      @term_regex[site.object_id] ||= begin
        alts = terms(site).sort_by { |t| -t["term"].length }.map do |t|
          not_before = Array(t["utom_fore"]).map { |w| "(?!\\s+#{Regexp.escape(w)})" }.join
          "#{Regexp.escape(t['term'])}#{not_before}"
        end
        /(?<![\p{L}\p{N}\-\/.])(?:#{alts.join('|')})(?![\p{L}\p{N}]|-\d)/
      end
    end

    def process(doc)
      return unless doc.output_ext == ".html" && doc.output&.include?("<main")

      site  = doc.site
      terms = terms(site).to_h { |t| [t["term"], t] }
      allowed = site.data.fetch("versaler", [])
      re = term_regex(site)
      base = site.config["baseurl"].to_s
      on_glossary = doc.url == "/referens/ordlista/"
      linked = {}
      where = doc.url

      head, rest = doc.output.split(/(?=<main)/, 2)
      main, tail = rest.split(%r{(?<=</main>)}, 2)
      open = Hash.new(0)
      verbatim = 0
      in_quote = false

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

        # Check: text outside code, verbatim extracts and ”quotations”.
        if SKIP_CHECK.none? { |n| open[n].positive? } && verbatim.zero?
          plain = part.gsub(/&[a-z]+;|&#\d+;/, " ")
          plain.split(/(”)/).each do |seg|
            if seg == "”"
              in_quote = !in_quote
              next
            end
            next if in_quote

            seg.scan(TOKEN) do |tok|
              next if terms.key?(tok) || allowed.include?(tok)

              errors << "#{where}: '#{tok}' is not in the glossary (_data/ordlista.yml) or _data/versaler.yml."
            end
          end
          MISSPELLINGS.each do |m|
            errors << "#{where}: misspelt name '#{m}'." if plain.include?(m)
          end
        end

        # Tag: body text outside links, headings, code and the like.
        next part if SKIP_TAG.any? { |n| open[n].positive? }

        part.gsub(re) do |tok|
          t = terms[tok] or next tok
          esc = ->(v) { v.to_s.gsub("&", "&amp;").gsub('"', "&quot;").gsub("<", "&lt;") }
          extra = +""
          extra << %( data-orgnr="#{esc.(t['org_nr'])}") if t["org_nr"]
          extra << %( data-forklaring="#{esc.(t['forklaring'])}") if t["forklaring"]
          extra << %( data-webb="#{esc.(t['webbplats'])}") if t["webbplats"]
          abbr = %(<abbr title="#{esc.(t['full'])}"#{extra}>#{tok}</abbr>)
          if on_glossary || linked[tok]
            abbr
          else
            linked[tok] = true
            %(<a class="term" href="#{base}/referens/ordlista/##{tok.downcase}">#{abbr}</a>)
          end
        end
      end.join

      doc.output = head + out + tail.to_s
    end
  end
  self.errors = []
end

Jekyll::Hooks.register :site, :pre_render do
  Ordlista.errors = []
end

Jekyll::Hooks.register [:pages, :documents], :post_render do |doc|
  Ordlista.process(doc)
end

Jekyll::Hooks.register :site, :post_render do
  errs = Ordlista.errors.uniq
  unless errs.empty?
    errs.each { |e| Jekyll.logger.error "Ordlista:", e }
    raise Jekyll::Errors::FatalException, "#{errs.size} glossary error(s) in rendered text."
  end
end
