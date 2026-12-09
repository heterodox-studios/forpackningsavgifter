# frozen_string_literal: true
#
# Tests for scripts/check_store_urls.rb against a local server: a copy that
# is in the bucket, one that is missing, and one whose size differs. No
# external request is made.
#
# Run: ruby test/check_store_urls_test.rb

require "minitest/autorun"
require "webrick"
require "tmpdir"
require "open3"
require "yaml"

class CheckStoreUrlsTest < Minitest::Test
  SCRIPT = File.expand_path("../scripts/check_store_urls.rb", __dir__)
  BODY = "%PDF test data\n"

  def setup
    @server = WEBrick::HTTPServer.new(Port: 0, BindAddress: "127.0.0.1",
                                      Logger: WEBrick::Log.new(File::NULL), AccessLog: [])
    @server.mount_proc("/a/ok.pdf") { |_q, r| r.status = 200; r.body = BODY }
    @server.mount_proc("/b/short.pdf") { |_q, r| r.status = 200; r.body = "%PDF" }
    @server.mount_proc("/c/missing.pdf") { |_q, r| r.status = 404 }
    @thread = Thread.new { @server.start }
    @base = "http://127.0.0.1:#{@server.config[:Port]}"
  end

  def teardown
    @server.shutdown
    @thread.join
  end

  def run_with(entries)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "dokument.yml")
      File.write(path, entries.to_yaml)
      out, err, st = Open3.capture3("ruby", SCRIPT, "--dokument", path, "--timeout", "5")
      [out.force_encoding("UTF-8"), err.force_encoding("UTF-8"), st]
    end
  end

  def entry(key, bytes = BODY.bytesize)
    { "key" => key, "bytes" => bytes, "url" => "#{@base}/#{key}" }
  end

  def test_all_present
    out, _err, st = run_with([entry("a/ok.pdf"), { "key" => "p/priv.pdf", "bytes" => 9, "privat" => true }])
    assert st.success?
    assert_match(/1 public copies in the bucket/, out)
  end

  def test_missing_and_wrong_size_fail
    _out, err, st = run_with([entry("a/ok.pdf"), entry("b/short.pdf"), entry("c/missing.pdf")])
    refute st.success?
    assert_match(%r{c/missing\.pdf: HTTP 404}, err)
    assert_match(%r{b/short\.pdf: 4 bytes in the bucket, #{BODY.bytesize} in dokument\.yml}, err)
    refute_match(%r{a/ok\.pdf}, err)
  end
end
