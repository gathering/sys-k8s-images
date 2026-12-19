<?php
// piwigo-migrate. Run from the command line, in Piwigo's directory.
//
// Piwigo upgrades its database in upgrade.php, in a browser, after a
// webmaster's password. Here it runs without one. A major upgrade turns off
// every plugin and theme that is not Piwigo's own, since they may not work
// with the new version. The ones in the image were tested with it, so those
// that were on are turned on again.
//
// What was on is saved on the _data volume before anything changes, and
// deleted only when every step has succeeded. A run that fails, or a pod
// that is stopped halfway, leaves it for the next run to finish.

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

// Errors of the plugins' update and install steps, which Piwigo only shows
// on the next admin page.
function fail_on_page_errors($what)
{
  global $page;
  if (!empty($page['errors']))
  {
    fwrite(STDERR, "$what: ".implode(' ', array_map('strip_tags', $page['errors']))."\n");
    exit(1);
  }
}

if ($step == 'load')
{
  fail_on_page_errors('Updating the plugins');
  exit(0);
}

if ($step == 'restore')
{
  include_once PHPWG_ROOT_PATH.'admin/include/plugins.class.php';
  include_once PHPWG_ROOT_PATH.'admin/include/themes.class.php';
  $before = json_decode(file_get_contents($argv[2]), true);

  // OpenID Connect is on also after a new install. It still needs its
  // settings there before anyone can log in through Keycloak.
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
      $errors = $themes->perform_action('activate', $id);
      if (!empty($errors))
      {
        fwrite(STDERR, "Theme $id: ".implode(' ', $errors)."\n");
        exit(1);
      }
      echo "Theme $id is on.\n";
      $themes = new themes();
    }
  }
  // Only when the upgrade changed it, since this also moves the users who
  // had the old default.
  $default = $before['default_theme'];
  if ($default && $default != get_default_theme() && isset($themes->db_themes_by_id[$default]))
  {
    $themes->perform_action('set_default', $default);
    echo "Theme $default is the default.\n";
  }
  if ($before['templates'] !== null)
  {
    conf_update_param('extents_for_templates', $before['templates']);
  }
  fail_on_page_errors('Turning the plugins on');
  exit(0);
}

// run
$self = escapeshellarg(__FILE__);
$saved = PHPWG_ROOT_PATH.'_data/piwigo-migrate-state.json';

function piwigo_state()
{
  global $self;
  exec("php $self state", $out, $rc);
  if ($rc != 0)
  {
    exit($rc);
  }
  return json_decode(implode('', $out), true);
}

// One pod at a time, since two would run the same upgrade steps. The lock is
// the database server's, and goes with this connection.
include PHPWG_ROOT_PATH.'local/config/database.inc.php';
$lock = new mysqli($conf['db_host'], $conf['db_user'], $conf['db_password'], $conf['db_base']);
$lock_name = $lock->real_escape_string($conf['db_base'].'.piwigo-migrate');
if (($lock->query("SELECT GET_LOCK('$lock_name', 900)")->fetch_row()[0] ?? 0) != 1)
{
  fwrite(STDERR, "Another pod has been migrating for 15 minutes.\n");
  exit(1);
}

$now = piwigo_state();
if ($now === null)
{
  echo "Piwigo is not installed.\n";
  exit(0);
}

if (is_file($saved))
{
  echo "An earlier run did not finish. Finishing it.\n";
  $before = json_decode(file_get_contents($saved), true);
}
else
{
  $before = $now;
  file_put_contents("$saved.new", json_encode($before));
  rename("$saved.new", $saved);
}

if ($now['db_version'] != $now['branch'])
{
  echo "Upgrading the database from {$now['db_version']} to {$now['branch']}.\n";
  exec('php -d auto_prepend_file='.escapeshellarg("$lib/upgrade-cli.php").' upgrade.php 2>&1', $output, $rc);
  $html = implode("\n", $output);
  // The page, as text.
  $text = preg_replace('#<(style|script)\b.*?</\1>#si', '', $html);
  echo trim(preg_replace('/\n\s*\n+/', "\n", html_entity_decode(strip_tags($text)))), "\n";
  // upgrade.php goes on after a failed SQL statement, and sets the new
  // version anyway. Such a statement, or an error of its own, is in the page.
  $failed = strpos($html, '[mysql error') !== false || strpos($html, 'class="errors"') !== false;
  $after = piwigo_state();
  if ($rc != 0 || $failed || $after['db_version'] != $after['branch'])
  {
    fwrite(STDERR, "The upgrade failed. Restore the database from its backup.\n");
    exit(1);
  }
}

passthru("php $self restore ".escapeshellarg($saved), $rc);
if ($rc == 0)
{
  passthru("php $self load", $rc);
}
if ($rc == 0)
{
  unlink($saved);
  // Also when there was nothing to do, which is most starts.
  echo "The database is ready for Piwigo {$now['branch']}.\n";
}
exit($rc);
