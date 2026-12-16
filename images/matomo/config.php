<?php

return [
    // On the volume, so a downloaded GeoIP database outlives the pod.
    'path.geoip2' => '/var/www/matomo/config/geoip/',

    // Matomo's file check would ask for it to be deleted.
    'fileintegrity.ignore' => Piwik\DI::add(['config/geoip/*.mmdb']),
];
