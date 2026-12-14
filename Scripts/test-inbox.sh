#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/did-core
unset DATABASE_URL POSTGRES_URL NEON_DATABASE_URL VERCEL
node --test Backend/tests/*.test.mjs
sdir="$(mktemp -d -t doit-sync-test)"
port=$(python3 -c "import socket;s=socket.socket();s.bind(('127.0.0.1',0));print(s.getsockname()[1]);s.close()")
DOIT_SYNC_BEARER="$(node -p "require('node:crypto').createHmac('sha256',Buffer.alloc(32,5)).update('do-it-done.device-auth.v1').digest('hex')")" DOIT_API_TOKEN=synthetic-test-automation DOIT_DATA_DIR="$sdir" DOIT_OWNER_ID=fixture PORT="$port" node Backend/server.mjs >"$sdir/server.log" 2>&1 &
child=$!
finish_core_tests() {
 kill "$child" 2>/dev/null || true
 wait "$child" 2>/dev/null || true
 if compgen -G "$sdir/device-sync-*.json" > /dev/null; then
   python3 - "$sdir"/device-sync-*.json <<'PY'
import sys,json
p=open(sys.argv[1]).read()
assert json.loads(p)["revision"] >= 3 and 'Synthetic' not in p and 'notes' not in p and 'Inbox' not in p
print('Isolated server revision',json.loads(p)['revision'],'opaque bytes',len(p))
PY
 fi
 rm -rf "$sdir"
}
trap finish_core_tests EXIT
xcodegen generate >/dev/null
export DOIT_TEST_API="http://127.0.0.1:$port/v1/device-sync"
export TEST_RUNNER_DOIT_TEST_API="$DOIT_TEST_API"
xcodebuild test -project DoIt.xcodeproj -scheme DoItCoreTests -destination 'platform=macOS,arch=arm64' -derivedDataPath build/did-core -jobs 3 -parallel-testing-enabled NO >build/did-core-tests.log 2>&1 || { grep -E 'error:|failed|FAILED' build/did-core-tests.log | tail -12 | cut -c1-230; exit 1; }
grep -E 'Executed |skipped |testSyncThrough|SUCCEEDED' build/did-core-tests.log | tail -9
if ! compgen -G "$sdir/device-sync-*.json" > /dev/null; then
  echo "The encrypted round trip did not run." >&2
  exit 1
fi
