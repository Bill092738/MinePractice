// Server List Ping: query a Minecraft server's status (MOTD, version,
// player count) without logging in. Skeleton — see docs/D-HELPERS.md.
//
// Protocol sketch (Java Edition, 1.7+):
//   -> Handshake packet (id 0x00): protocol version, host, port, next state=1
//   -> Status Request packet (id 0x00, empty)
//   <- Status Response packet (id 0x00): JSON string
//   -> Ping packet (id 0x01): int64 payload
//   <- Pong packet (id 0x01): same payload; round-trip time is the latency
// Every packet is framed as: VarInt length, VarInt packet id, payload.
module minepractice.serverping;

import core.time : Duration, MonoTime, seconds;
import std.json;
import std.socket;

import app : HelperException;
import minepractice.varint;

/// `server.ping` method: params {host, port?, timeout_ms?}.
JSONValue serverPing(JSONValue params)
{
    auto host = params["host"].str;
    auto port = ("port" in params) ? cast(ushort) params["port"].integer : 25_565;
    auto timeout = ("timeout_ms" in params)
        ? params["timeout_ms"].integer.msecs : 5.seconds;

    auto status = ping(host, port, timeout);

    JSONValue result;
    result["version"] = status.versionName;
    result["protocol"] = status.protocol;
    result["players"] = ["online": JSONValue(status.playersOnline),
        "max": JSONValue(status.playersMax)];
    result["motd"] = status.motd;
    result["latency_ms"] = status.latencyMs;
    // TODO: favicon (base64 PNG in the response) — pass through or drop.
    return result;
}

struct ServerStatus
{
    string versionName;
    int protocol;
    int playersOnline;
    int playersMax;
    string motd;
    long latencyMs;
}

ServerStatus ping(string host, ushort port, Duration timeout)
{
    auto socket = new TcpSocket();
    scope (exit)
        socket.close();
    socket.setOption(SocketOptionLevel.SOCKET, SocketOption.RCVTIMEO, timeout);
    socket.setOption(SocketOptionLevel.SOCKET, SocketOption.SNDTIMEO, timeout);

    try
        socket.connect(new InternetAddress(host, port));
    catch (SocketException e)
        throw new HelperException("http_error",
            "could not reach " ~ host ~ ": " ~ e.msg);

    // Handshake + status request.
    socket.send(packet(0x00, handshakePayload(host, port)));
    socket.send(packet(0x00, []));

    auto response = readPacket(socket);
    // TODO: parse response JSON into ServerStatus (version.name,
    // version.protocol, players.online/max, description -> plain MOTD text;
    // description may be a chat component tree, not just a string).

    // Ping/pong for latency.
    auto start = MonoTime.currTime;
    socket.send(packet(0x01, longPayload(start.ticks)));
    readPacket(socket); // pong
    auto latency = MonoTime.currTime - start;

    ServerStatus status;
    status.latencyMs = latency.total!"msecs";
    return status;
}

private ubyte[] packet(int id, const(ubyte)[] payload)
{
    auto body = encodeVarInt(id) ~ payload;
    return encodeVarInt(cast(int) body.length) ~ body;
}

private ubyte[] handshakePayload(string host, ushort port)
{
    // Protocol version -1: "pinging, don't care" is accepted by vanilla.
    ubyte[] payload = encodeVarInt(-1);
    payload ~= encodeVarInt(cast(int) host.length);
    payload ~= cast(const(ubyte)[]) host;
    payload ~= [cast(ubyte)(port >> 8), cast(ubyte)(port & 0xFF)];
    payload ~= encodeVarInt(1); // next state: status
    return payload;
}

private ubyte[] longPayload(long value)
{
    ubyte[] payload;
    foreach_reverse (i; 0 .. 8)
        payload ~= cast(ubyte)(value >> (i * 8));
    return payload;
}

/// Read one length-prefixed packet; returns its payload after the packet id.
private ubyte[] readPacket(Socket socket)
{
    // TODO: buffered reader. Reading byte-by-byte for the length prefix and
    // then exactly N bytes is correct but chatty; fine for a skeleton.
    ubyte[] header;
    ubyte[1] one;
    int length;
    size_t pos;
    do
    {
        enforce(socket.receive(one) == 1, "connection closed");
        header ~= one[0];
        pos = 0;
        try
            length = decodeVarInt(header, pos);
        catch (Exception)
            continue; // need more bytes
    }
    while (pos < header.length);

    auto body = new ubyte[length];
    size_t got = 0;
    while (got < body.length)
    {
        auto n = socket.receive(body[got .. $]);
        enforce(n > 0, "connection closed mid-packet");
        got += n;
    }

    size_t idPos = 0;
    decodeVarInt(body, idPos); // packet id; caller checks TODO
    return body[idPos .. $];
}

import std.exception : enforce;
import core.time : msecs;
