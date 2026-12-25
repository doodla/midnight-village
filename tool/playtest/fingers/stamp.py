"""Each line of a server's log with the time it came, written at once."""

import sys
import time

for line in sys.stdin:
    now = time.time()
    clock = time.strftime("%H:%M:%S", time.gmtime(now)) + f".{int(now % 1 * 1000):03d}"
    print(clock, line, end="", flush=True)
