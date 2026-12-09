source "https://rubygems.org"

# Jekyll 4 rather than the `github-pages` gem: the classic GitHub Pages build
# cannot run scripts/check_publishable.rb or the generators in _plugins/, and
# the check is what keeps unfiled material off the site. So the site builds in
# GitHub Actions instead. See .github/workflows/build.yml.
gem "jekyll", "~> 4.3"

group :jekyll_plugins do
  gem "jekyll-sitemap", "~> 1.4"
end

gem "webrick", "~> 1.8"          # not in the Ruby 3 standard library; `jekyll serve` needs it
gem "csv", "~> 3.3"              # gemified out of the standard library in Ruby 3.4
gem "base64", "~> 0.2"
gem "bigdecimal", "~> 3.1"       # gemified out of the standard library in Ruby 3.4

group :test do
  gem "minitest", "~> 6.0"       # a bundled gem since Ruby 3.4, so Bundler needs it named for the tests
end
