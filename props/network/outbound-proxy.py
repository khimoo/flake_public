"""HTTP proxy that goes out through a SOCKS5 proxy, or directly when that fails."""

import argparse
import asyncio
import contextlib
import ipaddress
import ssl
import struct
from urllib.parse import urlsplit

HEADER_LIMIT = 64 * 1024
CHUNK = 64 * 1024
CLIENT_TIMEOUT = 30
DIRECT_TIMEOUT = 20


class BadRequest(Exception):
    pass


def split_address(text, default_port=None):
    """host:port, [v6]:port or host, as (host, port)."""
    try:
        url = urlsplit("//" + text)
        host, port = url.hostname, url.port or default_port
    except ValueError as error:
        raise BadRequest(text) from error
    if not host or not port or url.path or url.query or url.fragment or "@" in text:
        raise BadRequest(text)
    return host, port


def parse_request(head):
    """(host, port, whether to wrap in TLS, bytes to send upstream); the bytes are None for CONNECT."""
    request, *fields = head[:-4].split(b"\r\n")
    try:
        method, target, version = request.decode("ascii").split(" ")
    except ValueError as error:
        raise BadRequest("request line") from error
    if not version.startswith("HTTP/1."):
        raise BadRequest(version)
    if method == "CONNECT":
        return *split_address(target), False, None
    scheme, separator, rest = target.partition("://")
    default_port = {"http": 80, "https": 443}.get(scheme.lower())
    if not separator or default_port is None:
        raise BadRequest(target)
    end = min((rest.find(c) for c in "/?#" if c in rest), default=len(rest))
    host, port = split_address(rest[:end], default_port)
    path = rest[end:].partition("#")[0]
    if not path.startswith("/"):
        path = "/" + path
    # One request per connection: the next one on a kept connection could name another host.
    names = (b"connection", b"keep-alive", b"proxy-connection", b"proxy-authorization")
    kept = [f for f in fields if f.partition(b":")[0].strip().lower() not in names]
    lines = [f"{method} {path} {version}".encode(), *kept, b"Connection: close"]
    return host, port, default_port == 443, b"\r\n".join(lines) + b"\r\n\r\n"


def socks_address(host):
    try:
        address = ipaddress.ip_address(host)
    except ValueError:
        name = host.encode("idna")
        return b"\x03" + bytes([len(name)]) + name
    return (b"\x01" if address.version == 4 else b"\x04") + address.packed


async def close(writer):
    writer.close()
    with contextlib.suppress(OSError):
        await writer.wait_closed()


async def open_socks(socks, host, port):
    reader, writer = await asyncio.open_connection(*socks)
    try:
        writer.write(b"\x05\x01\x00")
        await writer.drain()
        if await reader.readexactly(2) != b"\x05\x00":
            raise ConnectionError("SOCKS5 authentication refused")
        writer.write(b"\x05\x01\x00" + socks_address(host) + struct.pack(">H", port))
        await writer.drain()
        _, status, _, kind = await reader.readexactly(4)
        if status != 0:
            raise ConnectionError(f"SOCKS5 status {status}")
        length = {1: 4, 4: 16}.get(kind) or (await reader.readexactly(1))[0]
        await reader.readexactly(length + 2)
    except BaseException:
        writer.close()
        raise
    return reader, writer


async def open_upstream(socks, socks_timeout, host, port):
    try:
        return await asyncio.wait_for(open_socks(socks, host, port), socks_timeout)
    except (OSError, EOFError, ValueError, TimeoutError) as error:
        print(f"direct: {host}:{port}: {error!r}", flush=True)
    return await asyncio.wait_for(asyncio.open_connection(host, port), DIRECT_TIMEOUT)


async def copy(reader, writer):
    while data := await reader.read(CHUNK):
        writer.write(data)
        await writer.drain()
    if writer.can_write_eof():
        writer.write_eof()


async def relay(client, upstream):
    tasks = [
        asyncio.create_task(copy(client[0], upstream[1])),
        asyncio.create_task(copy(upstream[0], client[1])),
    ]
    try:
        # An error on one side ends both; an ordinary end of one side leaves the other open.
        await asyncio.gather(*tasks)
    except OSError:
        pass
    finally:
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


async def handle(reader, writer, socks, socks_timeout, tls):
    async def refuse(status):
        writer.write(f"HTTP/1.1 {status}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".encode())
        with contextlib.suppress(OSError):
            await writer.drain()

    try:
        try:
            head = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), CLIENT_TIMEOUT)
            host, port, secure, request = parse_request(head)
        except (BadRequest, asyncio.LimitOverrunError):
            return await refuse("400 Bad Request")
        except (OSError, EOFError, TimeoutError):
            return
        try:
            upstream = await open_upstream(socks, socks_timeout, host, port)
        except (OSError, ValueError, TimeoutError) as error:
            print(f"failed: {host}:{port}: {error!r}", flush=True)
            return await refuse("502 Bad Gateway")
        try:
            if secure:
                # axios sends https:// URLs to a proxy like this instead of using CONNECT.
                try:
                    await upstream[1].start_tls(
                        tls, server_hostname=host, ssl_handshake_timeout=DIRECT_TIMEOUT
                    )
                except (OSError, ValueError) as error:
                    print(f"failed: {host}:{port}: {error!r}", flush=True)
                    return await refuse("502 Bad Gateway")
            if request is None:
                writer.write(b"HTTP/1.1 200 Connection established\r\n\r\n")
            else:
                upstream[1].write(request)
            await relay((reader, writer), upstream)
        finally:
            await close(upstream[1])
    finally:
        await close(writer)


async def serve(listen, socks, socks_timeout):
    tls = ssl.create_default_context()
    server = await asyncio.start_server(
        lambda r, w: handle(r, w, socks, socks_timeout, tls), *listen, limit=HEADER_LIMIT
    )
    print("listening on {}:{}".format(*server.sockets[0].getsockname()[:2]), flush=True)
    async with server:
        await server.serve_forever()


def main():
    def address(text):
        host, _, port = text.rpartition(":")
        return host, int(port)

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--listen", type=address, required=True, metavar="HOST:PORT")
    parser.add_argument("--socks", type=address, required=True, metavar="HOST:PORT")
    parser.add_argument("--socks-timeout", type=float, default=10, metavar="SECONDS")
    args = parser.parse_args()
    with contextlib.suppress(KeyboardInterrupt):
        asyncio.run(serve(args.listen, args.socks, args.socks_timeout))


if __name__ == "__main__":
    main()
