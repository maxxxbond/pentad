#!/usr/bin/env python3
"""Private native fixture only: simulated acknowledgements, no gsettings or real app writes."""
import json
import os
import sys
import time
from pathlib import Path

mode = sys.argv[1]
parent_ok = len(sys.argv) == 4 and sys.argv[2] == '--parent-pid' and int(sys.argv[3]) == os.getppid()
root = Path(os.environ['XDG_STATE_HOME'])
count_file = root / 'app-appearance-fixture-count'
try:
    count = int(count_file.read_text()) + 1
except FileNotFoundError:
    count = 1
count_file.write_text(str(count))
reason = '' if parent_ok else 'cancelled'
if count == 1:
    time.sleep(.65)
elif count == 3:
    reason = 'no-schema'
elif count == 4:
    reason = 'refused'
elif count == 5:
    time.sleep(2)
print(json.dumps({'ok': not reason, 'changed': ['color-scheme'] if not reason else [], 'reason': reason,
                  'appearance': mode, 'scope': 'gnome-interface', 'verified': not reason}), flush=True)
