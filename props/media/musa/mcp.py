"""Expose MUSA's live prompts to clients that only surface MCP tools."""

import json
import subprocess
import sys
import threading

PROMPTS = {
    "musa_context": (
        "musa",
        "Read MUSA's current instructions and Studio selection at the start of each MUSA request and after switching projects.",
    ),
    "musa_handoff": (
        "musa_handoff",
        "Read work handed off by MUSA. This does not start the work.",
    ),
}


def relay(server):
    pending = {}

    def requests():
        # Keep reading while renders run so cancellation and progress still work.
        with server.stdin:
            for line in sys.stdin.buffer:
                message = json.loads(line)
                method = message.get("method")
                params = message.get("params") or {}
                if method == "tools/call" and params.get("name") in PROMPTS:
                    method = params["name"]
                    message["method"] = "prompts/get"
                    params.update(name=PROMPTS[method][0], arguments={})
                    line = json.dumps(message).encode() + b"\n"
                if "id" in message and method in (
                    *PROMPTS,
                    "tools/list",
                    "initialize",
                    "server/discover",
                ):
                    pending[message["id"]] = method
                server.stdin.write(line)
                server.stdin.flush()

    threading.Thread(target=requests, daemon=True).start()
    for line in server.stdout:
        message = json.loads(line)
        if "method" not in message:
            method = pending.pop(message.get("id"), None)
            result = message.get("result")
            if method and isinstance(result, dict):
                if method == "tools/list" and not result.get("nextCursor"):
                    for name, (_, description) in PROMPTS.items():
                        if not any(tool["name"] == name for tool in result["tools"]):
                            result["tools"].append(
                                {
                                    "name": name,
                                    "description": description,
                                    "inputSchema": {
                                        "type": "object",
                                        "properties": {},
                                        "additionalProperties": False,
                                    },
                                    "annotations": {"readOnlyHint": True},
                                }
                            )
                elif method in PROMPTS:
                    message["result"] = {
                        "content": [row["content"] for row in result["messages"]]
                    }
                elif method in ("initialize", "server/discover"):
                    result["instructions"] = (
                        "Call musa_context first for each MUSA request to get live instructions and selection. "
                        + result.get("instructions", "")
                    )
                line = json.dumps(message).encode() + b"\n"
        sys.stdout.buffer.write(line)
        sys.stdout.buffer.flush()


if __name__ == "__main__":
    with subprocess.Popen(
        sys.argv[1:], stdin=subprocess.PIPE, stdout=subprocess.PIPE
    ) as process:
        try:
            relay(process)
        finally:
            if process.poll() is None:
                process.terminate()
    sys.exit(process.returncode)
