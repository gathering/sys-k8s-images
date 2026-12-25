# Matomo with its code in the image instead of on a volume, so a new tag is
# an upgrade, and with the RebelOIDC plugin for logging in with Keycloak.
#
# The code is in /var/www/matomo, since upstream declares /var/www/html as a
# volume: it would be copied to a writable one at each start, read-only root
# filesystem or not. What must outlive a pod is in /var/www/matomo/config.
# matomo-migrate fills it with the image's defaults and runs the upgrades,
# so it must run before the server starts.
FROM matomo:6.0.1@sha256:f1ce5d6f3462d2f3e62839ebfa9653134c36772111bd3ff7cdd57ed7b17ab051

# Upstream's start script only copies Matomo when matomo.php is missing, so
# with the code in place it starts the server and nothing else. The grep
# fails the build when upstream's line has changed.
RUN mv /usr/src/matomo /var/www/matomo \
    && grep -q 'DocumentRoot /var/www/html$' /etc/apache2/sites-available/000-default.conf \
    && sed -i 's#DocumentRoot /var/www/html$#DocumentRoot /var/www/matomo#' /etc/apache2/sites-available/000-default.conf \
    && chown -R root:root /var/www/matomo \
    && chmod -R u=rwX,go=rX /var/www/matomo

# RebelOIDC 6.0.1, the commit of that tag.
ADD --checksum=sha256:9cbb5852d0917cf939c4296659cf98fab701ed7b4db70d70bb956ca9a58f44fb \
    https://codeload.github.com/Digitalist-Open-Cloud/Matomo-Plugin-RebelOIDC/tar.gz/967ef17bf3d113ff26cb62a93894f097d7699d9b \
    /tmp/plugin.tar.gz

WORKDIR /var/www/matomo/plugins/RebelOIDC
RUN tar -xzf /tmp/plugin.tar.gz --strip-components=1 --no-same-owner \
    && rm -rf /tmp/plugin.tar.gz tests screenshots
WORKDIR /var/www/matomo

COPY common.config.ini.php config.php /var/www/matomo/config/
COPY apache.conf /etc/apache2/conf-enabled/matomo.conf
COPY --chmod=0755 matomo-migrate matomo-archive /usr/local/bin/

# For the RequestHeader lines in apache.conf.
RUN a2enmod -q headers

# The volume hides config/, so matomo-migrate copies the defaults from here.
RUN cp -a /var/www/matomo/config /usr/local/share/matomo-config \
    && chown -R 33:33 /var/www/matomo/config /var/www/matomo/tmp

# www-data. The image starts as root without it.
USER 33
