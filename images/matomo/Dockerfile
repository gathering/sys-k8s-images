# Matomo with its code in the image instead of on a volume, so a new tag is
# an upgrade, and with the RebelOIDC plugin for logging in with Keycloak.
#
# The code is in /var/www/matomo, since upstream declares /var/www/html as a
# volume: it would be copied to a writable one at each start, read-only root
# filesystem or not. What must outlive a pod is in /var/www/matomo/config.
# matomo-migrate fills it with the image's defaults and runs the upgrades,
# so it must run before the server starts.
FROM matomo:6.0.0@sha256:c910520f0006f49d7e7679dfcd22f9e593b237c0a3761a7a6dbb20ed6b710e3b

# Upstream's start script only copies Matomo when matomo.php is missing, so
# with the code in place it starts the server and nothing else. The grep
# fails the build when upstream's line has changed.
RUN mv /usr/src/matomo /var/www/matomo \
    && grep -q 'DocumentRoot /var/www/html$' /etc/apache2/sites-available/000-default.conf \
    && sed -i 's#DocumentRoot /var/www/html$#DocumentRoot /var/www/matomo#' /etc/apache2/sites-available/000-default.conf \
    && chown -R root:root /var/www/matomo \
    && chmod -R u=rwX,go=rX /var/www/matomo

# RebelOIDC 5.2.1, the commit of that tag.
ADD --checksum=sha256:5157e415bb0ed0bd8d5d3676b152d9709006b7b1bca0f045c67d0615ff5651eb \
    https://codeload.github.com/Digitalist-Open-Cloud/Matomo-Plugin-RebelOIDC/tar.gz/5709035a77e5ae8c9aaca830f452bd6b8af8bcfc \
    /tmp/plugin.tar.gz

# No release of RebelOIDC is marked for Matomo 6 yet, and Matomo disables a
# plugin that is not. Only that mark is changed. The grep fails the build
# when upstream's line has changed, and then this step can probably go:
# https://github.com/Digitalist-Open-Cloud/Matomo-Plugin-RebelOIDC/issues/54
WORKDIR /var/www/matomo/plugins/RebelOIDC
RUN tar -xzf /tmp/plugin.tar.gz --strip-components=1 --no-same-owner \
    && rm -rf /tmp/plugin.tar.gz tests screenshots \
    && sed -i 's/\("matomo": ">=5.0.0-stable,<\)6.0.0-b1"/\17.0.0-b1"/' plugin.json \
    && grep -q '"matomo": ">=5.0.0-stable,<7.0.0-b1"' plugin.json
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
