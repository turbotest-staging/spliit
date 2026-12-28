#!/usr/bin/env bash
# scripts/turbo-test.sh: runs one test file, given as the last argument.
set -uo pipefail

# start NAME URL COMMAND...: runs COMMAND unless URL answers, then waits until it does.
start() {
  local name=$1 url=$2
  shift 2
  curl --silent --output /dev/null "$url" && return 0
  setsid "$@" >>"/tmp/$name.log" 2>&1 </dev/null &
  if ! timeout 60 bash -c "until curl --silent --output /dev/null $url; do sleep 1; done"; then
    echo "$name didn't start:"
    tail -n 50 "/tmp/$name.log"
    exit 1
  fi
}

start server http://127.0.0.1:3000 npx next start --hostname 0.0.0.0 --port 3000

exec npx playwright test --workers=1 --retries=0 "$@"
