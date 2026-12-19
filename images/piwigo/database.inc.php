<?php
// The database, from the variables the platform sets. No password is written
// to disk. upgrade.php reads this file and needs the closing tag below.
$conf['dblayer'] = 'mysqli';
$conf['db_base'] = getenv('DATABASE_NAME');
$conf['db_user'] = getenv('DATABASE_USER');
$conf['db_password'] = getenv('DATABASE_PASSWORD');
$conf['db_host'] = getenv('DATABASE_HOST');

// The prefix the site was installed with.
$prefixeTable = getenv('PIWIGO_TABLE_PREFIX') ?: 'piwigo_';

// install.php refuses to run once this is defined.
define('PHPWG_INSTALLED', true);
define('PWG_CHARSET', 'utf-8');
define('DB_CHARSET', 'utf8');
define('DB_COLLATE', '');
?>
