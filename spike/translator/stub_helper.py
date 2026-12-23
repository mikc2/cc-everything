"""Stands in for opus_helper.py in tests and in verify.sh, so failures can be made on purpose.

The mode is CAPTIONS_STUB, or else the first argument:
ok          answers every line with "zh:" and the line
die:N       answers N lines, then exits
no-start    exits before it is ready
hang        is ready, then never answers
stubborn    never answers and does not exit when stdin closes
"""

import json
import os
import sys
import time

mode = os.environ.get("CAPTIONS_STUB") or sys.argv[1]


def send(message):
    print(json.dumps(message), flush=True)


if mode == "no-start":
    sys.exit("stub: not starting")
send({"ready": True, "computeType": "stub", "threads": 0})
left = int(mode[4:]) if mode.startswith("die:") else -1
for line in sys.stdin:
    if left == 0:
        sys.exit("stub: dying")
    if mode in ("hang", "stubborn"):
        continue
    request = json.loads(line)
    send({"id": request["id"], "text": "zh:" + request["text"]})
    left -= 1
    if left == 0:
        sys.exit("stub: dying")
if mode == "stubborn":
    time.sleep(60)
