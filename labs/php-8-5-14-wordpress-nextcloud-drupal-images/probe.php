<?php
// Prints the settings the five critical PHP fixes of 17 December 2026 depend on. Reads only, changes nothing.
// Open it through your web server, not the command line: the web process can have other settings. Delete it after.
header('Content-Type: text/plain');
$jit = 'opcache not loaded';
if (function_exists('opcache_get_status')) {
    $s = @opcache_get_status(false);
    $jit = is_array($s) ? (!empty($s['jit']['on']) ? 'on' : 'off') : 'opcache off here';
}
$show = fn($v) => ($v === false || $v === '' || $v === null) ? '(empty)' : $v;
$sendmail = strtok((string) ini_get('sendmail_path'), ' ');
foreach ([
    'version' => PHP_VERSION,
    'sapi' => PHP_SAPI,
    'thread_safe' => PHP_ZTS ? 'yes' : 'no',
    'jit' => $jit,
    'opcache.jit' => $show(ini_get('opcache.jit')),
    'opcache.jit_buffer_size' => $show(ini_get('opcache.jit_buffer_size')),
    'lc_ctype' => setlocale(LC_CTYPE, 0),
    'env_LANG' => $show(getenv('LANG')),
    'env_LC_ALL' => $show(getenv('LC_ALL')),
    'env_LC_CTYPE' => $show(getenv('LC_CTYPE')),
    // The character set a shell started by this PHP process would use (fixed command, no input).
    'shell_charmap' => $show(trim((string) shell_exec('locale charmap 2>/dev/null'))),
    'default_charset' => $show(ini_get('default_charset')),
    'sendmail_program_exists' => ($sendmail && is_file($sendmail)) ? 'yes' : 'no',
    'virtual_function' => function_exists('virtual') ? 'yes' : 'no',
] as $k => $v) echo "$k\t$v\n";
