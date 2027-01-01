"""The outbound HTTP proxy: through SOCKS5 while it works, directly when it does not."""

import contextlib
import http.client
import http.server
import os
import pathlib
import socket
import ssl
import struct
import subprocess
import sys
import tempfile
import threading
import unittest

SCRIPT = sys.argv.pop(1)


def serve(handler):
    """Runs handler(connection) for every connection; returns the listening socket."""
    listener = socket.create_server(("127.0.0.1", 0))

    def accept():
        with contextlib.suppress(OSError):
            while True:
                threading.Thread(target=handler, args=(listener.accept()[0],), daemon=True).start()

    threading.Thread(target=accept, daemon=True).start()
    return listener


def closed_port():
    with socket.create_server(("127.0.0.1", 0)) as s:
        return s.getsockname()[1]


def pump(source, target):
    with contextlib.suppress(OSError):
        while data := source.recv(65536):
            target.sendall(data)
        target.shutdown(socket.SHUT_WR)


class Origin(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.reply(f"GET {self.path} {self.headers.get('Proxy-Authorization')}".encode())

    def do_POST(self):
        self.reply(b"POST " + self.rfile.read(int(self.headers["Content-Length"])))

    def reply(self, body):
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


class OutboundProxy(unittest.TestCase):
    def setUp(self):
        self.origin = self.serve_origin()
        self.requested = []

    def serve_origin(self, tls=None):
        origin = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Origin)
        if tls:
            origin.socket = tls.wrap_socket(origin.socket, server_side=True)
        threading.Thread(target=origin.serve_forever, daemon=True).start()
        self.addCleanup(origin.server_close)
        self.addCleanup(origin.shutdown)
        return origin.server_port

    def socks(self, status=0):
        """A SOCKS5 server that sends every destination to the origin, so any name is reachable only through it."""

        def handler(conn):
            stream = conn.makefile("rb")
            stream.read(3)
            conn.sendall(b"\x05\x00")
            kind = stream.read(4)[3]
            host = stream.read(stream.read(1)[0] if kind == 3 else 4)
            port = struct.unpack(">H", stream.read(2))[0]
            self.requested.append((kind, host, port))
            conn.sendall(bytes([5, status, 0, 1]) + bytes(6))
            if status:
                return conn.close()
            upstream = socket.create_connection(("127.0.0.1", self.origin))
            threading.Thread(target=pump, args=(upstream, conn), daemon=True).start()
            with contextlib.suppress(OSError):
                while data := stream.read1(65536):
                    upstream.sendall(data)
                upstream.shutdown(socket.SHUT_WR)

        listener = serve(handler)
        self.addCleanup(listener.close)
        return listener.getsockname()[1]

    def proxy(self, socks_port, **env):
        process = subprocess.Popen(
            [sys.executable, SCRIPT, "--listen", "127.0.0.1:0"]
            + ["--socks", f"127.0.0.1:{socks_port}", "--socks-timeout", "1"],
            stdout=subprocess.PIPE,
            text=True,
            env=os.environ | env,
        )
        self.addCleanup(process.stdout.close)
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        return int(process.stdout.readline().rpartition(":")[2])

    def get(self, proxy, host, port, tunnel, scheme="http"):
        conn = http.client.HTTPConnection("127.0.0.1", proxy, timeout=10)
        self.addCleanup(conn.close)
        if tunnel:
            conn.set_tunnel(host, port)
            conn.request("GET", "/x?y=1")
        else:
            headers = {"Proxy-Authorization": "secret"}
            conn.request("GET", f"{scheme}://{host}:{port}/x?y=1", headers=headers)
        response = conn.getresponse()
        return response.status, response.read()

    def test_goes_through_socks_with_the_name_unresolved(self):
        proxy = self.proxy(self.socks())
        for tunnel in (True, False):
            with self.subTest(tunnel=tunnel):
                self.requested.clear()
                self.assertEqual(
                    self.get(proxy, "only-remote.invalid", 8443, tunnel), (200, b"GET /x?y=1 None")
                )
                self.assertEqual(self.requested, [(3, b"only-remote.invalid", 8443)])

    def test_sends_https_urls_over_verified_tls(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        key, certificate = (str(pathlib.Path(directory.name, n)) for n in ("key.pem", "cert.pem"))
        subprocess.run(
            ["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes"]
            + ["-keyout", key, "-out", certificate, "-subj", "/CN=test"]
            + ["-addext", "subjectAltName=DNS:only-remote.invalid"],
            check=True,
            capture_output=True,
        )
        tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        tls.load_cert_chain(certificate, key)
        self.origin = self.serve_origin(tls)
        trusting = self.proxy(self.socks(), SSL_CERT_FILE=certificate, NIX_SSL_CERT_FILE=certificate)
        cases = {
            "trusted": (trusting, "only-remote.invalid", (200, b"GET /x?y=1 None")),
            "another name": (trusting, "other.invalid", (502, b"")),
            "unknown issuer": (self.proxy(self.socks()), "only-remote.invalid", (502, b"")),
        }
        for name, (proxy, host, expected) in cases.items():
            with self.subTest(certificate=name):
                self.assertEqual(self.get(proxy, host, 443, False, "https"), expected)

    def test_goes_directly_when_socks_fails(self):
        silent = serve(lambda conn: conn.recv(1) and threading.Event().wait())
        self.addCleanup(silent.close)
        cases = {
            "stopped": closed_port(),
            "refusing": self.socks(status=5),
            "silent": silent.getsockname()[1],
        }
        for name, socks_port in cases.items():
            proxy = self.proxy(socks_port)
            for tunnel in (True, False):
                with self.subTest(socks=name, tunnel=tunnel):
                    self.assertEqual(
                        self.get(proxy, "localhost", self.origin, tunnel), (200, b"GET /x?y=1 None")
                    )

    def test_recovers_when_socks_comes_back(self):
        port = closed_port()
        proxy = self.proxy(port)
        self.assertEqual(self.get(proxy, "localhost", self.origin, True)[0], 200)
        self.assertEqual(self.requested, [])
        backend = self.socks()
        with socket.create_server(("127.0.0.1", port)) as listener:

            def forward():
                conn = listener.accept()[0]
                upstream = socket.create_connection(("127.0.0.1", backend))
                threading.Thread(target=pump, args=(upstream, conn), daemon=True).start()
                pump(conn, upstream)

            threading.Thread(target=forward, daemon=True).start()
            self.assertEqual(self.get(proxy, "only-remote.invalid", 80, True)[0], 200)

    def test_reports_an_unreachable_destination_and_keeps_serving(self):
        proxy = self.proxy(closed_port())
        with socket.create_connection(("127.0.0.1", proxy), timeout=10) as conn:
            conn.sendall(f"CONNECT 127.0.0.1:{closed_port()} HTTP/1.1\r\n\r\n".encode())
            self.assertTrue(conn.recv(100).startswith(b"HTTP/1.1 502 "))
        for request in (b"nonsense\r\n\r\n", b"GET / HTTP/1.1\r\n\r\n", b"CONNECT x:y HTTP/1.1\r\n\r\n"):
            with self.subTest(request=request):
                with socket.create_connection(("127.0.0.1", proxy), timeout=10) as conn:
                    conn.sendall(request)
                    self.assertTrue(conn.recv(100).startswith(b"HTTP/1.1 400 "))
        self.assertEqual(self.get(proxy, "localhost", self.origin, True)[0], 200)

    def test_passes_a_body_sent_with_the_header_and_large_data(self):
        body = bytes(range(256)) * 8192
        proxy = self.proxy(self.socks())
        head = f"POST http://only-remote.invalid/ HTTP/1.1\r\nHost: x\r\nContent-Length: {len(body)}\r\n\r\n"
        with socket.create_connection(("127.0.0.1", proxy), timeout=10) as conn:
            conn.sendall(head.encode() + body)
            answer = b"".join(iter(lambda: conn.recv(65536), b""))
        self.assertTrue(answer.endswith(b"\r\n\r\nPOST " + body))


if __name__ == "__main__":
    unittest.main(warnings="ignore")
