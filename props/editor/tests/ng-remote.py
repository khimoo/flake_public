"""Verify ng-remote launcher behavior (mount/reuse/unmount/validation) and ng-remote.lua auto-reload."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(sys.argv.pop(1)).resolve()
LUA_FILE = Path(sys.argv.pop(1)).resolve()
HOST = "desktop-ts"

FAKES = {
    "sshfs": """#!/usr/bin/env bash
set -euo pipefail
printf 'sshfs %s\\n' "$*" >> "$CALL_LOG"
src=$1
dst=$2
printf '%s\\t%s\\tfuse.sshfs\\n' "$dst" "$src" >> "$MOUNT_TABLE"
touch "$dst/.mounted-marker"
""",
    "findmnt": """#!/usr/bin/env bash
set -euo pipefail
[ -f "$MOUNT_TABLE" ] || exit 1
mode=""
target=""
while [ "$#" -gt 0 ]; do
  case $1 in
    -M) target=$2; shift 2 ;;
    -o) mode=$2; shift 2 ;;
    *) shift ;;
  esac
done
if [ -n "$target" ]; then
  line=$(awk -F'\\t' -v t="$target" '$1 == t { print; exit }' "$MOUNT_TABLE")
  [ -n "$line" ] || exit 1
  if [ "$mode" = "FSTYPE" ]; then
    printf '%s\\n' "$line" | cut -f3
  else
    printf '%s\\n' "$line"
  fi
else
  awk -F'\\t' '{ printf "%s %s\\n", $1, $2 }' "$MOUNT_TABLE"
fi
""",
    "fusermount3": """#!/usr/bin/env bash
set -euo pipefail
printf 'fusermount3 %s\\n' "$*" >> "$CALL_LOG"
target=${*: -1}
rm -f "$target/.mounted-marker"
awk -F'\\t' -v t="$target" '$1 != t' "$MOUNT_TABLE" > "$MOUNT_TABLE.tmp"
mv "$MOUNT_TABLE.tmp" "$MOUNT_TABLE"
""",
    "ng": """#!/usr/bin/env bash
set -euo pipefail
python3 - "$PWD" "$@" <<'PY' > "$NG_OUT"
import json, sys
print(json.dumps({"cwd": sys.argv[1], "args": sys.argv[2:]}))
PY
""",
    "ssh": """#!/usr/bin/env bash
set -euo pipefail
printf 'chaos-from-permutation-map\\nflake_public\\n'
""",
}


class NgRemoteTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.home = root / "home"
        self.bin = root / "bin"
        self.home.mkdir()
        self.bin.mkdir()
        self.call_log = root / "calls.log"
        self.mount_table = root / "mounts.tsv"
        self.ng_out = root / "ng.json"
        bash = shutil.which("bash")
        assert bash is not None
        for name, body in FAKES.items():
            p = self.bin / name
            shebang_body = body.replace("#!/usr/bin/env bash", f"#!{bash}", 1)
            p.write_text(shebang_body)
            p.chmod(0o755)
        self.env = {
            **os.environ,
            "HOME": str(self.home),
            "PATH": f"{self.bin}:{os.environ['PATH']}",
            "NG_REMOTE_HOST": HOST,
            "NG_REMOTE_LUA": str(LUA_FILE),
            "CALL_LOG": str(self.call_log),
            "MOUNT_TABLE": str(self.mount_table),
            "NG_OUT": str(self.ng_out),
        }

    def tearDown(self):
        self.tmp.cleanup()

    def run_cmd(self, *args):
        return subprocess.run(
            ["bash", "-euo", "pipefail", str(SCRIPT), *args],
            env=self.env,
            text=True,
            capture_output=True,
        )

    def test_mount_reuse_and_unmount(self):
        res = self.run_cmd("chaos-from-permutation-map")
        self.assertEqual(res.returncode, 0, res.stderr)
        calls = self.call_log.read_text().splitlines()
        self.assertEqual(len(calls), 1)
        self.assertIn(f"{HOST}:sagyo/chaos-from-permutation-map", calls[0])
        self.assertIn("dcache_stat_timeout=1,attr_timeout=1", calls[0])

        ng_info = json.loads(self.ng_out.read_text())
        expected_mnt = str(self.home / "mnt" / "chaos-from-permutation-map")
        self.assertEqual(ng_info["cwd"], expected_mnt)
        self.assertEqual(
            ng_info["args"],
            ["--", "-c", f"luafile {LUA_FILE}", "."],
        )

        # Second invocation reuses existing sshfs mount and forwards file argument.
        res2 = self.run_cmd("chaos-from-permutation-map", "thesis/main.typ")
        self.assertEqual(res2.returncode, 0, res2.stderr)
        calls2 = self.call_log.read_text().splitlines()
        self.assertEqual(len(calls2), 1)
        ng_info2 = json.loads(self.ng_out.read_text())
        self.assertEqual(
            ng_info2["args"],
            ["--", "-c", f"luafile {LUA_FILE}", "thesis/main.typ"],
        )

        # Unmount removes empty mountpoint directory (when non-NixOS wrapper is absent, uses PATH fusermount3).
        if not Path("/run/wrappers/bin/fusermount3").is_file():
            res3 = self.run_cmd("-u", "chaos-from-permutation-map")
            self.assertEqual(res3.returncode, 0, res3.stderr)
            self.assertFalse(Path(expected_mnt).exists())

    def test_rejects_traversal(self):
        res = self.run_cmd("../secret")
        self.assertNotEqual(res.returncode, 0)
        self.assertFalse(self.call_log.exists())

    def test_lua_async_autoread_and_modified_guard(self):
        target = Path(self.tmp.name) / "doc.typ"
        target.write_text("before\n")
        driver = Path(self.tmp.name) / "driver.lua"
        driver.write_text(
            f"""
vim.o.autoread = true
vim.o.swapfile = false
vim.cmd.edit({json.dumps(str(target))})
dofile({json.dumps(str(LUA_FILE))})

local bufnr = vim.api.nvim_get_current_buf()
-- Let initial async record_stat complete.
vim.wait(300, function() return false end, 50)

local f = assert(io.open({json.dumps(str(target))}, "w"))
f:write("after\\n")
f:close()
local st = vim.uv.fs_stat({json.dumps(str(target))})
vim.uv.fs_utime({json.dumps(str(target))}, st.atime.sec + 5, st.mtime.sec + 5)

local ok = vim.wait(3000, function()
  return vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1] == "after"
end, 100)
assert(ok, "buffer did not auto-reload: " .. vim.inspect(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)))

-- Unsaved user modifications must never be clobbered.
vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {{ "unsaved" }})
assert(vim.bo[bufnr].modified)
local f2 = assert(io.open({json.dumps(str(target))}, "w"))
f2:write("external2\\n")
f2:close()
vim.uv.fs_utime({json.dumps(str(target))}, st.atime.sec + 10, st.mtime.sec + 10)
vim.wait(1500, function() return false end, 100)
assert(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1] == "unsaved", "modified buffer was clobbered")
"""
        )
        self.run_lua_driver(driver)

    def run_lua_driver(self, driver):
        # -c "luafile ..." exits 0 even when an assert fails; -l exits non-zero on a Lua error.
        proc = subprocess.run(
            ["nvim", "--clean", "-l", str(driver)],
            env=self.env,
            text=True,
            capture_output=True,
            timeout=15,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)

    def test_lua_reloads_one_second_mtime_step(self):
        # sshfs reports whole-second mtimes, and :checktime treats a 1 s difference as unchanged.
        target = Path(self.tmp.name) / "doc.typ"
        target.write_text("before\n")
        os.utime(target, (1_700_000_000, 1_700_000_000))
        driver = Path(self.tmp.name) / "driver.lua"
        driver.write_text(
            f"""
vim.o.autoread = true
vim.o.swapfile = false
vim.cmd.edit({json.dumps(str(target))})
dofile({json.dumps(str(LUA_FILE))})

local bufnr = vim.api.nvim_get_current_buf()
vim.wait(300, function() return false end, 50)

local f = assert(io.open({json.dumps(str(target))}, "w"))
f:write("after1\\n")
f:close()
vim.uv.fs_utime({json.dumps(str(target))}, 1700000001, 1700000001)

local ok = vim.wait(3000, function()
  return vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1] == "after1"
end, 100)
assert(ok, "1 s mtime step was not reloaded: " .. vim.inspect(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)))
"""
        )
        self.run_lua_driver(driver)


if __name__ == "__main__":
    unittest.main()
