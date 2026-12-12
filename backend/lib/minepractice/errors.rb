# frozen_string_literal: true

module MinePractice
  # Base class for errors the backend reports to its caller. Each subclass has a
  # stable +code+ that the UI can match on (see docs/PROTOCOL.md).
  class Error < StandardError
    def code
      "internal_error"
    end
  end

  # A request to a remote server failed: no connection, a timeout or a non-2xx status.
  class HttpError < Error
    def code
      "http_error"
    end
  end

  # A remote server answered with data we could not understand.
  class BadResponseError < Error
    def code
      "bad_response"
    end
  end

  # Something this platform can't do, e.g. Mojang publishes no Java runtime for it.
  class UnsupportedError < Error
    def code
      "unsupported"
    end
  end

  # The caller sent something invalid: an unknown method or bad parameters.
  class InvalidRequestError < Error
    def initialize(message, code: "invalid_request")
      super(message)
      @code = code
    end

    attr_reader :code
  end
end
