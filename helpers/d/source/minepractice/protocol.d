// The helper's side of its JSON-lines protocol with the backend: one request
// per line in, one answer per line out, shaped like the backend's own
// protocol (docs/PROTOCOL.md). See helpers/d/README.md for the methods.
module minepractice.protocol;

import std.json;

import minepractice.errors;
import minepractice.version_ : VERSION;

/// The first line the helper writes.
string readyLine()
{
    return JSONValue(["event": JSONValue("ready"), "data": hello()]).toString();
}

JSONValue hello()
{
    return JSONValue(["name": JSONValue("mp-helper"), "version": JSONValue(VERSION)]);
}

/// Answers one request line. Never throws: every failure is an error answer.
string handleLine(string line) nothrow
{
    try
        return answer(line).toString();
    catch (Exception e)
    {
        // Only reached if an answer couldn't even be built.
        return `{"id":null,"error":{"code":"internal_error","message":"could not answer"}}`;
    }
}

private JSONValue answer(string line)
{
    import std.stdio : stderr;

    JSONValue request;
    try
        request = parseJSON(line);
    catch (JSONException e)
        return error(JSONValue(null), ErrorCode.parseError, e.msg);

    auto id = JSONValue(null);
    try
    {
        if (request.type != JSONType.object)
            throw new HelperException(ErrorCode.invalidRequest, "a request must be a JSON object");
        if (auto i = "id" in request.object)
            id = *i;
        if (id.type == JSONType.null_)
            throw new HelperException(ErrorCode.invalidRequest, "a request needs an \"id\"");
        auto method = "method" in request.object;
        if (method is null || method.type != JSONType.string)
            throw new HelperException(ErrorCode.invalidRequest, "\"method\" must be a string");
        auto params = JSONValue(string[string].init);
        if (auto p = "params" in request.object)
        {
            if (p.type != JSONType.object)
                throw new HelperException(ErrorCode.invalidRequest, "params must be an object");
            params = *p;
        }

        JSONValue result = dispatch(method.str, params);
        return JSONValue(["id": id, "result": result]);
    }
    catch (HelperException e)
        return error(id, e.code, e.msg);
    catch (Exception e)
    {
        try
            stderr.writeln("mp-helper: ", e);
        catch (Exception)
        {
        }
        return error(id, ErrorCode.internalError, e.msg);
    }
}

private JSONValue dispatch(string method, JSONValue params)
{
    import minepractice.serverlist : readServersMethod;
    import minepractice.serverping : serverPingMethod;
    import minepractice.skin : skinHeadMethod;

    switch (method)
    {
    case "hello":
        return hello();
    case "servers.read":
        return readServersMethod(params);
    case "server.ping":
        return serverPingMethod(params);
    case "skin.head":
        return skinHeadMethod(params);
    default:
        throw new HelperException(ErrorCode.unknownMethod, "unknown method \"" ~ method ~ "\"");
    }
}

private JSONValue error(JSONValue id, string code, string message)
{
    import minepractice.text : scrub;

    return JSONValue([
        "id": id,
        "error": JSONValue(["code": JSONValue(code), "message": JSONValue(scrub(message))]),
    ]);
}

/// A non-empty string parameter, or invalid_request.
string stringParam(JSONValue params, string name)
{
    auto value = name in params.object;
    if (value is null || value.type != JSONType.string || value.str.length == 0)
        throw new HelperException(ErrorCode.invalidRequest, "\"" ~ name ~ "\" must be a non-empty string");
    return value.str;
}

unittest
{
    auto ready = parseJSON(readyLine());
    assert(ready["event"].str == "ready");
    assert(ready["data"]["version"].str == VERSION);

    auto hi = parseJSON(handleLine(`{"id": 7, "method": "hello"}`));
    assert(hi["id"].integer == 7 && hi["result"]["name"].str == "mp-helper");

    string code(string line)
    {
        return parseJSON(handleLine(line))["error"]["code"].str;
    }

    assert(code(`{not json`) == "parse_error");
    assert(code(`[1]`) == "invalid_request");
    assert(code(`{"method": "hello"}`) == "invalid_request");
    assert(code(`{"id": 1}`) == "invalid_request");
    assert(code(`{"id": 1, "method": "hello", "params": []}`) == "invalid_request");
    assert(code(`{"id": 1, "method": "nope"}`) == "unknown_method");
    assert(code(`{"id": 1, "method": "server.ping", "params": {}}`) == "invalid_request");
    assert(code(`{"id": 1, "method": "server.ping", "params": {"address": "x:0"}}`) == "invalid_request");
    assert(code(`{"id": 1, "method": "server.ping", "params": {"address": "x", "timeout_ms": 5}}`)
            == "invalid_request");
    assert(code(`{"id": "a", "method": "servers.read", "params": {"path": 3}}`) == "invalid_request");

    auto none = parseJSON(handleLine(`{"id": "a", "method": "servers.read", "params": {"path": "/nonexistent/servers.dat"}}`));
    assert(none["id"].str == "a" && none["result"]["servers"].array.length == 0);
}
