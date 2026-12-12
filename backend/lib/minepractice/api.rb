# frozen_string_literal: true

require_relative "errors"
require_relative "http"
require_relative "paths"
require_relative "version"
require_relative "version_manifest"

module MinePractice
  # The operations the backend offers. The CLI and the JSON-lines server both go
  # through here, so they always behave the same.
  #
  # Every method takes the request's params (a Hash with String keys) and a
  # context that can report progress, and returns a JSON-serializable value.
  class Api
    METHODS = {
      "hello" => :hello,
      "paths" => :paths,
      "versions.list" => :versions_list,
    }.freeze

    def initialize(http: Http.new, env: ENV)
      @http = http
      @env = env
    end

    def call(method, params = {}, context = NullContext)
      name = METHODS[method]
      raise InvalidRequestError.new("unknown method #{method.inspect}", code: "unknown_method") unless name
      raise InvalidRequestError, "params must be an object" unless params.is_a?(Hash)

      send(name, params, context)
    end

    def hello(_params, _context)
      { name: "minepractice", version: VERSION, protocol: PROTOCOL_VERSION }
    end

    def paths(_params, _context)
      { data_dir: Paths.data_dir(env: @env) }
    end

    # params: "type" => "release" | "snapshot" | "old_beta" | "old_alpha" (optional; all if absent)
    def versions_list(params, context)
      context.progress(stage: "fetching_manifest")
      VersionManifest.fetch(http: @http).to_h(type: params["type"])
    end

    # Used when nobody listens for progress, e.g. from the CLI.
    module NullContext
      def self.progress(**) = nil
    end
  end
end
