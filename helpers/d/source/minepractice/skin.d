// Minecraft skins: the face of a skin, with its hat layer on top, as the
// small square picture launchers show next to an account.
//
// A skin is 64x64 (since 1.8) or 64x32 (older skins), or a multiple of that
// for HD skins. The face is the 8x8 square at (8, 8), the hat layer the one
// at (40, 8), both in 64-pixel units.
module minepractice.skin;

import std.json : JSONType, JSONValue;

import minepractice.errors;
import minepractice.png : Image, decodePng, encodePng;

/// Far larger than any real skin file.
enum maxFileSize = 4 * 1024 * 1024;

/// Largest HD skin accepted: 1024x1024.
enum maxSkinWidth = 1024;

/// `skin.head` method: params {path} of a skin PNG, and {size} (optional,
/// 8 to 512, default 64) of the picture in pixels. Returns
/// {png: base64 PNG, width, height}.
JSONValue skinHeadMethod(JSONValue params)
{
    import std.base64 : Base64;
    import minepractice.protocol : stringParam;

    const path = stringParam(params, "path");
    uint size = 64;
    if (auto s = "size" in params.object)
    {
        if (s.type != JSONType.integer || s.integer < 8 || s.integer > 512)
            throw new HelperException(ErrorCode.invalidRequest, "\"size\" must be a whole number from 8 to 512");
        size = cast(uint) s.integer;
    }

    auto picture = head(decodePng(readSkin(path)), size);
    return JSONValue([
        "png": JSONValue(Base64.encode(encodePng(picture))),
        "width": JSONValue(size),
        "height": JSONValue(size),
    ]);
}

private const(ubyte)[] readSkin(string path)
{
    import std.file : exists, getSize, isFile, read, FileException;

    try
    {
        if (!exists(path) || !isFile(path))
            throw new HelperException(ErrorCode.badFile, path ~ " doesn't exist");
        if (getSize(path) > maxFileSize)
            throw new HelperException(ErrorCode.badFile, path ~ " is too large to be a skin");
        return cast(const(ubyte)[]) read(path);
    }
    catch (FileException e)
        throw new HelperException(ErrorCode.badFile, "could not read " ~ path ~ ": " ~ e.msg);
}

/// The face of +skin+ with its hat layer, scaled to +size+ x +size+ without
/// smoothing, so each skin pixel stays a sharp square.
Image head(const Image skin, uint size)
{
    import std.conv : to;

    const w = skin.width, h = skin.height;
    if (w < 64 || w > maxSkinWidth || w % 64 != 0 || (h != w && h != w / 2))
        throw new HelperException(ErrorCode.badFile,
                "a " ~ w.to!string ~ "x" ~ h.to!string ~ " image isn't a Minecraft skin");
    const scale = w / 64;

    // Old 64x32 skins were drawn without transparency in mind: the game
    // ignores their hat layer unless some of it is see-through.
    const hat = h == w || hasTransparency(skin, 32 * scale, 0, 32 * scale, 32 * scale);

    auto out_ = Image(size, size, new ubyte[](cast(size_t) size * size * 4));
    foreach (y; 0 .. size)
    {
        const sy = 8 * scale + y * 8 * scale / size;
        foreach (x; 0 .. size)
        {
            const sx = x * 8 * scale / size;
            auto px = out_.pixel(x, y);
            px[] = skin.pixel(8 * scale + sx, sy)[];
            px[3] = 255; // the face itself is always opaque in the game
            if (hat)
                blend(px, skin.pixel(40 * scale + sx, sy));
        }
    }
    return out_;
}

private bool hasTransparency(const Image image, uint x0, uint y0, uint width, uint height)
{
    foreach (y; y0 .. y0 + height)
        foreach (x; x0 .. x0 + width)
            if (image.pixel(x, y)[3] < 128)
                return true;
    return false;
}

/// Draws +over+ (RGBA) onto the opaque pixel +px+.
private void blend(ubyte[] px, const(ubyte)[] over)
{
    const a = over[3];
    foreach (c; 0 .. 3)
        px[c] = cast(ubyte)((over[c] * a + px[c] * (255 - a) + 127) / 255);
}

version (unittest)
{
    /// A blank skin of +width+ x +height+, transparent everywhere.
    Image blankSkin(uint width, uint height)
    {
        return Image(width, height, new ubyte[](cast(size_t) width * height * 4));
    }

    void fill(ref Image image, uint x0, uint y0, uint width, uint height, ubyte[4] rgba)
    {
        foreach (y; y0 .. y0 + height)
            foreach (x; x0 .. x0 + width)
                image.pixel(x, y)[] = rgba[];
    }
}

unittest
{
    // A 64x64 skin: red face, a hat that's transparent except one blue pixel
    // in the top-left corner.
    auto skin = blankSkin(64, 64);
    fill(skin, 8, 8, 8, 8, [200, 0, 0, 255]);
    fill(skin, 40, 8, 1, 1, [0, 0, 255, 255]);

    auto face = head(skin, 16);
    assert(face.width == 16 && face.height == 16);
    // Each skin pixel became a 2x2 square.
    assert(face.pixel(0, 0) == [0, 0, 255, 255] && face.pixel(1, 1) == [0, 0, 255, 255]);
    assert(face.pixel(2, 0) == [200, 0, 0, 255] && face.pixel(15, 15) == [200, 0, 0, 255]);
}

unittest
{
    // Half-transparent hat pixels are blended over the face.
    auto skin = blankSkin(64, 64);
    fill(skin, 8, 8, 8, 8, [0, 0, 0, 255]);
    fill(skin, 40, 8, 8, 8, [255, 255, 255, 128]);
    assert(head(skin, 8).pixel(3, 3) == [128, 128, 128, 255]);

    // A transparent face still shows as opaque, as in the game.
    auto ghost = blankSkin(64, 64);
    fill(ghost, 8, 8, 8, 8, [10, 20, 30, 0]);
    assert(head(ghost, 8).pixel(0, 0) == [10, 20, 30, 255]);
}

unittest
{
    // An old 64x32 skin with a fully opaque (black) hat area: the hat is ignored.
    auto old = blankSkin(64, 32);
    fill(old, 8, 8, 8, 8, [0, 200, 0, 255]);
    fill(old, 32, 0, 32, 32, [0, 0, 0, 255]);
    assert(head(old, 8).pixel(0, 0) == [0, 200, 0, 255]);

    // With some transparency in that area, it's drawn.
    old.pixel(63, 31)[3] = 0;
    assert(head(old, 8).pixel(0, 0) == [0, 0, 0, 255]);
}

unittest
{
    // HD skins use the same layout at a larger scale.
    auto hd = blankSkin(128, 128);
    fill(hd, 16, 16, 16, 16, [1, 2, 3, 255]);
    fill(hd, 16, 16, 2, 2, [9, 9, 9, 255]); // top-left face pixel
    auto face = head(hd, 8);
    assert(face.pixel(0, 0) == [9, 9, 9, 255]);
    assert(face.pixel(1, 0) == [1, 2, 3, 255]);
}

unittest
{
    void refused(uint w, uint h)
    {
        try
        {
            head(blankSkin(w, h), 64);
            assert(false);
        }
        catch (HelperException e)
            assert(e.code == ErrorCode.badFile);
    }

    refused(32, 32);
    refused(64, 48);
    refused(100, 100);
    refused(2048, 2048);
}

unittest
{
    import std.base64 : Base64;
    import std.file : remove, tempDir, write;
    import std.json : parseJSON;
    import std.path : buildPath;
    import minepractice.protocol : handleLine;

    auto skin = blankSkin(64, 64);
    fill(skin, 8, 8, 8, 8, [50, 60, 70, 255]);
    const path = buildPath(tempDir, "mp-helper-skin-test.png");
    write(path, encodePng(skin));
    scope (exit)
        remove(path);

    auto answer = parseJSON(handleLine(`{"id": 1, "method": "skin.head", "params": {"path": "` ~ path ~ `", "size": 24}}`));
    auto picture = decodePng(Base64.decode(answer["result"]["png"].str));
    assert(answer["result"]["width"].integer == 24);
    assert(picture.width == 24 && picture.pixel(23, 23) == [50, 60, 70, 255]);

    string code(string line)
    {
        return parseJSON(handleLine(line))["error"]["code"].str;
    }

    assert(code(`{"id": 1, "method": "skin.head", "params": {}}`) == "invalid_request");
    assert(code(`{"id": 1, "method": "skin.head", "params": {"path": "` ~ path ~ `", "size": 4}}`) == "invalid_request");
    assert(code(`{"id": 1, "method": "skin.head", "params": {"path": "/nonexistent/skin.png"}}`) == "bad_file");
}
