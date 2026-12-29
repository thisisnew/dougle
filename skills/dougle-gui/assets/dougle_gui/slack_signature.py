"""Format personal Dougle answers and guard message writes from the GUI."""

import json
import shlex
import sys
from pathlib import Path

SIGNATURE = "**✦ dougle**"
SIGNATURE_LINES = {SIGNATURE, "*✦ dougle*", "✦ dougle"}
BODY_FIELDS = ("message", "text", "markdown_text", "message_text", "markdown", "content")


def signed(text: str) -> bool:
    lines = text.strip().splitlines()
    return (len(lines) > 1 and lines[-1] in SIGNATURE_LINES
            and not any(line.strip() in SIGNATURE_LINES for line in lines[:-1]))


def sign_answer(text: str) -> str:
    """Finish a generated answer before display. Never modify a reviewed outgoing message."""
    body = "\n".join(line for line in text.split("\n") if line.strip() not in SIGNATURE_LINES).rstrip()
    return f"{body}\n\n{SIGNATURE}" if body else ""


def message_hook(tools):
    # Claude can invoke the connector directly, without going through the send panel.
    command = shlex.join([sys.executable, "-I", str(Path(__file__).resolve())])
    return {"matcher": "^(" + "|".join(tools) + ")$", "hooks": [{"type": "command", "command": command}]}


def check_message():
    try:
        payload = json.load(sys.stdin)
        args = payload.get("tool_input")
        bodies = [args[key] for key in BODY_FIELDS if key in args] if isinstance(args, dict) else []
        if bodies and all(isinstance(body, str) and signed(body) for body in bodies):
            return 0
    except (ValueError, AttributeError, RecursionError):
        pass
    print("더글 서명은 생략할 수 없습니다. 마지막 줄에 ✦ dougle 서명을 한 번만 넣어 주세요.", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(check_message())
