<?php
// Settings of the OpenID Connect plugin that replace those of its admin page,
// from the environment. A variable that is not set leaves the admin page's
// value. The client secret stays on the admin page: the page shows and saves
// whatever this file sets, so a secret from a file would end up in the
// database anyway.
defined('OIDC_PATH') or die('Hacking attempt!');

$settings = [
    'issuer_url' => getenv('OIDC_ISSUER_URL'),
    'client_id' => getenv('OIDC_CLIENT_ID'),
    'redirect_url' => getenv('OIDC_REDIRECT_URL'),
];
// A webmaster can still log in with a password, at
// identification.php?oidc_local=1, when Keycloak is down.
$settings['local_webmaster_login'] = true;

return array_filter($settings, fn($v) => $v !== false && $v !== '');
?>
