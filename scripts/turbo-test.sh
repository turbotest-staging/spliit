#!/usr/bin/env bash
#
# Helpers for .turbo_test.toml. Turbo Test runs [before_test_run] once per
# machine and the test command once per spec file, and it stops background
# processes when [before_test_run] exits -- so the app server cannot simply be
# started there and left running. Instead every test command makes sure the
# server is up (starting it if needed) before running Playwright.
#
#   scripts/turbo-test.sh server            start the built app if it is not up
#   scripts/turbo-test.sh test <spec file>  ensure the server, then run the spec
#
# Expects `npm run build` to have run (output: 'standalone').
set -euo pipefail
cd "$(dirname "$0")/.."

READY_URL="http://localhost:3000/api/health/readiness"
LOG=/tmp/spliit-server.log

ready() { curl -fsS -o /dev/null "$READY_URL" 2>/dev/null; }

server() {
  if ready; then return 0; fi

  # The standalone output does not include static assets or public/.
  if [ ! -d .next/standalone/.next/static ]; then
    cp -r .next/static .next/standalone/.next/static
  fi
  if [ ! -d .next/standalone/public ]; then
    cp -r public .next/standalone/public
  fi

  # Same entry point and bind address as the Docker image.
  (cd .next/standalone && HOSTNAME=0.0.0.0 PORT=3000 NODE_ENV=production \
    setsid nohup node server.js >> "$LOG" 2>&1 < /dev/null &)

  for _ in $(seq 1 60); do
    if ready; then return 0; fi
    sleep 1
  done
  echo "!! app not ready after 60s. Last readiness response:"
  curl -sS -i "$READY_URL" 2>&1 | head -n 20 || true
  echo "!! server log:"
  tail -n 60 "$LOG" || true
  return 1
}

case "${1:-}" in
server) server ;;
test)
  shift
  server
  npx playwright test --workers=1 --retries=0 "$@"
  ;;
*)
  echo "usage: $0 server | test <spec file>" >&2
  exit 2
  ;;
esac
