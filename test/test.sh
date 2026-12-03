#!/bin/bash
# Runs the heroku script against test/mock_api.py. Needs python3 (tests only).

set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/heroku-test.XXXXXX")
trap 'kill "$SERVER" 2>/dev/null; rm -rf "$WORK"' EXIT

python3 "$ROOT/test/mock_api.py" "$WORK/port" "$WORK/requests.log" &
SERVER=$!
for _ in $(seq 50); do [[ -s $WORK/port ]] && break; sleep 0.1; done

HEROKU_API_URL="http://127.0.0.1:$(cat "$WORK/port")"
export HEROKU_API_URL
export HEROKU_API_KEY=test-token
export HOME=$WORK/home NO_COLOR=1 TZ=UTC
unset HEROKU_APP
mkdir -p "$HOME"
cd "$WORK"

failures=0
heroku() { "$ROOT/heroku" "$@"; }

# check NAME EXPECTED ACTUAL
check() {
  if [[ $2 == "$3" ]]; then
    printf 'ok   %s\n' "$1"
  else
    printf 'FAIL %s\n--- expected\n%s\n--- actual\n%s\n' "$1" "$2" "$3"
    failures=$((failures + 1))
  fi
}

# last_request JQ_FILTER: inspects the most recent request the mock received
last_request() { tail -n1 "$WORK/requests.log" | jq -c "$1"; }

check "version" "heroku-sh" "$(heroku version | cut -d/ -f1)"
check "unknown command" " ›   Error: nope is not a heroku command, see: heroku help" "$(heroku nope 2>&1 || true)"
check "help for command" "  \$ heroku config:set KEY=VALUE... [--app APP]" "$(heroku help config:set | tail -n1)"
check "help via --help" "set one or more config vars" "$(heroku config:set --help | head -n1)"
check "missing app" " ›   Error: missing required flag --app, e.g. --app example-app" "$(heroku config 2>&1 || true)"

check "whoami" "user@example.com" "$(heroku whoami 2>/dev/null)"
check "token from HEROKU_API_KEY" "test-token" "$(heroku auth:token)"
check "api error passthrough" " ›   Error: Couldn't find that app." "$(heroku apps:info --app missing 2>&1 || true)"
check "invalid token" " ›   Error: Invalid credentials provided." "$(HEROKU_API_KEY=bad heroku whoami 2>&1 || true)"

check "apps" "=== user@example.com Apps
eu-app (eu)
example-app

=== Collaborated Apps
shared-app  other@example.com" "$(heroku apps)"

check "apps --all paginates" '["page-one","page-two"]' "$(heroku apps --all --json | jq -c 'map(.name)')"
check "second page requested with Next-Range" '"name ]page-one..; max=1"' "$(last_request .range)"

check "apps:info" "=== example-app
Addons:          heroku-postgresql:essential-0
Auto Cert Mgmt:  false
Collaborators:   friend@example.com
Dynos:           web: 1, worker: 0
Git URL:         https://git.heroku.com/example-app.git
Owner:           user@example.com
Region:          us
Repo Size:       2 KB
Slug Size:       10 MB
Stack:           heroku-24
Web URL:         https://example-app.herokuapp.com/" "$(heroku info -a example-app)"

check "app from HEROKU_APP" "off" "$(HEROKU_APP=example-app heroku maintenance)"
git init -q repo && git -C repo remote add heroku https://git.heroku.com/example-app.git
check "app from git remote" "off" "$(cd repo && heroku maintenance)"

check "config" "=== example-app Config Vars
DATABASE_URL:  postgres://x
GREETING:      hello world" "$(heroku config --app=example-app)"
check "config --shell" "DATABASE_URL=postgres://x
GREETING='hello world'" "$(heroku config -s -a example-app)"
check "config:get" "hello world" "$(heroku config:get GREETING -a example-app)"

check "config:set output" "FOO:  bar" "$(heroku config:set FOO=bar 'MSG=a = b' -a example-app 2>/dev/null)"
check "config:set progress" "Setting FOO, MSG and restarting ⬢ example-app... done, v7" \
  "$(heroku config:set FOO=bar 'MSG=a = b' -a example-app 2>&1 >/dev/null)"
heroku config:set FOO=bar 'MSG=a = b' -a example-app >/dev/null 2>&1
check "config:set body" '{"FOO":"bar","MSG":"a = b"}' "$(grep PATCH "$WORK/requests.log" | tail -n1 | jq -c '.body | fromjson')"
heroku config:unset FOO MSG -a example-app >/dev/null 2>&1
check "config:unset body" '{"FOO":null,"MSG":null}' "$(grep PATCH "$WORK/requests.log" | tail -n1 | jq -c '.body | fromjson')"
check "config:set validation" " ›   Error: FOO is invalid, must be in the format KEY=VALUE" \
  "$(heroku config:set FOO -a example-app 2>&1 || true)"

check "ps:scale list" "web=1:Basic worker=0:Basic" "$(heroku ps:scale -a example-app)"
check "ps:scale" "Scaling dynos... done, now running web at 2:Standard-1X" \
  "$(heroku ps:scale web=2:Standard-1X worker+1 -a example-app 2>&1)"
check "ps:scale body" '{"updates":[{"type":"web","quantity":"2","size":"Standard-1X"},{"type":"worker","quantity":"+1"}]}' \
  "$(last_request '.body | fromjson')"
check "ps:restart type" '"DELETE /apps/example-app/formation/web/dynos"' \
  "$(heroku restart web -a example-app 2>/dev/null; last_request '"\(.method) \(.path)"')"
check "ps" "=== web (Basic): npm start (1)" "$(heroku ps -a example-app | head -n1)"
check "ps:type" "Type    Size   Qty  Command
──────  ─────  ───  ──────────────
web     Basic  1    npm start
worker  Basic  0    node worker.js" "$(heroku ps:type -a example-app)"

check "releases" "=== example-app Releases - Current: v7
v7  Deploy abc123  user@example.com  2025/01/01 12:00:00 +0000" "$(heroku releases -a example-app)"
check "releases range" '"version ..; max=15, order=desc"' "$(last_request .range)"
check "rollback" "Rolling back ⬢ example-app to v6... done, v8" "$(heroku rollback -a example-app 2>&1 | head -n1)"
check "rollback body" '{"release":"release-6"}' "$(last_request '.body | fromjson')"

check "addons" "Add-on               Plan                           State
───────────────────  ─────────────────────────────  ───────────
postgresql-curved-1  heroku-postgresql:essential-0  provisioned" "$(heroku addons -a example-app)"

check "domains" "=== example-app Heroku Domain
example-app.herokuapp.com

=== example-app Custom Domains
Domain Name      DNS Target         SNI Endpoint
───────────────  ─────────────────  ────────────
www.example.com  abc.herokudns.com" "$(heroku domains -a example-app)"

check "buildpacks:add --index" '{"updates":[{"buildpack":"heroku/nodejs"},{"buildpack":"heroku/ruby"}]}' \
  "$(heroku buildpacks:add heroku/nodejs --index 1 -a example-app >/dev/null; last_request '.body | fromjson')"

check "regions" "ID        Location                 Runtime
────────  ───────────────────────  ──────────────
us        United States            Common Runtime
virginia  Virginia, United States  Private Spaces" "$(heroku regions)"

heroku apps:create new-app --region eu --no-remote >/dev/null 2>&1
check "apps:create body" '{"name":"new-app","region":"eu"}' "$(last_request '.body | fromjson')"
check "apps:destroy needs confirmation" " ›   Error: pass --confirm example-app to run this non-interactively" \
  "$(heroku destroy -a example-app </dev/null 2>&1 || true)"
check "apps:destroy" "Destroying ⬢ example-app (including all add-ons)... done" \
  "$(heroku destroy -a example-app --confirm example-app 2>&1)"

check "run:detached" "Run heroku logs --app example-app --dyno-name run.1234 to view the output." \
  "$(heroku run:detached -a example-app -s Basic rake 'db:migrate VERBOSE=1' 2>/dev/null)"
check "run:detached body" '{"command":"rake \"db:migrate VERBOSE=1\"","attach":false,"size":"Basic","type":"run","env":{}}' \
  "$(last_request '.body | fromjson')"
heroku run:detached -a example-app --env 'A=1; B = x=y' -- bash -c 'echo hi' >/dev/null 2>&1
check "run:detached env and --" '{"command":"bash -c \"echo hi\"","env":{"A":"1","B":"x=y"}}' \
  "$(last_request '.body | fromjson | {command, env}')"

heroku run:detached -a example-app echo 'say "hi"' >/dev/null 2>&1
check "run:detached quotes args" '"echo \"say \\\"hi\\\"\""' "$(last_request '.body | fromjson | .command')"

check "unexpected flag" " ›   Error: unexpected flag --bogus, see: heroku help apps:info" \
  "$(heroku apps:info --bogus 2>&1 || true)"

# credentials: netrc round trip and git credential helper
unset HEROKU_API_KEY
printf 'machine other.example.com\n  login me\n  password keep\n' >"$HOME/.netrc"
check "not logged in" " ›   Error: not logged in, run: heroku login" "$(heroku whoami 2>&1 || true)"
printf 'machine 127.0.0.1\n  login user@example.com\n  password test-token\n' >>"$HOME/.netrc"
check "token from netrc" "test-token" "$(heroku auth:token)"
check "git:credentials" "protocol=https
host=git.heroku.com
username=heroku
password=test-token" "$(printf 'protocol=https\nhost=git.heroku.com\n\n' | heroku git:credentials get)"
HEROKU_NETRC_WRITE=true heroku logout 2>/dev/null
check "logout keeps other netrc entries" "machine other.example.com
  login me
  password keep" "$(cat "$HOME/.netrc")"

printf '\n%s\n' "$([[ $failures == 0 ]] && echo 'all tests passed' || echo "$failures test(s) failed")"
exit $((failures > 0))
