// Minecraft VarInt encoding: 7 bits per byte, little-endian groups,
// high bit set on all but the last byte. Used by the server ping protocol.
module minepractice.varint;

import std.exception : enforce;

/// Encode a 32-bit integer as a Minecraft VarInt (1–5 bytes).
ubyte[] encodeVarInt(int value)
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
int decodeVarInt(const(ubyte)[] data, ref size_t pos)
{
    int result = 0;
    int shift = 0;
    while (true)
    {
        enforce(pos < data.length, "truncated VarInt");
        ubyte b = data[pos++];
        result |= (b & 0x7F) << shift;
        if ((b & 0x80) == 0)
            break;
        shift += 7;
        enforce(shift < 35, "VarInt too long");
    }
    return result;
}

unittest
{
    foreach (value; [0, 1, 127, 128, 255, 300, 16_384, 2_097_151,
            int.max, -1, int.min])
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
}
