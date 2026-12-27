#!/usr/bin/python3
"""Record what the kernel is doing when clumsy stalls on memory.

About once a day all processes stall in memory reclaim for a few minutes
(mem_full in openslr-monitor.sh's CSV) although processes use only a few GB of
64 GB. This keeps the last minute of kernel memory statistics in RAM, one
sample a second, and writes them to a file only when a stall starts, followed
by samples until it is over. While tasks stall, samples also hold the kernel
stacks of the blocked tasks (identical ones are counted) and of the reclaim
threads. No command lines or client data are recorded.

Runs as root (kernel stacks) from openslr-stall-capture.service. It stops for
good after MAX_CAPTURES files or DAYS days; to start over, empty OUT_DIR.
Each line of a file is one sample in JSON.
"""

import collections
import ctypes
import glob
import json
import os
import re
import sys
import time

OUT_DIR = os.environ.get("OUT_DIR", "/var/log/openslr-stall-capture")
THRESHOLD = float(os.environ.get("THRESHOLD", "30"))  # % of time all tasks stalled
WINDOW = 5            # seconds over THRESHOLD that start a capture
HISTORY = 60          # seconds kept from before the stall
QUIET = 20            # seconds below THRESHOLD that end a capture
MAX_SECONDS = 600     # per capture
MAX_CAPTURES = 6
MAX_BYTES = 30_000_000  # per capture
DAYS = 14
PER_CPU = re.compile(r"^  pagesets\n.*?(?=^  node_unreclaimable|\Z)", re.M | re.S)
KTHREADS = ("kswapd0", "kcompactd0", "khugepaged")


def read(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:  # e.g. the task has exited
        return ""


def psi_totals(path):
    """{'some': us, 'full': us} stalled since boot."""
    return {line.split()[0]: int(line.rsplit("total=", 1)[1])
            for line in read(path).splitlines() if "total=" in line}


def kthread_pids():
    pids = {}
    for path in glob.glob("/proc/[0-9]*/comm"):
        comm = read(path).strip()
        if comm in KTHREADS:
            pids[comm] = path.split("/")[2]
    return pids


def blocked_tasks():
    """Kernel stacks of tasks in uninterruptible sleep, most frequent first."""
    count = collections.Counter()
    for path in glob.glob("/proc/[0-9]*/task/[0-9]*/stat"):
        stat = read(path)
        if not stat or stat[stat.rfind(")") + 2] != "D":
            continue
        comm = stat[stat.find("(") + 1:stat.rfind(")")]
        count[comm, read(path[:-4] + "stack")] += 1
    return [{"n": n, "comm": comm, "stack": stack.splitlines()}
            for (comm, stack), n in count.most_common()]


def numbers(text):
    """'name value' or 'name: value kB' lines as a dict."""
    return {p[0].rstrip(":"): int(p[1]) for p in map(str.split, text.splitlines()) if len(p) > 1}


def sample(now, stalled, kthreads):
    s = {
        "time": time.strftime("%F %T"),
        "mono": round(now, 2),
        "mem_full": round(stalled, 1),
        "loadavg": read("/proc/loadavg").strip(),
        "io": psi_totals("/proc/pressure/io"),
        "memory": psi_totals("/proc/pressure/memory"),
        "vmstat": numbers(read("/proc/vmstat")),
        "meminfo": numbers(read("/proc/meminfo")),
        "zoneinfo": PER_CPU.sub("", read("/proc/zoneinfo")).splitlines(),
        "buddyinfo": read("/proc/buddyinfo").splitlines(),
        "diskstats": [l for l in read("/proc/diskstats").splitlines() if l.split()[2][:2] in ("sd", "md", "dm")],
        "services": {p.split("/")[-2]: psi_totals(p).get("full", 0)
                     for p in glob.glob("/sys/fs/cgroup/*.slice/*.service/memory.pressure")},
    }
    if stalled >= THRESHOLD:
        s["blocked"] = blocked_tasks()
        s["kthreads"] = {comm: {"state": read(f"/proc/{pid}/stat").rpartition(")")[2][1:2],
                                "stack": read(f"/proc/{pid}/stack").splitlines()}
                         for comm, pid in kthreads.items()}
    return s


def finished(started):
    return (len(glob.glob(OUT_DIR + "/stall-*.jsonl")) >= MAX_CAPTURES
            or time.time() - started >= DAYS * 86400)


def main():
    started_file = OUT_DIR + "/started"
    if not os.path.exists(started_file):
        with open(started_file, "w") as f:
            f.write(str(int(time.time())))
    started = int(read(started_file))

    # Stay in RAM, so that a stall does not stop this script as well.
    if ctypes.CDLL(None, use_errno=True).mlockall(3) != 0:
        print("mlockall failed:", os.strerror(ctypes.get_errno()), file=sys.stderr)

    kthreads = kthread_pids()
    history = collections.deque(maxlen=HISTORY)
    recent = collections.deque(maxlen=WINDOW)
    out, begun, last_stall = None, 0, 0
    before, t0 = psi_totals("/proc/pressure/memory").get("full", 0), time.monotonic()

    while out or not finished(started):
        time.sleep(1)
        now, total = time.monotonic(), psi_totals("/proc/pressure/memory").get("full", 0)
        stalled = (total - before) / 1e4 / (now - t0)
        before, t0 = total, now
        recent.append(stalled)
        s = sample(now, stalled, kthreads)
        if stalled >= THRESHOLD:
            last_stall = now
        if out is None:
            history.append(s)
            if len(recent) == WINDOW and sum(recent) / WINDOW >= THRESHOLD:
                name = time.strftime(OUT_DIR + "/stall-%Y%m%d-%H%M%S.jsonl")
                print("stall, recording to", name, flush=True)
                out, begun = open(name, "w"), now
                for old in history:
                    print(json.dumps(old), file=out)
                history.clear()
        else:
            print(json.dumps(s), file=out)
        if out:
            out.flush()
            if now - last_stall > QUIET or now - begun > MAX_SECONDS or out.tell() > MAX_BYTES:
                print("done:", out.name, flush=True)
                out.close()
                out = None
                recent.clear()
    print("finished: enough captures or days", flush=True)


if __name__ == "__main__":
    main()
