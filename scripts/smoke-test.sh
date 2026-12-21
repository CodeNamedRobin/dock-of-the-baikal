#!/bin/sh
# Builds the image, starts a throwaway container and checks that Baïkal works:
# versions, redirects, nothing private exposed, no PHP warnings, and a real
# CalDAV round trip with Digest auth. Run from the repo root: ./scripts/smoke-test.sh
# Exit code 0 means every check passed. The container is always removed.
set -u

IMAGE=${IMAGE:-dock-of-the-baikal:smoke}
NAME=${NAME:-dotb-smoke}
PORT=${PORT:-8080}
BASE="http://localhost:$PORT"
USER_NAME=smoke
USER_PASS=smoke-pass
REALM=BaikalDAV

want_php=$(sed -n 's/^FROM php:\([0-9][0-9.]*\)-apache.*/\1/p' Dockerfile)
want_baikal=$(sed -n 's/^ARG BAIKAL_VERSION=//p' Dockerfile)
[ -n "$want_php" ] && [ -n "$want_baikal" ] || { echo "Could not read versions from Dockerfile"; exit 2; }

if [ "${SKIP_BUILD:-0}" != 1 ]; then
  docker build --pull -t "$IMAGE" . || { echo "FAIL build"; exit 1; }
fi

docker rm -f "$NAME" >/dev/null 2>&1 || true
docker run -d --name "$NAME" -p "$PORT:80" "$IMAGE" >/dev/null || { echo "FAIL container start"; exit 1; }
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true' EXIT INT TERM

i=0
until curl -s -o /dev/null "$BASE/"; do
  i=$((i + 1)); [ "$i" -ge 30 ] && { echo "FAIL container did not answer on $BASE"; docker logs "$NAME"; exit 1; }
  sleep 1
done

fails=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then echo "PASS $1 ($3)"; else echo "FAIL $1: expected '$2', got '$3'"; fails=$((fails + 1)); fi
}
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
location() { curl -s -o /dev/null -w '%{redirect_url}' "$@"; }

# Versions
check "PHP version" "$want_php" "$(docker exec "$NAME" php -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;')"
check "Baikal version" "$want_baikal" "$(docker exec "$NAME" php -r 'require "/var/www/baikal/Core/Distrib.php"; echo BAIKAL_VERSION;')"

# Fresh install: wizard, redirects, nothing private reachable
check "fresh install redirects to wizard" "302 /admin/install/" "$(code "$BASE/") $(location "$BASE/" | sed 's#^https\{0,1\}://[^/]*##')"
check ".well-known/caldav (plain http)" "308 http://localhost:$PORT/dav.php" "$(code "$BASE/.well-known/caldav") $(location "$BASE/.well-known/caldav")"
check ".well-known/carddav (behind TLS proxy)" "308 https://dav.example.invalid/dav.php" \
  "$(code -H 'X-Forwarded-Proto: https' -H 'Host: dav.example.invalid' "$BASE/.well-known/carddav") $(location -H 'X-Forwarded-Proto: https' -H 'Host: dav.example.invalid' "$BASE/.well-known/carddav")"
check "config/ not exposed" "404" "$(code "$BASE/config/baikal.yaml")"
check "Specific/ not exposed" "404" "$(code "$BASE/Specific/db/db.sqlite")"
check "data owned by www-data" "www-data www-data" \
  "$(docker exec "$NAME" stat -c '%U' /var/www/baikal/Specific) $(docker exec "$NAME" stat -c '%U' /var/www/baikal/config)"
check "no warnings on install page" "" "$(curl -sL "$BASE/admin/" | grep -ioE 'deprecated|warning:|notice:|fatal error' | head -1)"

# Configure a throwaway install (SQLite, Digest auth, one user), like a restored instance
docker exec -u www-data "$NAME" php -r '
  $db = new PDO("sqlite:/var/www/baikal/Specific/db/db.sqlite");
  $db->exec(file_get_contents("/var/www/baikal/Core/Resources/Db/SQLite/db.sql"));
  $db->prepare("INSERT INTO users (username, digesta1) VALUES (?, ?)")
     ->execute(["'"$USER_NAME"'", md5("'"$USER_NAME:$REALM:$USER_PASS"'")]);
  $db->prepare("INSERT INTO principals (uri, email, displayname) VALUES (?, ?, ?)")
     ->execute(["principals/'"$USER_NAME"'", "smoke@example.invalid", "smoke"]);
' || { echo "FAIL could not create test database"; fails=$((fails + 1)); }
docker exec -i -u www-data "$NAME" sh -c "cat > /var/www/baikal/config/baikal.yaml" <<EOF
system:
    configured_version: '$want_baikal'
    timezone: Europe/Amsterdam
    card_enabled: true
    cal_enabled: true
    invite_from: ''
    dav_auth_type: Digest
    admin_passwordhash: $(printf 'admin:smoke-admin' | sha256sum | cut -d' ' -f1)
    failed_access_message: 'user %u authentication failure for Baikal'
    auth_realm: $REALM
    base_uri: ''
database:
    sqlite_file: /var/www/baikal/Specific/db/db.sqlite
    backend: sqlite
    mysql_host: ''
    mysql_dbname: ''
    mysql_username: ''
    mysql_password: ''
    mysql_ca_cert: ''
    encryption_key: 00000000000000000000000000000000
    pgsql_host: ''
    pgsql_dbname: ''
    pgsql_username: ''
    pgsql_password: ''
EOF

auth="--digest -u $USER_NAME:$USER_PASS"
ics=$(printf 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//smoke//smoke//EN\r\nBEGIN:VTODO\r\nUID:smoke-1\r\nDTSTAMP:20260101T000000Z\r\nSUMMARY:smoke-todo\r\nEND:VTODO\r\nEND:VCALENDAR\r\n')
# shellcheck disable=SC2086
{
  check "admin page (configured)" "200" "$(code "$BASE/admin/")"
  check "no warnings on admin page" "" "$(curl -s "$BASE/admin/" | grep -ioE 'deprecated|warning:|notice:|fatal error' | head -1)"
  check "PROPFIND principal" "207" "$(code $auth -X PROPFIND -H 'Depth: 0' "$BASE/dav.php/principals/$USER_NAME/")"
  check "wrong password refused" "401" "$(code --digest -u "$USER_NAME:wrong" -X PROPFIND -H 'Depth: 0' "$BASE/dav.php/principals/$USER_NAME/")"
  check "MKCALENDAR" "201" "$(code $auth -X MKCALENDAR "$BASE/dav.php/calendars/$USER_NAME/smoke/")"
  check "PUT to-do" "201" "$(printf '%s' "$ics" | curl -s -o /dev/null -w '%{http_code}' $auth -T - -H 'Content-Type: text/calendar' "$BASE/dav.php/calendars/$USER_NAME/smoke/smoke-1.ics")"
  check "GET to-do back" "SUMMARY:smoke-todo" "$(curl -s $auth "$BASE/dav.php/calendars/$USER_NAME/smoke/smoke-1.ics" | tr -d '\r' | grep '^SUMMARY:')"
}

# PHP problems in the server log (the missing-config notice on a fresh install and
# the deliberate wrong-password attempt are expected and ignored)
problems=$(docker logs "$NAME" 2>&1 | grep -iE 'fatal|deprecated|warning|parse error' | grep -v 'Error reading baikal.yaml' | grep -v 'authentication failure')
check "no PHP warnings in log" "" "$problems"

echo
if [ "$fails" -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "$fails CHECK(S) FAILED"; docker logs --tail 50 "$NAME" 2>&1; fi
[ "$fails" -eq 0 ]
