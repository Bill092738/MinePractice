# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "minitest/autorun"
require "stringio"
require "tmpdir"
require "zlib"
require_relative "../lib/minepractice"

FIXTURES = File.expand_path("fixtures", __dir__)

def fixture_json(name)
  JSON.parse(File.read(File.join(FIXTURES, name)))
end

def fixture_version(id)
  MinePractice::VersionDetails.new(fixture_json("versions/#{id}.json"))
end

LINUX = MinePractice::Platform.new(os: "linux", arch: "x86_64", os_version: "6.8.0")
WINDOWS = MinePractice::Platform.new(os: "windows", arch: "x86_64", os_version: "10.0")
MACOS_ARM = MinePractice::Platform.new(os: "osx", arch: "arm64", os_version: "23.0.0")

# Stands in for MinePractice::Http so tests never touch the network. Responses
# are keyed by URL: a Hash/Array is served as JSON, a String as a file body, an
# Exception is raised. Thread-safe, so the downloader's workers can share it.
#
# #fetch (any method and status) also takes keys like "POST <url>", a
# FakeHttp::Reply for other statuses and headers, and a Proc, called with
# the request's JSON or form body, that returns any of these.
class FakeHttp
  Reply = Struct.new(:status, :body, :headers) do
    def initialize(status, body = "", headers = {}) = super
  end

  def initialize(responses = {})
    @responses = responses
    @requested = []
    @sent = []
    @lock = Mutex.new
  end

  def requested = @lock.synchronize { @requested.dup }

  # [method, url, body, headers] of every #fetch, in order.
  def sent = @lock.synchronize { @sent.dup }

  def fetch(url, method: :get, json: nil, form: nil, headers: {}, max_bytes: nil)
    body = json || form
    key = method == :get ? url : "#{method.to_s.upcase} #{url}"
    @lock.synchronize { @sent << [method, url, body, headers] }
    response = respond(key)
    response = response.call(body) if response.is_a?(Proc)
    raise response if response.is_a?(Exception)

    reply = case response
            when Reply then response
            when String then Reply.new(200, response)
            else Reply.new(200, JSON.generate(response))
            end
    text = reply.body.is_a?(String) ? reply.body : JSON.generate(reply.body)
    raise MinePractice::BadResponseError, "too large" if max_bytes && text.bytesize > max_bytes

    MinePractice::Http::Response.new(status: reply.status, headers: reply.headers, body: text)
  end

  def get_json(url)
    response = respond(url)
    response.is_a?(String) ? JSON.parse(response) : response
  end

  def get(url)
    response = respond(url)
    response.is_a?(String) ? response : JSON.generate(response)
  end

  def download(url, io, offset: 0)
    body = get(url)
    io.write(body.byteslice(offset..) || "")
    yield body.bytesize - offset if block_given?
    offset.positive?
  end

  private

  def respond(url)
    @lock.synchronize { @requested << url }
    response = @responses.fetch(url) { raise MinePractice::HttpError, "no fake response for #{url}" }
    raise response if response.is_a?(Exception)

    response
  end
end

# A Download for a String body served by a FakeHttp, with the right size and hash.
def fake_download(url, path, body)
  MinePractice::Download.new(url: url, path: path, sha1: Digest::SHA1.hexdigest(body), size: body.bytesize)
end

def make_downloader(http)
  MinePractice::Downloader.new(threads: 4, retries: 1, http_factory: -> { http })
end

# Writes PNG images, for skins. The block gives each pixel's [r, g, b, a].
module TestPng
  module_function

  def rgba(width, height)
    rows = (0...height).map { |y| "\x00".b + (0...width).map { |x| yield(x, y).pack("C4") }.join }
    "\x89PNG\r\n\x1A\n".b + chunk("IHDR", [width, height, 8, 6, 0, 0, 0].pack("NNCCCCC")) +
      chunk("IDAT", Zlib::Deflate.deflate(rows.join)) + chunk("IEND", "")
  end

  def chunk(type, data)
    [data.bytesize].pack("N") + type.b + data.b + [Zlib.crc32(type + data)].pack("N")
  end
end

# A data dir that's removed when the tests finish.
def temp_data_dir
  dir = Dir.mktmpdir("mp-test")
  Minitest.after_run { FileUtils.rm_rf(dir) }
  dir
end

def fake_api(responses = { MinePractice::VersionManifest::URL => fixture_json("version_manifest_v2.json") },
             dir: temp_data_dir)
  MinePractice::Api.new(http: FakeHttp.new(responses), env: { "MINEPRACTICE_HOME" => dir })
end
