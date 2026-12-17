# frozen_string_literal: true
#
# Tests for scripts/check_links.rb against a local server: a page that has
# gone, a file that no longer matches the register (a bad link, so Gone), a redirect to the front page, a request that
# times out, a missing archive capture, and an unchanged file. No external
# request is made.
#
# Run: ruby test/check_links_test.rb

require "minitest/autorun"
require "webrick"
require "tmpdir"
require "open3"
require "digest"

class CheckLinksTest < Minitest::Test
  SCRIPT = File.expand_path("../scripts/check_links.rb", __dir__)
  BODY = "%PDF test data\n"

  def setup
    @server = WEBrick::HTTPServer.new(Port: 0, BindAddress: "127.0.0.1",
                                      Logger: WEBrick::Log.new(File::NULL), AccessLog: [])
    pdf = ->(body) { ->(_q, r) { r.status = 200; r["Content-Type"] = "application/pdf"; r.body = body } }
    @server.mount_proc("/ok.pdf", &pdf.call(BODY))
    @server.mount_proc("/changed.pdf", &pdf.call("%PDF new version\n"))
    @server.mount_proc("/page") { |_q, r| r.status = 200; r["Content-Type"] = "text/html"; r.body = "<p>new</p>" }
    @server.mount_proc("/gone") { |_q, r| r.status = 404 }
    @server.mount_proc("/docs/moved.pdf") { |_q, r| r.set_redirect(WEBrick::HTTPStatus::Found, "/") }
    @server.mount_proc("/") { |_q, r| r.status = 200; r.body = "front page" }
    @server.mount_proc("/slow") { |_q, r| sleep 3; r.status = 200; r.body = BODY }
    @server.mount_proc("/archive/ok") { |_q, r| r.status = 200; r.body = "capture" }
    @server.mount_proc("/archive/missing") { |_q, r| r.status = 404 }
    @thread = Thread.new { @server.start }
    @base = "http://127.0.0.1:#{@server.config[:Port]}"
  end

  def teardown
    @server.shutdown
    @thread.join
  end

  def entry(id, path, sha: Digest::SHA256.hexdigest(BODY), archive: "/archive/ok")
    "- id: #{id}\n  url: #{@base}#{path}\n  sha256: #{sha}\n  wayback: #{@base}#{archive}\n"
  end

  def run_links(yaml)
    Dir.mktmpdir do |dir|
      f = File.join(dir, "sources.yml")
      File.write(f, yaml)
      md = File.join(dir, "report.md")
      out, status = Open3.capture2e("ruby", SCRIPT, "--sources", f, "--timeout", "1", "--markdown", md)
      [status.exitstatus, out.force_encoding("UTF-8"), File.read(md, encoding: "UTF-8")]
    end
  end

  def test_each_outcome
    yaml = entry("ok", "/ok.pdf") +
           entry("gone", "/gone") +
           entry("changed", "/changed.pdf") +
           entry("page", "/page") +
           entry("moved", "/docs/moved.pdf") +
           entry("slow", "/slow") +
           entry("noarchive", "/ok.pdf", archive: "/archive/missing")
    code, out, md = run_links(yaml)

    assert_equal 1, code
    assert_match(/^OK\s+ok$/, out)
    assert_match(/^Gone\s+gone .*HTTP 404/, out)
    assert_match(/^Gone\s+changed .*no longer serves the registered file.*sha256 .*differs/, out)
    refute_match(/^Changed/, out)
    assert_match(/^OK\s+page\n\s+warning: .*HTML page; warning only/, out)
    assert_match(/^Gone\s+moved .*redirects to/, out)
    assert_match(/^Could not check\s+slow .*Timeout/, out)
    assert_match(/^Archive missing\s+noarchive/, out)
    assert_match(/^## Gone\n\n- `gone`/, md)
    assert_match(/## Warnings/, md)
  end

  # A gone source says which fallback it has: Wayback, our archived copy, or none.
  def test_gone_source_names_its_fallback
    bare = ->(id) { "- id: #{id}\n  url: #{@base}/gone\n" }
    yaml = entry("withwayback", "/gone") + bare.("withcopy") + bare.("privonly") + bare.("nofallback")
    Dir.mktmpdir do |dir|
      f = File.join(dir, "sources.yml")
      d = File.join(dir, "dokument.yml")
      File.write(f, yaml)
      File.write(d, "- key: withcopy/a.pdf\n  source_id: withcopy\n- key: withcopy/a.pdf\n  source_id: withcopy\n  privat: true\n" \
                    "- key: privonly/a.pdf\n  source_id: privonly\n  privat: true\n")
      out, status = Open3.capture2e("ruby", SCRIPT, "--sources", f, "--dokument", d, "--timeout", "1")
      assert_equal 1, status.exitstatus
      assert_match(/^Gone\s+withwayback .*fallback: Wayback capture/, out)
      assert_match(/^Gone\s+withcopy .*fallback: our hosted copy/, out)
      assert_match(/^Gone\s+privonly .*no public fallback \(we hold a private copy\)/, out)
      assert_match(/^Gone\s+nofallback .*no fallback/, out)
    end
  end

  def test_superseded_source_checks_only_its_archive
    yaml = entry("old", "/changed.pdf") + "  ersatt_av: new\n" +
           entry("old2", "/changed.pdf", archive: "/archive/missing") + "  ersatt_av: new\n"
    code, out, = run_links(yaml)
    assert_match(/Superseded\s+old\s+the address now serves new/, out)
    assert_match(/Archive missing\s+old2/, out)
    refute_match(/^Changed/, out)
    assert_equal 1, code
  end

  # A source marked `url_bruten` is a known bad link: only its archive is
  # checked, and it does not fail the run.
  def test_marked_bad_link_checks_only_its_archive
    yaml = entry("bad", "/gone") + "  url_bruten: 2026-12-15\n" +
           entry("bad2", "/gone", archive: "/archive/missing") + "  url_bruten: 2026-12-15\n"
    code, out, = run_links(yaml)
    assert_match(/^Bad link\s+bad\s+marked bad 2026-12-15; archive checked/, out)
    assert_match(/^Archive missing\s+bad2/, out)
    refute_match(/^Gone {2,}/, out)
    assert_equal 1, code
    code, out, = run_links(entry("bad", "/gone") + "  url_bruten: 2026-12-15\n")
    assert_equal 0, code, out
  end

  def test_all_well_exits_zero
    code, out, = run_links(entry("ok", "/ok.pdf"))
    assert_equal 0, code, out
  end
end
