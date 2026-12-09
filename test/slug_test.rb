# frozen_string_literal: true
#
# Tests for scripts/fulltext/slug.rb: an extract's id, made from where it sits
# in the document.
#
# Run: ruby test/slug_test.rb

require "minitest/autorun"
require_relative "../scripts/fulltext/slug"

class SlugTest < Minitest::Test
  def s(x) = UtdragSlug.from_sida(x)

  def test_provisions
    assert_equal "5-kap-6", s("5 kap. 6 §")
    assert_equal "2-kap-24-a", s("2 kap. 24 a §")
    assert_equal "7-kap-8-p", s("7 kap. 8 p §")
    assert_equal "paragraf-5", s("5 §")
    assert_equal "paragraf-6-7", s("6 och 7 §§")
    assert_equal "artikel-46-5", s("artikel 46.5")
    assert_equal "artikel-8a-4", s("artikel 8a.4")
    assert_equal "artikel-6-4-6-5", s("artikel 6.4–6.5")
    assert_equal "skal-1", s("skäl 1")
  end

  def test_pages
    assert_equal "s3", s("3")
    assert_equal "s3-4", s("3–4")
    assert_equal "s4", s("4 (14)")
    assert_equal "s4", s("4(11)")
  end

  def test_section_names
    assert_equal "avgifter", s("Avsnittet ”Avgifter”")
    assert_equal "sjatte-stycket", s("Sjätte stycket")
    assert s("Avsnittet ”Producenternas ersättning för förpackningsavgiften och mycket mer därtill”").split("-").size <= UtdragSlug::ORD
  end

  def test_repeats_in_a_file
    assert_equal %w[s3 s3b s3c 5-kap-6 5-kap-6-2], UtdragSlug.for_file(["3", "3", "3", "5 kap. 6 §", "5 kap. 6 §"])
    assert_equal %w[s3b], UtdragSlug.for_file(["3"], ["s3"])
  end

  def test_every_id_is_valid
    %w[5-kap-6 s3 s3b paragraf-5 artikel-46-5].each { |id| assert UtdragSlug.valid?(id), id }
    %w[u01 U1 5_kap -s3 s3-].each { |id| refute UtdragSlug.valid?(id), id }
  end
end
