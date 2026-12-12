# frozen_string_literal: true

require "json"
require "net/http"
require "uri"
require_relative "errors"
require_relative "version"

module MinePractice
  # A small HTTP client over Net::HTTP: timeouts, redirects and JSON parsing,
  # with failures raised as HttpError / BadResponseError.
  class Http
    USER_AGENT = "MinePractice/#{VERSION}"
    MAX_REDIRECTS = 5

    def initialize(open_timeout: 10, read_timeout: 30)
      @open_timeout = open_timeout
      @read_timeout = read_timeout
    end

    # Returns the response body of a GET request as a String.
    def get(url, redirects_left: MAX_REDIRECTS)
      uri = URI(url)
      response = request(uri)
      case response
      when Net::HTTPSuccess
        response.body
      when Net::HTTPRedirection
        raise HttpError, "too many redirects fetching #{url}" if redirects_left.zero?

        get(URI.join(uri, response["location"]).to_s, redirects_left: redirects_left - 1)
      else
        raise HttpError, "GET #{url} failed: HTTP #{response.code}"
      end
    end

    # Returns the parsed JSON body of a GET request.
    def get_json(url)
      JSON.parse(get(url))
    rescue JSON::ParserError => e
      raise BadResponseError, "#{url} did not return valid JSON: #{e.message}"
    end

    private

    def request(uri)
      Net::HTTP.start(uri.host, uri.port,
                      use_ssl: uri.scheme == "https",
                      open_timeout: @open_timeout,
                      read_timeout: @read_timeout) do |http|
        http.request(Net::HTTP::Get.new(uri, "User-Agent" => USER_AGENT))
      end
    rescue SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError => e
      raise HttpError, "could not reach #{uri.host}: #{e.message}"
    end
  end
end
