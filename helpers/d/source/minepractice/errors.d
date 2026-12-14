// Errors with a protocol error code, reported to the backend as
// {"error": {"code": ..., "message": ...}}. See helpers/d/README.md.
module minepractice.errors;

/// Error codes the helper reports. The backend passes them on to the UI, so
/// they are documented in docs/PROTOCOL.md.
enum ErrorCode : string
{
    invalidRequest = "invalid_request",
    unknownMethod = "unknown_method",
    parseError = "parse_error",
    serverUnreachable = "server_unreachable",
    badResponse = "bad_response",
    badFile = "bad_file",
    internalError = "internal_error",
}

/// Something went wrong in a way the caller should hear about, with a stable code.
class HelperException : Exception
{
    string code;

    this(string code, string message, string file = __FILE__, size_t line = __LINE__) pure nothrow @safe
    {
        super(message, file, line);
        this.code = code;
    }
}
