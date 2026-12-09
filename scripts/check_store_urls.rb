#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Checks that every public copy in _data/dokument.yml is in the bucket: each
# `url` must answer 200 to a HEAD request with a Content-Length equal to the
# entry's `bytes`. A copy hashed locally but not yet synced would otherwise
# show a download link that 404s.
#
#   ruby scripts/check_store_urls.rb                    # the site's store map
#   ruby scripts/check_store_urls.rb --dokument FILE    # another map (tests)
#   ruby scripts/check_store_urls.rb --timeout SECONDS  # per request (default 20)
#
# Runs in CI before the build, so the site is not deployed with a dead
# download link: sync the public store first (scripts/sync_store.sh --apply),
# then push. A request that fails on the network is retried once. Exit 1 if
# any copy is missing or differs in size.

require "net/http"
require "openssl"
require "uri"
require "yaml"
require "optparse"

ROOT = File.expand_path("..", __dir__)
dokument = File.join(ROOT, "_data", "dokument.yml")
timeout = 20
OptionParser.new do |o|
  o.on("--dokument FILE") { |f| dokument = f }
  o.on("--timeout SECONDS", Float) { |t| timeout = t }
end.parse!

entries = (YAML.safe_load_file(dokument) || []).select { |e| e["url"] }

def head(url, timeout)
  uri = URI(url)
  Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                  open_timeout: timeout, read_timeout: timeout) do |http|
    http.head(uri.request_uri)
  end
end

queue = Queue.new
entries.each { |e| queue << e }
problems = []
lock = Mutex.new
workers = Array.new([8, entries.size].min) do
  Thread.new do
    loop do
      e = begin
        queue.pop(true)
      rescue ThreadError
        break
      end
      result = nil
      2.times do
        res = head(e["url"], timeout)
        result =
          if res.code != "200"
            "HTTP #{res.code}"
          elsif res["Content-Length"].to_i != e["bytes"].to_i
            "#{res['Content-Length']} bytes in the bucket, #{e['bytes']} in dokument.yml"
          end
        break
      rescue StandardError => err
        result = "#{err.class}: #{err.message}"
      end
      lock.synchronize { problems << [e["key"], result] } if result
    end
  end
end
workers.each(&:join)

if problems.empty?
  puts "store urls ok — #{entries.size} public copies in the bucket."
else
  problems.sort.each { |key, why| warn "  #{key}: #{why}" }
  warn "#{problems.size} of #{entries.size} public copies are not in the bucket as indexed. " \
       "Sync the public store (scripts/sync_store.sh --apply) before pushing."
  exit 1
end
