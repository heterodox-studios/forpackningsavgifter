# frozen_string_literal: true
#
# Tests for scripts/check_publishable.rb. Each test builds a minimal site in a
# temporary directory and runs the check against it, so no fixture containing
# a forbidden marker is ever committed.
#
# Run: ruby test/check_publishable_test.rb

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "open3"

class CheckPublishableTest < Minitest::Test
  SCRIPT = File.expand_path("../scripts/check_publishable.rb", __dir__)

  def run_check(files)
    Dir.mktmpdir do |dir|
      files.each do |path, body|
        full = File.join(dir, path)
        FileUtils.mkdir_p(File.dirname(full))
        File.write(full, body)
      end
      out, status = Open3.capture2e("ruby", SCRIPT, dir)
      [status.success?, out]
    end
  end

  def page(front) = "---\n#{front}\n---\nText.\n"

  def test_clean_site_passes
    ok, out = run_check("index.md" => page("title: Start"))
    assert ok, out
  end

  def test_analysis_page_without_kind_fails
    ok, out = run_check("analys/per-kilo.md" => page("title: X"))
    refute ok
    assert_match(/not `kind: analys`/, out)
  end

  def test_analysis_permalink_without_kind_fails
    ok, out = run_check("x.md" => page("title: X\npermalink: /analys/x/"))
    refute ok
    assert_match(/not `kind: analys`/, out)
  end

  def test_analysis_page_with_kind_passes
    ok, out = run_check("analys/per-kilo.md" => page("title: X\nkind: analys"))
    assert ok, out
  end

  def test_unknown_kind_fails
    ok, out = run_check("x.md" => page("title: X\nkind: opinion"))
    refute ok
    assert_match(/kind 'opinion'/, out)
  end

  def test_switched_off_page_fails
    ok, = run_check("x.md" => page("title: X\npublished: #{'fal' + 'se'}"))
    refute ok
  end
end
