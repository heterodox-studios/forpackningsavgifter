#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Regenerates SOURCES.md from _data/sources.yml. Edit the YAML, then run this.
# CI re-runs it and fails if the committed file is out of date, so the two
# cannot drift.

require "yaml"
require "date"

ROOT = File.expand_path("..", __dir__)
list = YAML.safe_load(File.read(File.join(ROOT, "_data", "sources.yml")),
                      permitted_classes: [Date, Time]) || []

out = +<<~HEAD
  # Sources

  <!-- Generated from _data/sources.yml by scripts/gen_sources.rb. Do not edit by hand. -->

  Every source the site relies on. Third-party documents are cited, excerpted
  and archived, never committed here. A public source carries its Wayback
  capture; a filed one carries the matter, the date and the SHA-256 of the copy
  that was filed, so anyone holding a copy can confirm it is the same document.
  An on-request source is held privately and not published; it says where else
  it can be had.

HEAD

list.each do |s|
  out << "## #{s['title']}\n\n"
  out << "- **id** `#{s['id']}`\n"
  out << "- **Publisher** #{s['publisher']}\n"
  out << "- **Date** #{s['date']}\n" if s["date"]
  out << "- **Date** #{s['datering']}\n" if s["datering"] && !s["date"]
  out << "- **URL** <#{s['url']}>\n" if s["url"]
  out << "- **Retrieved** #{s['retrieved']}\n" if s["retrieved"]
  out << "- **SHA-256** `#{s['sha256']}`\n" if s["sha256"]
  out << "- **Archived** <#{s['wayback']}>\n" if s["wayback"]
  out << "- **Terms** #{s['terms']}\n"
  status = []
  status << "public" if s["public"]
  status << "filed in #{s['matter']}" if s["filed"]
  status << "not published here: #{s['tillganglighet']}" if s["on_request"]
  out << "- **Status** #{status.join(' · ')}\n\n"
end

File.write(File.join(ROOT, "SOURCES.md"), out)
puts "wrote SOURCES.md (#{list.size} sources)"
