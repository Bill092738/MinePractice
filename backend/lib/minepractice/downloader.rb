# frozen_string_literal: true

require "digest"
require "fileutils"
require_relative "download_source"
require_relative "errors"
require_relative "http"

module MinePractice
  class DownloadError < Error
    def code = "download_failed"
  end

  # One file to fetch. +sha1+, +sha256+, +sha512+ and +size+ are optional, but every
  # file from Mojang has a SHA-1 and a size, and they are checked when present.
  Download = Data.define(:url, :path, :sha1, :size, :sha256, :sha512) do
    def initialize(url:, path:, sha1: nil, size: nil, sha256: nil, sha512: nil)
      super
    end
  end

  # Fetches many files in parallel.
  #
  # - A file that already exists with the expected size is kept. That's cheap
  #   enough to check on every launch; hashes are verified for every file that
  #   is actually downloaded.
  # - Downloads go to "<path>.part" and are renamed when complete and verified,
  #   so a half-written file is never mistaken for a good one. An interrupted
  #   ".part" is resumed with an HTTP range request.
  # - A connection that ends early leaves a ".part" too, which the next try
  #   resumes. Large files can take several connections.
  # - Each file is tried +retries+ + 1 times, not counting tries that got at
  #   least RESUME_PROGRESS further. Failures are collected and raised
  #   together at the end, so one bad file doesn't hide the others.
  # - With a mirror as the +source+, the first try uses the mirror and later
  #   tries use the original URL. A partial file from the mirror is resumed
  #   from the original, which is fine: both serve the same, checked file.
  class Downloader
    # What +progress+ receives, at most every +progress_interval+ seconds and once at the end.
    Progress = Data.define(:files_done, :files_total, :bytes_done, :bytes_total)

    # A try that adds this many bytes to a file made progress.
    RESUME_PROGRESS = 1024 * 1024

    attr_reader :source

    def initialize(threads: 8, retries: 2, progress_interval: 0.25, http_factory: -> { Http.new(keep_alive: true) },
                   source: DownloadSource::MOJANG, cancelled: nil)
      @threads = threads
      @retries = retries
      @progress_interval = progress_interval
      @http_factory = http_factory
      @source = source
      @cancelled = cancelled
    end

    # A copy of this downloader that downloads from +source+.
    def with_source(source) = copy(source: source)

    # A copy of this downloader that stops, raising CancelledError, soon after
    # +cancelled+ (a callable) starts returning true.
    def with_cancel(cancelled) = copy(cancelled: cancelled)

    # Fetches every download that isn't already present. Calls +progress+ with a
    # Progress. Raises DownloadError if any file could not be fetched.
    def fetch_all(downloads, progress: nil)
      unique = downloads.uniq(&:path)
      missing = unique.reject { |d| present?(d) }
      state = State.new(files_total: missing.size, bytes_total: missing.sum { |d| d.size || 0 },
                        progress: progress, interval: @progress_interval)
      return state.finish if missing.empty?

      queue = Queue.new
      missing.each { |d| queue << d }
      queue.close
      errors = Queue.new

      workers = Array.new([@threads, missing.size].min) do
        Thread.new do
          http = @http_factory.call
          begin
            while !cancelled? && (download = queue.pop)
              fetch_with_retries(http, download, state, errors)
            end
          ensure
            http.close if http.respond_to?(:close)
          end
        end
      end
      workers.each(&:join)
      raise CancelledError, "The download was cancelled." if cancelled?

      state.finish

      failures = Array.new(errors.size) { errors.pop }
      return if failures.empty?

      shown = failures.first(3).map { |d, e| "#{File.basename(d.path)}: #{e.message}" }
      more = failures.size > 3 ? " (and #{failures.size - 3} more)" : ""
      raise DownloadError, "#{failures.size} of #{missing.size} downloads failed: #{shown.join('; ')}#{more}"
    end

    private

    def copy(**changes)
      Downloader.new(threads: @threads, retries: @retries, progress_interval: @progress_interval,
                     http_factory: @http_factory, source: @source, cancelled: @cancelled, **changes)
    end

    def cancelled? = @cancelled ? @cancelled.call : false

    def present?(download)
      File.file?(download.path) && (download.size.nil? || File.size(download.path) == download.size)
    end

    def fetch_with_retries(http, download, state, errors)
      urls = @source.candidates(download.url)
      attempts = 0
      failures = 0
      begin
        attempts += 1
        before = part_size(download)
        fetch(http, download, urls[[attempts, urls.size].min - 1], state)
        state.file_done
      rescue CancelledError
        nil # fetch_all raises it once every worker has stopped
      rescue Error, SystemCallError, IOError => e
        failures += 1 if part_size(download) < before + RESUME_PROGRESS
        retry if failures <= @retries

        errors << [download, e]
      end
    end

    def part_size(download)
      part = "#{download.path}.part"
      File.file?(part) ? File.size(part) : 0
    end

    def fetch(http, download, url, state)
      FileUtils.mkdir_p(File.dirname(download.path))
      part = "#{download.path}.part"
      offset = File.file?(part) ? File.size(part) : 0
      offset = 0 if download.size && offset >= download.size

      # Count bytes as they arrive; if this attempt fails, take them back out so
      # the retry doesn't count them twice.
      counted = 0
      count = lambda do |n|
        counted += n
        state.bytes(n)
        raise CancelledError, "The download was cancelled." if cancelled?
      end
      count.call(offset)
      File.open(part, offset.positive? ? "ab" : "wb") do |io|
        resumed = http.download(url, io, offset: offset) { |n| count.call(n) }
        count.call(-offset) if offset.positive? && !resumed
      end

      verify(download, part)
      File.rename(part, download.path)
    rescue StandardError
      state.bytes(-counted) if counted
      raise
    end

    def verify(download, part)
      if download.size && File.size(part) != download.size
        actual = File.size(part)
        File.delete(part) if actual > download.size # a shorter one is resumed
        raise DownloadError, "expected #{download.size} bytes, got #{actual}"
      end
      { download.sha1 => Digest::SHA1, download.sha256 => Digest::SHA256,
        download.sha512 => Digest::SHA512 }.each do |expected, digest|
        next unless expected

        actual = digest.file(part).hexdigest
        next if actual == expected

        File.delete(part)
        raise DownloadError, "checksum mismatch (expected #{expected}, got #{actual})"
      end
    end

    # Shared counters, updated from the worker threads.
    class State
      def initialize(files_total:, bytes_total:, progress:, interval:)
        @files_total = files_total
        @bytes_total = bytes_total
        @files_done = 0
        @bytes_done = 0
        @progress = progress
        @interval = interval
        @last_report = nil
        @lock = Mutex.new
      end

      def bytes(count)
        @lock.synchronize { @bytes_done += count }
        report
      end

      def file_done
        @lock.synchronize { @files_done += 1 }
        report
      end

      def finish
        report(force: true)
        nil
      end

      private

      def report(force: false)
        return unless @progress

        snapshot = @lock.synchronize do
          now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          next if !force && @last_report && now - @last_report < @interval

          @last_report = now
          Progress.new(files_done: @files_done, files_total: @files_total,
                       bytes_done: @bytes_done.clamp(0, nil), bytes_total: @bytes_total)
        end
        @progress.call(snapshot) if snapshot
      end
    end
  end
end
