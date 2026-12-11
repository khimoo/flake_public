"""Quaderno の文書を受け取ってアーカイブに置き、取り込みの記録を持つ（自分用サーバの側）。

各機体の quaderno_transfer.py が ssh でこのコマンドを呼ぶ。記録をサーバの1か所に置くので、
どの機体が Quaderno を見つけても、取り込み済みの改訂を二度取り込まない。

  quaderno-archive state
      記録（entry_id から file_revision への対応）を JSON で標準出力に出す。
  quaderno-archive store ENTRY_ID REVISION SIZE ENTRY_PATH
      標準入力の SIZE バイトを、アーカイブの ENTRY_PATH に置き、記録を更新する。
      同じ改訂がすでに記録されていれば、書かずに終わる。

クライアントの側（SshArchive）もこのファイルに置き、呼び出しの形を1か所で決める。
設計判断は docs/architecture/quaderno.md にある。
"""
import fcntl
import json
import os
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
from contextlib import contextmanager
from pathlib import Path, PurePosixPath


class ServerUnreachable(Exception):
    """自分用サーバに ssh で接続できない。"""


class ArchiveRefused(Exception):
    """自分用サーバの quaderno-archive が受け取りを断った。"""


class SshArchive:
    """自分用サーバの quaderno-archive を ssh で呼ぶ（クライアントの側）。"""

    # ssh は接続や認証に失敗すると 255 で終わる。リモートのコマンドの失敗と区別する。
    SSH_FAILED = 255
    # OpenSSH の ConnectTimeout はアドレス単位で効くため、IPv4/IPv6 の両方が返る環境では
    # 二重に待たされる。state 取得には全体の時間上限（STATE_TIMEOUT）も併せて設ける。
    STATE_CONNECT_TIMEOUT = 3
    STATE_TIMEOUT = 5
    STORE_CONNECT_TIMEOUT = 5
    SERVER_ALIVE_INTERVAL = 15
    SERVER_ALIVE_COUNT_MAX = 2
    CONTROL_PERSIST = 30

    def __init__(self, destination, ssh=("ssh",), *, use_control_master=None, state_timeout=STATE_TIMEOUT):
        self.destination = destination
        self.ssh = list(ssh)
        # テスト用の偽 ssh スクリプトは ControlMaster の制御ソケットを扱わないため、
        # 既定では本物の ssh コマンドを使うときだけ接続多重化を有効にする。
        if use_control_master is None:
            use_control_master = len(self.ssh) == 1 and os.path.basename(self.ssh[0]) == "ssh"
        self._use_control_master = use_control_master
        self._state_timeout = state_timeout
        self._control_dir = None
        self._control_path = None
        self._proc = None
        self._proc_lock = threading.Lock()
        self._cancelled = False

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    def _ensure_control_path(self):
        if self._control_path is None:
            # Unix ドメインソケットのパス長上限（約 104 バイト）を避けるため短い一時ディレクトリを使う。
            self._control_dir = tempfile.mkdtemp(prefix="qssh-")
            self._control_path = os.path.join(self._control_dir, "s")
        return self._control_path

    def _ssh_options(self, connect_timeout):
        options = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout={}".format(connect_timeout),
            "-o", "ServerAliveInterval={}".format(self.SERVER_ALIVE_INTERVAL),
            "-o", "ServerAliveCountMax={}".format(self.SERVER_ALIVE_COUNT_MAX),
        ]
        if self._use_control_master:
            options.extend([
                "-o", "ControlMaster=auto",
                "-o", "ControlPath={}".format(self._ensure_control_path()),
                "-o", "ControlPersist={}".format(self.CONTROL_PERSIST),
            ])
        return options

    def cancel(self):
        with self._proc_lock:
            self._cancelled = True
            proc = self._proc
        if proc is not None:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except OSError:
                try:
                    proc.terminate()
                except OSError:
                    pass

    def close(self):
        self.cancel()
        if self._control_path is not None:
            if os.path.exists(self._control_path):
                try:
                    subprocess.run(
                        self.ssh + ["-O", "exit", "-o", "ControlPath=" + self._control_path, self.destination],
                        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                        timeout=5,
                    )
                except (OSError, subprocess.TimeoutExpired):
                    pass
            shutil.rmtree(self._control_dir, ignore_errors=True)
            self._control_dir = None
            self._control_path = None

    def _run(self, args, data=b"", *, connect_timeout=STORE_CONNECT_TIMEOUT, timeout=None):
        command = " ".join(shlex.quote(a) for a in ["quaderno-archive", *args])
        cmd = self.ssh + self._ssh_options(connect_timeout) + [self.destination, command]
        with self._proc_lock:
            if self._cancelled:
                raise ServerUnreachable("接続を取り消しました")
            # ProxyCommand などの子プロセスがパイプを握ったまま残らないよう、独立したプロセスグループで起動する。
            proc = subprocess.Popen(
                cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                start_new_session=True,
            )
            self._proc = proc
        try:
            stdout, stderr = proc.communicate(input=data, timeout=timeout)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except OSError:
                proc.kill()
            proc.communicate()
            raise ServerUnreachable("接続がタイムアウトしました ({} 秒)".format(timeout))
        finally:
            with self._proc_lock:
                if self._proc is proc:
                    self._proc = None
        message = stderr.decode(errors="replace").strip()
        if self._cancelled and proc.returncode != 0:
            raise ServerUnreachable(message or "接続を取り消しました")
        if proc.returncode == self.SSH_FAILED:
            raise ServerUnreachable(message)
        if proc.returncode != 0:
            raise ArchiveRefused(message)
        return stdout

    def state(self):
        return json.loads(
            self._run(["state"], connect_timeout=self.STATE_CONNECT_TIMEOUT, timeout=self._state_timeout) or b"{}"
        )

    def store(self, entry, data):
        """置いたら True、サーバに記録済みで飛ばしたら False。"""
        out = self._run(
            ["store", entry["entry_id"], entry["file_revision"], str(len(data)), entry["entry_path"]],
            data,
            connect_timeout=self.STORE_CONNECT_TIMEOUT,
        )
        return out.decode().strip() == "placed"


def load_state(path):
    try:
        return json.loads(path.read_text())
    except FileNotFoundError:
        return {}
    except json.JSONDecodeError:
        # 壊れた記録は空として扱う。全件を受け取り直すが、アーカイブのファイルは壊れない。
        print("状態ファイルが読めないので、記録なしとして進めます: {}".format(path), file=sys.stderr)
        return {}


def save_state(path, state):
    """一時ファイルへ書いてから置き換える。中断しても半端な記録が残らない。"""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, ensure_ascii=False, indent=2, sort_keys=True))
    tmp.replace(path)


@contextmanager
def locked(state_file, mode):
    """記録の読み書きを、ほかの機体からの同時の呼び出しと排他する。"""
    state_file.parent.mkdir(parents=True, exist_ok=True)
    with open(state_file.with_suffix(".lock"), "a") as handle:
        fcntl.flock(handle, mode)
        try:
            yield
        finally:
            fcntl.flock(handle, fcntl.LOCK_UN)


def destination(archive_dir, entry_path):
    """デバイスの文書のパスを、アーカイブの中のパスに直す。アーカイブの外は指させない。"""
    relative = PurePosixPath(entry_path)
    if relative.is_absolute() or ".." in relative.parts or not relative.parts:
        raise ValueError("アーカイブの外を指すパスは受け取りません: {}".format(entry_path))
    return archive_dir.joinpath(*relative.parts)


def store(archive_dir, state_file, entry_id, revision, size, entry_path, source):
    """1 件を置いて記録する。置いたら True、記録済みで飛ばしたら False。"""
    target = destination(archive_dir, entry_path)
    data = source.read()
    if len(data) != size:
        raise ValueError("受け取ったサイズが一致しません: {} (期待 {} バイト、実際 {} バイト)".format(
            entry_path, size, len(data)))
    with locked(state_file, fcntl.LOCK_EX):
        state = load_state(state_file)
        if state.get(entry_id) == revision and target.exists():
            return False
        target.parent.mkdir(parents=True, exist_ok=True)
        tmp = target.with_name(target.name + ".part")
        try:
            tmp.write_bytes(data)
            tmp.replace(target)
        except BaseException:
            # 容量不足などで書き込みや置き換えが失敗しても、.part を残さない。
            # アーカイブは手動で Google Drive へ上げる単位なので、拾われない .part が溜まると邪魔になる。
            tmp.unlink(missing_ok=True)
            raise
        state[entry_id] = revision
        save_state(state_file, state)
    return True


def main(argv):
    archive_dir = Path(os.environ["QUADERNO_ARCHIVE_DIR"])
    state_file = Path(os.environ["QUADERNO_STATE_FILE"])
    if argv[1:2] == ["state"] and len(argv) == 2:
        with locked(state_file, fcntl.LOCK_SH):
            json.dump(load_state(state_file), sys.stdout, ensure_ascii=False)
        return 0
    if argv[1:2] == ["store"] and len(argv) == 6:
        _, _, entry_id, revision, size, entry_path = argv
        try:
            placed = store(archive_dir, state_file, entry_id, revision, int(size), entry_path, sys.stdin.buffer)
        except (OSError, ValueError) as e:
            print(e, file=sys.stderr)
            return 1
        print("placed" if placed else "known")
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
