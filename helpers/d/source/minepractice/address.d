// Server addresses as players type them, read the way the game reads them:
// "host", "host:port", "[IPv6]:port" or a bare IPv6 address.
module minepractice.address;

import minepractice.errors;

enum ushort defaultPort = 25_565;

struct ServerAddress
{
    string host;
    ushort port = defaultPort;

    /// Whether to look for a _minecraft._tcp SRV record first. The game does
    /// that for every address on the default port; an IP address has none.
    bool trySrv() const => port == defaultPort && !isIpLiteral(host);
}

/// Throws HelperException (invalid_request) for something that isn't an address.
ServerAddress parseServerAddress(string text)
{
    import std.algorithm : canFind, count;
    import std.conv : ConvException, to;
    import std.string : indexOf, lastIndexOf, strip;

    auto s = text.strip;
    ServerAddress address;
    string port;

    if (s.length > 0 && s[0] == '[')
    {
        auto close = s.indexOf(']');
        if (close < 0)
            throw invalid(text);
        address.host = s[1 .. close];
        auto rest = s[close + 1 .. $];
        if (rest.length > 0)
        {
            if (rest[0] != ':')
                throw invalid(text);
            port = rest[1 .. $];
            if (port.length == 0)
                throw invalid(text);
        }
    }
    else if (s.count(':') == 1)
    {
        auto colon = s.lastIndexOf(':');
        address.host = s[0 .. colon];
        port = s[colon + 1 .. $];
        if (port.length == 0)
            throw invalid(text);
    }
    else
        address.host = s; // a host name, or an IPv6 address without a port

    if (address.host.length == 0 || address.host.canFind(' ', '/', '[', ']'))
        throw invalid(text);
    if (port.length > 0)
    {
        try
        {
            auto number = port.to!uint;
            if (number < 1 || number > ushort.max)
                throw invalid(text);
            address.port = cast(ushort) number;
        }
        catch (ConvException)
            throw invalid(text);
    }
    return address;
}

private HelperException invalid(string text)
{
    return new HelperException(ErrorCode.invalidRequest, "not a server address: \"" ~ text ~ "\"");
}

/// Whether +host+ is a literal IPv4 or IPv6 address rather than a name.
bool isIpLiteral(string host)
{
    import std.algorithm : all, canFind;
    import std.ascii : isDigit;
    import std.string : split;

    if (host.canFind(':'))
        return true;
    auto parts = host.split('.');
    return parts.length == 4 && parts.all!(p => p.length > 0 && p.length <= 3 && p.all!isDigit);
}

unittest
{
    import std.exception : assertThrown;

    auto a = parseServerAddress("mc.example.com");
    assert(a.host == "mc.example.com" && a.port == 25_565 && a.trySrv);

    a = parseServerAddress("  mc.example.com:25566 ");
    assert(a.host == "mc.example.com" && a.port == 25_566 && !a.trySrv);

    // The default port, written out, still gets the SRV lookup, as in the game.
    assert(parseServerAddress("mc.example.com:25565").trySrv);

    a = parseServerAddress("192.168.1.5");
    assert(a.host == "192.168.1.5" && a.port == 25_565 && !a.trySrv);

    a = parseServerAddress("[::1]:25570");
    assert(a.host == "::1" && a.port == 25_570);

    a = parseServerAddress("2001:db8::1");
    assert(a.host == "2001:db8::1" && a.port == 25_565 && !a.trySrv);

    a = parseServerAddress("[2001:db8::1]");
    assert(a.host == "2001:db8::1" && a.port == 25_565);

    foreach (bad; ["", "  ", ":25565", "host:", "host:0", "host:65536", "host:abc", "[::1", "[::1]x",
            "[::1]:", "a b", "http://x"])
        assertThrown!HelperException(parseServerAddress(bad));
}
