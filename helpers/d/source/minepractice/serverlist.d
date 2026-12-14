// The game's own multiplayer server list: servers.dat in the game folder,
// uncompressed NBT. Its root holds "servers", a list of compounds with "name"
// and "ip" (the address as the player typed it), plus "icon" (base64 PNG),
// "acceptTextures" and, in newer versions, "hidden" for entries the game
// keeps but doesn't show.
module minepractice.serverlist;

import std.json : JSONType, JSONValue;

import minepractice.errors;
import minepractice.nbt : parseNbt;

/// Larger than any real servers.dat (a few icons of ~10 KB each).
enum maxFileSize = 16 * 1024 * 1024;

/// `servers.read` method: params {path} of a servers.dat. Returns
/// {servers: [{name, address}, ...]} in the game's order; an empty list if
/// the file doesn't exist (the game hasn't saved a server yet).
JSONValue readServersMethod(JSONValue params)
{
    import minepractice.protocol : stringParam;

    return JSONValue(["servers": JSONValue(readServers(stringParam(params, "path")))]);
}

JSONValue[] readServers(string path)
{
    import std.file : exists, getSize, isFile, read, FileException;

    if (!exists(path))
        return [];

    const(ubyte)[] data;
    try
    {
        if (!isFile(path))
            throw new HelperException(ErrorCode.badFile, path ~ " is not a file");
        if (getSize(path) > maxFileSize)
            throw new HelperException(ErrorCode.badFile, path ~ " is too large for a server list");
        data = cast(const(ubyte)[]) read(path);
    }
    catch (FileException e)
        throw new HelperException(ErrorCode.badFile, "could not read " ~ path ~ ": " ~ e.msg);

    return serversFrom(parseNbt(data));
}

/// The visible servers of a parsed servers.dat.
JSONValue[] serversFrom(JSONValue root)
{
    JSONValue[] servers;
    auto list = "servers" in root.object;
    if (list is null || list.type != JSONType.array)
        return servers;

    foreach (entry; list.array)
    {
        if (entry.type != JSONType.object)
            continue;
        auto ip = "ip" in entry.object;
        if (ip is null || ip.type != JSONType.string || ip.str.length == 0)
            continue;
        auto hidden = "hidden" in entry.object;
        if (hidden !is null && hidden.type == JSONType.integer && hidden.integer != 0)
            continue;
        auto name = "name" in entry.object;
        servers ~= JSONValue([
            "name": JSONValue(name !is null && name.type == JSONType.string ? name.str : ""),
            "address": JSONValue(ip.str),
        ]);
    }
    return servers;
}

unittest
{
    import std.json : parseJSON;

    auto root = parseJSON(`{"servers": [
        {"name": "Home", "ip": "mc.example.com", "icon": "iVBOR...", "acceptTextures": 1},
        {"name": "Hidden", "ip": "hidden.example.com", "hidden": 1},
        {"name": "No address"},
        {"ip": "192.168.1.5:25566"},
        "not a compound"
    ]}`);
    auto servers = serversFrom(root);
    assert(servers.length == 2);
    assert(servers[0]["name"].str == "Home" && servers[0]["address"].str == "mc.example.com");
    assert(servers[1]["name"].str == "" && servers[1]["address"].str == "192.168.1.5:25566");

    assert(serversFrom(parseJSON(`{}`)).length == 0);
    assert(readServers("/nonexistent/servers.dat").length == 0);
}
