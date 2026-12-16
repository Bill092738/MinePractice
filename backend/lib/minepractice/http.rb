# frozen_string_literal: true

require "json"
require "net/http"
require "uri"
require_relative "errors"
require_relative "version"

module MinePractice
  # A small HTTP client over Net::HTTP: timeouts, redirects, JSON, and streaming
  # downloads with resume. Failures are raised as HttpError / BadResponseError.
  #
  # With keep_alive: true it reuses one connection per host, which makes the
  # thousands of small asset downloads much faster. Such an instance must only be
  # used by one thread; the downloader gives each worker its own.
  class Http
    USER_AGENT = "MinePractice/#{VERSION}"
    MAX_REDIRECTS = 5

    def initialize(open_timeout: 10, read_timeout: 30, keep_alive: false)
      @open_timeout = open_timeout
      @read_timeout = read_timeout
      @keep_alive = keep_alive
      @connections = {}
    end

    # Returns the response body of a GET request as a String.
    def get(url)
      request(url, &:body)
    end

    # Returns the parsed JSON body of a GET request.
    def get_json(url)
      JSON.parse(get(url))
    rescue JSON::ParserError => e
      raise BadResponseError, "#{url} did not return valid JSON: #{e.message}"
    end

    # Streams the body of +url+ into +io+, a File opened for writing. With
    # +offset+ > 0, asks for the rest of the file only; if the server sends the
    # whole file instead, +io+ is emptied first. Yields the size of each chunk
    # written. Returns true if the download resumed at +offset+.
    def download(url, io, offset: 0)
      headers = offset.positive? ? { "Range" => "bytes=#{offset}-" } : {}
      request(url, headers) do |response|
        resumed = offset.positive? && response.is_a?(Net::HTTPPartialContent)
        unless resumed || offset.zero?
          io.rewind
          io.truncate(0)
        end
        response.read_body do |chunk|
          io.write(chunk)
          yield chunk.bytesize if block_given?
        end
        resumed
      end
    end

    # A response of any status, from #fetch. +headers+ has lower-case names.
    Response = Data.define(:status, :headers, :body) do
      def success? = (200..299).cover?(status)

      # The body as JSON, or nil if it isn't JSON.
      def json
        JSON.parse(body)
      rescue JSON::ParserError
        nil
      end
    end

    # Larger than any answer an API sends; a bigger body is refused.
    MAX_FETCH_BYTES = 8 * 1024 * 1024

    # Sends a request and returns its Response, whatever its status. GET
    # follows redirects; POST doesn't. +json+ is sent as application/json,
    # +form+ (a Hash) as application/x-www-form-urlencoded. Raises HttpError
    # if the server can't be reached, BadResponseError if the body is larger
    # than +max_bytes+.
    def fetch(url, method: :get, json: nil, form: nil, headers: {}, max_bytes: MAX_FETCH_BYTES,
              redirects_left: MAX_REDIRECTS)
      uri = URI(url)
      request = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri, { "User-Agent" => USER_AGENT,
                                                                                "Accept" => "application/json" }.merge(headers))
      if json
        request.content_type = "application/json"
        request.body = JSON.generate(json)
      elsif form
        request.set_form_data(form)
      end

      response = nil
      with_connection(uri) do |http|
        http.request(request) do |r|
          body = +"".b
          r.read_body do |chunk|
            body << chunk
            raise BadResponseError, "#{uri.host} sent more than #{max_bytes / 1024 / 1024} MB" if body.bytesize > max_bytes
          end
          response = Response.new(status: r.code.to_i, headers: r.each_header.to_h,
                                  body: body.force_encoding(Encoding::UTF_8))
          location = r["location"]
          if method == :get && r.is_a?(Net::HTTPRedirection) && location
            response = URI.join(uri, location).to_s
          end
        end
      end
      return response unless response.is_a?(String)
      raise HttpError, "too many redirects fetching #{url}" if redirects_left.zero?

      fetch(response, method: method, headers: headers, max_bytes: max_bytes, redirects_left: redirects_left - 1)
    end

    def close
      @connections.each_value { |http| http.finish if http.started? }
      @connections.clear
    end

    private

    # Performs a GET and returns what the block returns for the successful
    # response. The block runs while the body can still be streamed. Net::HTTP
    # always finishes reading the body afterwards, so a kept-alive connection
    # stays usable.
    def request(url, headers = {}, redirects_left: MAX_REDIRECTS, &block)
      uri = URI(url)
      get = Net::HTTP::Get.new(uri, { "User-Agent" => USER_AGENT }.merge(headers))
      outcome = nil
      with_connection(uri) do |http|
        http.request(get) do |response|
          outcome =
            if response.is_a?(Net::HTTPSuccess) then [:ok, block.call(response)]
            elsif response.is_a?(Net::HTTPRedirection) then [:redirect, URI.join(uri, response["location"]).to_s]
            else [:error, response.code]
            end
        end
      end

      kind, value = outcome
      case kind
      when :ok then value
      when :redirect
        raise HttpError, "too many redirects fetching #{url}" if redirects_left.zero?

        request(value, headers, redirects_left: redirects_left - 1, &block)
      else
        raise HttpError, "GET #{url} failed: HTTP #{value}"
      end
    end

    def with_connection(uri)
      if @keep_alive
        http = connection(uri)
        begin
          yield http
        rescue HttpError
          raise
        rescue StandardError
          # A kept-alive connection may have been closed by the server; drop it.
          @connections.delete([uri.host, uri.port])&.then { |h| h.finish if h.started? rescue nil }
          raise
        end
      else
        Net::HTTP.start(uri.host, uri.port, **options(uri)) { |http| yield http }
      end
    rescue SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError,
           Net::HTTPBadResponse, Zlib::Error => e
      raise HttpError, "could not reach #{uri.host}: #{e.message}"
    end

    def connection(uri)
      @connections[[uri.host, uri.port]] ||= Net::HTTP.start(uri.host, uri.port, **options(uri))
    end

    def options(uri)
      { use_ssl: uri.scheme == "https", open_timeout: @open_timeout, read_timeout: @read_timeout }
    end
  end
end
