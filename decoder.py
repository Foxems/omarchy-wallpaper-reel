"""One-shot diagnostic of the parent shell. Never reads other applications."""
import json
import os
from pathlib import Path
import re
import sys
import time


def counters(proc):
    engines = {}
    memory = {}
    for fd in (proc/"fdinfo").iterdir():
        try:
            text = fd.read_text()
        except OSError:
            continue
        client = re.search(r"drm-client-id:\s*(\d+)", text)
        if client:
            for name, value in re.findall(r"drm-engine-([\w-]+):\s*(\d+) ns", text):
                engines[client[1], name] = int(value)
            vram = re.search(r"drm-memory-vram:\s*(\d+) KiB", text)
            if vram:
                memory[client[1]] = int(vram[1])
    fields = (proc/"stat").read_text().rsplit(")", 1)[1].split()
    rss = int((proc/"statm").read_text().split()[1])*os.sysconf("SC_PAGE_SIZE")
    return engines, int(fields[11]) + int(fields[12]), rss, sum(memory.values()) if memory else None


def sample(live=False):
    proc = Path("/proc")/str(os.getppid())
    start, ticks, _, _ = counters(proc)
    before = time.monotonic()
    while True:
        time.sleep(2)
        end, now, rss, vram = counters(proc)
        after = time.monotonic()
        cpu = (now-ticks)*100/os.sysconf("SC_CLK_TCK")/(after-before)
        busy = {name for (client,name),v in end.items() if v > start.get((client,name),v)}
        video = any(name.startswith(("dec","video","vcn","enc")) for name in busy)
        status = "videoEngine" if video else "fallback" if cpu > 30 else "unconfirmed"
        if not live:
            return status
        print(json.dumps(dict(cpu=cpu,rss=rss,vram=vram,status=status)),flush=True)
        start, ticks, before = end, now, after


if __name__ == "__main__":
    try:
        print(sample("--live" in sys.argv))
    except (OSError, ValueError, IndexError):
        print("unconfirmed")
