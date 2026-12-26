"""Requests to PolyStrata and other GPU tasks, on a machine with the real queue, gate and server and a fake engine.

    polystrata.py PORT ENGINE_PORT QWEN GEMMA

/run/fake/events has what the server and the batches did, in order.
"""

from concurrent.futures import ThreadPoolExecutor
import http.client
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import socket
import subprocess
import sys
import threading
import time
import unittest

from machine import FAKE, QueueTest, calls, connects, run, until

PORT, ENGINE_PORT, QWEN, GEMMA = int(sys.argv.pop(1)), int(sys.argv.pop(1)), sys.argv.pop(1), sys.argv.pop(1)
EVENTS = FAKE / "events"


def events():
    return EVENTS.read_text().splitlines()


def request(method="POST", path="/v1/chat/completions", model=QWEN, headers={}, **body):
    connection = http.client.HTTPConnection("127.0.0.1", PORT, timeout=40)
    fields = {"Content-Type": "application/json"} | headers
    content = {"model": model, "max_tokens": 64, "messages": [{"role": "user", "content": "Hi"}]} | body
    connection.request(method, path, json.dumps(content) if method == "POST" else None, fields)
    return connection


def status(connection):
    response = connection.getresponse()
    response.read()
    connection.close()
    return response.status


class Gate(QueueTest):
    def reset(self):
        super().reset()
        self.start_server()
        until(lambda: status(request(path="/unload")) == 200 and run("gpu-queue", "try", "batch", "true").returncode == 0)
        EVENTS.write_text("")

    def start_server(self):
        run("sudo", "systemctl", "start", "polystrata")
        until(lambda: connects(ENGINE_PORT))

    def test_models_take_turns_and_the_last_one_stays_loaded(self):
        for model in [QWEN, QWEN, GEMMA]:
            connection = request(model=model)
            answer = json.load(connection.getresponse())
            self.assertIn(model, answer["choices"][0]["message"]["content"])
        self.assertEqual([event for event in events() if "load" in event], [f"load {QWEN}", f"unload {QWEN}", f"load {GEMMA}"])
        self.assertEqual(self.batch().wait(30), 0)
        self.assertEqual(events()[-2:], [f"unload {GEMMA}", "batch"])

    def test_answer_streams_and_body_may_be_chunked(self):
        body = json.dumps({"model": QWEN, "stream": True, "messages": [{"role": "user", "content": "Hi"}]}).encode()
        with socket.create_connection(("127.0.0.1", PORT), timeout=40) as client:
            client.sendall(b"POST /v1/chat/completions HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\n"
                           b"Expect: 100-continue\r\nTransfer-Encoding: chunked\r\n\r\n")
            self.assertEqual(client.recv(100), b"HTTP/1.1 100 Continue\r\n\r\n")
            client.sendall(b"%x\r\n%s\r\n0\r\n\r\n" % (len(body), body))
            answer = client.makefile("rb").read()
        self.assertTrue(answer.startswith(b"HTTP/1.1 200 "))
        self.assertIn(b"data: [DONE]", answer)

    def test_requests_and_batches_never_overlap(self):
        paths = ["/v1/chat/completions", "/v1/messages", "/v1/responses?beta=true"]
        batch = "echo batch >>/run/fake/events; sleep 0.1; echo end >>/run/fake/events"
        with ThreadPoolExecutor(9) as pool:
            batches = [pool.submit(run, "gpu-queue", "run", "batch", batch) for _ in range(3)]
            requests = [pool.submit(lambda path, model: status(request(path=path, model=model, input="Hi")), path, model)
                        for path in paths for model in [QWEN, GEMMA]]
            self.assertEqual([call.result().returncode for call in batches], [0] * 3)
            self.assertEqual([call.result() for call in requests], [200] * 6)
        open_work = None
        for event in events():
            if event in ("admission", "batch"):
                self.assertIsNone(open_work, events())
                open_work = event
            elif event in ("released", "end"):
                open_work = None

    def test_reads_and_unload_take_no_ticket(self):
        self.hold_gpu()
        for method, path in [("GET", "/v1/models"), ("GET", "/health"), ("POST", "/v1/messages/count_tokens"), ("POST", "/unload")]:
            self.assertEqual(status(request(method, path)), 200, path)
        self.assertEqual(len(calls()), 1)

    def test_what_cannot_run_is_refused_without_a_ticket(self):
        self.hold_gpu()
        self.assertEqual(status(request(model="other")), 404)
        self.assertEqual(status(request(path="/api/models/load")), 404)
        self.assertEqual(status(request(path="/load")), 404)
        self.assertEqual(status(request(headers={"Origin": "http://example.com"})), 403)
        self.assertEqual(status(request(headers={"Origin": "http://example.com", "Connection": "origin"})), 403)
        self.assertEqual(status(request(headers={"Host": "example.com"})), 403)
        self.assertEqual(len(calls()), 1)

    def test_client_that_leaves_gives_up_its_turn(self):
        self.hold_gpu()
        connection = request()
        until(lambda: len(calls()) == 2)
        connection.close()
        until(lambda: len(calls()) == 1)
        self.assertNotIn("admission", events())

    def test_client_that_leaves_during_a_release_gives_up_its_turn(self):
        self.assertEqual(status(request(model=QWEN)), 200)
        go_on = self.hold("unload")
        connection = request(model=GEMMA)
        until(lambda: f"unload {QWEN}" in events())
        connection.close()
        until(lambda: calls() == [], seconds=5)
        go_on()
        self.assertEqual(status(request(model=GEMMA)), 200)

    def test_refused_request_gives_up_its_turn_at_once(self):
        self.hold("full")
        answer = request().getresponse()
        self.assertEqual(answer.status, 429)
        # The client is still there, because it has not read the whole answer.
        until(lambda: calls() == [], seconds=2)
        answer.close()

    def test_body_over_the_limit_is_refused_before_it_is_sent(self):
        with socket.create_connection(("127.0.0.1", ENGINE_PORT), timeout=20) as engine:
            engine.sendall(b"POST /v1/chat/completions HTTP/1.1\r\nHost: localhost\r\nExpect: 100-continue\r\n"
                           b"Content-Length: %d\r\n\r\n" % (1 << 40))
            self.assertEqual(engine.recv(12), b"HTTP/1.1 413")

    def test_cancelled_request_is_told_to_come_again(self):
        self.hold_gpu()
        connection = request()
        until(lambda: len(calls()) == 2)
        run("gpu-queue", "cancel", str(calls()[1]))
        self.assertEqual(status(connection), 503)

    def test_answer_survives_a_restart_of_the_gate(self):
        go_on = self.hold("compute")
        connection = request()
        until(lambda: f"compute {QWEN}" in events())
        run("systemctl", "--user", "restart", "polystrata-gate")
        until(lambda: connects(PORT))
        go_on()
        self.assertEqual(status(connection), 200)

    def kill_task(self):
        self.assertEqual(run("pkill", "-KILL", "-f", "gate.py forward").returncode, 0)

    def test_request_whose_task_dies_before_the_reservation_never_runs(self):
        go_on = self.hold("admission")
        connection = request()
        until(lambda: "admission" in events())
        self.kill_task()
        self.assertEqual(self.batch().wait(30), 0)
        go_on()
        until(lambda: "released" in events())
        self.assertEqual(events(), ["admission", "batch", "released"])
        connection.close()

    def test_no_task_starts_while_the_server_works_for_a_request_that_ended(self):
        def kill(connection):
            self.kill_task()

        for work, end in [("load", kill), ("compute", kill), ("compute", http.client.HTTPConnection.close)]:
            with self.subTest(work=work, end=end.__name__):
                self.reset()
                go_on = self.hold(work)
                connection = request()
                until(lambda: f"{work} {QWEN}" in events())
                end(connection)
                batch = self.batch()
                time.sleep(1)
                self.assertNotIn("batch", events())
                go_on()
                self.assertEqual(batch.wait(30), 0)
                self.assertEqual(events()[-3:], ["released", f"unload {QWEN}", "batch"])
                connection.close()

    def test_server_that_does_not_run_holds_nothing_back(self):
        run("sudo", "systemctl", "stop", "polystrata")
        self.assertEqual(status(request()), 502)
        self.assertEqual(run("gpu-queue", "try", "batch", "true").returncode, 0)

    def test_server_that_starts_holds_tasks_back_only_when_an_engine_can_run(self):
        run("sudo", "systemctl", "stop", "polystrata")
        download_ends, listen = self.hold("download"), self.hold("listen")
        run("sudo", "systemctl", "start", "--no-block", "polystrata")
        until(lambda: "download" in events())
        self.assertEqual(run("gpu-queue", "try", "batch", "true").returncode, 0)
        download_ends()
        until(lambda: "listen" in events())
        self.assertEqual(run("gpu-queue", "try", "batch", "true").returncode, 75)
        listen()
        until(lambda: run("gpu-queue", "try", "batch", "true").returncode == 0)

    def test_server_that_confirms_no_reservation_gets_no_body(self):
        run("sudo", "systemctl", "stop", "polystrata")
        bodies = []

        class Upstream(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_GET(self):
                body = json.dumps({"work": {"admission_reserved": 0}, "model": {"loaded": True, "id": QWEN}}).encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_POST(self):
                bodies.append(self.rfile.read(int(self.headers["Content-Length"])))

            def log_message(self, *args):
                pass

        with HTTPServer(("127.0.0.1", ENGINE_PORT), Upstream) as server:
            thread = threading.Thread(target=server.serve_forever)
            thread.start()
            try:
                self.assertEqual(status(request()), 502)
            finally:
                server.shutdown()
                thread.join()
        self.assertEqual(bodies, [b""])


if __name__ == "__main__":
    unittest.main()
