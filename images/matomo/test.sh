#!/bin/sh
# Installs Matomo through its wizard on MariaDB, locked down as on the
# cluster, and checks what would be unsafe or lose visits if it broke.
# Usage: test.sh <image>
set -eu

image=$1
id=test-matomo-$$

cleanup() {
    docker rm -fv "$id" "$id-db" >/dev/null 2>&1 || true
    docker volume rm "$id" >/dev/null 2>&1 || true
    docker network rm "$id" >/dev/null 2>&1 || true
}
trap cleanup EXIT

fail() {
    echo "FAIL: $1" >&2
    docker logs "$id" 2>&1 | tail -20 >&2
    exit 1
}

# run <docker run arguments>. volume-nocopy: Docker would fill the empty
# volume from the image, which Kubernetes does not.
run() {
    docker run --user 33:33 --cap-drop ALL --security-opt no-new-privileges \
        --read-only --tmpfs /tmp:mode=1777 --tmpfs /var/run/apache2:mode=1777 \
        --tmpfs /var/www/matomo/tmp:mode=1777 \
        --mount "type=volume,src=$id,dst=/var/www/matomo/config,volume-nocopy" \
        --network "$id" "$@"
}

# web [docker run arguments]: matomo-migrate, then the server, as a new pod.
# Pods have only IPv6, so it must answer on that.
web() {
    docker rm -fv "$id" >/dev/null 2>&1 || true
    run --rm "$@" "$image" matomo-migrate || fail "matomo-migrate"
    run -d --name "$id" "$image" >/dev/null
    for _ in $(seq 60); do
        docker exec "$id" curl -sf -o /dev/null 'http://[::1]/robots.txt' && return
        sleep 1
    done
    fail "the server does not answer"
}

get() {
    path=$1
    shift
    docker exec "$id" curl -s -m 120 -b /tmp/jar -c /tmp/jar -o /dev/null -w '%{http_code}' \
        -H 'Host: matomo.tg.no' -H 'X-Real-IP: 192.0.2.1' -H 'X-Forwarded-For: 203.0.113.99' \
        "$@" "http://[::1]/$path"
}

step() {
    action=$1
    shift
    echo "$action $(get "index.php?module=Installation&action=$action" "$@")"
}

sql() {
    docker exec "$id-db" mariadb -N -uapp -papp app -e "$1"
}

docker network create --ipv6 "$id" >/dev/null
docker volume create "$id" >/dev/null
# The version and character set the clusters run.
docker run -d --name "$id-db" --network "$id" --network-alias db \
    -e MARIADB_RANDOM_ROOT_PASSWORD=1 -e MARIADB_DATABASE=app \
    -e MARIADB_USER=app -e MARIADB_PASSWORD=app mariadb:12.3 \
    --character-set-server=utf8mb3 --collation-server=utf8mb3_general_ci >/dev/null
docker run --rm --user 0 --entrypoint sh \
    --mount "type=volume,src=$id,dst=/v,volume-nocopy" "$image" \
    -c 'chown root:33 /v && chmod 2775 /v'
for _ in $(seq 60); do
    sql 'SELECT 1' >/dev/null 2>&1 && break
    sleep 1
done

web
[ "$(get 'index.php?module=Installation&action=databaseSetup')" != 200 ] \
    || fail "the wizard is open without MATOMO_INSTALLER"
echo "ok: no wizard without MATOMO_INSTALLER"

web -e MATOMO_INSTALLER=enabled
step welcome
step systemCheck
step databaseSetup -d 'host=db&username=app&password=app&dbname=app&tables_prefix=matomo_&adapter=PDO%5CMYSQL&schema=Mariadb&submit=Next'
step tablesCreation
step setupSuperUser -d 'login=admin&password=test-Passw0rd&password_bis=test-Passw0rd&email=admin%40example.com&submit=Next'
step firstWebsiteSetup -d 'siteName=Test&url=https%3A%2F%2Fexample.com&timezone=Europe%2FOslo&ecommerce=0&submit=Next'
step finished -d 'submit=Continue&do_not_track=1&anonymise_ip=0'
echo "ok: installed"

web
docker exec "$id" php console plugin:list | grep -q 'RebelOIDC.*Activated' \
    || fail "RebelOIDC is not activated"
# If the plugin renames the setting, everyone in the realm can log in.
docker exec "$id" grep -q 'makeSetting("allowedRole"' plugins/RebelOIDC/SystemSettings.php \
    || fail "RebelOIDC has no setting allowedRole"
[ "$(docker exec "$id" php console config:get RebelOIDC.allowedRole)" = '"crew"' ] \
    || fail "allowedRole is not crew"
echo "ok: login is for crew"

# The address must be X-Real-IP. Matomo masks the last bytes.
get 'matomo.php?idsite=1&rec=1&url=https%3A%2F%2Fexample.com%2F' -A 'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0' >/dev/null
case $(sql 'SELECT HEX(location_ip) FROM matomo_log_visit') in
    C000*) echo "ok: a visit" ;;
    *) fail "no visit from 192.0.2.1" ;;
esac

run --rm "$image" matomo-archive --url=https://matomo.tg.no/ >/dev/null || fail "matomo-archive"
echo "ok: matomo-archive"

for path in config/config.ini.php tmp/ console plugins/RebelOIDC/Controller.php; do
    [ "$(get "$path")" = 403 ] || fail "/$path is not refused"
done
[ "$(get matomo.js)" = 200 ] || fail "/matomo.js does not answer"
echo "ok: private paths answer 403"
