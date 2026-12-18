<?php
// piwigo-migrate. Run from the command line, in Piwigo's directory.
//
// Piwigo upgrades its database in upgrade.php, in a browser, after a
// webmaster's password. Here it runs without one. A major upgrade turns off
// every plugin and theme that is not Piwigo's own, since they may not work
// with the new version. The ones in the image were tested with it, so those
// that were on are turned on again.

define('PHPWG_ROOT_PATH', './');
$lib = __DIR__;

function db_state()
{
  global $conf, $prefixeTable;
  include PHPWG_ROOT_PATH.'include/config_default.inc.php';
  @include PHPWG_ROOT_PATH.'local/config/config.inc.php';
  include PHPWG_ROOT_PATH.'local/config/database.inc.php';
  include PHPWG_ROOT_PATH.'include/constants.php';
  $db = new mysqli($conf['db_host'], $conf['db_user'], $conf['db_password'], $conf['db_base']);
  $db->set_charset('utf8');
  $p = $prefixeTable;
  if (!$db->query("SHOW TABLES LIKE '{$p}config'")->num_rows)
  {
    return null;
  }
  $param = fn($name) => ($db->query("SELECT value FROM {$p}config WHERE param = '$name'")->fetch_row() ?? [null])[0];
  $col = fn($sql) => array_column($db->query($sql)->fetch_all(), 0);
  return [
    'db_version' => $param('piwigo_db_version'),
    'branch' => implode('.', array_slice(explode('.', PHPWG_VERSION), 0, 1)),
    'plugins' => $col("SELECT id FROM {$p}plugins WHERE state = 'active'"),
    'themes' => $col("SELECT id FROM {$p}themes"),
    'default_theme' => ($db->query("SELECT theme FROM {$p}user_infos WHERE user_id = ".$conf['default_user_id'])->fetch_row() ?? [null])[0],
    'templates' => $param('extents_for_templates'),
  ];
}

// Each step runs in a PHP of its own: Piwigo's files define the same
// functions and constants, and upgrade.php ends with exit.
$step = $argv[1] ?? 'run';

if ($step == 'state')
{
  echo json_encode(db_state());
  exit(0);
}

// Piwigo as a page loads it, at the top level since its files set globals. A
// plugin that is on and older in the database than in the image is updated
// here, by its own update step.
if ($step == 'load' || $step == 'restore')
{
  // As an admin page, which an empty gallery does not replace with its
  // welcome page.
  define('IN_ADMIN', true);
  $_SERVER += ['REQUEST_URI' => '/', 'SCRIPT_NAME' => '/admin.php', 'HTTP_HOST' => 'localhost', 'REQUEST_METHOD' => 'GET', 'REMOTE_ADDR' => '127.0.0.1'];
  include PHPWG_ROOT_PATH.'include/common.inc.php';
}

if ($step == 'load')
{
  include_once PHPWG_ROOT_PATH.'admin/include/plugins.class.php';
  $plugins = new plugins();
  foreach ($plugins->db_plugins_by_id as $id => $db)
  {
    $fs = $plugins->fs_plugins[$id]['version'] ?? null;
    if ($db['state'] == 'active' && $fs !== null && $fs != $db['version'])
    {
      fwrite(STDERR, "Plugin $id is {$db['version']} in the database and $fs in the image. Its update failed.\n");
      exit(1);
    }
  }
  exit(0);
}

if ($step == 'restore')
{
  include_once PHPWG_ROOT_PATH.'admin/include/plugins.class.php';
  include_once PHPWG_ROOT_PATH.'admin/include/themes.class.php';
  $before = json_decode(file_get_contents($argv[2]), true);

  // Logging in must work, also on a new install.
  $wanted = array_unique(array_merge($before['plugins'], ['OpenIdConnect']));
  $plugins = new plugins();
  foreach ($wanted as $id)
  {
    if (!isset($plugins->fs_plugins[$id]))
    {
      echo "Plugin $id is not in the image, and stays off.\n";
      continue;
    }
    if (($plugins->db_plugins_by_id[$id]['state'] ?? null) == 'active')
    {
      continue;
    }
    // Installs it first when it never was.
    $errors = $plugins->perform_action('activate', $id);
    if (!empty($errors))
    {
      fwrite(STDERR, "Plugin $id: ".implode(' ', $errors)."\n");
      exit(1);
    }
    echo "Plugin $id is on.\n";
    $plugins = new plugins();
  }

  $themes = new themes();
  foreach ($before['themes'] as $id)
  {
    if (!isset($themes->fs_themes[$id]))
    {
      echo "Theme $id is not in the image, and stays off.\n";
      continue;
    }
    if (!isset($themes->db_themes_by_id[$id]))
    {
      $themes->perform_action('activate', $id);
      echo "Theme $id is on.\n";
      $themes = new themes();
    }
  }
  if ($before['default_theme'] && isset($themes->db_themes_by_id[$before['default_theme']]))
  {
    $themes->perform_action('set_default', $before['default_theme']);
  }
  if ($before['templates'] !== null)
  {
    conf_update_param('extents_for_templates', $before['templates']);
  }
  exit(0);
}

// run
$self = escapeshellarg(__FILE__);
exec("php $self state", $out, $rc);
if ($rc != 0)
{
  exit($rc);
}
$before = json_decode(implode('', $out), true);
if ($before === null)
{
  echo "Piwigo is not installed.\n";
  exit(0);
}

if ($before['db_version'] != $before['branch'])
{
  echo "Upgrading the database from {$before['db_version']} to {$before['branch']}.\n";
  exec('php -d auto_prepend_file='.escapeshellarg("$lib/upgrade-cli.php").' upgrade.php 2>&1', $page, $rc);
  // The page, as text.
  $html = preg_replace('#<(style|script)\b.*?</\1>#si', '', implode("\n", $page));
  $text = trim(preg_replace('/\n\s*\n+/', "\n", html_entity_decode(strip_tags($html))));
  echo $text, "\n";
  exec("php $self state", $out2);
  $after = json_decode(implode('', $out2), true);
  if ($rc != 0 || $after['db_version'] != $after['branch'])
  {
    fwrite(STDERR, "The upgrade did not finish.\n");
    exit(1);
  }
}

$saved = tempnam(sys_get_temp_dir(), 'piwigo-state');
file_put_contents($saved, json_encode($before));
passthru("php $self restore ".escapeshellarg($saved), $rc);
unlink($saved);
if ($rc == 0)
{
  passthru("php $self load", $rc);
}
exit($rc);
