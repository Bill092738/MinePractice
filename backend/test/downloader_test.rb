# frozen_string_literal: true

require_relative "test_helper"

class DownloaderTest < Minitest::Test
  def test_downloads_and_verifies
    Dir.mktmpdir do |dir|
      bodies = { "https://x/a" => "alpha", "https://x/b" => "bravo" * 100 }
      downloads = bodies.map { |url, body| fake_download(url, File.join(dir, "sub", url[-1]), body) }
      reports = []
      make_downloader(FakeHttp.new(bodies)).fetch_all(downloads, progress: ->(p) { reports << p })

      assert_equal "alpha", File.read(File.join(dir, "sub", "a"))
      assert_equal 2, reports.last.files_done
      assert_equal reports.last.bytes_total, reports.last.bytes_done
      assert_empty Dir.glob(File.join(dir, "**", "*.part"))
    end
  end

  def test_skips_files_that_are_present
    Dir.mktmpdir do |dir|
      path = File.join(dir, "a")
      File.write(path, "alpha")
      http = FakeHttp.new
      make_downloader(http).fetch_all([fake_download("https://x/a", path, "alpha")])

      assert_empty http.requested
    end
  end

  def test_checksum_mismatch_fails_and_leaves_nothing
    Dir.mktmpdir do |dir|
      path = File.join(dir, "a")
      download = MinePractice::Download.new(url: "https://x/a", path: path, sha1: "0" * 40, size: 5)
      error = assert_raises(MinePractice::DownloadError) do
        make_downloader(FakeHttp.new("https://x/a" => "alpha")).fetch_all([download])
      end

      assert_match(/checksum mismatch/, error.message)
      refute File.exist?(path)
      refute File.exist?("#{path}.part")
    end
  end

  def test_retries_then_reports_every_failure
    Dir.mktmpdir do |dir|
      http = FakeHttp.new("https://x/a" => MinePractice::HttpError.new("offline"),
                          "https://x/b" => MinePractice::HttpError.new("offline"))
      downloads = %w[a b].map { |n| MinePractice::Download.new(url: "https://x/#{n}", path: File.join(dir, n)) }
      error = assert_raises(MinePractice::DownloadError) { make_downloader(http).fetch_all(downloads) }

      assert_match(/2 of 2 downloads failed/, error.message)
      assert_equal 4, http.requested.size, "each file is tried twice (retries: 1)"
    end
  end

  def test_resumes_a_partial_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "a")
      File.write("#{path}.part", "alp")
      make_downloader(FakeHttp.new("https://x/a" => "alpha")).fetch_all([fake_download("https://x/a", path, "alpha")])

      assert_equal "alpha", File.read(path)
    end
  end
end
