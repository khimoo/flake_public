"""Quaderno と PDF を受け渡す。

  quaderno send [FILE...]   FILE を Send フォルダへコピーし、Send フォルダの PDF を Quaderno へ送る。
  quaderno receive          Quaderno の受け渡しフォルダの PDF を、手元の Received フォルダへ落とす。
                            --latest N で、更新が新しい N 件だけに絞る。
  quaderno archive          Quaderno の文書を、自分用サーバのアーカイブへ取り込む。

頼まれた処理を最初に行い、つながったついでに、溜まっている送信と取り込みも済ませる。
Quaderno とつながる機会は少ない。受け取りだけは receive のときにしか行わない。
--background は定期実行のための指定で、Quaderno が見つからなくても失敗にせず、
ほかの実行が進行中なら何もしない。

取り込みは未取得・改訂された文書だけを、自分用サーバのアーカイブへ ssh で送る。取り込みの
記録もサーバが持つので、どの機体が Quaderno を見つけても同じ改訂を二度取り込まない。
送信は Send フォルダのファイルだけを、デバイス上の文書を上書きせずに送り、送れたら Send から
消す。Quaderno がスリープしていれば Send に残り、次に見つかった回に送る。
同じ LAN に見つからなければ、ペアリング済みの Digital Paper に Bluetooth の PAN をつないで探し直す。
双方向のマージはしない。設計判断は docs/architecture/quaderno.md にある。
"""
import argparse
import fcntl
import json
import os
import queue
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from urllib.parse import quote_plus

import requests
from dptrp1.dptrp1 import DigitalPaper, DigitalPaperException, find_auth_files
from zeroconf import ServiceBrowser, Zeroconf

from quaderno_archive import (
    ArchiveRefused, ServerUnreachable, SshArchive, destination, load_state, save_state,
)
from quaderno_plan import latest, plan_downloads, plan_uploads

SERVICE_TYPES = ["_digitalpaper._tcp.local.", "_dp_fujitsu._tcp.local."]
# ダウンロードが転送より速いときにメモリへ PDF を溜め込みすぎないよう、パイプラインの滞留件数を制限する。
PULL_QUEUE_SIZE = 2


class _Finder:
    """mDNS で広告されている Digital Paper の住所を拾う。

    serial が None なら最初に見つかった一台を採る。指定されている場合は、mDNS の
    TXT レコードにシリアルが載っていないので、候補ごとに平文 HTTP の
    /register/information へ問い合わせて照合する。
    """

    def __init__(self, serial):
        self.serial = serial
        self.addr = None

    def add_service(self, zc, type_, name):
        if self.addr is not None:
            return
        info = zc.get_service_info(type_, name)
        if info is None or not info.addresses:
            return
        addr = socket.inet_ntoa(info.addresses[0])
        if self.serial is None:
            self.addr = addr
            return
        try:
            response = requests.get(
                "http://{}:{}/register/information".format(addr, info.port), timeout=5
            )
            found = response.json().get("serial_number")
        except (requests.RequestException, ValueError):
            return
        if found == self.serial:
            self.addr = addr

    def update_service(self, zc, type_, name):
        pass

    def remove_service(self, zc, type_, name):
        pass


def discover(serial, timeout):
    """接続する機器の IP を返す。見つからなければ None。

    serial が None なら最初に見つかった Digital Paper を採る。
    """
    finder = _Finder(serial)
    zc = Zeroconf()
    try:
        ServiceBrowser(zc, SERVICE_TYPES, finder)
        deadline = time.monotonic() + timeout
        while finder.addr is None and time.monotonic() < deadline:
            time.sleep(0.2)
    finally:
        zc.close()
    return finder.addr


# Bluetooth の機器名は「機種名_シリアルの末尾」の形をしている（例 FMVDP41_2006338）。
# スマホもテザリング用に NAP を公開するので、NAP の有無だけで選ぶとスマホの回線につながる。
PAN_NAME_PREFIXES = ("FMVDP", "DPT-")
PAN_PROFILE = "quaderno-pan"
LAN_FIRST_WAIT = 5


def _run(args, timeout):
    """コマンドを実行して標準出力を返す。失敗や時間切れ、コマンドが無いときは None。"""
    try:
        result = subprocess.run(
            args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=timeout
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    return result.stdout if result.returncode == 0 else None


def paired_papers():
    """ペアリング済みの Digital Paper の Bluetooth アドレスを返す。"""
    listed = _run(["bluetoothctl", "devices", "Paired"], 5)
    if listed is None:
        return []
    found = []
    for line in listed.splitlines():
        parts = line.split(" ", 2)
        if len(parts) == 3 and parts[0] == "Device" and parts[2].startswith(PAN_NAME_PREFIXES):
            found.append(parts[1])
    return found


def pan_up(bdaddr):
    """Bluetooth の PAN をつなぐ。つながれば True。

    接続プロファイルは保存せずに作り、pan_down で消す。default route は受け取らない。
    Quaderno は PAN の DHCP で default route を配るので、受け取ると Wi-Fi が無いときに
    全通信が Quaderno へ向く。
    """
    pan_down()
    added = _run(
        [
            "nmcli", "connection", "add", "save", "no", "type", "bluetooth",
            "con-name", PAN_PROFILE, "bluetooth.bdaddr", bdaddr, "bluetooth.type", "panu",
            "connection.autoconnect", "no",
            "ipv4.never-default", "yes", "ipv6.never-default", "yes",
        ],
        10,
    )
    if added is None:
        return False
    if _run(["nmcli", "--wait", "30", "connection", "up", "id", PAN_PROFILE], 40) is None:
        pan_down()
        return False
    return True


def pan_down():
    _run(["nmcli", "connection", "delete", "id", PAN_PROFILE], 10)


def connect(addr):
    """ペアリング済みの鍵で認証した接続を返す。"""
    deviceid, privatekey = find_auth_files()
    if not os.path.exists(deviceid) or not os.path.exists(privatekey):
        raise SystemExit(
            "ペアリングの記録がありません: {} と {}\n"
            "  → Quaderno の Wi-Fi を入れ、"
            "dptrp1 --addr <IP> register を一度実行してください。".format(
                deviceid, privatekey
            )
        )
    paper = DigitalPaper(addr=addr, quiet=True)
    with open(deviceid) as handle:
        client_id = handle.readline().strip()
    with open(privatekey) as handle:
        key = handle.read()
    try:
        paper.authenticate(client_id, key)
    except (requests.RequestException, KeyError, ValueError) as e:
        # このライブラリは raise_for_status を呼ばないので、HTTP エラーは
        # レスポンスを読む段で KeyError や ValueError として現れる。
        raise SystemExit(
            "認証に失敗しました: {}\n"
            "  → ペアリングが古い可能性があります。"
            "dptrp1 --addr <IP> register をやり直してください。".format(e)
        )
    return paper


def fetch(paper, entry):
    """文書 1 件を落として、中身を検査してから返す。

    paper.download() はライブラリ内部で raise_for_status() を呼ばないため、
    HTTP エラーが返ってもエラーの JSON 本文がそのまま返る。それを検査せず保存すると、
    直後に state へ改訂が記録されて二度と再取得されなくなる。書き出す前にサイズと
    （PDF なら）先頭バイトを検査し、食い違うなら呼び出し側の except に委ねて
    state を更新させない。
    """
    data = paper.download(entry["entry_path"])
    # デバイスは file_size を文字列で返す（例 "1964912"）。int に直さずに
    # len(data) と比べると常に不一致になり、全件が失敗する。
    expected_size = int(entry["file_size"])
    if len(data) != expected_size:
        raise DigitalPaperException(
            "ダウンロードしたサイズが一致しません: {} (期待 {} バイト、実際 {} バイト)".format(
                entry["entry_path"], expected_size, len(data)
            )
        )
    # mime_type が application/pdf のときだけ PDF のマジックバイトを見る。将来
    # PDF 以外のエントリが現れても、サイズ一致だけで判定できるようにしておく。
    if entry.get("mime_type") == "application/pdf" and not data.startswith(b"%PDF"):
        raise DigitalPaperException(
            "PDF として認識できない中身です: {}".format(entry["entry_path"])
        )
    return data


def settled_pdfs(send_dir, now, ready=()):
    """Send フォルダにある PDF のうち、書き込みが終わっていそうなものを返す。

    コピーの途中で送ると、半端なファイルがデバイスに残り、手元からは消える。
    ready は、このプロセスがコピーし終えたファイルの名前。更新直後でも送る。
    """
    return sorted(
        p for p in send_dir.iterdir()
        if p.is_file() and p.suffix.lower() == ".pdf"
        and (p.name in ready or now - p.stat().st_mtime > 10)
    )


def queue_files(send_dir, sources):
    """PDF を Send フォルダへコピーし、置いた名前を返す。同じ名前があれば新しいもので置き換える。"""
    names = []
    for source in sources:
        if source.suffix.lower() != ".pdf" or not source.is_file():
            raise SystemExit("PDF ファイルではありません: {}".format(source))
    for source in sources:
        target = send_dir / source.name
        if source.resolve() != target.resolve():
            tmp = target.with_name(target.name + ".part")
            shutil.copyfile(source, tmp)
            tmp.replace(target)
        names.append(target.name)
    return names


def create(paper, folder_id, name, handle):
    """デバイスに新しい文書を作る。同じ名前があれば作らずに例外にする。

    dptrp1 の upload は同じパスの文書を探して中身を差し替えるので使わない。
    この要求なら、名前が重なったときはデバイスが断る（error_code 40007）。
    """
    r = paper._post_endpoint(
        "/documents2",
        data={"file_name": name, "parent_folder_id": folder_id, "document_source": ""},
    )
    if not r.ok:
        raise DigitalPaperException("文書を作れません: {} ({})".format(name, r.text))
    doc_url = "/documents/{}/file".format(r.json()["document_id"])
    r = paper._put_endpoint(doc_url, files={"file": (quote_plus(name), handle, "rb")})
    if not r.ok:
        raise DigitalPaperException("中身を送れません: {} ({})".format(name, r.text))


def send(paper, send_dir, remote_dir, docs, ready):
    """Send フォルダの PDF を送る。送れたものは Send から消す。失敗が一つでもあれば 1。"""
    files = {p.name: p for p in settled_pdfs(send_dir, time.time(), ready)}
    if not files:
        return 0
    prefix = remote_dir.rstrip("/") + "/"
    taken = {
        entry["entry_path"][len(prefix):]
        for entry in docs
        if entry["entry_path"].startswith(prefix) and "/" not in entry["entry_path"][len(prefix):]
    }
    try:
        folder_id = paper._get_object_id(remote_dir)
    except (requests.RequestException, DigitalPaperException, KeyError, ValueError) as e:
        print("送り先のフォルダが見つかりません: {} ({})".format(remote_dir, e))
        return 1
    status = 0
    for name, target in plan_uploads(sorted(files), taken):
        local = files[name]
        path = prefix + target
        try:
            with open(local, "rb") as handle:
                create(paper, folder_id, target, handle)
            info = paper.list_document_info(path)
            if int(info["file_size"]) != local.stat().st_size:
                raise DigitalPaperException(
                    "送ったサイズが一致しません: {} (手元 {} バイト、デバイス {} バイト)".format(
                        path, local.stat().st_size, info["file_size"]
                    )
                )
        except (requests.RequestException, OSError, DigitalPaperException, KeyError, ValueError) as e:
            print("送信に失敗: {} ({})".format(path, e))
            status = 1
            continue
        local.unlink()
        print("  送信: {}".format(path))
    return status


def receive(paper, docs, receive_dir, state_file, remote_dir, count):
    """デバイスの remote_dir の文書のうち、未取得か改訂されたものを receive_dir へ落とす。

    count があれば、更新が新しい count 件だけを対象にする。対象から外れた文書は記録しないので、
    count なしの実行で落ちてくる。
    記録は手元に持ち、自分用サーバを使わない。失敗が一つでもあれば 1。
    """
    state = load_state(state_file)
    prefix = remote_dir.rstrip("/") + "/"
    status = 0
    if count is not None:
        docs = latest(docs, remote_dir, count)
    for entry in plan_downloads(docs, state, remote_dir):
        try:
            target = destination(receive_dir, entry["entry_path"][len(prefix):])
            data = fetch(paper, entry)
            target.parent.mkdir(parents=True, exist_ok=True)
            tmp = target.with_name(target.name + ".part")
            try:
                tmp.write_bytes(data)
                tmp.replace(target)
            except BaseException:
                tmp.unlink(missing_ok=True)
                raise
        except (requests.RequestException, OSError, DigitalPaperException, KeyError, ValueError) as e:
            print("受け取りに失敗: {} ({})".format(entry["entry_path"], e))
            status = 1
            continue
        state[entry["entry_id"]] = entry["file_revision"]
        save_state(state_file, state)
        print("  受け取り: {} ({} バイト)".format(target, len(data)))
    return status


class StatePrefetch:
    """Quaderno の探索や送受信と並列に、自分用サーバから取り込み記録を先読みする。"""

    def __init__(self, archive):
        self._archive = archive
        self._done = threading.Event()
        self._value = None
        self._error = None
        self._thread = threading.Thread(target=self._run, daemon=True)
        self._thread.start()

    def _run(self):
        try:
            self._value = self._archive.state()
        except BaseException as e:
            self._error = e
        finally:
            self._done.set()

    def is_done(self):
        return self._done.is_set()

    def result(self):
        self._done.wait()
        if self._error is not None:
            raise self._error
        return self._value

    def cancel(self):
        self._archive.cancel()
        self._thread.join(timeout=1)


def positive(text):
    value = int(text)
    if value < 1:
        raise argparse.ArgumentTypeError("1 以上の整数を指定してください")
    return value


def main(argv):
    if argv[1:2] == ["_pull-detached"]:
        return run_detached_pull(argv[2:])

    parser = argparse.ArgumentParser(prog="quaderno", description="Quaderno と PDF を受け渡す。")
    commands = parser.add_subparsers(dest="command", required=True, metavar="{send,receive,archive}")
    background = argparse.ArgumentParser(add_help=False)
    background.add_argument("--background", action="store_true", help="定期実行のための指定")
    sending = commands.add_parser("send", parents=[background], help="Send フォルダの PDF を Quaderno へ送る")
    sending.add_argument("files", nargs="*", type=Path, metavar="FILE", help="先に Send フォルダへコピーする PDF")
    receiving = commands.add_parser("receive", parents=[background], help="受け渡しフォルダの PDF を手元へ落とす")
    receiving.add_argument("--latest", type=positive, metavar="N", help="更新が新しい N 件だけを対象にする")
    commands.add_parser("archive", parents=[background], help="文書を自分用サーバのアーカイブへ取り込む")
    args = parser.parse_args(argv[1:])

    # 空文字は「指定なし」を意味する。Nix 側は null をこの形で渡す。
    serial = os.environ.get("QUADERNO_SERIAL") or None
    timeout = int(os.environ.get("QUADERNO_DISCOVERY_TIMEOUT", "15"))
    # 取り込みと受け渡しフォルダは、利用者に入った要素（use_quaderno_archive、quaderno_exchange）の分だけ設定される。
    archive = os.environ.get("QUADERNO_ARCHIVE_SSH")
    remote_root = os.environ.get("QUADERNO_REMOTE_ROOT", "Document")
    exchange_remote = os.environ.get("QUADERNO_EXCHANGE_REMOTE")
    if args.command in ("send", "receive") and not exchange_remote:
        print("受け渡しフォルダの設定がありません（要素 quaderno_exchange が入っていません）。")
        return 1
    if args.command == "archive" and not archive:
        print("アーカイブの設定がありません（要素 use_quaderno_archive が入っていません）。")
        return 1
    # 文書一覧は一度だけ取る。送り先にある名前も、受け取る文書も、その一覧から知る。
    listed = remote_root if archive else exchange_remote
    root = listed.rstrip("/")
    if exchange_remote and exchange_remote.rstrip("/") != root and not exchange_remote.startswith(root + "/"):
        print("受け渡しフォルダ {} が、取り込み対象 {} の外にあります。".format(exchange_remote, listed))
        return 1
    job = Job(listed, archive, remote_root, exchange_remote)
    if exchange_remote:
        job.send_dir = Path(os.environ["QUADERNO_SEND_DIR"])
        # 置き場所が無いと、送りたいときに作り方が分からない。見つからない回でも作っておく。
        job.send_dir.mkdir(parents=True, exist_ok=True)
    if args.command == "send":
        job.ready = queue_files(job.send_dir, args.files)
    if args.command == "receive":
        job.receive_dir = Path(os.environ["QUADERNO_RECEIVE_DIR"])
        job.receive_state = Path(os.environ["QUADERNO_RECEIVE_STATE"])
        job.receive_dir.mkdir(parents=True, exist_ok=True)
        job.receive_latest = args.latest
    # 頼まれた処理が先。未取り込みの文書が多いときに、送信や受け取りを取り込みの後ろで待たせない。
    job.steps = {
        "send": ["send", "pull"],
        "receive": ["receive", "send", "pull"],
        "archive": ["pull", "send"],
    }[args.command]
    # systemd の Type=oneshot（--background）では親の終了時に cgroup 内の子プロセスが終了されるため、
    # 対話実行の send / receive でのみ取り込みを裏プロセスへ分離する。
    job.detach_pull = args.command in ("send", "receive") and not args.background and bool(archive)

    # 定期実行とコマンドが同時に Quaderno へつなぐと、PAN の接続と切断が互いを壊す。
    lock_dir = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp")
    with open(lock_dir / "quaderno.lock", "a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | (fcntl.LOCK_NB if args.background else 0))
        except BlockingIOError:
            return 0
        archive_client = SshArchive(job.archive) if (job.archive and "pull" in job.steps) else None
        state_prefetch = StatePrefetch(archive_client) if archive_client is not None else None
        handed_off = False
        raised = False
        try:
            addr, raised = find(serial, timeout)
            if addr is None:
                return missing(job, args)
            status, handed_off = transfer(
                addr, job, raised=raised, lock=lock, lock_dir=lock_dir,
                archive=archive_client, state_prefetch=state_prefetch,
            )
            return status
        finally:
            if state_prefetch is not None:
                state_prefetch.cancel()
            if archive_client is not None:
                archive_client.close()
            if raised and not handed_off:
                pan_down()


class Job:
    """一度の接続で行うこと。"""

    def __init__(self, listed, archive, remote_root, exchange_remote):
        self.listed = listed
        self.archive = archive
        self.remote_root = remote_root
        self.exchange_remote = exchange_remote
        self.send_dir = None
        self.ready = []
        self.receive_dir = None
        self.receive_state = None
        self.receive_latest = None
        self.steps = []
        self.detach_pull = False


def missing(job, args):
    """Quaderno が見つからなかったときの終了コードを返す。

    スリープ中は Wi-Fi も Bluetooth も切れている。send は PDF が Send に残って後で送られるので、
    頼まれたことは果たされる。receive と archive は何も起きていないので、人が頼んだときは失敗にする。
    """
    print("Quaderno が見つかりません（スリープ中とみられます）。")
    if job.send_dir and settled_pdfs(job.send_dir, time.time(), job.ready):
        print("  Send フォルダの PDF は、次に Quaderno が見つかったときに送ります。")
    if args.background or args.command == "send":
        return 0
    print("  → Quaderno のスリープを解除してから、もう一度実行してください。")
    return 1


def find(serial, timeout):
    """Quaderno の IP と、この実行が PAN をつないだかを返す。見つからなければ IP は None。"""
    # Bluetooth しか使えない場所で待たされないよう、LAN は短く探してから PAN を試す。
    # LAN の応答が遅かった場合に備えて、PAN で見つからなければ残りの時間で LAN を探し直す。
    deadline = time.monotonic() + timeout
    addr = discover(serial, min(LAN_FIRST_WAIT, timeout))
    raised = False
    if addr is None:
        for bdaddr in paired_papers():
            if pan_up(bdaddr):
                # zeroconf は作った時点のインターフェースしか見ない。PAN をつないだ後に探し直す。
                raised = True
                addr = discover(serial, timeout)
                break
    if addr is None and not raised and deadline > time.monotonic():
        addr = discover(serial, deadline - time.monotonic())
    return addr, raised


def spawn_detached_pull(payload, lock, lock_dir):
    """ロックと PAN の後始末を子プロセスへ引き継いで、取り込みだけを裏で実行する。"""
    fd, payload_name = tempfile.mkstemp(prefix="quaderno-pull-", suffix=".json", dir=str(lock_dir))
    payload_path = Path(payload_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False)
        log_path = lock_dir / "quaderno-pull.log"
        lock_fd = lock.fileno()
        with open(log_path, "a", encoding="utf-8") as log_handle:
            # マルチスレッド実行中に os.fork するとデッドロックの危険があるため、別プロセスで起動する。
            # pass_fds でロックの FD を引き継ぐことで、親終了後も排他ロックが途切れずに保持される。
            subprocess.Popen(
                [
                    sys.executable, os.path.abspath(__file__),
                    "_pull-detached", "--lock-fd", str(lock_fd), "--payload", str(payload_path),
                ],
                stdin=subprocess.DEVNULL,
                stdout=log_handle,
                stderr=subprocess.STDOUT,
                pass_fds=(lock_fd,),
                start_new_session=True,
                close_fds=True,
            )
    except OSError:
        payload_path.unlink(missing_ok=True)
        raise


def run_detached_pull(argv):
    parser = argparse.ArgumentParser(prog="quaderno _pull-detached")
    parser.add_argument("--lock-fd", type=int, required=True)
    parser.add_argument("--payload", type=Path, required=True)
    args = parser.parse_args(argv)
    raised = False
    with os.fdopen(args.lock_fd, "a"):
        try:
            payload = json.loads(args.payload.read_text(encoding="utf-8"))
            args.payload.unlink(missing_ok=True)
            raised = bool(payload.get("raised"))
            paper = connect(payload["addr"])
            with SshArchive(payload["archive"]) as archive:
                return pull(
                    paper, payload["docs"], archive, payload["remote_root"], payload["addr"],
                    preloaded_state=payload.get("state"),
                )
        finally:
            args.payload.unlink(missing_ok=True)
            if raised:
                pan_down()


def maybe_detach_pull(paper, addr, raised, docs, job, lock, lock_dir, archive, state_prefetch):
    """取り込みを裏プロセスへ引き継ぐ。引き継いだ場合は (status, True)、この場で終わった場合は (status, False)。"""
    preloaded_state = None
    planned_count = None
    if state_prefetch is not None and state_prefetch.is_done():
        try:
            state = state_prefetch.result()
        except ServerUnreachable as e:
            print("自分用サーバ {} に接続できないので、取り込みは次の機会にします。({})".format(job.archive, e))
            return 0, False
        except (ArchiveRefused, OSError, ValueError) as e:
            print("自分用サーバから取り込みの記録を読めません: {}".format(e))
            return 1, False
        planned = plan_downloads(docs, state, job.remote_root)
        if not planned:
            return 0, False
        preloaded_state = state
        planned_count = len(planned)
    payload = {
        "addr": addr,
        "raised": raised,
        "docs": docs,
        "state": preloaded_state,
        "archive": job.archive,
        "remote_root": job.remote_root,
    }
    try:
        spawn_detached_pull(payload, lock, lock_dir)
    except OSError:
        return pull(paper, docs, archive, job.remote_root, addr,
                    state_prefetch=state_prefetch, preloaded_state=preloaded_state), False
    if planned_count is not None:
        print("アーカイブ取り込み（{} 件）をバックグラウンドで続けます。".format(planned_count))
    else:
        print("アーカイブ取り込みをバックグラウンドで続けます。")
    return 0, True


def transfer(addr, job, *, raised=False, lock=None, lock_dir=None, archive=None, state_prefetch=None):
    paper = connect(addr)
    try:
        if job.exchange_remote and not paper.path_exists(job.exchange_remote):
            # new_folder は応答を確かめない。作れたかは、もう一度パスを引いて確かめる。
            paper.new_folder(job.exchange_remote)
            if not paper.path_exists(job.exchange_remote):
                print("受け渡しフォルダを作れません: {}".format(job.exchange_remote))
                return 1, False
            print("受け渡しフォルダを作りました: {}".format(job.exchange_remote))
        docs = paper.traverse_folder_recursively(job.listed)
    except DigitalPaperException as e:
        # フォルダはホストの値で変えられるので、設定ミスをそれと分かる形で伝える。
        print("文書フォルダが見つかりません: {} ({})".format(job.listed, e))
        print("  → ホストの quaderno_remote_root と quaderno_exchange_remote を確かめてください。")
        return 1, False
    except requests.RequestException as e:
        print("文書一覧の取得中に通信が切れました: {}".format(e))
        print("  → デバイスの Wi-Fi が有効か確かめてください。")
        return 1, False
    except (KeyError, ValueError) as e:
        # traverse_folder_recursively は .json()['entry_list'] を無検査で引く。
        # セッション切れなどで HTTP エラーが返ると、ここで KeyError や ValueError になる。
        print("文書一覧の取得に失敗しました: {}".format(e))
        print("  → セッションが切れている可能性があります。しばらくしてから再実行してください。")
        return 1, False
    print("{} に接続しました。".format(addr))
    status = 0
    handed_off = False
    for step in job.steps:
        if step == "pull" and job.archive:
            if job.detach_pull and lock is not None and lock_dir is not None:
                pull_status, handed_off = maybe_detach_pull(
                    paper, addr, raised, docs, job, lock, lock_dir, archive, state_prefetch,
                )
                status = max(status, pull_status)
            else:
                target_archive = archive if archive is not None else SshArchive(job.archive)
                status = max(status, pull(paper, docs, target_archive, job.remote_root, addr, state_prefetch=state_prefetch))
        if step == "receive":
            status = max(status, receive(paper, docs, job.receive_dir, job.receive_state, job.exchange_remote, job.receive_latest))
        if step == "send" and job.send_dir:
            status = max(status, send(paper, job.send_dir, job.exchange_remote, docs, job.ready))
    return status, handed_off


def pull(paper, docs, archive, remote_root, addr, *, state_prefetch=None, preloaded_state=None):
    if preloaded_state is not None:
        state = preloaded_state
    else:
        try:
            state = state_prefetch.result() if state_prefetch is not None else archive.state()
        except ServerUnreachable as e:
            # 出先で自分用サーバに届かないときは、文書を Quaderno に残して次の機会に取り込む。
            print("自分用サーバ {} に接続できないので、取り込みは次の機会にします。({})".format(archive.destination, e))
            return 0
        except (ArchiveRefused, OSError, ValueError) as e:
            print("自分用サーバから取り込みの記録を読めません: {}".format(e))
            return 1
    planned = plan_downloads(docs, state, remote_root)
    if not planned:
        return 0

    print("{} 件を取り込みます。".format(len(planned)))
    upload_queue = queue.Queue(maxsize=PULL_QUEUE_SIZE)
    stop = threading.Event()
    upload_error = []

    def uploader():
        while True:
            item = upload_queue.get()
            if item is None:
                return
            entry, data = item
            try:
                # サーバは 1 件ごとに記録を更新する。途中で落ちても、済んだ分は次回落とし直さない。
                placed = archive.store(entry, data)
                print("  {}: {} ({} バイト)".format("取り込み" if placed else "取り込み済み", entry["entry_path"], len(data)))
            except ServerUnreachable as e:
                print("自分用サーバとの接続が切れました: {}".format(e))
                print("  済んだ分はサーバに記録されています。次回の実行が続きから取り込みます。")
                upload_error.append(e)
                stop.set()
                return
            except (OSError, ArchiveRefused, ValueError) as e:
                print("取り込みに失敗: {} ({})".format(entry["entry_path"], e))
                print("  済んだ分はサーバに記録されています。次回の実行が続きから取り込みます。")
                upload_error.append(e)
                stop.set()
                return

    worker = threading.Thread(target=uploader)
    worker.start()
    download_failed = False
    try:
        for entry in planned:
            if stop.is_set():
                break
            try:
                data = fetch(paper, entry)
            except (requests.RequestException, OSError, DigitalPaperException, KeyError, ValueError) as e:
                # requests: 通信断。OSError: ファイルやソケットの失敗。
                # DigitalPaperException: 文書が途中で消えた、またはダウンロード内容の検証に失敗。
                # KeyError/ValueError: セッション切れ等で HTTP エラーの JSON がそのまま返った場合。
                print("取り込みに失敗: {} ({})".format(entry["entry_path"], e))
                print("  済んだ分はサーバに記録されています。次回の実行が続きから取り込みます。")
                download_failed = True
                break
            while not stop.is_set():
                try:
                    upload_queue.put((entry, data), timeout=0.2)
                    break
                except queue.Full:
                    continue
    finally:
        while worker.is_alive():
            try:
                upload_queue.put(None, timeout=0.2)
                break
            except queue.Full:
                if stop.is_set():
                    break
        worker.join()
    return 1 if (download_failed or upload_error) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
