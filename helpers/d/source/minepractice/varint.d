// Minecraft VarInt encoding: 7 bits per byte, least significant group first,
// high bit set on all but the last byte. Used by the server ping protocol.
module minepractice.varint;

/// The data isn't a valid VarInt.
class VarIntException : Exception
{
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow @safe
    {
        super(message, file, line);
    }
}

/// The data ends before the VarInt does; more bytes may complete it.
class TruncatedVarIntException : VarIntException
{
    this(string file = __FILE__, size_t line = __LINE__) pure nothrow @safe
    {
        super("truncated VarInt", file, line);
    }
}

/// Encode a 32-bit integer as a Minecraft VarInt (1–5 bytes).
ubyte[] encodeVarInt(int value) pure nothrow @safe
{
    ubyte[] out_;
    uint v = cast(uint) value;
    do
    {
        ubyte b = v & 0x7F;
        v >>= 7;
        if (v != 0)
            b |= 0x80;
        out_ ~= b;
    }
    while (v != 0);
    return out_;
}

/// Decode a VarInt from `data` starting at `pos`, advancing `pos` past it.
/// Leaves `pos` alone if it throws.
int decodeVarInt(const(ubyte)[] data, ref size_t pos) pure @safe
{
    uint result = 0;
    size_t at = pos;
    foreach (i; 0 .. 5)
    {
        if (at >= data.length)
            throw new TruncatedVarIntException();
        ubyte b = data[at++];
        result |= cast(uint)(b & 0x7F) << (7 * i);
        if ((b & 0x80) == 0)
        {
            pos = at;
            return cast(int) result;
        }
    }
    throw new VarIntException("VarInt too long");
}

unittest
{
    import std.exception : assertThrown;

    foreach (value; [0, 1, 127, 128, 255, 300, 16_384, 2_097_151, int.max, -1, int.min])
    {
        auto encoded = encodeVarInt(value);
        size_t pos = 0;
        assert(decodeVarInt(encoded, pos) == value);
        assert(pos == encoded.length);
    }
    // Known encodings from the protocol documentation.
    assert(encodeVarInt(0) == [0x00]);
    assert(encodeVarInt(127) == [0x7F]);
    assert(encodeVarInt(128) == [0x80, 0x01]);
    assert(encodeVarInt(-1) == [0xFF, 0xFF, 0xFF, 0xFF, 0x0F]);

    size_t pos = 0;
    assertThrown!TruncatedVarIntException(decodeVarInt([0x80, 0x80], pos));
    assert(pos == 0);
    assertThrown!VarIntException(decodeVarInt([0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01], pos));
}
