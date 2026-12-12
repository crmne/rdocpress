# frozen_string_literal: true

require "test_helper"
require "digest"
require "json"

# The theme's CSS, JavaScript, fonts and images are used as Jekyll VitePress
# releases them: script/sync-theme copies them and records their checksums.
# rdocpress's own changes belong in rdocpress.css and rdocpress.js.
class ThemeAssetsTest < Minitest::Test
  ASSETS = File.join(Rdocpress::ROOT, "assets")

  def test_the_theme_files_are_the_release_s_own
    manifest = JSON.parse(File.read(File.join(ASSETS, "theme.json")))
    manifest["files"].each do |file, checksum|
      assert_equal checksum, Digest::SHA256.file(File.join(ASSETS, file)).hexdigest,
                   "#{file} differs from Jekyll VitePress #{manifest['release']}: run script/sync-theme"
    end
  end

  def test_the_card_drawing_is_the_theme_s_own
    manifest = JSON.parse(File.read(File.join(ASSETS, "theme.json")))
    manifest.fetch("code").each do |file, checksum|
      assert_equal checksum, Digest::SHA256.file(File.join(Rdocpress::ROOT, file)).hexdigest,
                   "#{file} differs from Jekyll VitePress #{manifest['release']}: change it there and run script/sync-theme"
    end
  end
end
