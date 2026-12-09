# frozen_string_literal: true
#
# Builds site.data["begaranden"] for /referens/begaranden/: every request we have sent
# (a source with kind begäran, or one of ours with begar: true) and what has
# come back, from the besvarar / delsvar / kvitterar fields on the answers. A
# request is open until a source names it in besvarar. Days are counted to the
# day the site is built, which the page states, since the page is static.
# scripts/check_publishable.rb validates the links.

require "date"

module Forpackningsavgifter
  class BegaranGenerator < Jekyll::Generator
    safe true
    priority :high

    TYPER = { "besvarar" => "svar", "delsvar" => "delsvar", "kvitterar" => "kvittens" }.freeze

    def generate(site)
      sources = site.data["sources"] || []
      by_id = sources.to_h { |s| [s["id"].to_s, s] }
      matter = ->(s) { s["matter"] || by_id[s["del_av"].to_s]&.dig("matter") }
      received = ->(s) { to_date(s["filed_on"] || s["date"]) }
      built = site.time.to_date

      answers = Hash.new { |h, k| h[k] = [] }
      sources.each do |s|
        TYPER.each do |field, typ|
          Array(s[field]).each do |r|
            answers[r.to_s] << { "id" => s["id"], "title" => s["title"], "typ" => typ, "date" => received.(s) }
          end
        end
      end

      list = sources.select { |s| s["kind"].to_s == "begäran" || s["begar"] == true }.map do |s|
        sent = to_date(s["date"])
        svar = answers[s["id"].to_s].sort_by { |a| [a["date"].to_s, a["typ"] == "svar" ? 1 : 0] }
        closing = svar.find { |a| a["typ"] == "svar" }
        {
          "id" => s["id"], "title" => s["title"], "till" => s["till"], "matter" => matter.(s),
          "date" => sent, "svar" => svar,
          "oppen" => closing.nil?,
          "besvarad" => closing,
          "senaste" => svar.last,
          "dagar" => sent && ((closing ? closing["date"] : built) - sent).to_i
        }
      end
      site.data["begaranden"] = list
      site.data["begaranden_byggd"] = built
    end

    private

    def to_date(v)
      case v
      when Date then v
      when Time then v.to_date
      when String then Date.parse(v)
      end
    end
  end
end
