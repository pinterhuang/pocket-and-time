<?php
// Copy to config.php (outside public_html on the shared host) and fill in.
return [
    'db_dsn'  => 'mysql:host=localhost;dbname=YOUR_DB;charset=utf8mb4',
    'db_user' => 'YOUR_USER',
    'db_pass' => 'YOUR_PASSWORD',
    // Bug-report screenshots are stored here: a writable folder OUTSIDE public_html.
    'bug_storage_dir' => __DIR__ . '/../storage/bugs',
    // Admin page /api/v1/admin/bugs (HTTP Basic, user "admin"). Generate with:
    //   php -r 'echo password_hash("your-password", PASSWORD_DEFAULT);'
    'admin_password_hash' => '',
    // Words refused in nicknames (lower-case, substring match). Extend as needed.
    'banned_words' => ['fuck', 'shit', 'admin', 'moderator'],
];
