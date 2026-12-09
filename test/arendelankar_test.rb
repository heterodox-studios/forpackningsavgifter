# frozen_string_literal: true

require "minitest/autorun"
require_relative "../_plugins/arendelankar"

class ArendelankarTest < Minitest::Test
  NAMES = ["NV-26-047294", "M 6211-26", "KN2025/02333"].freeze

  def link(html, own = nil) = Arendelankar.link(html, NAMES, "", own)

  def test_known_number_is_linked
    assert_equal %(<p>Se <a class="arendelank" href="/referens/arenden/nv-26-047294/">NV-26-047294</a>.</p>),
                 link("<p>Se NV-26-047294.</p>")
  end

  def test_number_with_space_and_slash
    out = link("<p>M 6211-26 och KN2025/02333</p>")
    assert_includes out, %(href="/referens/arenden/m-6211-26/">M 6211-26</a>)
    assert_includes out, %(href="/referens/arenden/kn2025-02333/">KN2025/02333</a>)
  end

  def test_unknown_number_stays_plain
    assert_equal "<p>NV-25-052925</p>", link("<p>NV-25-052925</p>")
  end

  def test_not_inside_link_heading_or_summary
    html = %(<a href="/x/">NV-26-047294</a><h1>NV-26-047294</h1><summary>NV-26-047294</summary>)
    assert_equal html, link(html)
  end

  def test_not_part_of_longer_number
    assert_equal "<p>NV-26-0472940</p>", link("<p>NV-26-0472940</p>")
  end

  def test_not_on_own_page
    assert_equal "<p>NV-26-047294</p>", link("<p>NV-26-047294</p>", "NV-26-047294")
  end

  def test_inside_verbatim_extract
    out = link(%(<blockquote class="citat"><p>i ärende NV-26-047294</p></blockquote>))
    assert_includes out, %(<a class="arendelank")
  end
end
