#!/bin/sh
# Claude Code hook: forwards the event JSON (stdin) to Dekka on this Mac.
# Must never slow Claude down or fail it: short timeout, output discarded, exit 0.
curl -s -m 1 -X POST -H 'Content-Type: application/json' --data-binary @- \
  "http://127.0.0.1:${DEKKA_PORT:-8787}/claude" >/dev/null 2>&1
exit 0
