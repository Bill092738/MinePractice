# frozen_string_literal: true

module MinePractice
  VERSION = "0.5.1"

  # The JSON-lines protocol's version (see docs/PROTOCOL.md): the major part,
  # bumped when a change breaks the other side, and the minor part, bumped
  # for additions (and back to 0 with the major part).
  PROTOCOL_VERSION = 2
  PROTOCOL_MINOR = 1
  # The oldest major version this backend still serves.
  PROTOCOL_OLDEST = 2
end
