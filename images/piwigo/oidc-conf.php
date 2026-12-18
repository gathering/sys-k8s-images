<?php
// Settings of the OpenID Connect plugin that replace those of its admin page,
// from the environment. A variable that is not set leaves the admin page's
// value.
defined('OIDC_PATH') or die('Hacking attempt!');

$settings = [
    'issuer_url' => getenv('OIDC_ISSUER_URL'),
    'client_id' => getenv('OIDC_CLIENT_ID'),
    'redirect_url' => getenv('OIDC_REDIRECT_URL'),
];
$secret_file = getenv('OIDC_CLIENT_SECRET_FILE');
if ($secret_file && is_readable($secret_file))
{
    $settings['client_secret'] = trim(file_get_contents($secret_file));
}
// A webmaster can still log in with a password, at
// identification.php?oidc_local=1, when Keycloak is down.
$settings['local_webmaster_login'] = true;

return array_filter($settings, fn($v) => $v !== false && $v !== '');
?>
