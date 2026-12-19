#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Writes _data/dokument.yml from the document store folders.
#
#   ruby scripts/hash_store.rb                       # folders from scripts/store.conf
#   ruby scripts/hash_store.rb PUBLIC [PRIVATE]      # folders given explicitly
#   ruby scripts/hash_store.rb --out FILE ...        # write somewhere else
#
# A store folder is laid out exactly as its bucket: <source-id>/<filename>,
# with an optional sidecar <filename>.meta.yml (source_id, redacted,
# original_sha256). README.txt, dotfiles and sidecars are not documents. A
# sidecar is any file named after another file in its folder plus a suffix:
# <filename>.meta.yml, and <filename>.txt, the plain text of a document kept
# beside it in the private archive so that the archive can be searched.
#
# Public-store entries get a url under the site's store_url. Private-archive
# entries get `privat: true` and never a url: the site can say a copy is
# archived, and give its checksum, without exposing it.
#
# A folder named after a source that is not in _data/sources.yml is skipped
# with a warning, so a document can be archived before its source is listed.

require "digest"
require "yaml"
require "date"
require "uri"

ROOT = File.expand_path("..", __dir__)
out = File.join(ROOT, "_data", "dokument.yml")
args = ARGV.dup
if (i = args.index("--out"))
  out = args[i + 1] or abort("--out needs a file")
  args.slice!(i, 2)
end

def expand(path) = path.sub(/\A~(?=\/|\z)/, Dir.home)

stores =
  if args.empty?
    File.readlines(File.join(__dir__, "store.conf")).filter_map do |line|
      next if line.strip.empty? || line.lstrip.start_with?("#")

      _name, folder, _bucket, vis = line.split
      [expand(folder), vis == "private"]
    end
  else
    abort "usage: hash_store.rb [--out FILE] [PUBLIC [PRIVATE]]" if args.size > 2
    args.each_with_index.map { |f, i| [expand(f), i == 1] }
  end

config    = YAML.safe_load_file(File.join(ROOT, "_config.yml"))
store_url = config.fetch("store_url").chomp("/") + "/"
known     = (YAML.safe_load_file(File.join(ROOT, "_data", "sources.yml"), permitted_classes: [Date]) || [])
            .map { |s| s["id"] }

entries = []
stores.each do |folder, privat|
  abort "not a folder: #{folder}" unless Dir.exist?(folder)
  Dir.children(folder).sort.each do |sid|
    dir = File.join(folder, sid)
    next if sid.start_with?(".") || !File.directory?(dir)

    unless known.include?(sid)
      warn "skipped #{File.basename(folder)}/#{sid}/: no source '#{sid}' in _data/sources.yml"
      next
    end
    names = Dir.children(dir).sort
    names.each do |name|
      path = File.join(dir, name)
      next if name.start_with?(".") || name.end_with?(".meta.yml") || !File.file?(path)
      next if names.any? { |other| other != name && name.start_with?("#{other}.") }

      meta = File.exist?("#{path}.meta.yml") ? (YAML.safe_load_file("#{path}.meta.yml") || {}) : {}
      if meta["source_id"] && meta["source_id"] != sid
        abort "#{path}.meta.yml: source_id '#{meta['source_id']}' does not match folder '#{sid}'"
      end
      key = "#{sid}/#{name}"
      e = { "key" => key, "sha256" => Digest::SHA256.file(path).hexdigest,
            "bytes" => File.size(path), "source_id" => sid,
            "redacted" => meta["redacted"] == true }
      e["original_sha256"] = meta["original_sha256"] if meta["original_sha256"]
      if privat
        e["privat"] = true
      else
        e["url"] = store_url + key.split("/").map { |p| URI.encode_www_form_component(p).gsub("+", "%20") }.join("/")
      end
      entries << e
    end
  end
end

header = <<~TXT
  # Copies in the document stores, written by scripts/hash_store.rb. Do not edit.
  #
  # key              <source-id>/<filename>, as in the bucket
  # sha256, bytes    of the stored copy
  # source_id        the source in _data/sources.yml
  # redacted         true when personal data has been masked in this copy
  # original_sha256  checksum of the unredacted original, when redacted
  # url              public copies only
  # privat           true for the private archive; such an entry has no url
TXT
File.write(out, header + "\n" + (entries.empty? ? "[]\n" : entries.to_yaml.sub(/\A---\n/, "")))
puts "#{entries.size} document(s) -> #{out.sub(ROOT + '/', '')}"
