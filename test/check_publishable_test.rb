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

  # Unless a test passes its own _data/dokument.yml, or stored: false, every
  # filed source in the fixture is given a private copy, so that tests about
  # other rules are not refused for want of one.
  def run_check(files, stored = true)
    files = files.dup
    if stored && !files.key?("_data/dokument.yml") && files["_data/sources.yml"]
      ids = files["_data/sources.yml"].split(/^(?=- id: )/).select { |b| b.include?("\n  filed: true\n") && !b.include?("\n  del_av:") }
                                       .map { |b| b[/\A- id: (\S+)/, 1] }
      files["_data/dokument.yml"] = ids.map { |id| "- key: #{id}/a.pdf\n  sha256: #{'c' * 64}\n  bytes: 1\n  source_id: #{id}\n  redacted: false\n  privat: true\n" }.join unless ids.empty?
    end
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

  TIMELINE_HEAD = "- id: handlingar\n  grupp: amne\n  namn: H\n"

  def timeline(spar, typ = "handling")
    "- date: 2026-01-01\n  matter: X\n  spar: [#{spar}]\n  typ: #{typ}\n  sv: Text.\n"
  end

  def test_unknown_track_fails
    ok, out = run_check("_data/spar.yml" => TIMELINE_HEAD, "_data/tidslinje.yml" => timeline("okand"))
    refute ok
    assert_match(/unknown spar 'okand'/, out)
  end

  def test_known_track_passes
    ok, out = run_check("_data/spar.yml" => TIMELINE_HEAD, "_data/tidslinje.yml" => timeline("handlingar"))
    assert ok, out
  end

  def test_track_groups
    ok, out = run_check("_data/spar.yml" => "- id: x\n  grupp: annat\n  namn: X\n")
    refute ok
    assert_match(/grupp 'annat'/, out)
    ok, out = run_check("_data/spar.yml" => "- id: x\n  grupp: avgift\n  namn: X\n")
    refute ok
    assert_match(/names no avgift section/, out)
    ok, out = run_check("_data/spar.yml" => "- id: x\n  grupp: avgift\n  namn: X\n  avgift: x\n")
    assert ok, out
  end

  def test_entry_without_track_fails
    ok, out = run_check("_data/spar.yml" => TIMELINE_HEAD, "_data/tidslinje.yml" => timeline(""))
    refute ok
    assert_match(/no spar/, out)
  end

  def test_timeline_out_of_date_order_fails
    two = timeline("handlingar").sub("2026-01-01", "2026-02-01") + timeline("handlingar")
    ok, out = run_check("_data/spar.yml" => TIMELINE_HEAD, "_data/tidslinje.yml" => two)
    refute ok
    assert_match(/keep the file in date order/, out)
  end

  def test_timeline_same_date_passes
    ok, out = run_check("_data/spar.yml" => TIMELINE_HEAD, "_data/tidslinje.yml" => timeline("handlingar") * 2)
    assert ok, out
  end

  def test_unknown_type_fails
    ok, out = run_check("_data/spar.yml" => TIMELINE_HEAD, "_data/tidslinje.yml" => timeline("handlingar", "brev"))
    refute ok
    assert_match(/typ 'brev'/, out)
  end

  # ---------------------------------------------------------------- extracts

  SOURCE = "- id: s1\n  title: T\n  publisher: P\n  terms: Fri\n  upphov: myndighet\n  omfattning: urval\n" \
           "  filed: true\n  matter: M 1-26\n  filed_on: 2026-01-01\n  sha256: #{'a' * 64}\n  hela_handlingen: Hos domstolen.\n"
  AMNEN = "- id: avgift\n  namn: Avgift\n"

  def extract(id, amne = "avgift", extra = "")
    "- id: #{id}\n  sida: \"1\"\n  sammanhang: S.\n  amnen: [#{amne}]\n  text: |-\n    Citat.\n#{extra}"
  end

  def reference(extracts, retired = "[]\n")
    { "_data/sources.yml" => SOURCE, "_data/amnen.yml" => AMNEN,
      "_data/utdrag/s1.yml" => extracts, "_data/utdrag-retired.yml" => retired }
  end

  def test_utan_utdrag_cannot_stand_beside_extracts
    files = reference(extract("s1"))
    files["_data/sources.yml"] = SOURCE.sub("- id: s1\n", "- id: s1\n  utan_utdrag: true\n")
    ok, out = run_check(files)
    refute ok
    assert_match(/'s1' has utan_utdrag but also extracts/, out)
  end

  def test_ersatt_av_must_name_a_source
    files = reference(extract("s1"))
    files["_data/sources.yml"] = SOURCE.sub("- id: s1\n", "- id: s1\n  ersatt_av: s9\n")
    ok, out = run_check(files)
    refute ok
    assert_match(/'s1' has ersatt_av 's9', which is not a source/, out)
    assert_match(/'s1' has ersatt_av but no wayback capture/, out)
  end

  # `url_bruten: <date>` marks the address as a bad link; it needs an address
  # to mark, and a real date.
  def test_url_bruten_needs_a_url_and_a_date
    files = reference(extract("s1"))
    files["_data/sources.yml"] = SOURCE.sub("- id: s1\n", "- id: s1\n  url_bruten: snart\n")
    ok, out = run_check(files)
    refute ok
    assert_match(/'s1' has url_bruten but no url/, out)
    assert_match(/'s1' has url_bruten "snart"; it must be a date/, out)
  end

  def test_utdrag_i_must_point_at_extracts
    files = reference(extract("s1"))
    files.delete("_data/utdrag/s1.yml")
    files["_data/sources.yml"] = SOURCE.sub("- id: s1\n", "- id: s1\n  utdrag_i: s9\n")
    ok, out = run_check(files)
    refute ok
    assert_match(/'s1' has utdrag_i 's9', which has no extracts/, out)
  end

  def test_utan_utdrag_takes_only_true
    files = reference(extract("s1"))
    files.delete("_data/utdrag/s1.yml")
    files["_data/sources.yml"] = SOURCE.sub("- id: s1\n", "- id: s1\n  utan_utdrag: ja\n")
    ok, out = run_check(files)
    refute ok
    assert_match(/'s1' has utan_utdrag: "ja"; the only value is true/, out)
    files["_data/sources.yml"] = SOURCE.sub("- id: s1\n", "- id: s1\n  utan_utdrag: true\n")
    ok, out = run_check(files)
    assert ok, out
  end

  def test_valid_extracts_pass
    ok, out = run_check(reference(extract("s1") + extract("s2", "avgift", "  relaterat: [s1]\n")))
    assert ok, out
  end

  def test_extract_file_for_unknown_source_fails
    files = reference(extract("s1"))
    files["_data/utdrag/okand.yml"] = files.delete("_data/utdrag/s1.yml")
    ok, out = run_check(files)
    refute ok
    assert_match(/no source 'okand'/, out)
  end

  def test_malformed_and_duplicate_ids_fail
    ok, out = run_check(reference(extract("u07") + extract("s1") + extract("s1")))
    refute ok
    assert_match(/'u07', not made from its place/, out)
    assert_match(/used 2 times/, out)
  end

  def test_unknown_topic_and_dangling_relation_fail
    ok, out = run_check(reference(extract("s1", "okant", "  relaterat: [s9]\n")))
    refute ok
    assert_match(/unknown amne 'okant'/, out)
    assert_match(/relaterat 's9'/, out)
  end

  def test_hanvisar_must_name_an_extract_and_have_a_text
    ok, out = run_check(reference(extract("s1") + extract("s2", "avgift", "  hanvisar:\n    - {till: \"s1#s1\", text: \"S1, s. 1\"}\n")))
    assert ok, out
    ok, out = run_check(reference(extract("s1", "avgift", "  hanvisar:\n    - {till: \"s1#s9\", text: \"X\"}\n    - {till: \"okand#s1\", text: \"X\"}\n    - {till: \"s1#s1\"}\n")))
    refute ok
    assert_match(/hanvisar 's1#s9' is not an extract/, out)
    assert_match(/hanvisar 'okand#s1' is not an extract/, out)
    assert_match(/hanvisar 's1#s1' has no text/, out)
  end

  MISSPELT = "Näringslivets Producentansvar AB"

  def misspelt_extract(extra = "")
    "- id: s1\n  sida: \"1\"\n  sammanhang: S.\n  amnen: [avgift]\n  text: |-\n    Enligt #{MISSPELT}.\n#{extra}"
  end

  def test_misspelt_name_in_quoted_text_needs_a_note
    ok, out = run_check(reference(misspelt_extract))
    refute ok
    assert_match(/add an anmarkning/, out)
  end

  def test_misspelt_name_in_quoted_text_with_a_note_passes
    ok, out = run_check(reference(misspelt_extract("  anmarkning: Namnet står så i källan.\n")))
    assert ok, out
  end

  def test_misspelt_name_outside_quoted_text_still_fails
    ok, out = run_check(reference(misspelt_extract("  anmarkning: Står #{MISSPELT} i källan.\n")))
    refute ok
    assert_match(/is not the organisation's name/, out)
  end

  def test_full_text_source_without_extracts_fails
    ok, out = run_check("_data/sources.yml" => SOURCE.sub("omfattning: urval", "omfattning: hel"), "_data/amnen.yml" => AMNEN)
    refute ok
    assert_match(/omfattning hel but has no extracts/, out)
  end

  def test_full_text_source_with_extracts_passes
    files = reference(extract("s1"))
    files["_data/sources.yml"] = SOURCE.sub("omfattning: urval", "omfattning: hel")
    ok, out = run_check(files)
    assert ok, out
  end

  # A thread split into messages: the thread is the file, each message a source.
  THREAD = SOURCE.sub("omfattning: urval", "omfattning: hel")

  def message(extra = "", drop = [])
    m = { "id" => "s1-01", "title" => "M", "publisher" => "P", "terms" => "Fri", "upphov" => "myndighet",
          "omfattning" => "hel", "fran" => "A", "till" => "B", "date" => "2026-01-02", "del_av" => "s1",
          "sidor" => "\"2–3\"", "nr" => "1" }
    drop.each { |k| m.delete(k) }
    "- " + m.map { |k, v| "#{k}: #{v}" }.join("\n  ") + "\n#{extra}"
  end

  def thread_files(msg)
    { "_data/sources.yml" => THREAD + msg, "_data/amnen.yml" => AMNEN, "_data/utdrag/s1-01.yml" => extract("s1") }
  end

  def test_thread_with_messages_passes
    ok, out = run_check(thread_files(message))
    assert ok, out
  end

  def test_message_without_sidor_fails
    ok, out = run_check(thread_files(message("", ["sidor"])))
    refute ok
    assert_match(/part of a thread but has no sidor/, out)
  end

  def test_message_with_own_checksum_fails
    ok, out = run_check(thread_files(message("  sha256: #{'d' * 64}\n")))
    refute ok
    assert_match(/may not have its own sha256/, out)
  end

  def test_message_of_unknown_thread_fails
    ok, out = run_check(thread_files(message.sub("del_av: s1", "del_av: okand")))
    refute ok
    assert_match(/unknown thread 'okand'/, out)
  end

  def test_split_thread_keeping_extracts_fails
    files = thread_files(message)
    files["_data/utdrag/s1.yml"] = extract("s1")
    ok, out = run_check(files)
    refute ok
    assert_match(/its extracts belong on the messages/, out)
  end

  def test_reusing_a_retired_id_fails
    ok, out = run_check(reference(extract("s1"), "- s1#s1\n"))
    refute ok
    assert_match(/retired but in use again/, out)
  end

  # A document neither online nor filed, held privately and available on
  # request: it must say so, carry a checksum and a date.
  ON_REQUEST = "- id: r1\n  title: T\n  publisher: Bolagsverket\n  terms: Fri\n  upphov: foretag\n  omfattning: urval\n" \
               "  on_request: true\n  date: 2026-05-22\n  sha256: #{'b' * 64}\n"

  def test_on_request_source_with_note_passes
    ok, out = run_check("_data/sources.yml" => ON_REQUEST + "  tillganglighet: Kan beställas.\n")
    assert ok, out
  end

  def test_on_request_source_without_note_fails
    ok, out = run_check("_data/sources.yml" => ON_REQUEST)
    refute ok
    assert_match(/on request but has no tillganglighet/, out)
  end

  def test_on_request_source_with_url_fails
    ok, out = run_check("_data/sources.yml" => ON_REQUEST + "  tillganglighet: Kan beställas.\n  url: https://example.invalid/\n")
    refute ok
    assert_match(/on request but has a url/, out)
  end

  # A public source without a Wayback capture is allowed when a copy is held
  # in a document store: that copy is the fallback, available on request.
  PUBLIC = "- id: p1\n  title: T\n  publisher: P\n  terms: Fri\n  upphov: foretag\n  omfattning: urval\n" \
           "  public: true\n  url: https://example.invalid/a.pdf\n  retrieved: 2026-12-04\n  sha256: #{'c' * 64}\n"
  COPY = "- key: p1/a.pdf\n  sha256: #{'c' * 64}\n  bytes: 1\n  source_id: p1\n  redacted: false\n  privat: true\n"

  def test_public_source_without_capture_or_copy_fails
    ok, out = run_check("_data/sources.yml" => PUBLIC)
    refute ok
    assert_match(/public but has neither a wayback capture nor an archived copy/, out)
  end

  def test_public_source_without_capture_but_with_copy_passes
    ok, out = run_check("_data/sources.yml" => PUBLIC, "_data/dokument.yml" => COPY)
    assert ok, out
  end

  # A statute with extracts says which wording they quote.
  def test_statute_extracts_need_lydelse
    src = "- id: f1\n  title: F\n  publisher: P\n  terms: Fri\n  upphov: lagstiftare\n  kind: förordning\n  omfattning: urval\n  public: false\n"
    ex = "- id: s1\n  sida: \"1 §\"\n  sammanhang: \"S.\"\n  amnen: [avgiftssattning]\n  text: |-\n    Text.\n"
    files = { "_data/sources.yml" => src, "_data/amnen.yml" => "- id: avgiftssattning\n  namn: A\n", "_data/utdrag/f1.yml" => ex }
    _, out = run_check(files)
    assert_match(/no `lydelse`/, out)
    _, out = run_check(files.merge("_data/sources.yml" => src + "  lydelse: \"t.o.m. SFS 2026:1\"\n"))
    refute_match(/no `lydelse`/, out)
  end

  # Every filed source has a stored copy, public or private.
  def test_filed_source_without_copy_fails
    filed = PUBLIC + "  filed: true\n  matter: \"X\"\n  filed_on: 2026-12-04\n"
    ok, out = run_check({ "_data/sources.yml" => filed }, false)
    refute ok
    assert_match(/'p1' is filed but has no copy in either document store/, out)
    ok, out = run_check("_data/sources.yml" => filed, "_data/dokument.yml" => COPY)
    refute_match(/no copy in either document store/, out)
  end

  # An e-mail thread is shown in date order: the first date in each extract's
  # sammanhang must not go backwards. An undated extract ("Samma e-post")
  # takes the date before it. Other kinds of source are not checked.
  def thread(kind, *dates)
    src = SOURCE.sub("  upphov: myndighet\n", "  upphov: myndighet\n  kind: #{kind}\n")
    ex = dates.each_with_index.map do |d, i|
      "- id: s#{i + 1}\n  sida: \"1\"\n  sammanhang: \"#{d}\"\n  amnen: [avgift]\n  text: |-\n    Citat.\n"
    end.join
    reference(ex).merge("_data/sources.yml" => src)
  end

  def test_thread_out_of_date_order_fails
    ok, out = run_check(thread("e-post", "Svar den 7 september 2026.", "Fråga den 28 augusti 2026."))
    refute ok
    assert_match(/s1\.yml#s2 is dated 2026-08-28, before 2026-09-07 above it/, out)
  end

  def test_thread_in_date_order_with_undated_extract_passes
    ok, out = run_check(thread("e-post", "Fråga den 28 augusti 2026.", "Samma e-post.", "Svar den 7 september 2026."))
    assert ok, out
  end

  def test_other_kinds_are_not_ordered
    ok, out = run_check(thread("beslut", "Beslut den 7 september 2026.", "Hänvisar till den 28 augusti 2026."))
    assert ok, out
  end

  # Every source says whether it is reproduced in full or in part.
  def test_source_without_omfattning_fails
    ok, out = run_check("_data/sources.yml" => SOURCE.sub("  omfattning: urval\n", ""))
    refute ok
    assert_match(/'s1' has omfattning '', not hel or urval/, out)
  end

  # An undated document says so in words, in place of a date.
  def test_datering_without_date_passes
    ok, out = run_check("_data/sources.yml" => SOURCE + "  datering: Odaterad (2019)\n")
    assert ok, out
  end

  def test_datering_with_date_fails
    ok, out = run_check("_data/sources.yml" => SOURCE + "  datering: Odaterad (2019)\n  date: 2019-05-01\n")
    refute ok
    assert_match(/'s1' has both date and datering/, out)
  end

  # A register extract may link each table row to a source, or give a status.
  def register(lankar)
    ex = "- id: s1\n  sida: \"1\"\n  sammanhang: S.\n  amnen: [avgift]\n  text: |-\n    Register.\n" \
         "  tabell:\n    - [Nr, Handling]\n    - [\"1\", A]\n    - [\"2\", B]\n  lankar: #{lankar}\n"
    reference(ex)
  end

  def test_register_links_pass
    ok, out = run_check(register("[s1, ej-begard]"))
    assert ok, out
  end

# utelamnad marks a row for one of our own filings that the topic rule leaves out.
def test_register_left_out_row_passes
  ok, out = run_check(register("[s1, utelamnad]"))
  assert ok, out
end

# A selection must be checkable: a source with no public copy, no url and not
# on request says where the whole document can be had.
def test_source_without_way_to_whole_document_fails
  ok, out = run_check(reference(extract("s1")).merge("_data/sources.yml" => SOURCE.sub("  hela_handlingen: Hos domstolen.\n", "")))
  refute ok
  assert_match(/'s1' cannot be downloaded here and is not online; add hela_handlingen/, out)
end

  def test_register_links_wrong_length_fail
    ok, out = run_check(register("[s1]"))
    refute ok
    assert_match(/lankar has 1 entries for 2 rows/, out)
  end

  def test_register_link_to_unknown_source_fails
    ok, out = run_check(register("[s1, okand]"))
    refute ok
    assert_match(/lankar 'okand' is neither a source nor one of/, out)
  end

  # begard:<id> marks a row asked for and not yet received; <id> is the request.
  REQUEST = "\n- id: b1\n  title: B\n  publisher: P\n  terms: Fri\n  upphov: egen\n  kind: begäran\n" \
            "  omfattning: urval\n  date: 2026-01-01\n  filed: true\n  matter: M 1-26\n  filed_on: 2026-01-01\n  sha256: #{'b' * 64}\n  hela_handlingen: Hos domstolen.\n"

  def test_register_requested_row_passes
    files = register("[s1, \"begard:b1\"]")
    files["_data/sources.yml"] += REQUEST
    files["_data/utdrag/b1.yml"] = extract("s1")
    ok, out = run_check(files)
    assert ok, out
  end

  def test_register_requested_row_must_name_a_request
    files = register("[\"begard:okand\", \"begard:s1\"]")
    files["_data/sources.yml"] += REQUEST
    ok, out = run_check(files)
    refute ok
    assert_match(/'begard:okand' names no source/, out)
    assert_match(/'begard:s1' names a source that is not a begäran/, out)
  end

  # Removing a committed id without retiring it fails; retiring it passes.
  def test_removed_id_must_be_retired
    Dir.mktmpdir do |dir|
      write = lambda do |files|
        files.each do |path, body|
          full = File.join(dir, path)
          FileUtils.mkdir_p(File.dirname(full))
          File.write(full, body)
        end
      end
      git = ->(*args) { Open3.capture2e("git", "-C", dir, *args) }
      git.call("init", "-q")
      git.call("config", "user.name", "Test")
      git.call("config", "user.email", "test@example.invalid")
      write.call(reference(extract("s1") + extract("s2")))
      write.call("_data/dokument.yml" => "- key: s1/a.pdf\n  sha256: #{'c' * 64}\n  bytes: 1\n  source_id: s1\n  redacted: false\n  privat: true\n")
      git.call("add", "-A")
      git.call("commit", "-q", "-m", "extracts")

      write.call("_data/utdrag/s1.yml" => extract("s1"))
      out, status = Open3.capture2e("ruby", SCRIPT, dir)
      refute status.success?
      assert_match(/'s1#s2' has disappeared/, out)

      write.call("_data/utdrag-retired.yml" => "- s1#s2\n")
      out, status = Open3.capture2e("ruby", SCRIPT, dir)
      assert status.success?, out
    end
  end

  def test_numbered_ids_from_before_the_slugs_are_not_required_to_stay
    Dir.mktmpdir do |dir|
      write = lambda do |files|
        files.each do |path, body|
          full = File.join(dir, path)
          FileUtils.mkdir_p(File.dirname(full))
          File.write(full, body)
        end
      end
      git = ->(*args) { Open3.capture2e("git", "-C", dir, *args) }
      git.call("init", "-q")
      git.call("config", "user.name", "Test")
      git.call("config", "user.email", "test@example.invalid")
      write.call(reference(extract("u01") + extract("u02")))
      write.call("_data/dokument.yml" => "- key: s1/a.pdf\n  sha256: #{'c' * 64}\n  bytes: 1\n  source_id: s1\n  redacted: false\n  privat: true\n")
      git.call("add", "-A")
      git.call("commit", "-q", "-m", "extracts")

      write.call("_data/utdrag/s1.yml" => extract("s1") + extract("s2"))
      out, status = Open3.capture2e("ruby", SCRIPT, dir)
      assert status.success?, out
    end
  end
  # ------------------------------------------------------- release status
  # s1 is the authority's letter stating the ground; s2 the document released
  # or withheld.

  def released(extra)
    "- id: s2\n  title: D\n  publisher: P\n  terms: Fri\n  upphov: myndighet\n#{extra}"
  end

  WITHHELD = "  utlamnande: inte-utlamnad\n  grund: \"30 kap. 23 § OSL\"\n  utlamnande_kalla: s1\n" \
             "  kand_genom: [s1]\n  date: 2026-01-01\n"
  MASKED = "  omfattning: urval\n  filed: true\n  matter: M 1-26\n  filed_on: 2026-01-01\n  sha256: #{'b' * 64}\n  hela_handlingen: Hos verket.\n" \
           "  utlamnande: maskad\n  grund: \"30 kap. 23 § OSL\"\n  utlamnande_kalla: s1\n"

  def release_files(extra)
    { "_data/sources.yml" => SOURCE + released(extra), "_data/amnen.yml" => AMNEN }
  end

  def test_withheld_document_passes
    ok, out = run_check(release_files(WITHHELD))
    assert ok, out
  end

  def test_masked_document_passes
    ok, out = run_check(release_files(MASKED))
    assert ok, out
  end

  def test_unknown_release_status_fails
    ok, out = run_check(release_files(MASKED.sub("utlamnande: maskad", "utlamnande: hemlig")))
    refute ok
    assert_match(/utlamnande 'hemlig'/, out)
  end

  def test_masked_without_ground_fails
    ok, out = run_check(release_files(MASKED.sub(/  grund:.*\n/, "")))
    refute ok
    assert_match(/no grund/, out)
  end

  def test_ground_from_unknown_letter_fails
    ok, out = run_check(release_files(MASKED.sub("utlamnande_kalla: s1", "utlamnande_kalla: okand")))
    refute ok
    assert_match(/utlamnande_kalla 'okand'/, out)
  end

  def test_withheld_without_evidence_fails
    ok, out = run_check(release_files(WITHHELD.sub(/  kand_genom:.*\n/, "")))
    refute ok
    assert_match(/no kand_genom/, out)
  end

  def test_withheld_with_unknown_evidence_fails
    ok, out = run_check(release_files(WITHHELD.sub("kand_genom: [s1]", "kand_genom: [okand]")))
    refute ok
    assert_match(/kand_genom names 'okand'/, out)
  end

  def test_withheld_with_checksum_fails
    ok, out = run_check(release_files(WITHHELD + "  sha256: #{'c' * 64}\n"))
    refute ok
    assert_match(/not released and may not have sha256/, out)
  end

  def test_withheld_with_extracts_fails
    files = release_files(WITHHELD)
    files["_data/utdrag/s2.yml"] = extract("s1")
    ok, out = run_check(files)
    refute ok
    assert_match(/not released but has extracts/, out)
  end
  # ------------------------------------------------- neutrality of /referens/

  def test_neutral_timeline_passes
    ok, out = run_check("_data/tidslinje.yml" => "- date: 2026-01-01\n  matter: \"—\"\n  typ: handling\n  sv: \"Naturvårdsverket fattar beslut.\"\n  sources: []\n")
    refute_match(/takes a position/, out)
  end

  def test_evaluative_word_in_timeline_fails
    ok, out = run_check("_data/tidslinje.yml" => "- date: 2026-01-01\n  matter: \"—\"\n  typ: handling\n  sv: \"Avgiften är orimlig.\"\n  sources: []\n")
    refute ok
    assert_match(/'orimlig' takes a position/, out)
  end

  def test_quoted_word_in_extract_context_passes
    ok, out = run_check("_data/utdrag/x.yml" => "- id: s1\n  sammanhang: \"Under rubriken ”Avgiften bör vara rimlig”.\"\n  text: T.\n")
    refute_match(/takes a position/, out)
  end

  def test_evaluative_word_on_reference_page_fails
    ok, out = run_check("referens/index.html" => "---\ntitle: R\n---\n<p>Handlingen är tyvärr ofullständig.</p>\n")
    refute ok
    assert_match(/'tyvärr' takes a position/, out)
  end

  def test_reference_page_linking_to_examples_fails
    ok, out = run_check("referens/x.html" => "---\ntitle: R\n---\n<p><a href=\"/exempel/\">Exempel</a></p>\n")
    refute ok
    assert_match(/links to \/exempel\//, out)
  end

  # ------------------------------------------------------- ärende summaries

  def test_matter_with_summary_passes
    ok, out = run_check("_data/sources.yml" => SOURCE, "_data/arenden.yml" => "- namn: M 1-26\n  beskrivning: B.\n")
    assert ok, out
  end

  def test_matter_without_summary_fails
    ok, out = run_check("_data/sources.yml" => SOURCE, "_data/arenden.yml" => "[]\n")
    refute ok
    assert_match(/ärende 'M 1-26' has no summary/, out)
  end

  def test_summary_of_unknown_matter_fails
    ok, out = run_check("_data/sources.yml" => SOURCE,
                        "_data/arenden.yml" => "- namn: M 1-26\n  beskrivning: B.\n- namn: M 2-26\n  beskrivning: B.\n")
    refute ok
    assert_match(/'M 2-26' is not an ärende/, out)
  end

  # Answers point at requests with besvarar, delsvar or kvitterar; /referens/begaranden/ is built from them.
  def answer(field, target, extra = "")
    "\n- id: a1\n  title: A\n  publisher: P\n  terms: Fri\n  upphov: myndighet\n  omfattning: urval\n" \
      "  #{field}: [#{target}]\n  date: 2026-01-02\n  filed: true\n  matter: M 1-26\n  filed_on: 2026-01-02\n" \
      "  sha256: #{'d' * 64}\n  hela_handlingen: Hos domstolen.\n#{extra}"
  end

  def requests(answer_entry)
    files = reference(extract("s1"))
    files["_data/sources.yml"] += REQUEST + answer_entry
    files
  end

  def test_answer_to_request_passes
    ok, out = run_check(requests(answer("besvarar", "b1")))
    assert ok, out
  end

  def test_answer_must_name_a_request
    ok, out = run_check(requests(answer("delsvar", "s1")))
    refute ok
    assert_match(/delsvar names 's1', which is not a request/, out)
  end

  def test_answer_cannot_predate_request
    ok, out = run_check(requests(answer("kvitterar", "b1").sub("filed_on: 2026-01-02", "filed_on: 2025-12-31")))
    refute ok
    assert_match(/was received 2025-12-31, before it/, out)
  end

  def test_own_source_cannot_answer
    ok, out = run_check(requests(answer("besvarar", "b1").sub("upphov: myndighet", "upphov: egen")))
    refute ok
    assert_match(/answers a request but is our own/, out)
  end

  def test_begar_only_on_own_sources
    files = reference(extract("s1"))
    files["_data/sources.yml"] = files["_data/sources.yml"].sub("upphov: myndighet\n", "upphov: myndighet\n  begar: true\n  date: 2026-01-01\n")
    ok, out = run_check(files)
    refute ok
    assert_match(/has begar but is not ours/, out)
  end
end
