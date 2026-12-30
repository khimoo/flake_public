from contextlib import contextmanager
import os
from pathlib import Path
import shutil
import tempfile
import threading
import time
import unittest
from unittest import mock

HOME = Path(tempfile.mkdtemp())
os.environ["HERMES_HOME"] = str(HOME / ".hermes")
(HOME / ".hermes").mkdir()
(HOME / ".hermes/config.yaml").write_text("plugins: {hook_callback_timeout: 0}\n")

# A real turn has loaded the conversation loop before it ends; importing it in the turn would count as a stall.
from agent import conversation_loop, turn_finalizer
from agent.activity_tracking import ActivityTrackingMixin
from agent.turn_liveness import TurnLivenessWatchdog
from hermes_cli.plugins import discover_plugins, get_plugin_manager
from tools.context import set_interrupt

REPLY = "The build passed."
REWRITTEN = "ビルドは通りました。"
FAKE_HOOK = f"""#!{shutil.which("bash")}
event=$(cat)
sleep "$HOOK_SECONDS" &
echo $$ $! > "$HOOK_PIDS"
trap 'kill $!; wait $!; exit 1' TERM
wait $!
[[ $event == *"{REPLY}"* ]] && printf '%s' '{{"hookSpecificOutput": {{"displayContent": "{REWRITTEN}"}}}}'
"""


class Agent(ActivityTrackingMixin):
    session_id = "session"
    model = "local-qwen4"
    platform = "webapp"

    def finish(self) -> str:
        return turn_finalizer.apply_llm_output_transform(
            self, REPLY, turn_id="turn", logger=conversation_loop.logger)[0]


@contextmanager
def watched_turn(agent):
    aborts = []
    ended = threading.Event()

    def commit_abort(snapshot, message):
        aborts.append(message)
        return True

    watchdog = TurnLivenessWatchdog(
        agent, session_id=agent.session_id, timeout_s=0.2, poll_s=0.04, stop_event=ended,
        activity_lock=agent._liveness_activity_lock(), is_turn_active=lambda: not ended.is_set(),
        commit_abort=commit_abort, deactivate_turn=ended.set)
    agent._touch_activity("starting new turn")
    timer = watchdog.schedule()
    try:
        yield aborts
    finally:
        ended.set()
        timer.cancel(wait=1)


def runs(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


class HermesClaudish(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.addClassCleanup(shutil.rmtree, HOME)
        hook = HOME / "bin/claudish-hook"
        hook.parent.mkdir()
        hook.write_text(FAKE_HOOK)
        hook.chmod(0o755)
        cls.pids = HOME / "pids"
        cls.enterClassContext(mock.patch.dict(os.environ, {
            "PATH": f"{hook.parent}:{os.environ['PATH']}", "HOOK_PIDS": str(cls.pids)}))

    def load(self, *, heartbeat: float, hook_seconds: float) -> None:
        discover_plugins(force=True)
        plugin = get_plugin_manager()._plugins["claudish"].module
        self.enterContext(mock.patch.object(plugin, "HEARTBEAT_SECONDS", heartbeat))
        self.enterContext(mock.patch.dict(os.environ, {"HOOK_SECONDS": str(hook_seconds)}))
        self.pids.unlink(missing_ok=True)

    def running_hook_processes(self) -> list[int]:
        return [pid for pid in map(int, self.pids.read_text().split()) if runs(pid)]

    def test_a_turn_that_waits_for_the_rewrite_outlives_the_watchdog(self):
        for load in ("first", "reloaded"):
            with self.subTest(load=load):
                self.load(heartbeat=0.04, hook_seconds=0.55)
                agent = Agent()
                with watched_turn(agent) as aborts:
                    before = agent._turn_liveness_activity_generation
                    self.assertEqual(agent.finish(), REWRITTEN)
                self.assertEqual(aborts, [])
                self.assertGreater(agent._turn_liveness_activity_generation, before + 2)

    def test_the_watchdog_aborts_the_same_turn_without_a_heartbeat(self):
        self.load(heartbeat=10, hook_seconds=0.55)
        agent = Agent()
        with watched_turn(agent) as aborts:
            agent.finish()
        self.assertEqual(len(aborts), 1)

    def test_an_interrupt_ends_the_rewrite_and_the_request_that_waits_for_the_gpu(self):
        self.load(heartbeat=0.04, hook_seconds=10)
        turn = threading.get_ident()
        self.addCleanup(set_interrupt, False, turn)
        stop = threading.Timer(0.1, set_interrupt, (True, turn))
        started = time.monotonic()
        stop.start()
        self.assertEqual(Agent().finish(), REPLY)
        self.assertLess(time.monotonic() - started, 1.5)
        self.assertEqual(self.running_hook_processes(), [])

    def test_a_timed_out_transform_stops_heartbeating_before_the_next_turn(self):
        self.load(heartbeat=0.03, hook_seconds=5)
        self.enterContext(mock.patch("hermes_cli.plugins._resolve_hook_callback_timeout", return_value=0.1))
        agent = Agent()
        self.assertEqual(agent.finish(), REPLY)
        time.sleep(0.12)
        with watched_turn(agent) as aborts:
            time.sleep(0.55)
        self.assertEqual(len(aborts), 1)
        self.assertEqual(self.running_hook_processes(), [])


if __name__ == "__main__":
    unittest.main()
