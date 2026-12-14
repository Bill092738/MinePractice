// NBT (Named Binary Tag), the format of Minecraft's own files such as
// servers.dat: a tree of typed, named tags, all numbers big-endian, strings
// in Java's modified UTF-8. The root is a compound tag (type 10) with a name,
// usually empty; a compound ends with a TAG_End (0) byte.
//
// The files come from the player's game folder, which other programs (mods,
// other launchers) write too, so the reader checks every length against the
// data left and limits nesting instead of trusting the file.
module minepractice.nbt;

import std.json : JSONValue;

import minepractice.errors;
import minepractice.text : decodeModifiedUtf8;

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

/// How deep compounds and lists may nest. Vanilla allows 512; real files
/// are a handful deep.
enum maxDepth = 128;

/// Parses an NBT document into JSON-shaped data: compounds become objects,
/// lists and arrays become arrays. Gzip-compressed documents (level.dat,
/// player files) are unpacked first. Throws HelperException (bad_file).
JSONValue parseNbt(const(ubyte)[] data)
{
    if (data.length >= 2 && data[0] == 0x1F && data[1] == 0x8B)
        data = gunzip(data);

    try
    {
        auto reader = Reader(data);
        enforce(reader.read!ubyte() == TagType.compound, "the root is not a compound");
        reader.readString(); // the root's name
        return reader.readCompound(0);
    }
    catch (NbtException e)
        throw new HelperException(ErrorCode.badFile, "damaged NBT: " ~ e.msg);
}

private const(ubyte)[] gunzip(const(ubyte)[] data)
{
    import std.zlib : HeaderFormat, UnCompress, ZlibException;

    try
    {
        auto unpacker = new UnCompress(HeaderFormat.gzip);
        auto unpacked = cast(const(ubyte)[]) unpacker.uncompress(data);
        return unpacked ~ cast(const(ubyte)[]) unpacker.flush();
    }
    catch (ZlibException e)
        throw new HelperException(ErrorCode.badFile, "damaged gzip data: " ~ e.msg);
}

private class NbtException : Exception
{
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow @safe
    {
        super(message, file, line);
    }
}

private T enforce(T)(T value, lazy string message)
{
    if (!value)
        throw new NbtException(message);
    return value;
}

private struct Reader
{
    const(ubyte)[] data;
    size_t pos;

    size_t left() const => data.length - pos;

    T read(T)()
    {
        import std.bitmanip : bigEndianToNative;

        enforce(left >= T.sizeof, "truncated");
        ubyte[T.sizeof] bytes = data[pos .. pos + T.sizeof];
        pos += T.sizeof;
        return bigEndianToNative!T(bytes);
    }

    string readString()
    {
        auto length = read!ushort();
        enforce(left >= length, "truncated string");
        auto s = decodeModifiedUtf8(data[pos .. pos + length]);
        pos += length;
        return s;
    }

    /// A length for +count+ items of +itemSize+ bytes each, checked against the data left.
    size_t readCount(size_t itemSize)
    {
        auto count = read!int();
        enforce(count >= 0, "negative length");
        enforce(cast(ulong) count * itemSize <= left, "length past the end");
        return count;
    }

    JSONValue readCompound(int depth)
    {
        enforce(depth < maxDepth, "nested too deep");
        JSONValue[string] fields;
        while (true)
        {
            auto type = read!ubyte();
            if (type == TagType.end)
                break;
            auto name = readString();
            fields[name] = readPayload(type, depth + 1);
        }
        return JSONValue(fields);
    }

    JSONValue readPayload(ubyte type, int depth)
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
            return readCompound(depth);
        case TagType.list:
            return readList(depth);
        case TagType.byteArray:
            return readArray!byte();
        case TagType.intArray:
            return readArray!int();
        case TagType.longArray:
            return readArray!long();
        default:
            throw new NbtException("unknown tag type");
        }
    }

    JSONValue readList(int depth)
    {
        enforce(depth < maxDepth, "nested too deep");
        auto type = read!ubyte();
        // Every element takes at least one byte, except in an empty list
        // (whose element type is often TAG_End).
        auto count = readCount(1);
        enforce(count == 0 || type != TagType.end, "list of TAG_End");
        auto items = new JSONValue[count];
        foreach (ref item; items)
            item = readPayload(type, depth);
        return JSONValue(items);
    }

    JSONValue readArray(T)()
    {
        auto count = readCount(T.sizeof);
        auto items = new JSONValue[count];
        foreach (ref item; items)
            item = JSONValue(read!T());
        return JSONValue(items);
    }
}

version (unittest)
{
    /// Builds NBT bytes for the tests.
    struct Writer
    {
        ubyte[] data;

        void put(T)(T value)
        {
            import std.bitmanip : nativeToBigEndian;

            data ~= nativeToBigEndian(value)[];
        }

        void name(ubyte type, string name)
        {
            data ~= type;
            str(name);
        }

        void str(string s)
        {
            put(cast(ushort) s.length);
            data ~= cast(const(ubyte)[]) s;
        }
    }
}

unittest
{
    Writer w;
    w.name(TagType.compound, "");
    w.name(TagType.string_, "name");
    w.str("服务器");
    w.name(TagType.byte_, "flag");
    w.put(cast(byte) 1);
    w.name(TagType.long_, "big");
    w.put(-2L);
    w.name(TagType.intArray, "ints");
    w.put(2);
    w.put(7);
    w.put(-7);
    w.name(TagType.list, "empty");
    w.data ~= TagType.end;
    w.put(0);
    w.name(TagType.list, "nested");
    w.data ~= TagType.compound;
    w.put(1);
    w.name(TagType.double_, "d");
    w.put(1.5);
    w.data ~= TagType.end; // end of the list's compound
    w.data ~= TagType.end; // end of the root

    auto root = parseNbt(w.data);
    assert(root["name"].str == "服务器");
    assert(root["flag"].integer == 1);
    assert(root["big"].integer == -2);
    assert(root["ints"].array.length == 2 && root["ints"][1].integer == -7);
    assert(root["empty"].array.length == 0);
    assert(root["nested"][0]["d"].floating == 1.5);
}

unittest
{
    import std.exception : assertThrown;
    import std.zlib : Compress, HeaderFormat;

    Writer w;
    w.name(TagType.compound, "");
    w.name(TagType.int_, "n");
    w.put(42);
    w.data ~= TagType.end;

    // Gzip-compressed, like level.dat.
    auto packer = new Compress(HeaderFormat.gzip);
    auto gz = cast(ubyte[]) packer.compress(w.data) ~ cast(ubyte[]) packer.flush();
    assert(parseNbt(gz)["n"].integer == 42);

    // Damaged files fail with bad_file, never crash or allocate wildly.
    foreach (cut; 0 .. w.data.length)
        assertThrown!HelperException(parseNbt(w.data[0 .. cut]));

    Writer huge;
    huge.name(TagType.compound, "");
    huge.name(TagType.list, "l");
    huge.data ~= TagType.int_;
    huge.put(int.max);
    assertThrown!HelperException(parseNbt(huge.data));

    Writer negative;
    negative.name(TagType.compound, "");
    negative.name(TagType.byteArray, "a");
    negative.put(-1);
    assertThrown!HelperException(parseNbt(negative.data));

    Writer deep;
    deep.name(TagType.compound, "");
    foreach (_; 0 .. maxDepth + 1)
        deep.name(TagType.compound, "c");
    assertThrown!HelperException(parseNbt(deep.data));

    ubyte[] notCompound = [TagType.int_, 0, 0, 0, 0, 0, 1];
    assertThrown!HelperException(parseNbt(notCompound));
}
