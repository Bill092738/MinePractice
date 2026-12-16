// PNG images: a decoder for every kind of PNG (all colour types and bit
// depths, palettes, tRNS transparency, Adam7 interlacing) to 8-bit RGBA, and
// an encoder for 8-bit RGBA. Skins come from skin servers on the internet,
// so the decoder trusts nothing: every chunk length is checked against the
// data left, every CRC is checked, the image size is limited, and inflating
// stops as soon as it produces more than the image can hold.
module minepractice.png;

import std.bitmanip : bigEndianToNative, nativeToBigEndian;

import minepractice.errors;

/// Larger than any skin: HD skins are 128 to 1024 pixels wide.
enum maxDimension = 2048;

/// An image as 8-bit RGBA, row by row from the top, 4 bytes per pixel.
struct Image
{
    uint width;
    uint height;
    ubyte[] rgba;

    /// The pixel at (x, y) as [r, g, b, a].
    inout(ubyte)[] pixel(uint x, uint y) inout
    {
        const i = (cast(size_t) y * width + x) * 4;
        return rgba[i .. i + 4];
    }
}

private immutable ubyte[8] signature = [0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n'];

private HelperException bad(string message)
{
    return new HelperException(ErrorCode.badFile, "not a valid PNG image: " ~ message);
}

/// Decodes a PNG. Throws HelperException(bad_file) for anything that isn't
/// a valid PNG, or one larger than maxDimension in either direction.
Image decodePng(const(ubyte)[] data)
{
    if (data.length < signature.length || data[0 .. signature.length] != signature[])
        throw bad("it doesn't start with the PNG signature");
    data = data[signature.length .. $];

    Header header;
    bool haveHeader;
    ubyte[] palette; // RGBA, 4 bytes per entry
    Transparency transparency;
    ubyte[] compressed;
    bool ended;

    while (!ended)
    {
        if (data.length < 12)
            throw bad("it ends in the middle of a chunk");
        const length = bigEndianToNative!uint(data[0 .. 4]);
        if (length > data.length - 12)
            throw bad("a chunk is longer than the file");
        const type = cast(const(char)[]) data[4 .. 8];
        const body = data[8 .. 8 + length];
        const crc = bigEndianToNative!uint(data[8 + length .. 12 + length][0 .. 4]);
        if (crc != crc32(data[4 .. 8 + length]))
            throw bad("the checksum of a " ~ type.idup ~ " chunk is wrong");
        data = data[12 + length .. $];

        if (!haveHeader && type != "IHDR")
            throw bad("it doesn't start with a header");
        switch (type)
        {
        case "IHDR":
            if (haveHeader)
                throw bad("it has two headers");
            header = parseHeader(body);
            haveHeader = true;
            break;
        case "PLTE":
            palette = parsePalette(body, header, palette);
            break;
        case "tRNS":
            transparency = parseTransparency(body, header, palette);
            break;
        case "IDAT":
            if (compressed.length + body.length > maxCompressed(header))
                throw bad("its image data is far larger than its size needs");
            compressed ~= body;
            break;
        case "IEND":
            ended = true;
            break;
        default:
            // Ancillary chunks (text, gamma, ...) don't change the pixels.
            // A critical chunk we don't know (upper case first letter) does.
            if (type[0] >= 'A' && type[0] <= 'Z')
                throw bad("it has an unknown critical chunk " ~ type.idup);
        }
    }

    if (header.colorType == 3 && palette.length == 0)
        throw bad("a palette image has no palette");
    if (compressed.length == 0)
        throw bad("it has no image data");

    auto raw = inflateExactly(compressed, rawSize(header));
    return toRgba(header, raw, palette, transparency);
}

/// Encodes 8-bit RGBA as a PNG (no filtering; the images are tiny).
ubyte[] encodePng(const Image image)
{
    import std.zlib : compress;

    assert(image.rgba.length == cast(size_t) image.width * image.height * 4);
    const stride = cast(size_t) image.width * 4;
    auto raw = new ubyte[](image.height * (stride + 1));
    foreach (y; 0 .. image.height)
    {
        raw[y * (stride + 1)] = 0; // filter: none
        raw[y * (stride + 1) + 1 .. (y + 1) * (stride + 1)] = image.rgba[y * stride .. (y + 1) * stride];
    }

    ubyte[] ihdr;
    ihdr ~= nativeToBigEndian(image.width)[];
    ihdr ~= nativeToBigEndian(image.height)[];
    ihdr ~= [cast(ubyte) 8, 6, 0, 0, 0]; // 8 bits, RGBA, deflate, standard filters, not interlaced

    ubyte[] png = signature.dup;
    png ~= chunk("IHDR", ihdr);
    png ~= chunk("IDAT", cast(const(ubyte)[]) compress(raw, 9));
    png ~= chunk("IEND", []);
    return png;
}

private ubyte[] chunk(string type, const(ubyte)[] body)
{
    ubyte[] out_;
    out_ ~= nativeToBigEndian(cast(uint) body.length)[];
    out_ ~= cast(const(ubyte)[]) type;
    out_ ~= body;
    out_ ~= nativeToBigEndian(crc32(out_[4 .. $]))[];
    return out_;
}

/// The CRC-32 PNG uses, as a number.
private uint crc32(const(ubyte)[] data)
{
    import std.bitmanip : littleEndianToNative;
    import std.digest.crc : crc32Of;

    // std.digest gives the CRC's bytes least significant first.
    return littleEndianToNative!uint(crc32Of(data));
}

private struct Header
{
    uint width;
    uint height;
    ubyte bitDepth;
    ubyte colorType;
    bool interlaced;

    /// Samples per pixel.
    uint channels() const
    {
        switch (colorType)
        {
        case 0, 3: return 1;
        case 4: return 2;
        case 2: return 3;
        default: return 4; // 6
        }
    }

    uint bitsPerPixel() const { return channels * bitDepth; }

    /// The bytes of one row of +columns+ pixels, before filtering.
    size_t rowBytes(uint columns) const { return (cast(size_t) columns * bitsPerPixel + 7) / 8; }
}

private Header parseHeader(const(ubyte)[] body)
{
    if (body.length != 13)
        throw bad("its header has the wrong size");
    Header h;
    h.width = bigEndianToNative!uint(body[0 .. 4]);
    h.height = bigEndianToNative!uint(body[4 .. 8]);
    h.bitDepth = body[8];
    h.colorType = body[9];
    if (h.width == 0 || h.height == 0)
        throw bad("it has no pixels");
    if (h.width > maxDimension || h.height > maxDimension)
        throw new HelperException(ErrorCode.badFile, "the image is too large to be a skin");
    if (body[10] != 0 || body[11] != 0)
        throw bad("it uses an unknown compression or filter method");
    if (body[12] > 1)
        throw bad("it uses an unknown interlace method");
    h.interlaced = body[12] == 1;

    bool valid;
    switch (h.colorType)
    {
    case 0: valid = h.bitDepth == 1 || h.bitDepth == 2 || h.bitDepth == 4 || h.bitDepth == 8 || h.bitDepth == 16; break;
    case 3: valid = h.bitDepth == 1 || h.bitDepth == 2 || h.bitDepth == 4 || h.bitDepth == 8; break;
    case 2, 4, 6: valid = h.bitDepth == 8 || h.bitDepth == 16; break;
    default: valid = false;
    }
    if (!valid)
        throw bad("its colour type and bit depth don't go together");
    return h;
}

private ubyte[] parsePalette(const(ubyte)[] body, const ref Header h, ubyte[] previous)
{
    if (previous.length != 0)
        throw bad("it has two palettes");
    if (body.length == 0 || body.length % 3 != 0 || body.length / 3 > 256)
        throw bad("its palette has the wrong size");
    if (h.colorType == 3 && body.length / 3 > (1 << h.bitDepth))
        throw bad("its palette has more colours than its bit depth allows");
    auto palette = new ubyte[](body.length / 3 * 4);
    foreach (i; 0 .. body.length / 3)
    {
        palette[i * 4 .. i * 4 + 3] = body[i * 3 .. i * 3 + 3];
        palette[i * 4 + 3] = 255;
    }
    return palette;
}

/// tRNS: alpha for palette entries, or the one colour that is transparent.
private struct Transparency
{
    bool present;
    ushort[3] key; // the transparent grey (key[0]) or RGB, in the image's bit depth
}

private Transparency parseTransparency(const(ubyte)[] body, const ref Header h, ubyte[] palette)
{
    Transparency t;
    switch (h.colorType)
    {
    case 3:
        if (palette.length == 0 || body.length > palette.length / 4)
            throw bad("its transparency doesn't match its palette");
        foreach (i, alpha; body)
            palette[i * 4 + 3] = alpha;
        return t; // stored in the palette itself
    case 0:
        if (body.length != 2)
            throw bad("its transparency has the wrong size");
        t.key[0] = bigEndianToNative!ushort(body[0 .. 2]);
        break;
    case 2:
        if (body.length != 6)
            throw bad("its transparency has the wrong size");
        foreach (c; 0 .. 3)
            t.key[c] = bigEndianToNative!ushort(body[c * 2 .. c * 2 + 2][0 .. 2]);
        break;
    default:
        throw bad("it has transparency for a colour type that has alpha already");
    }
    t.present = true;
    return t;
}

// Adam7: where each pass starts and how far apart its pixels are.
private immutable uint[4][7] adam7 = [
    [0, 0, 8, 8], [4, 0, 8, 8], [0, 4, 4, 8], [2, 0, 4, 4], [0, 2, 2, 4], [1, 0, 2, 2], [0, 1, 1, 2],
];

/// One pass of the image: the whole image, or one of Adam7's seven.
private struct Pass
{
    uint x0, y0, dx, dy, columns, rows;
}

private Pass[] passes(const ref Header h)
{
    if (!h.interlaced)
        return [Pass(0, 0, 1, 1, h.width, h.height)];
    Pass[] list;
    foreach (p; adam7)
    {
        const columns = h.width > p[0] ? (h.width - p[0] + p[2] - 1) / p[2] : 0;
        const rows = h.height > p[1] ? (h.height - p[1] + p[3] - 1) / p[3] : 0;
        list ~= Pass(p[0], p[1], p[2], p[3], columns, rows);
    }
    return list;
}

/// Bytes the inflated data must have: each row of each pass, plus a filter byte.
private size_t rawSize(const ref Header h)
{
    size_t size;
    foreach (p; passes(h))
        if (p.columns > 0)
            size += p.rows * (1 + h.rowBytes(p.columns));
    return size;
}

/// Deflate can't do better than about 1:1032, so image data much larger
/// than that bound (plus room for chunking) is not an image of this size.
private size_t maxCompressed(const ref Header h)
{
    return rawSize(h) + rawSize(h) / 2 + 1024 * 1024;
}

/// Inflates +compressed+ (a zlib stream) into exactly +size+ bytes. Feeds
/// zlib small pieces, so a "zip bomb" can't make more than about a megabyte
/// beyond +size+ before it's stopped.
private ubyte[] inflateExactly(const(ubyte)[] compressed, size_t size)
{
    import std.zlib : UnCompress, ZlibException;

    enum piece = 1024;
    auto inflater = new UnCompress();
    auto out_ = new ubyte[](0);
    out_.reserve(size);
    try
    {
        for (size_t i = 0; i < compressed.length; i += piece)
        {
            const end = i + piece < compressed.length ? i + piece : compressed.length;
            out_ ~= cast(const(ubyte)[]) inflater.uncompress(compressed[i .. end]);
            if (out_.length > size)
                break; // anything after the image is ignored, as other decoders do
        }
        if (out_.length < size)
            out_ ~= cast(const(ubyte)[]) inflater.flush();
    }
    catch (ZlibException e)
        throw bad("its image data can't be unpacked (" ~ e.msg ~ ")");
    if (out_.length < size)
        throw bad("its image data is shorter than its size needs");
    return out_[0 .. size];
}

/// Undoes the filters of one pass, in place. +raw+ holds each row with its
/// filter byte first.
private void unfilter(ubyte[] raw, size_t rowBytes, uint rows, uint bitsPerPixel)
{
    const bpp = bitsPerPixel >= 8 ? bitsPerPixel / 8 : 1;
    const stride = rowBytes + 1;
    foreach (y; 0 .. rows)
    {
        auto row = raw[y * stride + 1 .. (y + 1) * stride];
        const(ubyte)[] above = y > 0 ? raw[(y - 1) * stride + 1 .. y * stride] : null;
        const filter = raw[y * stride];
        foreach (i; 0 .. rowBytes)
        {
            const int a = i >= bpp ? row[i - bpp] : 0;
            const int b = above !is null ? above[i] : 0;
            const int c = above !is null && i >= bpp ? above[i - bpp] : 0;
            int predicted;
            switch (filter)
            {
            case 0: predicted = 0; break;
            case 1: predicted = a; break;
            case 2: predicted = b; break;
            case 3: predicted = (a + b) / 2; break;
            case 4: predicted = paeth(a, b, c); break;
            default: throw bad("a row uses an unknown filter");
            }
            row[i] = cast(ubyte)(row[i] + predicted);
        }
    }
}

private int paeth(int a, int b, int c)
{
    import std.math : abs;

    const p = a + b - c;
    const pa = abs(p - a), pb = abs(p - b), pc = abs(p - c);
    if (pa <= pb && pa <= pc)
        return a;
    return pb <= pc ? b : c;
}

private Image toRgba(const ref Header h, ubyte[] raw, const(ubyte)[] palette, const ref Transparency t)
{
    Image image = Image(h.width, h.height, new ubyte[](cast(size_t) h.width * h.height * 4));
    size_t offset;
    foreach (p; passes(h))
    {
        if (p.columns == 0)
            continue;
        const rowBytes = h.rowBytes(p.columns);
        auto data = raw[offset .. offset + p.rows * (rowBytes + 1)];
        offset += data.length;
        unfilter(data, rowBytes, p.rows, h.bitsPerPixel);

        foreach (row; 0 .. p.rows)
        {
            const line = data[row * (rowBytes + 1) + 1 .. (row + 1) * (rowBytes + 1)];
            foreach (column; 0 .. p.columns)
            {
                auto px = image.pixel(p.x0 + column * p.dx, p.y0 + row * p.dy);
                decodePixel(h, line, column, palette, t, px);
            }
        }
    }
    return image;
}

/// Sample +index+ of a row, in the image's bit depth.
private uint sample(const ref Header h, const(ubyte)[] line, size_t index)
{
    switch (h.bitDepth)
    {
    case 16:
        return bigEndianToNative!ushort(line[index * 2 .. index * 2 + 2][0 .. 2]);
    case 8:
        return line[index];
    default:
        const bit = index * h.bitDepth;
        const shift = 8 - h.bitDepth - bit % 8;
        return (line[bit / 8] >> shift) & ((1 << h.bitDepth) - 1);
    }
}

private ubyte to8(const ref Header h, uint value)
{
    if (h.bitDepth == 16)
        return cast(ubyte)(value >> 8);
    if (h.bitDepth == 8)
        return cast(ubyte) value;
    return cast(ubyte)(value * 255 / ((1 << h.bitDepth) - 1));
}

private void decodePixel(const ref Header h, const(ubyte)[] line, uint column, const(ubyte)[] palette,
        const ref Transparency t, ubyte[] px)
{
    const first = cast(size_t) column * h.channels;
    switch (h.colorType)
    {
    case 3:
        const index = sample(h, line, first);
        if (index * 4 >= palette.length)
            throw bad("a pixel uses a colour the palette doesn't have");
        px[] = palette[index * 4 .. index * 4 + 4];
        break;
    case 0:
        const grey = sample(h, line, first);
        px[0] = px[1] = px[2] = to8(h, grey);
        px[3] = t.present && grey == t.key[0] ? 0 : 255;
        break;
    case 4:
        px[0] = px[1] = px[2] = to8(h, sample(h, line, first));
        px[3] = to8(h, sample(h, line, first + 1));
        break;
    case 2:
        uint[3] rgb;
        foreach (c; 0 .. 3)
        {
            rgb[c] = sample(h, line, first + c);
            px[c] = to8(h, rgb[c]);
        }
        px[3] = t.present && rgb[0] == t.key[0] && rgb[1] == t.key[1] && rgb[2] == t.key[2] ? 0 : 255;
        break;
    default: // 6
        foreach (c; 0 .. 4)
            px[c] = to8(h, sample(h, line, first + c));
    }
}

version (unittest)
{
    /// A PNG made of the given chunks, for tests.
    ubyte[] testPng(uint width, uint height, ubyte bitDepth, ubyte colorType, ubyte interlace,
            const(ubyte)[] raw, const(ubyte)[][string] extra = null)
    {
        import std.zlib : compress;

        ubyte[] ihdr;
        ihdr ~= nativeToBigEndian(width)[];
        ihdr ~= nativeToBigEndian(height)[];
        ihdr ~= [bitDepth, colorType, 0, 0, interlace];
        ubyte[] png = signature.dup;
        png ~= chunk("IHDR", ihdr);
        if (auto p = "PLTE" in extra)
            png ~= chunk("PLTE", *p);
        if (auto t = "tRNS" in extra)
            png ~= chunk("tRNS", *t);
        png ~= chunk("IDAT", cast(const(ubyte)[]) compress(raw));
        png ~= chunk("IEND", []);
        return png;
    }

    void assertBadFile(const(ubyte)[] data)
    {
        try
        {
            decodePng(data);
            assert(false, "expected bad_file");
        }
        catch (HelperException e)
            assert(e.code == ErrorCode.badFile, e.msg);
    }
}

unittest
{
    // The CRC is the standard one: every IEND chunk ends in AE 42 60 82.
    assert(chunk("IEND", [])[$ - 4 .. $] == [0xAE, 0x42, 0x60, 0x82]);
}

unittest
{
    // Round trip through the encoder.
    auto image = Image(3, 2, [
        255, 0, 0, 255,  0, 255, 0, 128,  0, 0, 255, 0,
        1, 2, 3, 4,      5, 6, 7, 8,      9, 10, 11, 12,
    ]);
    auto decoded = decodePng(encodePng(image));
    assert(decoded.width == 3 && decoded.height == 2);
    assert(decoded.rgba == image.rgba);
}

unittest
{
    // RGB with every filter, including Paeth; the decoder must undo each one.
    // Two pixels per row, so Sub and Paeth look left.
    ubyte[] raw = [
        0, 10, 20, 30, 40, 50, 60,       // none
        1, 10, 20, 30, 30, 30, 30,       // sub: second pixel = first + 30
        2, 1, 1, 1, 1, 1, 1,             // up: previous row + 1
        3, 0, 0, 0, 0, 0, 0,             // average
        4, 0, 0, 0, 0, 0, 0,             // paeth
    ];
    auto image = decodePng(testPng(2, 5, 8, 2, 0, raw));
    assert(image.pixel(0, 0) == [10, 20, 30, 255] && image.pixel(1, 0) == [40, 50, 60, 255]);
    assert(image.pixel(0, 1) == [10, 20, 30, 255] && image.pixel(1, 1) == [40, 50, 60, 255]);
    assert(image.pixel(0, 2) == [11, 21, 31, 255] && image.pixel(1, 2) == [41, 51, 61, 255]);
    // average: (left + above) / 2; first pixel has no left
    assert(image.pixel(0, 3) == [5, 10, 15, 255]);
    assert(image.pixel(1, 3) == [(5 + 41) / 2, (10 + 51) / 2, (15 + 61) / 2, 255]);
    // paeth with everything equal to the row above picks "above"
    assert(image.pixel(0, 4) == image.pixel(0, 3));
}

unittest
{
    // A 2-bit palette with transparency for its first entry.
    ubyte[] palette = [255, 0, 0, 0, 255, 0, 0, 0, 255];
    ubyte[] raw = [0, 0b00_01_10_00]; // four pixels: 0, 1, 2, 0
    auto image = decodePng(testPng(4, 1, 2, 3, 0, raw, ["PLTE": palette, "tRNS": cast(ubyte[]) [0]]));
    assert(image.pixel(0, 0) == [255, 0, 0, 0]);
    assert(image.pixel(1, 0) == [0, 255, 0, 255]);
    assert(image.pixel(2, 0) == [0, 0, 255, 255]);

    // An index the palette doesn't have.
    assertBadFile(testPng(4, 1, 2, 3, 0, [0, 0b11_000000], ["PLTE": palette]));
    // A palette image without a palette.
    assertBadFile(testPng(4, 1, 2, 3, 0, raw));
}

unittest
{
    // 16-bit grey with alpha, and 1-bit grey with a transparent key.
    auto ga = decodePng(testPng(1, 1, 16, 4, 0, [0, 0x80, 0x01, 0xFF, 0xFF]));
    assert(ga.pixel(0, 0) == [0x80, 0x80, 0x80, 0xFF]);

    auto mono = decodePng(testPng(3, 1, 1, 0, 0, [0, 0b101_00000], ["tRNS": cast(ubyte[]) [0, 0]]));
    assert(mono.pixel(0, 0) == [255, 255, 255, 255]);
    assert(mono.pixel(1, 0) == [0, 0, 0, 0]);
    assert(mono.pixel(2, 0) == [255, 255, 255, 255]);
}

unittest
{
    // Adam7: a 3x3 RGBA image where each pixel's red is its position. The
    // passes that exist for 3x3 are 1 (0,0), 4 (2,0), 5 (0,2) and (2,2),
    // 6 (1,0) (1,2), 7 (0,1) (1,1) (2,1).
    ubyte[] px(ubyte r) { return [r, 0, 0, 255]; }
    ubyte[] raw;
    raw ~= cast(ubyte[])[0] ~ px(0);                       // pass 1: (0,0)
    raw ~= cast(ubyte[])[0] ~ px(2);                       // pass 4: (2,0)
    raw ~= cast(ubyte[])[0] ~ px(6) ~ px(8);               // pass 5: (0,2) (2,2)
    raw ~= cast(ubyte[])[0] ~ px(1);                       // pass 6, row 0: (1,0)
    raw ~= cast(ubyte[])[0] ~ px(7);                       // pass 6, row 1: (1,2)
    raw ~= cast(ubyte[])[0] ~ px(3) ~ px(4) ~ px(5);       // pass 7: row 1
    auto image = decodePng(testPng(3, 3, 8, 6, 1, raw));
    foreach (y; 0 .. 3)
        foreach (x; 0 .. 3)
            assert(image.pixel(x, y)[0] == y * 3 + x);
}

unittest
{
    // Hostile and damaged files.
    auto good = encodePng(Image(2, 2, new ubyte[](16)));
    assertBadFile([]);
    assertBadFile(cast(const(ubyte)[]) "GIF89a not a png");
    foreach (n; [8, 20, 33, good.length - 1])
        assertBadFile(good[0 .. n]); // cut off anywhere

    auto flipped = good.dup;
    flipped[20] ^= 1; // inside IHDR: its CRC no longer matches
    assertBadFile(flipped);

    // A chunk claiming to be longer than the file.
    auto long_ = good.dup;
    long_[8 .. 12] = [0x7F, 0xFF, 0xFF, 0xFF];
    assertBadFile(long_);

    // Too large, wrong bit depth, image data too short or not deflate.
    assertBadFile(testPng(maxDimension + 1, 1, 8, 6, 0, [0, 0, 0, 0, 0]));
    assertBadFile(testPng(1, 1, 3, 2, 0, [0, 0, 0, 0]));
    assertBadFile(testPng(2, 2, 8, 6, 0, [0, 1, 2, 3]));
    assertBadFile(testPng(1, 1, 8, 6, 0, [5, 0, 0, 0, 0])); // unknown filter
}

unittest
{
    // A "zip bomb": 16 MB of zeros in the data of a 1x1 image is cut off
    // after the one row the image needs, and the image still decodes.
    auto bomb = testPng(1, 1, 8, 6, 0, new ubyte[](16 * 1024 * 1024));
    auto image = decodePng(bomb);
    assert(image.pixel(0, 0) == [0, 0, 0, 0]);
}
