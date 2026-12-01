#!/bin/sh
# Installs Matomo through its wizard on MariaDB, as the cluster runs it: not
# root, no capabilities, a read-only root filesystem and a config volume that
# belongs to root with group 33. Then checks what the image adds.
# Usage: test.sh <image>
set -eu

image=$1
id=test-matomo-$$
# The version the clusters run.
mariadb=mariadb:12.3

cleanup() {
    docker rm -f "$id" "$id-db" >/dev/null 2>&1 || true
    docker volume rm "$id" >/dev/null 2>&1 || true
    docker network rm "$id" >/dev/null 2>&1 || true
}
trap cleanup EXIT

fail() {
    echo "FAIL: $1" >&2
    docker logs "$id" 2>&1 | tail -20 >&2
    exit 1
}

# run <docker run arguments>: the image, locked down as on the cluster.
run() {
    docker run --user 33:33 --cap-drop ALL --security-opt no-new-privileges \
        --read-only --tmpfs /tmp:mode=1777 --tmpfs /var/run/apache2:mode=1777 \
        --tmpfs /var/www/html/tmp:mode=1777 \
        -v "$id:/var/www/html/config" --network "$id" "$@"
}

# web: start the server.
web() {
    run -d --name "$id" "$image" >/dev/null
    for _ in $(seq 60); do
        if curl_ -o /dev/null http://127.0.0.1/robots.txt; then
            return
        fi
        sleep 1
    done
    fail "robots.txt did not answer"
}

curl_() {
    docker exec "$id" curl -sSf -m 60 "$@" 2>/dev/null
}

# step <action> [curl arguments]: one page of the wizard, as the ingress
# would send it.
step() {
    action=$1
    shift
    docker exec "$id" curl -sS -m 120 -b /tmp/jar -c /tmp/jar -o /dev/null \
        -w "$action %{http_code}\n" \
        -H 'Host: matomo.tg.no' -H 'X-Forwarded-Proto: https' \
        -H 'X-Forwarded-For: 203.0.113.99' -H 'X-Real-IP: 192.0.2.1' \
        "$@" "http://127.0.0.1/index.php?module=Installation&action=$action"
}

sql() {
    docker exec "$id-db" mariadb -N -uapp -papp main -e "$1"
}

docker network create --ipv6 "$id" >/dev/null
docker volume create "$id" >/dev/null
docker run -d --name "$id-db" --network "$id" --network-alias db \
    -e MARIADB_RANDOM_ROOT_PASSWORD=1 -e MARIADB_DATABASE=main \
    -e MARIADB_USER=app -e MARIADB_PASSWORD=app "$mariadb" >/dev/null
docker run --rm --user 0 --entrypoint sh -v "$id:/v" "$image" \
    -c 'rm -rf /v/* && chown root:33 /v && chmod 2775 /v'
for _ in $(seq 60); do
    sql 'SELECT 1' >/dev/null 2>&1 && break
    sleep 1
done

run --rm "$image" matomo-migrate || fail "matomo-migrate before the install"
run --rm "$image" matomo-archive || fail "matomo-archive before the install"
docker run --rm -v "$id:/c" --entrypoint sh "$image" -c '! test -e /c/config.ini.php' \
    || fail "a config.ini.php before the install"
echo "ok: the scripts do nothing before the install"

web
for url in "http://[::1]/robots.txt" http://127.0.0.1/robots.txt; do
    curl_ -o /dev/null "$url" || fail "no answer on $url"
done
echo "ok: IPv4 and IPv6"

step welcome
step systemCheck
step databaseSetup -d 'host=db&username=app&password=app&dbname=main&tables_prefix=matomo_&adapter=PDO%5CMYSQL&schema=Mariadb&submit=Next'
step tablesCreation
step setupSuperUser -d 'login=admin&password=test-Passw0rd&password_bis=test-Passw0rd&email=admin%40example.com&submit=Next'
step firstWebsiteSetup -d 'siteName=Test&url=https%3A%2F%2Fexample.com&timezone=Europe%2FOslo&ecommerce=0&submit=Next'
step finished -d 'submit=Continue&do_not_track=1&anonymise_ip=0'
[ "$(sql 'SELECT COUNT(*) FROM matomo_site')" = 1 ] || fail "the wizard made no site"
docker exec "$id" sh -c "! grep -q 'proxy_client_headers\|installation_in_progress' config/config.ini.php" \
    || fail "the installer replaced proxy_client_headers, or is not finished"
echo "ok: installed"

docker rm -f "$id" >/dev/null
run --rm "$image" matomo-migrate || fail "matomo-migrate after the install"
run --rm "$image" matomo-migrate >/dev/null || fail "matomo-migrate a second time"
web
docker exec "$id" php console plugin:list | grep -E 'RebelOIDC.*Activated' \
    || fail "RebelOIDC is not activated"
# The button only shows when the plugin has all it needs. The client ID comes
# from common.config.ini.php. The URLs are set so the test needs no network.
docker exec -i "$id" sh -c 'cat >> config/config.ini.php' <<'INI'

[RebelOIDC]
discoveryUrl = ""
authorizeUrl = "https://sso.example.com/auth"
tokenUrl = "https://sso.example.com/token"
userInfoUrl = "https://sso.example.com/userinfo"
clientSecret = "test"
INI
docker exec "$id" php console core:clear-caches >/dev/null
curl_ -H 'Host: matomo.tg.no' http://127.0.0.1/ | grep -q 'RebelOIDC&amp;action=signIn' \
    || fail "the login page has no RebelOIDC button"
echo "ok: RebelOIDC is activated"

# The address must be the one the ingress says, not the one in
# X-Forwarded-For. Matomo masks the last bytes, so the first ones differ.
curl_ -H 'Host: matomo.tg.no' -H 'X-Real-IP: 192.0.2.1' -H 'X-Forwarded-For: 203.0.113.99' \
    -A 'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0' \
    -o /dev/null 'http://127.0.0.1/matomo.php?idsite=1&rec=1&action_name=Hi&url=https%3A%2F%2Fexample.com%2F' \
    || fail "matomo.php refused a hit"
ip=$(sql 'SELECT HEX(location_ip) FROM matomo_log_visit')
case $ip in
    C000*) echo "ok: a hit, from $ip" ;;
    *) fail "the hit came from '$ip', not from 192.0.2.1" ;;
esac

run --rm "$image" matomo-archive --url=https://matomo.tg.no/ >/dev/null || fail "matomo-archive"
echo "ok: matomo-archive"

for path in config/config.ini.php config/global.ini.php tmp/ console core/Config.php; do
    code=$(docker exec "$id" curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1/$path")
    [ "$code" = 403 ] || fail "/$path answers $code"
done
for path in matomo.js robots.txt; do
    curl_ -o /dev/null "http://127.0.0.1/$path" || fail "/$path does not answer"
done
echo "ok: private paths answer 403"
