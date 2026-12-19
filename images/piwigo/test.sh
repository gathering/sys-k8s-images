#!/bin/sh
# Installs Piwigo on MariaDB, locked down as on the cluster, and checks what
# would lose logins or photos, or be unsafe, if it broke.
# Usage: test.sh <image>
set -eu

image=$1
id=test-piwigo-$$
log=$(mktemp)

cleanup() {
    docker rm -fv "$id" "$id-db" >/dev/null 2>&1 || true
    docker volume rm "$id-upload" "$id-data" >/dev/null 2>&1 || true
    docker network rm "$id" >/dev/null 2>&1 || true
    rm -f "$log"
}
trap cleanup EXIT

fail() {
    echo "FAIL: $1" >&2
    docker logs "$id" 2>&1 | tail -20 >&2 || true
    exit 1
}

sql() {
    docker exec "$id-db" mariadb -N -uapp -papp app -e "$1"
}

# run <docker run arguments>, with the variables the platform sets for a
# mysql database. volume-nocopy: Docker would fill the empty volumes from
# the image, which Kubernetes does not.
run() {
    docker run --user 33:33 --cap-drop ALL --security-opt no-new-privileges \
        --read-only --tmpfs /tmp:mode=1777 --tmpfs /var/run/apache2:mode=1777 \
        --mount "type=volume,src=$id-upload,dst=/var/www/html/upload,volume-nocopy" \
        --mount "type=volume,src=$id-data,dst=/var/www/html/_data,volume-nocopy" \
        -e DATABASE_HOST=db -e DATABASE_PORT=3306 -e DATABASE_NAME=app \
        -e DATABASE_USER=app -e DATABASE_PASSWORD=app \
        --network "$id" "$@"
}

# web [docker run arguments]: piwigo-migrate, then the server, as a new pod.
# Pods have only IPv6, so it must answer on that.
web() {
    docker rm -fv "$id" >/dev/null 2>&1 || true
    run --rm "$@" "$image" piwigo-migrate >"$log" 2>&1 \
        || { cat "$log" >&2; fail "piwigo-migrate"; }
    run -d --name "$id" "$@" "$image" >/dev/null
    for _ in $(seq 60); do
        docker exec "$id" curl -sf -o /dev/null 'http://[::1]/themes/default/icon/favicon.ico' && return
        sleep 1
    done
    fail "the server does not answer"
}

# get <path> [curl arguments]: the status, through the ingress's headers.
get() {
    path=$1
    shift
    docker exec "$id" curl -s -m 120 -b /tmp/jar -c /tmp/jar -o /tmp/body -w '%{http_code}' \
        -H 'Host: bildebank.tg.no' -H 'X-Forwarded-Proto: https' -H 'X-Real-IP: 192.0.2.1' \
        "$@" "http://[::1]/$path"
}

body() {
    docker exec "$id" cat /tmp/body
}

# answers <status> <text> <path> [curl arguments]
answers() {
    status=$1
    text=$2
    shift 2
    [ "$(get "$@")" = "$status" ] || return 1
    body | grep -q "$text"
}

docker network create --ipv6 "$id" >/dev/null
docker volume create "$id-upload" >/dev/null
docker volume create "$id-data" >/dev/null
# The version and character set the clusters run.
docker run -d --name "$id-db" --network "$id" --network-alias db \
    -e MARIADB_RANDOM_ROOT_PASSWORD=1 -e MARIADB_DATABASE=app \
    -e MARIADB_USER=app -e MARIADB_PASSWORD=app mariadb:12.3 \
    --character-set-server=utf8mb3 --collation-server=utf8mb3_general_ci >/dev/null
# The volumes as the platform makes them: group 33 may write.
docker run --rm --user 0 --entrypoint sh \
    --mount "type=volume,src=$id-upload,dst=/u,volume-nocopy" \
    --mount "type=volume,src=$id-data,dst=/d,volume-nocopy" "$image" \
    -c 'chown root:33 /u /d && chmod 2775 /u /d'
for _ in $(seq 60); do
    sql 'SELECT 1' >/dev/null 2>&1 && break
    sleep 1
done

# An empty database: the pod must still start.
run --rm "$image" piwigo-migrate | grep -q 'Piwigo is not installed' \
    || fail "piwigo-migrate fails on an empty database"
echo "ok: an empty database"

# Piwigo's install.php writes its own local/config/database.inc.php, so it
# gets a writable one in place of the image's.
run -d --name "$id" --tmpfs /var/www/html/local/config:mode=1777 "$image" >/dev/null
for _ in $(seq 60); do
    docker exec "$id" curl -sf -o /dev/null 'http://[::1]/themes/default/icon/favicon.ico' && break
    sleep 1
done
get 'install.php?language=en_GB' -d 'install=1&dbhost=db&dbuser=app&dbpasswd=app&dbname=app&prefix=piwigo_&admin_name=admin&admin_pass1=test-Passw0rd&admin_pass2=test-Passw0rd&admin_mail=admin%40example.com' >/dev/null
[ "$(sql "SELECT value FROM piwigo_config WHERE param = 'piwigo_db_version'")" = 16 ] \
    || fail "Piwigo did not install"
echo "ok: installed"

# Logging in through Keycloak needs the plugin on, also on a new install.
web
[ "$(sql "SELECT state FROM piwigo_plugins WHERE id = 'OpenIdConnect'")" = active ] \
    || fail "OpenIdConnect is not on"
docker exec "$id" test ! -e _data/piwigo-migrate-state.json || fail "the state of a finished run is kept"
echo "ok: OpenIdConnect on"

# A run that stopped halfway, after an upgrade turned Copyrights off: the
# next one turns it on again.
docker exec "$id" sh -c 'echo "{\"plugins\":[\"Copyrights\"],\"themes\":[],\"default_theme\":null,\"templates\":null}" >_data/piwigo-migrate-state.json'
web
grep -q 'An earlier run did not finish' "$log" || fail "the earlier run is not finished: $(cat "$log")"
[ "$(sql "SELECT state FROM piwigo_plugins WHERE id = 'Copyrights'")" = active ] \
    || fail "Copyrights is not on after the earlier run is finished"
echo "ok: a run that stopped halfway is finished"

# Settings from the environment replace the admin page's.
web -e OIDC_REDIRECT_URL=https://bildebank.tg.no/plugins/OpenIdConnect/auth.php
grep -qx 'The database is ready for Piwigo 16.' "$log" \
    || fail "a run with nothing to do says nothing: $(cat "$log")"
docker exec "$id" php -r '
    define("OIDC_PATH", "plugins/OpenIdConnect/");
    $c = include "plugins/OpenIdConnect/conf.php";
    exit($c["redirect_url"] === "https://bildebank.tg.no/plugins/OpenIdConnect/auth.php"
        && $c["local_webmaster_login"] === true
        && !isset($c["issuer_url"]) && !isset($c["client_secret"]) ? 0 : 1);' \
    || fail "conf.php does not read the environment"
echo "ok: OpenID Connect settings from the environment"

# A webmaster can log in with a password, and upload a photo. Piwigo makes
# its thumbnail on the first request, with ImageMagick, on the _data volume.
answers 200 '"stat":"ok"' 'ws.php?format=json' -d 'method=pwg.session.login&username=admin&password=test-Passw0rd' \
    || fail "the webmaster cannot log in: $(body)"
docker exec "$id" php -r '
    $i = new Imagick(); $i->newImage(2400, 1600, "steelblue"); $i->setImageFormat("jpeg");
    $i->writeImage("/tmp/photo.jpg");'
answers 200 '"stat":"ok"' 'ws.php?format=json' -F method=pwg.images.addSimple -F 'image=@/tmp/photo.jpg' -F name=test \
    || fail "upload: $(body)"
path=$(sql 'SELECT path FROM piwigo_images LIMIT 1')
case $path in
    ./upload/*.jpg) ;;
    *) fail "the photo is not under upload/: $path" ;;
esac
thumb="i.php?/${path#./}"
thumb="${thumb%.jpg}-th.jpg"
[ "$(get "$thumb")" = 200 ] || fail "no thumbnail at /$thumb"
docker exec "$id" sh -c 'find _data/i -name "*-th.jpg" | grep -q .' || fail "the thumbnail is not on the _data volume"
echo "ok: upload and thumbnail"

# The theme bildebank uses renders the gallery.
docker exec "$id" php -r '
    define("PHPWG_ROOT_PATH", "./");
    define("IN_ADMIN", true);
    $_SERVER += ["REQUEST_URI" => "/", "SCRIPT_NAME" => "/admin.php", "HTTP_HOST" => "localhost",
                 "REQUEST_METHOD" => "GET", "REMOTE_ADDR" => "127.0.0.1"];
    include "include/common.inc.php";
    include_once "admin/include/themes.class.php";
    $themes = new themes();
    $themes->perform_action("activate", "bootstrap_darkroom");
    $themes->perform_action("set_default", "bootstrap_darkroom");' >/dev/null
docker exec "$id" rm -f /tmp/jar
answers 200 'themes/bootstrap_darkroom/' index.php || fail "Bootstrap Darkroom does not render"
# Our custom.css, in the CSS Piwigo combines on the _data volume.
css=$(body | grep -o '_data/combined/[^"]*\.css' | head -1)
answers 200 '#quickconnect #username' "$css" || fail "custom.css is not in /$css"
echo "ok: Bootstrap Darkroom, with custom.css"

# The upgrade, the installer, settings and files Piwigo writes for itself.
answers 200 'already installed' install.php || fail "install.php is open"
docker exec "$id" sh -c 'echo "<?php echo 1;" > upload/x.php'
for path in upgrade.php upgrade_feed.php local/config/database.inc.php \
    include/config_default.inc.php _data/logs/ _data/templates_c/ upload/x.php \
    plugins/OpenIdConnect/conf.php plugins/OpenIdConnect/vendor/autoload.php \
    plugins/OpenIdConnect/composer.json; do
    [ "$(get "$path")" = 403 ] || fail "/$path is not refused"
done
echo "ok: private paths answer 403"
[ "$(get server-status)" = 404 ] || fail "/server-status answers"
echo "ok: no /server-status"

! docker logs "$id" 2>&1 | grep -q AH00558 || fail "Apache warns that it has no ServerName"
echo "ok: no ServerName warning"
