// SRV records: a server can publish "_minecraft._tcp.<name>" in DNS to say
// which host and port actually serve <name>, so players type a short address
// without a port. The game looks for one on every address that uses the
// default port; many servers can't be reached without it.
//
// Phobos has no SRV lookup, so this asks the system's resolver: res_query on
// Linux (it honours /etc/resolv.conf, systemd-resolved, VPNs, ...) and
// DnsQuery_W on Windows.
module minepractice.srv;

struct SrvTarget
{
    string host;
    ushort port;
}

struct SrvRecord
{
    ushort priority;
    ushort weight;
    ushort port;
    string target;
}

/// The host and port the SRV record for +host+ points at, or null if there
/// is none (or DNS can't be asked). Never throws: without a record, the game
/// connects to the address itself, and so do we.
SrvTarget* lookupMinecraftSrv(string host) nothrow
{
    try
    {
        auto records = querySrv("_minecraft._tcp." ~ host);
        auto best = pick(records);
        return best is null ? null : new SrvTarget(best.target, best.port);
    }
    catch (Exception)
        return null;
}

/// The record to use: lowest priority first, then the highest weight. (The
/// game takes the first record DNS returns; this is what RFC 2782 means by
/// that order, without the random weighting nobody relies on for this.)
const(SrvRecord)* pick(const(SrvRecord)[] records)
{
    const(SrvRecord)* best = null;
    foreach (ref r; records)
    {
        if (r.target.length == 0 || r.port == 0)
            continue; // "." means "no service here"
        if (best is null || r.priority < best.priority || (r.priority == best.priority && r.weight > best.weight))
            best = &r;
    }
    return best;
}

version (Posix)
{
    private extern (C) int res_query(const(char)* dname, int cls, int type, ubyte* answer, int anslen) nothrow @nogc;

    private SrvRecord[] querySrv(string name)
    {
        import std.string : toStringz;

        enum classIn = 1;
        enum typeSrv = 33;
        auto answer = new ubyte[65_535];
        auto length = res_query(name.toStringz, classIn, typeSrv, answer.ptr, cast(int) answer.length);
        if (length <= 0)
            return null; // no such name, no record, or no DNS
        return parseSrvAnswer(answer[0 .. length]);
    }
}
else version (Windows)
{
    import core.sys.windows.windef : DWORD, PVOID, WORD;

    pragma(lib, "dnsapi");

    private enum WORD DNS_TYPE_SRV = 0x0021;
    private enum DWORD DNS_QUERY_STANDARD = 0;
    private enum int DnsFreeRecordList = 1;

    private struct DNS_SRV_DATAW
    {
        const(wchar)* pNameTarget;
        WORD wPriority;
        WORD wWeight;
        WORD wPort;
        WORD Pad;
    }

    // windns.h's DNS_RECORDW, up to the start of its data union; only the
    // SRV member of the union is read.
    private struct DNS_RECORDW
    {
        DNS_RECORDW* pNext;
        const(wchar)* pName;
        WORD wType;
        WORD wDataLength;
        DWORD Flags;
        DWORD dwTtl;
        DWORD dwReserved;
        DNS_SRV_DATAW Srv;
    }

    private extern (Windows) int DnsQuery_W(const(wchar)* name, WORD type, DWORD options, PVOID extra,
            DNS_RECORDW** results, PVOID* reserved) nothrow @nogc;
    private extern (Windows) void DnsRecordListFree(DNS_RECORDW* list, int freeType) nothrow @nogc;

    private SrvRecord[] querySrv(string name)
    {
        import core.stdc.wchar_ : wcslen;
        import std.conv : to;
        import std.utf : toUTF16z;

        DNS_RECORDW* results;
        if (DnsQuery_W(name.toUTF16z, DNS_TYPE_SRV, DNS_QUERY_STANDARD, null, &results, null) != 0)
            return null;
        scope (exit)
            DnsRecordListFree(results, DnsFreeRecordList);

        SrvRecord[] records;
        for (auto r = results; r !is null; r = r.pNext)
        {
            // The answer can include other records, such as the target's address.
            if (r.wType != DNS_TYPE_SRV || r.Srv.pNameTarget is null)
                continue;
            auto target = r.Srv.pNameTarget[0 .. wcslen(r.Srv.pNameTarget)].to!string;
            records ~= SrvRecord(r.Srv.wPriority, r.Srv.wWeight, r.Srv.wPort, trimDot(target));
        }
        return records;
    }
}

private string trimDot(string name)
{
    return name.length > 0 && name[$ - 1] == '.' ? name[0 .. $ - 1] : name;
}

/// The SRV records in a DNS response message (RFC 1035 section 4, RFC 2782).
/// Throws on a malformed message.
SrvRecord[] parseSrvAnswer(const(ubyte)[] message)
{
    import std.exception : enforce;

    size_t pos = 0;
    ushort u16()
    {
        enforce(pos + 2 <= message.length, "truncated DNS message");
        auto v = cast(ushort)((message[pos] << 8) | message[pos + 1]);
        pos += 2;
        return v;
    }

    enforce(message.length >= 12, "truncated DNS header");
    pos = 4;
    auto questions = u16();
    auto answers = u16();
    pos = 12;

    foreach (_; 0 .. questions)
    {
        readName(message, pos);
        pos += 4; // type, class
    }

    SrvRecord[] records;
    foreach (_; 0 .. answers)
    {
        readName(message, pos);
        auto type = u16();
        u16(); // class
        pos += 4; // TTL
        auto length = u16();
        enforce(pos + length <= message.length, "truncated DNS record");
        auto end = pos + length;
        if (type == 33)
        {
            auto priority = u16();
            auto weight = u16();
            auto port = u16();
            auto target = readName(message, pos);
            records ~= SrvRecord(priority, weight, port, target);
        }
        pos = end;
    }
    return records;
}

/// Reads a domain name at +pos+, following compression pointers, and moves
/// +pos+ past it (past the pointer, if it ends in one).
private string readName(const(ubyte)[] message, ref size_t pos)
{
    import std.exception : enforce;

    string name;
    size_t at = pos;
    bool jumped = false;
    int jumps = 0;
    while (true)
    {
        enforce(at < message.length, "truncated DNS name");
        auto length = message[at];
        if ((length & 0xC0) == 0xC0)
        {
            enforce(at + 1 < message.length, "truncated DNS pointer");
            enforce(++jumps <= 32, "DNS name pointer loop");
            if (!jumped)
                pos = at + 2;
            jumped = true;
            at = ((length & 0x3F) << 8) | message[at + 1];
            continue;
        }
        enforce((length & 0xC0) == 0, "unknown DNS label type");
        at += 1;
        if (length == 0)
            break;
        enforce(at + length <= message.length, "truncated DNS label");
        if (name.length > 0)
            name ~= '.';
        name ~= cast(const(char)[]) message[at .. at + length];
        at += length;
    }
    if (!jumped)
        pos = at;
    return name;
}

unittest
{
    // A response for _minecraft._tcp.example.com with two SRV records; the
    // second one's target is compressed (a pointer to "example.com" in the question).
    ubyte[] message = [
        0x12, 0x34, 0x81, 0x80, 0, 1, 0, 2, 0, 0, 0, 0, // header: 1 question, 2 answers
        10, '_', 'm', 'i', 'n', 'e', 'c', 'r', 'a', 'f', 't', 4, '_', 't', 'c', 'p',
        7, 'e', 'x', 'a', 'm', 'p', 'l', 'e', 3, 'c', 'o', 'm', 0, // question name
        0, 33, 0, 1, // type SRV, class IN
        // answer 1: name is a pointer to the question; priority 10, weight 5, port 25570, target mc1.example.com
        0xC0, 12, 0, 33, 0, 1, 0, 0, 1, 0, 0, 23,
        0, 10, 0, 5, 0x63, 0xE2, 3, 'm', 'c', '1', 7, 'e', 'x', 'a', 'm', 'p', 'l', 'e', 3, 'c', 'o', 'm', 0,
        // answer 2: priority 1, weight 0, port 25565, target mc2 + pointer to "example.com" (offset 28)
        0xC0, 12, 0, 33, 0, 1, 0, 0, 1, 0, 0, 12,
        0, 1, 0, 0, 0x63, 0xDD, 3, 'm', 'c', '2', 0xC0, 28,
    ];
    auto records = parseSrvAnswer(message);
    assert(records.length == 2);
    assert(records[0] == SrvRecord(10, 5, 25_570, "mc1.example.com"));
    assert(records[1] == SrvRecord(1, 0, 25_565, "mc2.example.com"));
    assert(pick(records).target == "mc2.example.com");
}

unittest
{
    import std.exception : assertThrown;

    assert(pick([]) is null);
    assert(pick([SrvRecord(0, 0, 0, "")]) is null);
    assert(pick([SrvRecord(5, 1, 1, "a"), SrvRecord(5, 9, 2, "b")]).target == "b");

    // Truncated and looping messages are rejected, not crashed on.
    assertThrown(parseSrvAnswer([0, 0, 0, 0]));
    ubyte[] loop = [0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0xC0, 12];
    assertThrown(parseSrvAnswer(loop));
}
