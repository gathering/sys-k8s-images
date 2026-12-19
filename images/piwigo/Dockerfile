# Piwigo with its code and plugins in the image instead of on a volume, so a
# new tag is an upgrade. Only the photos (upload/) and what Piwigo makes from
# them (_data/) are on volumes. piwigo-migrate upgrades the database and sets
# the plugins, so it must run before the server starts.

# Piwigo's code, from Piwigo's official image, which runs it as root with
# the code on a volume. Renovate raises its tag, and the version of this
# image follows it (image.yaml). The plugins and the theme are added here:
# the PHP image has no unzip.
FROM busybox:1.38.0@sha256:850f8d5ddea5167d5818f023fbbf809d9dcffc9d3c844e597e26b27b401ab7d5 AS src

COPY --from=piwigo/piwigo:16.5.0@sha256:ab7d95dbdf8a3555332f938e6a3cf8895a37fa25391d81ed1c0edd9069cc81ae \
    /var/www/source/piwigo /src/piwigo

# Plugins from piwigo.org/ext, by revision: OpenID Connect Next 2.2.0
# (eid 1049), Copyrights 15.a (eid 537) and RV Thumb Scroller 12.a (eid 493).
# Admin Tools and Language Switch come with Piwigo.
ADD --checksum=sha256:09300d6d7039ec009e9b79cf3d4aea6ffc5703e672d76b61e3800034263ba868 \
    https://piwigo.org/ext/download.php?rid=10875 /tmp/OpenIdConnect.zip
ADD --checksum=sha256:8b14afc31f0810a8ebae199cb7e597188843df46aa88057ea922060bd73fa475 \
    https://piwigo.org/ext/download.php?rid=9279 /tmp/Copyrights.zip
ADD --checksum=sha256:96ab0aba2bdd28caa12b91c22aefadf35343576da5f5a31c602cd81275a912a6 \
    https://piwigo.org/ext/download.php?rid=8014 /tmp/rv_tscroller.zip
# The theme, Bootstrap Darkroom 16.f (eid 831). Its settings page writes
# custom CSS to local/bootstrap_darkroom/custom.css, which is read-only here:
# custom CSS is custom.css, in the image.
ADD --checksum=sha256:ead5836161ac6467ca7b2a94b8e9012db097df839823a2e2161a5ca43896dde9 \
    https://piwigo.org/ext/download.php?rid=10899 /tmp/bootstrap_darkroom.zip

# The build fails when a zip no longer has the directory we use.
WORKDIR /src
RUN for p in OpenIdConnect Copyrights rv_tscroller; do \
         unzip -q "/tmp/$p.zip" -d piwigo/plugins && test -f "piwigo/plugins/$p/main.inc.php" || exit 1; \
    done \
    && unzip -q /tmp/bootstrap_darkroom.zip -d piwigo/themes \
    && test -f piwigo/themes/bootstrap_darkroom/themeconf.inc.php

FROM php:8.4.29-apache@sha256:54b559e39b20e078bd045e26a7b356aa16a04de3c34df7a22241120353d0d3fd

# imagick makes the thumbnails, as ImageMagick did on the old site. exif reads
# the date a photo was taken.
COPY --from=mlocati/php-extension-installer:2.13.4@sha256:584fcc217b94a10187367552f6571cd8680ee4bf22bd752f1087a7d55e35e7de \
    /usr/bin/install-php-extensions /usr/local/bin/
RUN install-php-extensions exif gd imagick mysqli \
    && rm /usr/local/bin/install-php-extensions \
    && cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini" \
    && a2enmod -q headers remoteip \
    && a2dismod -q -f status

COPY --from=src --chown=0:0 /src/piwigo /var/www/html
COPY database.inc.php config.inc.php /var/www/html/local/config/
COPY custom.css /var/www/html/local/bootstrap_darkroom/
COPY oidc-conf.php /var/www/html/plugins/OpenIdConnect/conf.php
COPY apache.conf /etc/apache2/conf-enabled/piwigo.conf
COPY php.ini "$PHP_INI_DIR/conf.d/piwigo.ini"
COPY migrate.php upgrade-cli.php /usr/local/share/piwigo/
COPY --chmod=0755 piwigo-migrate /usr/local/bin/

# Only upload/ and _data/ are written to, and both are volumes on the
# cluster. Without one, they are here.
RUN chmod -R u=rwX,go=rX /var/www/html \
    && chown 33:33 /var/www/html/upload /var/www/html/_data

# www-data. The image starts as root without it.
USER 33
