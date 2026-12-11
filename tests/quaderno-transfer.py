"""quaderno_transfer.py の並列化（state 先読み、取り込みパイプライン、裏プロセス引き継ぎ）を検証する。"""
import fcntl
import subprocess
import sys
import tempfile
import threading
import time
import types
from pathlib import Path

# 単体テスト環境には dptrp1 / requests / zeroconf が無いため、最小限のスタブを差し込む。
requests_mod = types.ModuleType("requests")
requests_mod.RequestException = type("RequestException", (Exception,), {})
sys.modules["requests"] = requests_mod

dptrp1_pkg = types.ModuleType("dptrp1")
dptrp1_mod = types.ModuleType("dptrp1.dptrp1")
dptrp1_mod.DigitalPaper = object
dptrp1_mod.DigitalPaperException = type("DigitalPaperException", (Exception,), {})
dptrp1_mod.find_auth_files = lambda: ("", "")
sys.modules["dptrp1"] = dptrp1_pkg
sys.modules["dptrp1.dptrp1"] = dptrp1_mod

zeroconf_mod = types.ModuleType("zeroconf")
zeroconf_mod.ServiceBrowser = object
zeroconf_mod.Zeroconf = object
sys.modules["zeroconf"] = zeroconf_mod

import quaderno_transfer as qt
from quaderno_archive import ServerUnreachable


def make_doc(i, content=b"%PDF-sample"):
    return {
        "entry_id": str(i),
        "entry_type": "document",
        "file_revision": "r1",
        "entry_path": "Document/doc{}.pdf".format(i),
        "file_size": str(len(content)),
        "mime_type": "application/pdf",
    }


# 1. StatePrefetch が別スレッドで走り、cancel() で中断できる。
class BlockingArchive:
    destination = "desktop-ts"

    def __init__(self):
        self.cancelled = threading.Event()

    def state(self):
        self.cancelled.wait(timeout=5)
        raise ServerUnreachable("cancelled")

    def cancel(self):
        self.cancelled.set()


blocking = BlockingArchive()
prefetch = qt.StatePrefetch(blocking)
t0 = time.monotonic()
prefetch.cancel()
assert time.monotonic() - t0 < 1.0
try:
    prefetch.result()
except ServerUnreachable:
    pass
else:
    raise AssertionError("cancelled prefetch should raise ServerUnreachable")


# 2. pull() がダウンロードとアップロードをパイプラインで重ねて実行する。
payload = b"%PDF-123456"
docs = [make_doc(1, payload), make_doc(2, payload)]
store_started = threading.Event()
overlap_confirmed = threading.Event()


class OverlapPaper:
    def download(self, path):
        if path.endswith("doc2.pdf"):
            if store_started.wait(timeout=2):
                overlap_confirmed.set()
        return payload


class OverlapArchive:
    destination = "desktop-ts"

    def __init__(self):
        self.stored = []

    def state(self):
        return {}

    def store(self, entry, data):
        if entry["entry_id"] == "1":
            store_started.set()
            overlap_confirmed.wait(timeout=2)
        self.stored.append((entry["entry_id"], data))
        return True


overlap_archive = OverlapArchive()
assert qt.pull(OverlapPaper(), docs, overlap_archive, "Document", "127.0.0.1") == 0
assert overlap_confirmed.is_set(), "doc2 の取得が doc1 の転送と重なっていない"
assert [entry_id for entry_id, _ in overlap_archive.stored] == ["1", "2"]


# 3. キューが満杯でもアップロード失敗時にデッドロックせず 1 を返す。
many_docs = [make_doc(i, payload) for i in range(1, 7)]


class FastPaper:
    def download(self, path):
        return payload


class FailingArchive:
    destination = "desktop-ts"

    def state(self):
        return {}

    def store(self, entry, data):
        time.sleep(0.05)
        raise ServerUnreachable("connection lost")


t0 = time.monotonic()
assert qt.pull(FastPaper(), many_docs, FailingArchive(), "Document", "127.0.0.1") == 1
assert time.monotonic() - t0 < 2.0


# 4. ダウンロード失敗時、すでに取得済みの分を転送しきってから 1 を返す。
class HalfFailPaper:
    def download(self, path):
        if path.endswith("doc2.pdf"):
            raise dptrp1_mod.DigitalPaperException("gone")
        return payload


class RecordingArchive:
    destination = "desktop-ts"

    def __init__(self):
        self.stored = []

    def state(self):
        return {}

    def store(self, entry, data):
        self.stored.append(entry["entry_id"])
        return True


rec_archive = RecordingArchive()
assert qt.pull(HalfFailPaper(), docs, rec_archive, "Document", "127.0.0.1") == 1
assert rec_archive.stored == ["1"]


# 5. maybe_detach_pull は不通確定時・取り込み不要時に裏プロセスを起動せず、必要時だけ起動する。
class DonePrefetch:
    def __init__(self, value=None, error=None):
        self._value = value
        self._error = error

    def is_done(self):
        return True

    def result(self):
        if self._error is not None:
            raise self._error
        return self._value


job = qt.Job("Document", "desktop-ts", "Document", "Document/PC-Exchange")
spawned = []
orig_spawn = qt.spawn_detached_pull
qt.spawn_detached_pull = lambda p, lock, lock_dir: spawned.append(p)
try:
    with tempfile.TemporaryDirectory() as td:
        lock_dir = Path(td)
        with open(lock_dir / "quaderno.lock", "a") as lock:
            # 5a. すでに不通と分かっているときは裏プロセスを起動しない。
            status, handed = qt.maybe_detach_pull(
                FastPaper(), "127.0.0.1", True, docs, job, lock, lock_dir, None,
                DonePrefetch(error=ServerUnreachable("down")),
            )
            assert (status, handed) == (0, False)
            assert spawned == []

            # 5b. 未取り込み文書が 0 件のときも裏プロセスを起動しない。
            status, handed = qt.maybe_detach_pull(
                FastPaper(), "127.0.0.1", True, docs, job, lock, lock_dir, None,
                DonePrefetch(value={"1": "r1", "2": "r1"}),
            )
            assert (status, handed) == (0, False)
            assert spawned == []

            # 5c. 未取り込み文書があるときは裏プロセスへ引き継ぐ。
            status, handed = qt.maybe_detach_pull(
                FastPaper(), "127.0.0.1", True, docs, job, lock, lock_dir, None,
                DonePrefetch(value={"1": "r1"}),
            )
            assert (status, handed) == (0, True)
            assert len(spawned) == 1
            assert spawned[0]["raised"] is True
            assert spawned[0]["state"] == {"1": "r1"}
finally:
    qt.spawn_detached_pull = orig_spawn


# 6. pass_fds で引き継いだロックは、親が FD を閉じても子プロセス終了まで保持される。
with tempfile.TemporaryDirectory() as td:
    lock_path = Path(td) / "quaderno.lock"
    lock_handle = open(lock_path, "a")
    fcntl.flock(lock_handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
    child = subprocess.Popen(
        [sys.executable, "-c", "import time; time.sleep(0.4)"],
        pass_fds=(lock_handle.fileno(),),
        close_fds=True,
    )
    lock_handle.close()
    try:
        with open(lock_path, "a") as probe:
            try:
                fcntl.flock(probe, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                pass
            else:
                raise AssertionError("親終了後にロックが外れてしまった")
    finally:
        child.wait(timeout=5)
    with open(lock_path, "a") as probe:
        fcntl.flock(probe, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fcntl.flock(probe, fcntl.LOCK_UN)

print("quaderno transfer tests passed")
