// mp-helper: native D helper speaking the MinePractice JSON-lines protocol
// (docs/PROTOCOL.md). Skeleton only — see docs/D-HELPERS.md.
//
// One JSON object per line on stdin/stdout; diagnostics go to stderr.
// Exits when stdin closes, like `mp serve`.
module app;

import std.json;
import std.stdio;

import minepractice.serverping;
import minepractice.verify;
import minepractice.nbt;

int main()
{
    // Always the first message, same shape as the Ruby backend.
    writeln(`{"event":"ready","data":{"name":"mp-helper","protocol":2}}`);
    stdout.flush();

    foreach (line; stdin.byLineCopy)
    {
        if (line.length == 0)
            continue;
        handle(line);
        stdout.flush();
    }
    return 0;
}

private void handle(string line)
{
    JSONValue req;
    try
        req = parseJSON(line);
    catch (Exception e)
    {
        writeln(`{"id":null,"error":{"code":"parse_error","message":"invalid JSON"}}`);
        return;
    }

    auto id = ("id" in req) ? req["id"] : JSONValue(null);
    auto method = ("method" in req) ? req["method"].str : "";
    auto params = ("params" in req) ? req["params"] : parseJSON("{}");

    try
    {
        JSONValue result;
        switch (method)
        {
        case "hello":
            result = parseJSON(`{"name":"mp-helper","protocol":2}`);
            break;
        case "server.ping":
            result = serverPing(params);
            break;
        case "world.info":
            result = worldInfo(params);
            break;
        case "verify.files":
            result = verifyFiles(params);
            break;
        default:
            writeError(id, "unknown_method", "no such method: " ~ method);
            return;
        }
        JSONValue answer;
        answer["id"] = id;
        answer["result"] = result;
        writeln(answer.toString());
    }
    catch (HelperException e)
    {
        writeError(id, e.code, e.msg);
    }
    catch (Exception e)
    {
        stderr.writeln("mp-helper: ", e);
        writeError(id, "internal_error", e.msg);
    }
}

private void writeError(JSONValue id, string code, string message)
{
    JSONValue answer;
    answer["id"] = id;
    answer["error"] = ["code": JSONValue(code), "message": JSONValue(message)];
    writeln(answer.toString());
}

/// Error with a protocol error code (docs/PROTOCOL.md).
class HelperException : Exception
{
    string code;
    this(string code, string message)
    {
        super(message);
        this.code = code;
    }
}

// TODO: requests currently run one at a time. The Ruby backend runs them
// concurrently; if a long-lived method (verify.files on a big instance)
// lands here, dispatch to std.parallelism taskPool and guard stdout writes
// with a mutex.
