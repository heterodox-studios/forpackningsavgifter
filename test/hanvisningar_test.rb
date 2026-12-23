# frozen_string_literal: true
#
# Tests for _plugins/hanvisningar.rb: which references in an extract's text
# are resolved to documents on the site, and which are left alone.
#
# Run: ruby test/hanvisningar_test.rb

require "minitest/autorun"
require_relative "../_plugins/hanvisningar"

class HanvisningarTest < Minitest::Test
  SOURCES = [
    { "id" => "forordning-2022-1274", "upphov" => "lagstiftare", "title" => "Förordning (2022:1274) om producentansvar för förpackningar" },
    { "id" => "miljobalken-1998-808", "upphov" => "lagstiftare", "title" => "Miljöbalk (1998:808)" },
    { "id" => "forvaltningslagen-2017-900", "upphov" => "lagstiftare", "title" => "Förvaltningslag (2017:900)" },
    { "id" => "avfallsdirektivet-2008-98", "upphov" => "eu", "title" => "Europaparlamentets och rådets direktiv 2008/98/EG om avfall" },
    { "id" => "nfs-2022-11", "upphov" => "lagstiftare", "kind" => "föreskrift", "title" => "Naturvårdsverkets föreskrifter (NFS 2022:11) om förpackningsavgifter" },
    { "id" => "nv-beslut", "upphov" => "myndighet", "title" => "Beslut" },
  ].freeze
  LAG = [{ "id" => "5-kap-5", "sida" => "5 kap. 5 §", "text" => "x" }, { "id" => "5-kap-6", "sida" => "5 kap. 6 §", "text" => "y" },
         { "id" => "4-kap-1", "sida" => "4 kap. 1 §", "text" => "z" }].freeze
  ART = [{ "id" => "artikel-8a-1", "sida" => "artikel 8a.1", "text" => "x" }].freeze

  def links(text, sid: "nv-beslut", arenden: [])
    ut = { "forordning-2022-1274" => LAG, "avfallsdirektivet-2008-98" => ART, "nfs-2022-11" => [{ "id" => "paragraf-4", "sida" => "4 §", "text" => "x" }] }
    ut[sid] = (ut[sid] || []) + [{ "id" => "s1", "text" => text }]
    l, m = Hanvisningar.resolve(SOURCES, ut, arenden)
    [(l[sid] || {})["s1"] || [], m]
  end

  def test_paragraph_with_act_after_it_links_to_its_extract
    l, = links("enligt 5 kap. 6 § förordningen (2022:1274) ska")
    assert_equal [["5 kap. 6 § (2022:1274)", "/referens/forordning-2022-1274/#5-kap-6"]], l.map { |x| [x["label"], x["url"]] }
  end

  def test_act_by_name
    l, = links("i enlighet med 5 kap. 6 § förpackningsförordningen.")
    assert_equal "/referens/forordning-2022-1274/#5-kap-6", l.first["url"]
  end

  def test_list_of_paragraphs_links_each
    l, = links("förenliga med 5 kap. 5 och 6 §§ förordningen (2022:1274).")
    assert_equal %w[#5-kap-5 #5-kap-6], l.map { |x| x["url"][/#.+/] }
  end

  def test_paragraph_without_named_act_outside_an_act_is_not_linked
    l, = links("se 5 kap. 6 § ovan.")
    assert_empty l
  end

  def test_paragraph_inside_an_act_refers_to_the_same_act
    l, = links("enligt 4 kap. 1 § ska", sid: "forordning-2022-1274")
    assert_equal [["4 kap. 1 §", "/referens/forordning-2022-1274/#4-kap-1"]], l.map { |x| [x["label"], x["url"]] }
  end

  def test_paragraph_of_act_without_extract_links_to_the_act
    l, = links("Det får överklagas (16 kap. 12 § miljöbalken).")
    assert_equal "/referens/miljobalken-1998-808/", l.first["url"]
  end

  def test_act_without_chapters
    l, = links("enligt 23 § förvaltningslagen.")
    assert_equal "/referens/forvaltningslagen-2017-900/", l.first["url"]
  end

  def test_eu_article_and_label
    l, = links("minimikraven i artikel 8a.1 i direktiv 2008/98/EG.")
    assert_equal ["artikel 8a.1 direktiv 2008/98/EG", "/referens/avfallsdirektivet-2008-98/#artikel-8a-1"], [l.first["label"], l.first["url"]]
  end

  def test_nfs_and_whole_document_dropped_when_extract_linked
    l, = links("föreskrifterna NFS 2022:11, se 4 § NFS 2022:11.")
    assert_equal ["/referens/nfs-2022-11/#paragraf-4"], l.map { |x| x["url"] }
  end

  def test_matter_by_diarienummer
    l, = links("i ärende NV-26-047294 beslutade", arenden: [{ "namn" => "NV-26-047294" }])
    assert_equal "/referens/arenden/nv-26-047294/", l.first["url"]
  end

  def test_amendment_note_is_not_a_citation
    l, m = links("ska betala avgift. Förordning (2022:1302).", sid: "forordning-2022-1274")
    assert_empty l
    refute m.key?("2022:1302")
  end

  def test_uncited_document_goes_to_the_missing_list
    _, m = links("enligt offentlighets- och sekretesslagen (2009:400)")
    assert_includes m.keys, "2009:400"
  end

  def test_no_link_to_itself
    l, = links("enligt 5 kap. 5 §", sid: "forordning-2022-1274")
    assert_equal ["/referens/forordning-2022-1274/#5-kap-5"], l.map { |x| x["url"] }
  end

  BILAGOR = [
    { "id" => "skrift", "upphov" => "egen", "matter" => "M 1-26", "title" => "Skrift" },
    { "id" => "taxa", "upphov" => "foretag", "matter" => "M 1-26", "bilaga" => "F", "title" => "Taxa" },
    { "id" => "avtal", "upphov" => "foretag", "matter" => "M 1-26", "bilaga" => "O", "title" => "Avtal" },
    { "id" => "villkor", "upphov" => "foretag", "matter" => "M 1-26", "bilaga" => "O", "title" => "Villkor" },
    { "id" => "nv-beslut-x", "upphov" => "myndighet", "matter" => "NV-1", "bilaga" => "B", "bilaga_i" => "M 1-26", "title" => "Beslut" },
    { "id" => "annat", "upphov" => "foretag", "matter" => "NV-1", "title" => "Annat" },
  ].freeze

  def bilaga_links(sid, text)
    l, = Hanvisningar.resolve(BILAGOR, { sid => [{ "id" => "s1", "text" => text }] }, [])
    ((l[sid] || {})["s1"] || []).map { |x| [x["label"], x["url"]] }
  end

  def test_bilaga_in_the_same_matter
    assert_equal [["Bilaga F", "/referens/taxa/"]], bilaga_links("skrift", "se bilaga F")
  end

  def test_bilaga_given_in_from_another_matter
    assert_equal [["Bilaga B", "/referens/nv-beslut-x/"]], bilaga_links("skrift", "beslutet (bilaga B)")
  end

  def test_bilaga_of_two_documents_links_both
    assert_equal %w[/referens/avtal/ /referens/villkor/], bilaga_links("skrift", "bilaga O").map(&:last)
  end

  def test_bilaga_in_another_matter_is_left_alone
    assert_equal [], bilaga_links("annat", "se bilaga F")
  end

  def test_diarienummer_without_a_page_links_to_its_register
    src = [{ "id" => "db", "upphov" => "myndighet", "kind" => "dagboksblad", "title" => "Dagboksblad M2021/02118 (numera KN2023/01167)" },
           { "id" => "brev", "upphov" => "myndighet", "title" => "Brev" }]
    l, = Hanvisningar.resolve(src, { "brev" => [{ "id" => "s1", "text" => "i ärende KN2023/01167" }] }, [])
    assert_equal [["KN2023/01167", "/referens/db/"]], l["brev"]["s1"].map { |x| [x["label"], x["url"]] }
  end

  DOMAR = [
    { "id" => "hfd-2018-ref-8", "upphov" => "domstol", "kind" => "dom", "title" => "HFD 2018 ref. 8, dom den 23 februari 2018" },
    { "id" => "ra-1991-ref-50", "upphov" => "domstol", "kind" => "dom", "title" => "RÅ 1991 ref. 50, dom den 7 juni 1991" },
    { "id" => "mod-2009-16", "upphov" => "domstol", "kind" => "dom", "title" => "MÖD 2009:16, dom" },
    { "id" => "brev", "upphov" => "myndighet", "title" => "Brev" },
  ].freeze

  def dom_links(sid, extract)
    ut = { "hfd-2018-ref-8" => [{ "id" => "hjalpa", "sida" => "3", "text" => "x" }] }
    ut[sid] = [{ "id" => "s1", "text" => "x" }.merge(extract)]
    l, m = Hanvisningar.resolve(DOMAR, ut, [])
    [((l[sid] || {})["s1"] || []).map { |x| [x["label"], x["url"]] }, m]
  end

  def test_rulings_cited_by_their_reference
    l, = dom_links("brev", "text" => "(jfr. RÅ 1991 ref. 50 och HFD 2018 ref. 8) samt MÖD 2009:16")
    assert_equal [["RÅ 1991 ref. 50", "/referens/ra-1991-ref-50/"], ["HFD 2018 ref. 8", "/referens/hfd-2018-ref-8/"],
                  ["MÖD 2009:16", "/referens/mod-2009-16/"]], l
  end

  def test_ruling_not_on_the_site_is_listed_as_missing
    l, m = dom_links("brev", "text" => "se HFD 2015 ref. 1")
    assert_equal [], l
    assert_equal ["brev#s1"], m["HFD 2015 ref. 1"]
  end

  def test_ruling_does_not_link_to_itself
    l, = dom_links("ra-1991-ref-50", "text" => "RÅ 1991 ref. 50")
    assert_equal [], l
  end

  def test_hand_picked_extract_replaces_the_link_to_the_whole_ruling
    l, = dom_links("brev", "text" => "RÅ 1991 ref. 50 och HFD 2018 ref. 8",
                           "hanvisar" => [{ "till" => "hfd-2018-ref-8#hjalpa", "text" => "HFD 2018 ref. 8, s. 3" }])
    assert_equal [["RÅ 1991 ref. 50", "/referens/ra-1991-ref-50/"], ["HFD 2018 ref. 8, s. 3", "/referens/hfd-2018-ref-8/#hjalpa"]], l
  end
end
