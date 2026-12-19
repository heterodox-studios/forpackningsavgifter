# frozen_string_literal: true
#
# Tests for the document store scripts and the check's rules on
# _data/dokument.yml. Store folders, the store map and a stub `aws` are built
# in temporary directories; no bucket is touched and none is created.
#
# Run: ruby test/store_test.rb

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "open3"
require "yaml"

class StoreTest < Minitest::Test
  ROOT  = File.expand_path("..", __dir__)
  HASH  = File.join(ROOT, "scripts", "hash_store.rb")
  SYNC  = File.join(ROOT, "scripts", "sync_store.sh")
  CHECK = File.join(ROOT, "scripts", "check_publishable.rb")
  SID   = "npa-faq-webbinarium-2024" # a listed, company-authored source

  def hash_store(*folders)
    Dir.mktmpdir do |tmp|
      out = File.join(tmp, "dokument.yml")
      text, status = Open3.capture2e("ruby", HASH, "--out", out, *folders)
      [status.success?, text, File.exist?(out) ? YAML.safe_load_file(out) : nil]
    end
  end

  def test_hash_empty_folder
    Dir.mktmpdir do |pub|
      ok, text, data = hash_store(pub)
      assert ok, text
      assert_equal [], data
    end
  end

  def test_hash_one_public_and_one_private_file
    Dir.mktmpdir do |pub|
      Dir.mktmpdir do |priv|
        FileUtils.mkdir_p(File.join(pub, SID))
        File.write(File.join(pub, SID, "kopia.txt"), "abc")
        File.write(File.join(pub, SID, "kopia.txt.meta.yml"), "redacted: true\noriginal_sha256: #{'b' * 64}\n")
        File.write(File.join(pub, "README.txt"), "not a document")
        FileUtils.mkdir_p(File.join(priv, SID))
        File.write(File.join(priv, SID, "original.txt"), "abc")
        File.write(File.join(priv, SID, "original.txt.txt"), "the text, a sidecar")
        FileUtils.mkdir_p(File.join(priv, "okand-kalla"))
        File.write(File.join(priv, "okand-kalla", "x.txt"), "x")

        ok, text, data = hash_store(pub, priv)
        assert ok, text
        assert_match(/skipped .*okand-kalla/, text)
        assert_equal 2, data.size
        pub_e, priv_e = data
        assert_equal "#{SID}/kopia.txt", pub_e["key"]
        assert_equal "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", pub_e["sha256"]
        assert_equal 3, pub_e["bytes"]
        assert_equal true, pub_e["redacted"]
        assert_equal "b" * 64, pub_e["original_sha256"]
        assert_match(%r{\Ahttps://forpackningsavgifter-files-public\.s3\.eu-north-1\.amazonaws\.com/#{SID}/kopia\.txt\z}, pub_e["url"])
        assert_equal true, priv_e["privat"]
        refute priv_e.key?("url")
      end
    end
  end

  # --- sync_store.sh, with a stub aws that records its arguments

  def sync(*args)
    Dir.mktmpdir do |tmp|
      pub  = File.join(tmp, "filer")
      priv = File.join(tmp, "arkiv")
      FileUtils.mkdir_p([pub, priv, File.join(tmp, "bin")])
      File.write(File.join(tmp, "store.conf"),
                 "# test map\nfiler #{pub} s3://pub public\narkiv #{priv} s3://priv private\n")
      log = File.join(tmp, "aws.log")
      stub = File.join(tmp, "bin", "aws")
      File.write(stub, "#!/bin/sh\necho \"$@\" > #{log}\n")
      File.chmod(0o755, stub)
      env = { "STORE_CONF" => File.join(tmp, "store.conf"), "PATH" => "#{File.dirname(stub)}:#{ENV['PATH']}" }
      argv = args.map { |a| a.sub("PUB", pub).sub("PRIV", priv) }
      text, status = Open3.capture2e(env, "bash", SYNC, *argv)
      [status.exitstatus, text, File.exist?(log) ? File.read(log) : nil]
    end
  end

  def test_private_folder_to_public_bucket_is_refused
    code, text, log = sync("--apply", "PRIV", "s3://pub")
    assert_equal 3, code
    assert_match(/refusing to sync the private folder/, text)
    assert_nil log
  end

  def test_unlisted_pair_is_refused
    code, _, log = sync("PUB", "s3://elsewhere")
    assert_equal 3, code
    assert_nil log
  end

  def test_delete_is_refused
    code, text, log = sync("--delete", "PUB", "s3://pub")
    assert_equal 2, code
    assert_match(/refusing --delete/, text)
    assert_nil log
  end

  def test_dry_run_by_default_and_apply_writes
    code, _, log = sync("PUB", "s3://pub")
    assert_equal 0, code
    assert_match(/s3 sync .* s3:\/\/pub .*--exclude \*\.meta\.yml.*--dryrun/, log)
    refute_match(/--delete/, log)

    code, _, log = sync("--apply", "PRIV", "s3://priv")
    assert_equal 0, code
    refute_match(/--dryrun/, log)
  end

  # --- the check's rules on _data/dokument.yml

  SOURCES = "- id: f1\n  title: T\n  publisher: P\n  terms: T\n  upphov: foretag\n  omfattning: urval\n" \
            "  filed: true\n  matter: M 1-26\n  filed_on: 2026-01-01\n  sha256: #{'a' * 64}\n  hela_handlingen: Hos domstolen.\n"

  def check(dokument)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "_data"))
      File.write(File.join(dir, "_data", "sources.yml"), SOURCES)
      File.write(File.join(dir, "_data", "dokument.yml"), dokument)
      text, status = Open3.capture2e("ruby", CHECK, dir)
      [status.success?, text]
    end
  end

  def entry(extra) = "- key: f1/x.pdf\n  sha256: #{'c' * 64}\n  bytes: 1\n  source_id: f1\n#{extra}"

  def test_private_copy_of_company_document_passes
    ok, text = check(entry("  privat: true\n"))
    assert ok, text
  end

  def test_public_copy_of_company_document_fails
    ok, text = check(entry("  url: https://filer.example/f1/x.pdf\n"))
    refute ok
    assert_match(/company-authored and may not be hosted/, text)
  end

  def test_public_copy_of_mixed_authority_and_company_document_passes
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "_data"))
      File.write(File.join(dir, "_data", "sources.yml"), SOURCES.sub("upphov: foretag", "upphov: blandad"))
      File.write(File.join(dir, "_data", "dokument.yml"), entry("  url: https://filer.example/f1/x.pdf\n"))
      text, status = Open3.capture2e("ruby", CHECK, dir)
      assert status.success?, text
    end
  end

  def test_private_copy_with_url_fails
    ok, text = check(entry("  privat: true\n  url: https://filer.example/f1/x.pdf\n"))
    refute ok
    assert_match(/private but has a url/, text)
  end
end
