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

  # The player cancelled something that was waiting or running: a sign-in
  # waiting for the browser, or copying worlds (operations.cancel).
  class CancelledError < Error
    def code = "cancelled"
  end

  # The worlds to copy changed since the player saw the plan, or a world
  # whose name is taken in the destination has no answer: ask again.
  class FolderConflictError < Error
    def code = "folder_conflict"
  end

  # The disk ran out of space while copying worlds. Nothing was changed.
  class DiskFullError < Error
    def code = "disk_full"
  end

  # Copying worlds failed for another reason (a file couldn't be read or
  # written). Nothing was changed.
  class CopyError < Error
    def code = "copy_failed"
  end
end
