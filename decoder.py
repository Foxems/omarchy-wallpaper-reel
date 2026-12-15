"""One-shot diagnostic of the parent shell. Never reads other applications."""
import os
from pathlib import Path
import re
import time


def counters(proc):
    engines = {}
    for fd in (proc/"fdinfo").iterdir():
        try:
            text = fd.read_text()
        except OSError:
            continue
        client = re.search(r"drm-client-id:\s*(\d+)", text)
        if client:
            for name, value in re.findall(r"drm-engine-([\w-]+):\s*(\d+) ns", text):
                if name.startswith(("dec", "video", "vcn", "enc")):
                    engines[client[1], name] = int(value)
    fields = (proc/"stat").read_text().rsplit(")", 1)[1].split()
    return engines, int(fields[11]) + int(fields[12])


def sample():
    proc = Path("/proc")/str(os.getppid())
    start, ticks = counters(proc)
    time.sleep(2)
    end, now = counters(proc)
    if any(v > start.get(k, v) for k, v in end.items()):
        return "videoEngine"
    if (now - ticks) / os.sysconf("SC_CLK_TCK") > 0.6:
        return "fallback"
    return "unconfirmed"


if __name__ == "__main__":
    try:
        print(sample())
    except (OSError, ValueError, IndexError):
        print("unconfirmed")
