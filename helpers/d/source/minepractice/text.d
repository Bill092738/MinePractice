// Text as Minecraft stores and sends it, turned into plain UTF-8:
// - Java's "modified UTF-8" in NBT files,
// - chat components (the JSON a server sends as its MOTD),
// - § formatting codes, which the UI doesn't draw.
module minepractice.text;

import std.json : JSONType, JSONValue;
import std.utf : toUTF8;

/// Decodes Java's modified UTF-8 (NBT strings): like UTF-8, except that NUL
/// is two bytes (C0 80) and characters outside the BMP are a surrogate pair,
/// each half encoded on its own in three bytes. Invalid input becomes U+FFFD
/// instead of failing: a damaged server name shouldn't hide the whole list.
string decodeModifiedUtf8(const(ubyte)[] bytes)
{
    wchar[] units;
    units.reserve(bytes.length);
    size_t i = 0;
    while (i < bytes.length)
    {
        immutable b = bytes[i];
        if (b < 0x80)
        {
            units ~= cast(wchar) b;
            i += 1;
        }
        else if ((b & 0xE0) == 0xC0 && i + 1 < bytes.length && (bytes[i + 1] & 0xC0) == 0x80)
        {
            units ~= cast(wchar)(((b & 0x1F) << 6) | (bytes[i + 1] & 0x3F));
            i += 2;
        }
        else if ((b & 0xF0) == 0xE0 && i + 2 < bytes.length
                && (bytes[i + 1] & 0xC0) == 0x80 && (bytes[i + 2] & 0xC0) == 0x80)
        {
            units ~= cast(wchar)(((b & 0x0F) << 12) | ((bytes[i + 1] & 0x3F) << 6) | (bytes[i + 2] & 0x3F));
            i += 3;
        }
        else
        {
            units ~= '\uFFFD';
            i += 1;
        }
    }
    return fromUtf16(units);
}

/// UTF-16 to UTF-8, with unpaired surrogates replaced by U+FFFD.
private string fromUtf16(const(wchar)[] units)
{
    dchar[] chars;
    chars.reserve(units.length);
    for (size_t i = 0; i < units.length; i++)
    {
        immutable u = units[i];
        if (u >= 0xD800 && u <= 0xDBFF && i + 1 < units.length && units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF)
        {
            chars ~= cast(dchar)(0x10000 + ((u - 0xD800) << 10) + (units[i + 1] - 0xDC00));
            i++;
        }
        else if (u >= 0xD800 && u <= 0xDFFF)
            chars ~= '\uFFFD';
        else
            chars ~= cast(dchar) u;
    }
    return toUTF8(chars);
}

/// Replaces invalid UTF-8 with U+FFFD, so the text can go into JSON.
string scrub(const(char)[] text)
{
    import std.utf : decode, validate, UTFException;

    try
    {
        validate(text);
        return text.idup;
    }
    catch (UTFException)
    {
    }
    dchar[] chars;
    for (size_t i = 0; i < text.length;)
    {
        immutable start = i;
        try
            chars ~= decode(text, i);
        catch (UTFException)
        {
            chars ~= '\uFFFD';
            i = start + 1;
        }
    }
    return toUTF8(chars);
}

/// Removes § formatting codes (colours, bold, ...): § and the character after it.
string stripFormatting(string text)
{
    import std.array : appender;

    auto result = appender!string();
    bool skip = false;
    foreach (dchar c; text)
    {
        if (skip)
            skip = false;
        else if (c == '§')
            skip = true;
        else
            result.put(c);
    }
    return result[];
}

/// The plain text of a chat component: a string, an array of components, or
/// an object with "text" and "extra" (and sometimes "translate", whose key is
/// the best we can show without the game's translations).
string componentText(JSONValue component, int depth = 0)
{
    if (depth > 32)
        return "";
    switch (component.type)
    {
    case JSONType.string:
        return component.str;
    case JSONType.array:
        string text;
        foreach (part; component.array)
            text ~= componentText(part, depth + 1);
        return text;
    case JSONType.object:
        string text;
        if (auto t = "text" in component.object)
            text ~= componentText(*t, depth + 1);
        else if (auto t = "translate" in component.object)
            if (t.type == JSONType.string)
                text ~= t.str;
        if (auto extra = "extra" in component.object)
            text ~= componentText(*extra, depth + 1);
        return text;
    case JSONType.integer, JSONType.uinteger, JSONType.float_:
        return component.toString();
    default:
        return "";
    }
}

/// A MOTD as plain text: no formatting codes, no trailing spaces on its lines.
string plainMotd(JSONValue description)
{
    import std.algorithm : map;
    import std.array : join;
    import std.string : lineSplitter, strip, stripRight;

    auto text = stripFormatting(componentText(description));
    return text.lineSplitter.map!(l => l.stripRight).join("\n").strip;
}

unittest
{
    // ASCII, two-byte NUL, a BMP character (中) and an emoji as a surrogate pair.
    assert(decodeModifiedUtf8(cast(const(ubyte)[]) "abc") == "abc");
    assert(decodeModifiedUtf8([0xC0, 0x80]) == "\0");
    assert(decodeModifiedUtf8([0xE4, 0xB8, 0xAD]) == "中");
    assert(decodeModifiedUtf8([0xED, 0xA0, 0xBD, 0xED, 0xB8, 0x80]) == "😀");
    // Broken input doesn't throw.
    assert(decodeModifiedUtf8([0xFF, 0x41]) == "\uFFFDA");
    assert(decodeModifiedUtf8([0xED, 0xA0, 0xBD]) == "\uFFFD");
}

unittest
{
    assert(scrub("ok") == "ok");
    assert(scrub("a\xFFb") == "a\uFFFDb");
}

unittest
{
    import std.json : parseJSON;

    assert(stripFormatting("§aGreen §lbold§r") == "Green bold");
    assert(plainMotd(parseJSON(`"§6A Minecraft Server  \n§7second line"`)) == "A Minecraft Server\nsecond line");
    assert(plainMotd(parseJSON(`{"text": "", "extra": [{"text": "Hello ", "color": "gold"}, {"text": "world"}, "!"]}`))
            == "Hello world!");
    assert(plainMotd(parseJSON(`[{"text": "a"}, {"text": "b", "extra": [{"text": "c"}]}]`)) == "abc");
    assert(plainMotd(parseJSON(`{"translate": "multiplayer.status.unknown"}`)) == "multiplayer.status.unknown");
    assert(plainMotd(parseJSON(`null`)) == "");
}
