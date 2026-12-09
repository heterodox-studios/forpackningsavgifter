#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Checks that the sources the site cites are still where _data/sources.yml
# says they are, and still the same.
#
#   ruby scripts/check_links.rb                      # all sources with a url
#   ruby scripts/check_links.rb --only ID[,ID...]    # some of them
#   ruby scripts/check_links.rb --markdown FILE      # also write a report
#   ruby scripts/check_links.rb --timeout SECONDS    # per request (default 30)
#   ruby scripts/check_links.rb --sources FILE       # another register (tests)
#   ruby scripts/check_links.rb --dokument FILE      # another store map (tests)
#
# Each source is put in one of these:
#   Gone            404 or 410, or redirected to an unrelated page (another
#                   site, or the front page in place of a document)
#   Changed         the file's SHA-256 differs from the register. For an HTML
#                   page this is a warning only: pages change for reasons that
#                   have nothing to do with their text.
#   Archive missing the Wayback capture does not load
#   Could not check server error, timeout, or the site refuses automated
#                   requests (401, 403, 429). Each is retried once.
#   Superseded      the source has `ersatt_av: <id>`: the publisher reused its
#                   address for a later version, so only the Wayback capture
#                   is checked. The capture missing is still Archive missing.
#   OK
#
# A Gone source also says what a reader can fall back on: the Wayback
# capture, our archived copy (from _data/dokument.yml; its checksum is on the source page),
# or nothing.
#
# This is a maintenance tool, not part of the publishability check or the
# build: a source that has gone is news to act on, not a reason to refuse a
# commit. It exits 1 when anything is Gone, Changed (non-HTML) or Archive
# missing, so a scheduled run can flag it.

require "net/http"
require "openssl"
require "uri"
require "yaml"
require "date"
require "digest"
require "optparse"

ROOT = File.expand_path("..", __dir__)
opts = { sources: File.join(ROOT, "_data", "sources.yml"), dokument: File.join(ROOT, "_data", "dokument.yml"), timeout: 30, only: nil, markdown: nil }
OptionParser.new do |o|
  o.on("--sources FILE") { |v| opts[:sources] = v }
  o.on("--dokument FILE") { |v| opts[:dokument] = v }
  o.on("--timeout SECONDS", Float) { |v| opts[:timeout] = v }
  o.on("--only IDS") { |v| opts[:only] = v.split(",") }
  o.on("--markdown FILE") { |v| opts[:markdown] = v }
end.parse!

AGENT = "forpackningsavgifter-link-check/1.0 (+https://forpackningsavgifter.heterodox.se/)"
REFUSED = [401, 403, 429].freeze
TIMEOUT = opts[:timeout]

Result = Struct.new(:id, :status, :detail, :warning)

# GET with manual redirects. Returns [response, final_uri] or raises.
def fetch(url, limit = 6)
  uri = URI(url)
  limit.times do
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = TIMEOUT
    http.read_timeout = TIMEOUT
    req = Net::HTTP::Get.new(uri)
    req["User-Agent"] = AGENT
    req["Accept-Encoding"] = "identity"
    res = http.request(req)
    return [res, uri] unless res.is_a?(Net::HTTPRedirection) && res["location"]

    uri = URI.join(uri.to_s, res["location"])
  end
  raise "too many redirects"
end

# One retry for anything that is not a definite answer.
def fetch_retry(url)
  attempt = 0
  begin
    attempt += 1
    res, final = fetch(url)
    raise Retryable, res.code if res.code.to_i >= 500 || REFUSED.include?(res.code.to_i)

    [res, final, nil]
  rescue Retryable, Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError, IOError => e
    retry if attempt < 2
    [nil, nil, e.is_a?(Retryable) ? "HTTP #{e.message}" : e.class.name.split("::").last]
  end
end

class Retryable < StandardError; end

def unrelated?(from, to)
  return false if from.to_s == to.to_s

  strip = ->(h) { h.to_s.sub(/\Awww\./, "") }
  return true unless strip.(from.host) == strip.(to.host)

  deep = from.path.to_s.length > 1
  deep && ["", "/"].include?(to.path.to_s)
end

COPIED = (File.exist?(opts[:dokument]) ? (YAML.safe_load_file(opts[:dokument], permitted_classes: [Date]) || []) : [])
         .map { |d| d["source_id"].to_s }

def fallback(s)
  return "fallback: Wayback capture" unless s["wayback"].to_s.empty?
  return "fallback: our archived copy" if COPIED.include?(s["id"].to_s)

  "no fallback"
end

def check(s)
  id = s["id"]
  if s["ersatt_av"]
    return Result.new(id, "Archive missing", "superseded by #{s['ersatt_av']} and has no Wayback capture") if s["wayback"].to_s.empty?
    wres, _, werr = fetch_retry(s["wayback"])
    return Result.new(id, "Could not check", "archive #{s['wayback']}: #{werr}") if werr
    return Result.new(id, "Archive missing", "#{s['wayback']}: HTTP #{wres.code}") unless wres.code.to_i == 200
    return Result.new(id, "Superseded", "the address now serves #{s['ersatt_av']}; archive checked")
  end
  res, final, err = fetch_retry(s["url"])
  return Result.new(id, "Could not check", "#{s['url']}: #{err}") if err

  code = res.code.to_i
  return Result.new(id, "Gone", "#{s['url']}: HTTP #{code}; #{fallback(s)}") if [404, 410].include?(code)
  return Result.new(id, "Gone", "#{s['url']} now redirects to #{final}; #{fallback(s)}") if unrelated?(URI(s["url"]), final)
  return Result.new(id, "Could not check", "#{s['url']}: HTTP #{code}") unless code == 200

  warning = nil
  if s["sha256"] && !s["sha256"].to_s.empty?
    got = Digest::SHA256.hexdigest(res.body.to_s)
    if got != s["sha256"]
      html = res["content-type"].to_s.include?("html")
      msg = "#{s['url']}: sha256 #{got[0, 12]}… differs from the register's #{s['sha256'][0, 12]}…"
      return Result.new(id, "Changed", msg) unless html

      warning = "#{msg} (HTML page; warning only)"
    end
  end

  if s["wayback"] && !s["wayback"].to_s.empty?
    wres, _, werr = fetch_retry(s["wayback"])
    return Result.new(id, "Could not check", "archive #{s['wayback']}: #{werr}", warning) if werr
    return Result.new(id, "Archive missing", "#{s['wayback']}: HTTP #{wres.code}", warning) unless wres.code.to_i == 200
  end
  Result.new(id, "OK", nil, warning)
end

sources = (YAML.safe_load_file(opts[:sources], permitted_classes: [Date]) || [])
          .select { |s| s["url"] && !s["url"].to_s.empty? }
sources.select! { |s| opts[:only].include?(s["id"]) } if opts[:only]

results = sources.map do |s|
  r = check(s)
  line = "#{r.status.ljust(16)} #{r.id}"
  line += "  #{r.detail}" if r.detail
  puts line
  puts "#{' ' * 17}warning: #{r.warning}" if r.warning
  r
end

order = ["Gone", "Changed", "Archive missing", "Could not check", "Superseded", "OK"]
counts = order.to_h { |st| [st, results.count { |r| r.status == st }] }
warns = results.count(&:warning)
puts
puts counts.map { |st, n| "#{st}: #{n}" }.join(" · ") + (warns.positive? ? " · HTML warnings: #{warns}" : "")

if opts[:markdown]
  md = +"# Link check #{Date.today}\n\n"
  md << counts.map { |st, n| "#{st}: #{n}" }.join(" · ") << "\n"
  order.each do |st|
    rows = results.select { |r| r.status == st }
    next if rows.empty? || st == "OK"

    md << "\n## #{st}\n\n"
    rows.each { |r| md << "- `#{r.id}` — #{r.detail}\n" }
  end
  w = results.select(&:warning)
  unless w.empty?
    md << "\n## Warnings\n\n"
    w.each { |r| md << "- `#{r.id}` — #{r.warning}\n" }
  end
  File.write(opts[:markdown], md)
end

exit(results.any? { |r| ["Gone", "Changed", "Archive missing"].include?(r.status) } ? 1 : 0)
