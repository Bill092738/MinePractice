// NBT (Named Binary Tag) reader for world inspection: level.dat is
// gzip-compressed NBT; region and player files are variations on the theme.
// Skeleton — see docs/D-HELPERS.md.
//
// Format sketch: a tree of typed, named tags, all numbers big-endian.
// Root is a compound tag (type 10) with an empty name; compounds end with
// a TAG_End (type 0) byte.
module minepractice.nbt;

import std.file : read;
import std.json;
import std.path : buildPath;
import std.zlib : uncompress;

import app : HelperException;

enum TagType : ubyte
{
    end = 0,
    byte_ = 1,
    short_ = 2,
    int_ = 3,
    long_ = 4,
    float_ = 5,
    double_ = 6,
    byteArray = 7,
    string_ = 8,
    list = 9,
    compound = 10,
    intArray = 11,
    longArray = 12,
}

/// A parsed NBT value. Compounds and lists nest; scalars box into JSONValue
/// for the protocol reply.
alias NbtValue = JSONValue;

/// `world.info` method: params {path} — a world save directory.
JSONValue worldInfo(JSONValue params)
{
    auto levelDat = buildPath(params["path"].str, "level.dat");
    auto root = parseNbt(cast(const(ubyte)[]) uncompress(read(levelDat)));

    // level.dat wraps everything in a "Data" compound.
    auto data = root["Data"];
    JSONValue result;
    result["name"] = data["LevelName"];
    // TODO: game_mode from GameType (0 survival, 1 creative, ...),
    // seed from WorldGenSettings.seed (1.16+) or RandomSeed (older),
    // last_played from LastPlayed (epoch millis) as ISO 8601.
    return result;
}

/// Parse a whole NBT document (already decompressed) into JSON-shaped data.
NbtValue parseNbt(const(ubyte)[] data)
{
    auto reader = Reader(data);
    auto type = reader.read!ubyte();
    if (type != TagType.compound)
        throw new HelperException("bad_response", "NBT root is not a compound");
    reader.readString(); // root name, usually empty
    return reader.readCompound();
}

private struct Reader
{
    const(ubyte)[] data;
    size_t pos;

    T read(T)()
    {
        import std.bitmanip : bigEndianToNative;

        enforce(pos + T.sizeof <= data.length, "truncated NBT");
        ubyte[T.sizeof] bytes = data[pos .. pos + T.sizeof];
        pos += T.sizeof;
        return bigEndianToNative!T(bytes);
    }

    string readString()
    {
        auto length = read!ushort();
        enforce(pos + length <= data.length, "truncated NBT string");
        auto s = cast(string) data[pos .. pos + length].idup;
        pos += length;
        return s;
    }

    JSONValue readCompound()
    {
        JSONValue compound = parseJSON("{}");
        while (true)
        {
            auto type = cast(TagType) read!ubyte();
            if (type == TagType.end)
                break;
            auto name = readString();
            compound[name] = readPayload(type);
        }
        return compound;
    }

    JSONValue readPayload(TagType type)
    {
        switch (type)
        {
        case TagType.byte_:
            return JSONValue(read!byte());
        case TagType.short_:
            return JSONValue(read!short());
        case TagType.int_:
            return JSONValue(read!int());
        case TagType.long_:
            return JSONValue(read!long());
        case TagType.float_:
            return JSONValue(read!float());
        case TagType.double_:
            return JSONValue(read!double());
        case TagType.string_:
            return JSONValue(readString());
        case TagType.compound:
            return readCompound();
        case TagType.list:
            return readList();
        // TODO: byteArray / intArray / longArray — length-prefixed; decide
        // whether the protocol reply wants them as arrays or base64.
        default:
            throw new HelperException("bad_response",
                "unsupported NBT tag type");
        }
    }

    JSONValue readList()
    {
        auto elementType = cast(TagType) read!ubyte();
        auto length = read!int();
        JSONValue[] items;
        foreach (_; 0 .. length)
            items ~= readPayload(elementType);
        return JSONValue(items);
    }
}

import std.exception : enforce;
