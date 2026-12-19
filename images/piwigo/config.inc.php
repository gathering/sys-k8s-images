<?php
// Settings that replace include/config_default.inc.php. Piwigo's defaults
// otherwise, as far as they suit.

// Plugins and themes come with the image. Installed from the admin page they
// would be lost with the pod.
$conf['enable_extensions_install'] = false;
// So is Piwigo: a new version is a new image.
$conf['enable_core_update'] = false;
$conf['dashboard_check_for_updates'] = false;

// PHP errors go to the log, not to the page. Notices, warnings and
// deprecations are left out, as on the old site: Piwigo's template engine
// writes many on PHP 8.4.
$conf['show_php_errors'] = E_ALL & ~E_NOTICE & ~E_DEPRECATED & ~E_WARNING;
$conf['show_php_errors_on_frontend'] = false;

// Piwigo's own log is on the _data volume. Errors are enough.
$conf['log_level'] = 'ERROR';
?>
