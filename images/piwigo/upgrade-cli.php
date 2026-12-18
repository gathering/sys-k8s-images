<?php
// Prepended to upgrade.php by migrate.php. Without it upgrade.php asks for a
// webmaster's password before it upgrades.
define('PHPWG_IN_UPGRADE', true);
$_GET['now'] = '';
