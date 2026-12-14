#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Builds the site once into a scratch folder and checks the pages given, with
# no server and no browser. Use it after an edit instead of waiting on
# `jekyll serve`: a build error is printed straight away instead of the
# server dying silently, and links are checked against the built files.
#
#   ruby scripts/check_built.rb                       # build, report errors
#   ruby scripts/check_built.rb /analys/x/ /analys/y/ # also check these pages
#   ruby scripts/check_built.rb --dest DIR ...        # build into DIR
#
# For each page given: every internal link resolves to a built file, and every
# #anchor exists on the page it points to. Exits non-zero on any failure.

require "tmpdir"
require "open3"
require "set"
require "uri"

ROOT = File.expand_path("..", __dir__)
args = ARGV.dup
dest = nil
if (i = args.index("--dest"))
  dest = args[i + 1]
  args.slice!(i, 2)
end
dest ||= Dir.mktmpdir("site-build-")

env = { "LANG" => "en_US.UTF-8", "LC_ALL" => "en_US.UTF-8" }
t0 = Time.now
out, status = Open3.capture2e(env, "bundle", "exec", "jekyll", "build",
                              "--config", "_config.yml,_config_dev.yml", "-d", dest, chdir: ROOT)
secs = (Time.now - t0).round(1)
unless status.success?
  # Only the messages, not the Ruby backtrace.
  puts out.lines.reject { |l| l =~ /^\s*from |^\s*$|\.rb:\d+:in / }.map { |l| l.gsub(/\e\[\d+m/, "") }.last(25)
  puts "BUILD FAILED after #{secs}s"
  exit 1
end
puts "built in #{secs}s -> #{dest}"

def file_for(dest, path)
  p = path.sub(/[?#].*/, "")
  p += "index.html" if p.end_with?("/")
  f = File.join(dest, p)
  File.file?(f) ? f : (File.file?("#{f}.html") ? "#{f}.html" : nil)
end

ids = Hash.new { |h, f| h[f] = File.read(f, encoding: "UTF-8").scan(/\bid="([^"]+)"/).flatten.to_set }
bad = 0
args.each do |page|
  f = file_for(dest, page)
  unless f
    puts "MISSING PAGE #{page}"
    bad += 1
    next
  end
  html = File.read(f, encoding: "UTF-8")
  article = html[%r{<article.*</article>}m] || html
  links = article.scan(/href="([^"]+)"/).flatten.uniq.map { |h| h.gsub("&amp;", "&") }
  links.select! { |h| h.start_with?("/", "#") }
  links.each do |h|
    target, frag = h.split("#", 2)
    tf = target.to_s.empty? ? f : file_for(dest, target)
    if tf.nil?
      puts "#{page}: 404 #{h}"
      bad += 1
    elsif frag && !frag.empty? && !ids[tf].include?(frag) && !ids[tf].include?(URI.decode_www_form_component(frag))
      puts "#{page}: no anchor #{h}"
      bad += 1
    end
  end
  puts "#{page}: #{links.size} links checked"
end
exit(bad.zero? ? 0 : 1)
