"""ExecStopPost of a service that calls gpu-queue: stop its calls, which run in scopes outside the service.

The service sets GPU_QUEUE_CALLER to its own name. Every process of a call inherits it, also while the call waits.
"""

import os
from pathlib import Path
import subprocess
import sys
import time

CALLER = os.fsencode(f"GPU_QUEUE_CALLER={os.environ['GPU_QUEUE_CALLER']}")


def systemctl(*args: str) -> str:
    return subprocess.run(["systemctl", "--user", *args], check=True, stdout=subprocess.PIPE, text=True).stdout


def processes(scope: Path) -> list[str]:
    try:
        return (scope / "cgroup.procs").read_text().split()
    except OSError:
        if scope.exists():
            raise
        return []


def called_by_service(scope: Path) -> bool | None:
    """None: not known yet."""
    known = True
    for pid in processes(scope):
        try:
            environ = Path("/proc", pid, "environ").read_bytes()
        except (FileNotFoundError, ProcessLookupError):
            continue
        except PermissionError:
            environ = b""
        if CALLER in environ.split(b"\0"):
            return True
        # It is empty for a moment while a process executes another program.
        known = known and environ != b""
    return False if known else None


def main() -> None:
    scopes = {}
    for line in systemctl("list-units", "--plain", "--no-legend", "--type=scope", "gpu-queue-*").splitlines():
        unit = line.split()[0]
        # A scope that has ended since has no cgroup.
        if group := systemctl("show", "-P", "ControlGroup", unit).strip():
            scopes[unit] = Path(f"/sys/fs/cgroup{group}")
    failed = False
    deadline = time.monotonic() + 5
    while scopes:
        answers = {unit: called_by_service(scope) for unit, scope in scopes.items()}
        # Before the unknown ones: a call of this service must not go on because of a call that cannot be read.
        if ours := [unit for unit, answer in answers.items() if answer]:
            subprocess.run(["systemctl", "--user", "stop", *ours])
            for unit in ours:
                if processes(scopes[unit]):
                    print(f"{unit} did not stop", file=sys.stderr)
                    failed = True
        scopes = {unit: scope for unit, scope in scopes.items() if answers[unit] is None}
        if scopes and time.monotonic() > deadline:
            print("cannot tell who called", *scopes, file=sys.stderr)
            failed = True
            break
        time.sleep(0.05)
    sys.exit(failed)


main()
