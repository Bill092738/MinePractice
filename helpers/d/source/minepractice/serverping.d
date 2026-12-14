// Server List Ping: what the game's multiplayer screen shows about a server
// (MOTD, version, players, latency), asked without logging in. Java Edition
// 1.7 and newer:
//
//   -> Handshake (packet 0x00): protocol version, host, port, next state 1 (status)
//   -> Status Request (0x00, empty)
//   <- Status Response (0x00): a JSON string
//   -> Ping (0x01): an 8-byte number
//   <- Pong (0x01): the same number; the round trip is the latency
//
// Every packet is a VarInt length, a VarInt packet id and the payload.
module minepractice.serverping;

import core.time : Duration, MonoTime, msecs;
import std.json;
import std.socket;

import minepractice.address;
import minepractice.errors;
import minepractice.srv : lookupMinecraftSrv;
import minepractice.text : plainMotd, scrub, stripFormatting;
import minepractice.varint;

enum defaultTimeout = 5000.msecs;

/// The biggest packet accepted: status responses are a few KB, plus a
/// favicon of a few tens of KB.
enum maxPacketLength = 2 * 1024 * 1024;

/// `server.ping` method: params {address, timeout_ms?}. See helpers/d/README.md.
JSONValue serverPingMethod(JSONValue params)
{
    import minepractice.protocol : stringParam;

    auto address = parseServerAddress(stringParam(params, "address"));
    auto timeout = defaultTimeout;
    if (auto t = "timeout_ms" in params.object)
    {
        if (t.type != JSONType.integer || t.integer < 100 || t.integer > 60_000)
            throw new HelperException(ErrorCode.invalidRequest, "\"timeout_ms\" must be between 100 and 60000");
        timeout = t.integer.msecs;
    }
    return ping(address, timeout).toJson();
}

struct ServerStatus
{
    string host; /// what was connected to, after the SRV lookup
    ushort port;
    string versionName;
    long protocol;
    long playersOnline;
    long playersMax;
    string motd;
    long latencyMs;

    JSONValue toJson() const
    {
        JSONValue result;
        result["host"] = host;
        result["port"] = port;
        result["version"] = versionName;
        result["protocol"] = protocol;
        result["players"] = JSONValue(["online": JSONValue(playersOnline), "max": JSONValue(playersMax)]);
        result["motd"] = motd;
        result["latency_ms"] = latencyMs;
        return result;
    }
}

/// Asks the server at +address+ for its status, giving up after +timeout+ in total.
ServerStatus ping(ServerAddress address, Duration timeout)
{
    auto deadline = MonoTime.currTime + timeout;
    auto host = address.host;
    auto port = address.port;
    if (address.trySrv)
        if (auto target = lookupMinecraftSrv(address.host))
        {
            host = target.host;
            port = target.port;
        }

    auto socket = connect(host, port, deadline);
    scope (exit)
        socket.close();
    auto conn = Connection(socket, deadline, host, port);

    // Like the game, the handshake names the host and port it connected to.
    conn.send(packet(0x00, handshakePayload(host, port)) ~ packet(0x00, []));
    auto start = MonoTime.currTime;
    auto response = conn.readPacket(0x00);
    auto statusTime = MonoTime.currTime - start;

    auto status = parseStatus(response, host, port);

    // Some servers close the connection after the status; then the status
    // round trip stands in for the ping.
    status.latencyMs = statusTime.total!"msecs";
    try
    {
        auto sent = MonoTime.currTime;
        conn.send(packet(0x01, longPayload(sent.ticks)));
        conn.readPacket(0x01);
        status.latencyMs = (MonoTime.currTime - sent).total!"msecs";
    }
    catch (HelperException)
    {
    }
    return status;
}

/// Reads a Status Response packet's JSON.
ServerStatus parseStatus(const(ubyte)[] payload, string host, ushort port)
{
    size_t pos = 0;
    JSONValue json;
    try
    {
        auto length = decodeVarInt(payload, pos);
        if (length < 0 || pos + length > payload.length)
            throw new HelperException(ErrorCode.badResponse, "the server's status is cut off");
        json = parseJSON(scrub(cast(const(char)[]) payload[pos .. pos + length]));
    }
    catch (JSONException e)
        throw new HelperException(ErrorCode.badResponse, "the server's status isn't valid JSON: " ~ e.msg);
    catch (VarIntException e)
        throw new HelperException(ErrorCode.badResponse, "the server's status is cut off");
    if (json.type != JSONType.object)
        throw new HelperException(ErrorCode.badResponse, "the server's status isn't a JSON object");

    ServerStatus status;
    status.host = host;
    status.port = port;
    if (auto ver = "version" in json.object)
    {
        status.versionName = stripFormatting(stringField(*ver, "name"));
        status.protocol = intField(*ver, "protocol");
    }
    if (auto players = "players" in json.object)
    {
        status.playersOnline = intField(*players, "online");
        status.playersMax = intField(*players, "max");
    }
    if (auto description = "description" in json.object)
        status.motd = plainMotd(*description);
    return status;
}

private string stringField(JSONValue obj, string name)
{
    if (obj.type != JSONType.object)
        return "";
    auto v = name in obj.object;
    return v !is null && v.type == JSONType.string ? v.str : "";
}

private long intField(JSONValue obj, string name)
{
    if (obj.type != JSONType.object)
        return 0;
    auto v = name in obj.object;
    if (v is null)
        return 0;
    switch (v.type)
    {
    case JSONType.integer:
        return v.integer;
    case JSONType.uinteger:
        return cast(long) v.uinteger;
    case JSONType.float_:
        return cast(long) v.floating;
    default:
        return 0;
    }
}

/// Connects to the first of +host+'s addresses that answers before the deadline.
private Socket connect(string host, ushort port, MonoTime deadline)
{
    Address[] addresses;
    try
        addresses = getAddress(host, port);
    catch (SocketException e)
        // getaddrinfo's own message ("System error", ...) says little.
        throw new HelperException(ErrorCode.serverUnreachable, "no server called " ~ host ~ " was found");
    if (addresses.length == 0)
        throw new HelperException(ErrorCode.serverUnreachable, "no server called " ~ host ~ " was found");

    string lastError = "timed out";
    foreach (address; addresses)
    {
        auto left = deadline - MonoTime.currTime;
        if (left <= Duration.zero)
            break;
        auto socket = new Socket(address.addressFamily, SocketType.STREAM, ProtocolType.TCP);
        try
        {
            socket.blocking = false;
            socket.connect(address);
            auto writable = new SocketSet();
            auto failed = new SocketSet();
            writable.add(socket);
            failed.add(socket);
            if (Socket.select(null, writable, failed, left) <= 0)
            {
                lastError = "timed out";
                socket.close();
                continue;
            }
            int error;
            socket.getOption(SocketOptionLevel.SOCKET, SocketOption.ERROR, error);
            if (error != 0)
            {
                lastError = formatSocketError(error);
                socket.close();
                continue;
            }
            socket.blocking = true;
            return socket;
        }
        catch (SocketException e)
        {
            lastError = e.msg;
            socket.close();
        }
    }
    throw new HelperException(ErrorCode.serverUnreachable,
            "could not connect to " ~ hostPort(host, port) ~ ": " ~ lastError);
}

private string hostPort(string host, ushort port)
{
    import std.conv : to;
    import std.string : indexOf;

    return (host.indexOf(':') >= 0 ? "[" ~ host ~ "]" : host) ~ ":" ~ port.to!string;
}

/// A connected socket, read through a buffer, every read bounded by the deadline.
private struct Connection
{
    Socket socket;
    MonoTime deadline;
    string host;
    ushort port;
    ubyte[] buffer;
    ubyte[4096] chunk;

    void send(const(ubyte)[] data)
    {
        while (data.length > 0)
        {
            setTimeouts();
            auto n = socket.send(data);
            if (n == Socket.ERROR || n == 0)
                throw unreachable("the connection broke");
            data = data[n .. $];
        }
    }

    /// Reads one packet and returns its payload. Fails unless its id is +expectedId+.
    ubyte[] readPacket(int expectedId)
    {
        auto length = readVarInt();
        if (length <= 0 || length > maxPacketLength)
            throw new HelperException(ErrorCode.badResponse,
                    "the server sent a packet of " ~ lengthText(length) ~ " bytes; is it a Minecraft server?");
        fill(length);
        auto body = buffer[0 .. length].dup;
        buffer = buffer[length .. $];

        size_t pos = 0;
        int id;
        try
            id = decodeVarInt(body, pos);
        catch (VarIntException)
            throw new HelperException(ErrorCode.badResponse, "the server sent a damaged packet");
        if (id != expectedId)
            throw new HelperException(ErrorCode.badResponse, "the server didn't answer a status request");
        return body[pos .. $];
    }

    private int readVarInt()
    {
        while (true)
        {
            size_t pos = 0;
            try
            {
                auto value = decodeVarInt(buffer, pos);
                buffer = buffer[pos .. $];
                return value;
            }
            catch (TruncatedVarIntException)
                fill(buffer.length + 1);
            catch (VarIntException)
                throw new HelperException(ErrorCode.badResponse, "the server sent a damaged packet");
        }
    }

    /// Receives until the buffer holds at least +count+ bytes.
    private void fill(size_t count)
    {
        while (buffer.length < count)
        {
            setTimeouts();
            auto n = socket.receive(chunk[]);
            if (n == 0)
                throw unreachable("the server closed the connection without answering"
                        ~ " (servers older than Minecraft 1.7 can't be asked)");
            if (n == Socket.ERROR)
                throw unreachable(wouldHaveBlocked() ? "timed out" : lastSocketError());
            buffer ~= chunk[0 .. n];
        }
    }

    private void setTimeouts()
    {
        auto left = deadline - MonoTime.currTime;
        if (left <= Duration.zero)
            throw unreachable("timed out");
        // A zero timeout would mean "wait forever".
        if (left < 1.msecs)
            left = 1.msecs;
        socket.setOption(SocketOptionLevel.SOCKET, SocketOption.RCVTIMEO, left);
        socket.setOption(SocketOptionLevel.SOCKET, SocketOption.SNDTIMEO, left);
    }

    private HelperException unreachable(string why)
    {
        return new HelperException(ErrorCode.serverUnreachable, hostPort(host, port) ~ ": " ~ why);
    }
}

private string lengthText(int length)
{
    import std.conv : to;

    return length.to!string;
}

private ubyte[] packet(int id, const(ubyte)[] payload)
{
    auto body = encodeVarInt(id) ~ payload;
    return encodeVarInt(cast(int) body.length) ~ body;
}

private ubyte[] handshakePayload(string host, ushort port)
{
    // Protocol version -1: "only asking for the status", which servers accept.
    ubyte[] payload = encodeVarInt(-1);
    payload ~= encodeVarInt(cast(int) host.length);
    payload ~= cast(const(ubyte)[]) host;
    payload ~= [cast(ubyte)(port >> 8), cast(ubyte)(port & 0xFF)];
    payload ~= encodeVarInt(1); // next state: status
    return payload;
}

private ubyte[] longPayload(long value)
{
    import std.bitmanip : nativeToBigEndian;

    return nativeToBigEndian(value).dup;
}

version (unittest)
{
    import core.thread : Thread;

    /// A pretend Minecraft server on localhost that answers one status
    /// request with +status+ (or, with +silent+, accepts and never answers).
    struct FakeServer
    {
        TcpSocket listener;
        Thread thread;
        ushort port;

        this(string status, bool answerPing = true, bool silent = false)
        {
            listener = new TcpSocket();
            listener.setOption(SocketOptionLevel.SOCKET, SocketOption.REUSEADDR, true);
            listener.bind(new InternetAddress("127.0.0.1", 0));
            listener.listen(1);
            port = (cast(InternetAddress) listener.localAddress).port;
            auto l = listener;
            thread = new Thread({ serve(l, status, answerPing, silent); });
            thread.start();
        }

        void stop()
        {
            thread.join();
            listener.close();
        }

        static void serve(TcpSocket listener, string status, bool answerPing, bool silent)
        {
            auto client = listener.accept();
            scope (exit)
                client.close();
            ubyte[] received;
            ubyte[512] chunk;
            // Handshake and status request.
            while (countPackets(received) < 2)
            {
                auto n = client.receive(chunk[]);
                if (n <= 0)
                    return;
                received ~= chunk[0 .. n];
            }
            if (silent)
            {
                Thread.sleep(400.msecs);
                return;
            }
            auto json = cast(const(ubyte)[]) status;
            client.send(packet(0x00, encodeVarInt(cast(int) json.length) ~ json));
            if (!answerPing)
                return;
            received = [];
            while (countPackets(received) < 1)
            {
                auto n = client.receive(chunk[]);
                if (n <= 0)
                    return;
                received ~= chunk[0 .. n];
            }
            size_t pos = 0;
            auto length = decodeVarInt(received, pos);
            client.send(encodeVarInt(length) ~ received[pos .. pos + length]); // pong: the ping, echoed
        }

        static int countPackets(const(ubyte)[] data)
        {
            int count = 0;
            size_t pos = 0;
            while (pos < data.length)
            {
                try
                {
                    auto length = decodeVarInt(data, pos);
                    if (pos + length > data.length)
                        break;
                    pos += length;
                    count++;
                }
                catch (VarIntException)
                    break;
            }
            return count;
        }
    }
}

unittest
{
    auto server = FakeServer(`{"version": {"name": "§a1.21.4", "protocol": 769},
        "players": {"max": 20, "online": 3, "sample": []},
        "description": {"text": "A ", "extra": [{"text": "§6Minecraft", "bold": true}, " Server"]},
        "favicon": "data:image/png;base64,AAAA"}`);
    scope (exit)
        server.stop();

    auto status = ping(parseServerAddress("127.0.0.1:" ~ portText(server.port)), 2000.msecs);
    assert(status.versionName == "1.21.4");
    assert(status.protocol == 769);
    assert(status.playersOnline == 3 && status.playersMax == 20);
    assert(status.motd == "A Minecraft Server");
    assert(status.host == "127.0.0.1" && status.port == server.port);
    assert(status.latencyMs >= 0 && status.latencyMs < 2000);
}

unittest
{
    // A server that hangs up after the status still has a status.
    auto server = FakeServer(`{"description": "hi", "players": {"online": 0, "max": 1}}`, false);
    scope (exit)
        server.stop();

    auto status = ping(parseServerAddress("127.0.0.1:" ~ portText(server.port)), 2000.msecs);
    assert(status.motd == "hi" && status.versionName == "");
}

unittest
{
    import std.exception : collectException;

    // Not JSON.
    auto garbage = FakeServer(`<html>`);
    auto e = collectException!HelperException(ping(parseServerAddress("127.0.0.1:" ~ portText(garbage.port)), 2000.msecs));
    garbage.stop();
    assert(e !is null && e.code == ErrorCode.badResponse);

    // Accepts, then says nothing: the deadline holds.
    auto silent = FakeServer(``, true, true);
    auto start = MonoTime.currTime;
    e = collectException!HelperException(ping(parseServerAddress("127.0.0.1:" ~ portText(silent.port)), 200.msecs));
    auto took = MonoTime.currTime - start;
    silent.stop();
    assert(e !is null && e.code == ErrorCode.serverUnreachable);
    assert(took < 1000.msecs);

    // Nobody listening.
    auto closed = new TcpSocket();
    closed.bind(new InternetAddress("127.0.0.1", 0));
    auto port = (cast(InternetAddress) closed.localAddress).port;
    closed.close();
    e = collectException!HelperException(ping(parseServerAddress("127.0.0.1:" ~ portText(port)), 2000.msecs));
    assert(e !is null && e.code == ErrorCode.serverUnreachable);
}

unittest
{
    import std.exception : collectException;

    // Unknown host names fail quickly, with the right code.
    auto e = collectException!HelperException(ping(parseServerAddress("nonexistent.invalid:25566"), 2000.msecs));
    assert(e !is null && e.code == ErrorCode.serverUnreachable);
}

version (unittest) private string portText(ushort port)
{
    import std.conv : to;

    return port.to!string;
}
