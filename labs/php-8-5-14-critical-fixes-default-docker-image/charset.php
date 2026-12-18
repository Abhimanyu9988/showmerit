<?php
// Which character set does a MySQL connection get when the app doesn't ask for one? Reads only.
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);
[$h, $p] = [getenv('DB_HOST'), getenv('DB_PASS')];
$m = new mysqli($h, 'root', $p);
echo "mysqli_charset_no_setting\t", $m->character_set_name(), "\n";
$m->set_charset('utf8mb4');
echo "mysqli_charset_after_set_charset\t", $m->character_set_name(), "\n";
foreach (['no_setting' => '', 'charset_in_dsn' => ';charset=utf8mb4'] as $n => $c) {
    $d = new PDO("mysql:host=$h$c", 'root', $p);
    echo "pdo_charset_$n\t", $d->query('select @@character_set_client')->fetchColumn(), "\n";
}
echo "pdo_emulated_prepares\t", $d->getAttribute(PDO::ATTR_EMULATE_PREPARES) ? 'on' : 'off', "\n";
