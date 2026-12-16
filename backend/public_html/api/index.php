<?php
declare(strict_types=1);

// Pocket & Time API — single entry point. PHP 8+, PDO, JSON in/out.

const GAMES = ['cat', 'chef', 'fire', 'diver', 'astro', 'fortress', 'maze', 'boxing'];
const MODES = ['GAME_A', 'GAME_B'];
const MAX_SCORE = 9999;

header('Content-Type: application/json; charset=utf-8');
header('X-Content-Type-Options: nosniff');
header('Cache-Control: no-store');

function out(int $code, array $body): never
{
    http_response_code($code);
    echo json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

function fail(int $code, string $error): never
{
    out($code, ['error' => $error]);
}

set_exception_handler(function (Throwable $e): void {
    error_log('[pt-api] ' . $e);
    fail(500, 'server_error'); // never leak internals
});

$configPath = getenv('PT_CONFIG') ?: __DIR__ . '/../../config/config.php';
if (!is_file($configPath)) {
    fail(500, 'server_error');
}
$cfg = require $configPath;

$pdo = new PDO($cfg['db_dsn'], $cfg['db_user'], $cfg['db_pass'], [
    PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
    PDO::ATTR_EMULATE_PREPARES => false,
    PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
]);
$pdo->exec("SET time_zone = '+00:00'");

// ---- request parsing -------------------------------------------------------
$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
$pos = strpos($path, '/v1/');
$route = $pos === false ? '' : trim(substr($path, $pos + 4), '/');

$input = [];
if ($method === 'POST' && !str_starts_with($route, 'admin/')) {
    $raw = file_get_contents('php://input');
    if ($raw !== '' && $raw !== false) {
        $input = json_decode($raw, true);
        if (!is_array($input)) {
            fail(400, 'bad_json');
        }
    }
}

// ---- helpers ---------------------------------------------------------------
function clientIp(): string
{
    return substr((string)($_SERVER['REMOTE_ADDR'] ?? '0.0.0.0'), 0, 45);
}

/** Fixed-window counter in MySQL. Returns false when the limit is exceeded. */
function rateOk(PDO $pdo, string $key, int $limit, int $windowSec): bool
{
    $key = substr($key, 0, 80);
    $pdo->beginTransaction();
    $st = $pdo->prepare('SELECT n, reset_at FROM rate_limits WHERE k = ? FOR UPDATE');
    $st->execute([$key]);
    $row = $st->fetch();
    $now = gmdate('Y-m-d H:i:s');
    if (!$row || $row['reset_at'] <= $now) {
        $pdo->prepare('REPLACE INTO rate_limits (k, n, reset_at) VALUES (?, 1, ?)')
            ->execute([$key, gmdate('Y-m-d H:i:s', time() + $windowSec)]);
        $pdo->commit();
        return true;
    }
    if ((int)$row['n'] >= $limit) {
        $pdo->commit();
        return false;
    }
    $pdo->prepare('UPDATE rate_limits SET n = n + 1 WHERE k = ?')->execute([$key]);
    $pdo->commit();
    return true;
}

function adminAuth(array $cfg): void
{
    $hash = (string)($cfg['admin_password_hash'] ?? '');
    $user = $_SERVER['PHP_AUTH_USER'] ?? '';
    $pass = $_SERVER['PHP_AUTH_PW'] ?? '';
    if (!$user && preg_match('/^Basic (.+)$/', $_SERVER['HTTP_AUTHORIZATION'] ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? '', $m)) {
        [$user, $pass] = array_pad(explode(':', (string)base64_decode($m[1]), 2), 2, '');
    }
    if ($hash === '' || $user !== 'admin' || !password_verify($pass, $hash)) {
        header('WWW-Authenticate: Basic realm="admin"');
        fail(401, 'unauthorized');
    }
}

function transferCodeHash(string $code): ?string
{
    // Crockford base32: case-insensitive, O->0, I/L->1, dashes and spaces ignored.
    $c = strtr(strtoupper(preg_replace('/[\s-]+/', '', $code)), ['O' => '0', 'I' => '1', 'L' => '1']);
    return preg_match('/^[0-9A-HJKMNP-TV-Z]{10}$/', $c) ? hash('sha256', $c) : null;
}

function authUser(PDO $pdo): array
{
    $h = $_SERVER['HTTP_AUTHORIZATION'] ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? '';
    if (!preg_match('/^Bearer ([A-Za-z0-9_-]{20,128})$/', $h, $m)) {
        fail(401, 'unauthorized');
    }
    $st = $pdo->prepare('SELECT * FROM users WHERE token_hash = ?');
    $st->execute([hash('sha256', $m[1])]);
    $u = $st->fetch();
    if (!$u) {
        fail(401, 'unauthorized');
    }
    if ((int)$u['banned'] === 1) {
        fail(403, 'banned');
    }
    return $u;
}

function randomAvatar(): string
{
    return sprintf('s%d-c%d-i%d', random_int(0, 5), random_int(0, 7), random_int(0, 7));
}

function validAvatar(mixed $a): bool
{
    return is_string($a) && preg_match('/^s[0-5]-c[0-7]-i[0-7]$/', $a) === 1;
}

/** Nickname: 2–16 characters, letters/digits/CJK/space/_-, no banned words. Returns error code or null. */
function nicknameError(string $nick, array $cfg): ?string
{
    $len = mb_strlen($nick);
    if ($len < 2 || $len > 16) {
        return 'nickname_length';
    }
    if (preg_match('/^[\p{L}\p{N}_\- ]+$/u', $nick) !== 1 || trim($nick) !== $nick) {
        return 'nickname_chars';
    }
    $lc = mb_strtolower($nick);
    foreach ($cfg['banned_words'] ?? [] as $w) {
        if ($w !== '' && str_contains($lc, mb_strtolower($w))) {
            return 'nickname_forbidden';
        }
    }
    return null;
}

/** UTC period keys: ISO week starts Monday. */
function periodKeys(?int $ts = null): array
{
    $ts ??= time();
    return ['week' => gmdate('o\WW', $ts), 'month' => gmdate('Ym', $ts), 'all' => 'all'];
}

function publicUser(array $u): array
{
    return ['user_id' => (int)$u['id'], 'nickname' => $u['nickname'], 'avatar_id' => $u['avatar_id']];
}

// ---- routes ----------------------------------------------------------------
switch ($method . ' ' . $route) {
    case 'POST register':
        if (!rateOk($pdo, 'reg:' . clientIp(), 10, 3600)) {
            fail(429, 'rate_limited');
        }
        for ($try = 0; $try < 8; $try++) {
            $token = rtrim(strtr(base64_encode(random_bytes(32)), '+/', '-_'), '=');
            $nick = 'Player-' . strtoupper(bin2hex(random_bytes(2)));
            try {
                $pdo->prepare('INSERT INTO users (token_hash, nickname, nickname_lc, avatar_id) VALUES (?, ?, ?, ?)')
                    ->execute([hash('sha256', $token), $nick, mb_strtolower($nick), randomAvatar()]);
                $id = (int)$pdo->lastInsertId();
                $st = $pdo->prepare('SELECT * FROM users WHERE id = ?');
                $st->execute([$id]);
                out(201, publicUser($st->fetch()) + ['token' => $token]);
            } catch (PDOException $e) {
                if ($e->getCode() !== '23000') {
                    throw $e; // only retry nickname collisions
                }
            }
        }
        fail(500, 'server_error');

    case 'GET profile':
        out(200, publicUser(authUser($pdo)));

    case 'POST profile':
        $u = authUser($pdo);
        $sets = [];
        $args = [];
        if (array_key_exists('avatar_id', $input)) {
            if (!validAvatar($input['avatar_id'])) {
                fail(422, 'avatar_invalid');
            }
            $sets[] = 'avatar_id = ?';
            $args[] = $input['avatar_id'];
        }
        if (array_key_exists('nickname', $input)) {
            $nick = is_string($input['nickname']) ? $input['nickname'] : '';
            if ($nick !== $u['nickname']) {
                if ($err = nicknameError($nick, $cfg)) {
                    fail(422, $err);
                }
                if ($u['nick_changed_at'] !== null && strtotime($u['nick_changed_at'] . ' UTC') > time() - 7 * 86400) {
                    fail(429, 'nickname_cooldown');
                }
                $sets[] = 'nickname = ?, nickname_lc = ?, nick_changed_at = ?';
                array_push($args, $nick, mb_strtolower($nick), gmdate('Y-m-d H:i:s'));
            }
        }
        if ($sets) {
            try {
                $args[] = $u['id'];
                $pdo->prepare('UPDATE users SET ' . implode(', ', $sets) . ' WHERE id = ?')->execute($args);
            } catch (PDOException $e) {
                if ($e->getCode() === '23000') {
                    fail(409, 'nickname_taken');
                }
                throw $e;
            }
        }
        $st = $pdo->prepare('SELECT * FROM users WHERE id = ?');
        $st->execute([$u['id']]);
        out(200, publicUser($st->fetch()));

    case 'POST scores':
        $u = authUser($pdo);
        $game = $input['game'] ?? null;
        $mode = $input['mode'] ?? null;
        $score = $input['score'] ?? null;
        $dur = $input['duration_ms'] ?? null;
        $runId = $input['run_id'] ?? null;
        if (!in_array($game, GAMES, true) || !in_array($mode, MODES, true)
            || !is_int($score) || !is_int($dur) || !is_string($runId)
            || preg_match('/^[0-9a-fA-F-]{36}$/', $runId) !== 1) {
            fail(422, 'invalid_payload');
        }
        // Plausibility only (client-side scores cannot be trusted fully).
        if ($score < 0 || $score > MAX_SCORE || $dur < 1000 || $dur > 6 * 3600 * 1000
            || $score > 60 + ($dur / 1000) * 25) {
            fail(422, 'implausible_score');
        }
        if (!rateOk($pdo, 'score:' . $u['id'], 120, 3600)) {
            fail(429, 'rate_limited');
        }
        $ver = isset($input['client_ver']) && is_string($input['client_ver']) ? substr($input['client_ver'], 0, 16) : null;
        $now = gmdate('Y-m-d H:i:s');
        $pdo->beginTransaction();
        try {
            $pdo->prepare('INSERT INTO score_runs (run_id, user_id, game_id, mode, score, duration_ms, client_ver) VALUES (?,?,?,?,?,?,?)')
                ->execute([strtolower($runId), $u['id'], $game, $mode, $score, $dur, $ver]);
        } catch (PDOException $e) {
            $pdo->rollBack();
            if ($e->getCode() === '23000') {
                out(200, ['ok' => true, 'duplicate' => true]); // idempotent resend
            }
            throw $e;
        }
        $up = $pdo->prepare(
            'INSERT INTO lb_entries (user_id, game_id, period, period_key, best, total, plays, updated_at)
             VALUES (?, ?, ?, ?, ?, ?, 1, ?)
             ON DUPLICATE KEY UPDATE best = GREATEST(best, VALUES(best)), total = total + VALUES(total),
                                     plays = plays + 1, updated_at = VALUES(updated_at)'
        );
        foreach (periodKeys() as $period => $key) {
            $up->execute([$u['id'], $game, $period, $key, $score, $score, $now]);
        }
        $pdo->commit();
        out(201, ['ok' => true]);

    case 'GET leaderboard':
    case 'GET leaderboard/me':
        $game = $_GET['game'] ?? '';
        $period = $_GET['period'] ?? '';
        $metric = $_GET['metric'] ?? '';
        if (!in_array($game, GAMES, true) || !in_array($period, ['week', 'month', 'all'], true)
            || !in_array($metric, ['best', 'total'], true)) {
            fail(422, 'invalid_query');
        }
        $key = periodKeys()[$period];
        $col = $metric === 'best' ? 'best' : 'total'; // whitelisted above
        $base = "FROM lb_entries e JOIN users u ON u.id = e.user_id
                 WHERE e.game_id = ? AND e.period = ? AND e.period_key = ? AND e.$col > 0 AND u.banned = 0";
        $params = [$game, $period, $key];

        if ($route === 'leaderboard/me') {
            $u = authUser($pdo);
            $st = $pdo->prepare("SELECT e.$col AS value $base AND e.user_id = ?");
            $st->execute([...$params, $u['id']]);
            $mine = $st->fetch();
            if (!$mine) {
                out(200, ['rank' => null, 'value' => null, 'period_key' => $key]);
            }
            $st = $pdo->prepare("SELECT COUNT(*) + 1 AS r $base AND e.$col > ?");
            $st->execute([...$params, $mine['value']]);
            out(200, ['rank' => (int)$st->fetch()['r'], 'value' => (int)$mine['value'], 'period_key' => $key]);
        }

        $limit = max(1, min(100, (int)($_GET['limit'] ?? 50)));
        $offset = max(0, min(10000, (int)($_GET['offset'] ?? 0)));
        $st = $pdo->prepare("SELECT u.id, u.nickname, u.avatar_id, e.$col AS value $base
                             ORDER BY e.$col DESC, e.updated_at ASC, u.id ASC LIMIT $limit OFFSET $offset");
        $st->execute($params);
        $rows = $st->fetchAll();
        $items = [];
        if ($rows) {
            // Rank of the first row = people strictly ahead + 1; ties share a rank.
            $c = $pdo->prepare("SELECT COUNT(*) + 1 AS r $base AND e.$col > ?");
            $c->execute([...$params, $rows[0]['value']]);
            $rank = (int)$c->fetch()['r'];
            $prevValue = null;
            foreach ($rows as $i => $r) {
                if ($prevValue !== null && (int)$r['value'] !== $prevValue) {
                    $rank = $offset + $i + 1; // everyone before this row has a strictly higher value
                }
                $items[] = ['rank' => $rank, 'user_id' => (int)$r['id'], 'nickname' => $r['nickname'],
                            'avatar_id' => $r['avatar_id'], 'value' => (int)$r['value']];
                $prevValue = (int)$r['value'];
            }
        }
        out(200, ['period_key' => $key, 'items' => $items]);

    case 'POST reports/user':
        $u = authUser($pdo);
        $target = $input['user_id'] ?? null;
        if (!is_int($target) || $target === (int)$u['id']) {
            fail(422, 'invalid_payload');
        }
        if (!rateOk($pdo, 'urep:' . $u['id'], 20, 86400)) {
            fail(429, 'rate_limited');
        }
        $reason = is_string($input['reason'] ?? null) ? mb_substr($input['reason'], 0, 40) : '';
        $pdo->prepare('INSERT IGNORE INTO user_reports (reporter, target, reason) VALUES (?, ?, ?)')
            ->execute([$u['id'], $target, $reason]);
        out(200, ['ok' => true]);

    case 'POST reports/bug':
        $u = authUser($pdo);
        if (!rateOk($pdo, 'bug:' . $u['id'], 5, 86400) || !rateOk($pdo, 'bugip:' . clientIp(), 20, 86400)) {
            fail(429, 'rate_limited');
        }
        $msg = trim((string)($input['message'] ?? ''));
        if (mb_strlen($msg) < 5 || mb_strlen($msg) > 2000) {
            fail(422, 'invalid_message');
        }
        $shots = $input['screenshots'] ?? [];
        if (!is_array($shots) || count($shots) > 3) {
            fail(422, 'too_many_screenshots');
        }
        $dir = $cfg['bug_storage_dir'] ?? (__DIR__ . '/../../storage/bugs');
        if (!is_dir($dir) && !@mkdir($dir, 0750, true)) {
            error_log('[pt-api] cannot create ' . $dir);
            fail(500, 'server_error');
        }
        $decoded = [];
        foreach ($shots as $b64) {
            $bin = is_string($b64) ? base64_decode($b64, true) : false;
            if ($bin === false || strlen($bin) < 100 || strlen($bin) > 900000) {
                fail(422, 'invalid_screenshot');
            }
            if (str_starts_with($bin, "\xFF\xD8\xFF")) {
                $ext = 'jpg';
            } elseif (str_starts_with($bin, "\x89PNG\r\n\x1a\n")) {
                $ext = 'png';
            } else {
                fail(422, 'invalid_screenshot'); // only real JPEG/PNG bytes are kept
            }
            $decoded[] = [$bin, $ext];
        }
        $short = static fn(string $k, int $n): string => mb_substr(trim((string)($input[$k] ?? '')), 0, $n);
        $game = in_array($input['game'] ?? '', GAMES, true) ? $input['game'] : '';
        $pdo->prepare('INSERT INTO bug_reports (user_id, message, contact, game, app_ver, platform, lang, files) VALUES (?,?,?,?,?,?,?,?)')
            ->execute([$u['id'], $msg, $short('contact', 100), $game, $short('app_ver', 20), $short('platform', 120), $short('lang', 10), '[]']);
        $id = (int)$pdo->lastInsertId();
        $names = [];
        foreach ($decoded as $i => [$bin, $ext]) {
            $name = $id . '-' . ($i + 1) . '.' . $ext; // server-chosen name only
            file_put_contents($dir . '/' . $name, $bin);
            $names[] = $name;
        }
        $pdo->prepare('UPDATE bug_reports SET files = ? WHERE id = ?')->execute([json_encode($names), $id]);
        out(200, ['ok' => true, 'id' => $id]);

    case 'GET admin/bugs':
    case 'POST admin/bugs':
        adminAuth($cfg);
        header_remove('Content-Type');
        header('Content-Type: text/html; charset=utf-8');
        if ($method === 'POST' && isset($_POST['id'], $_POST['status']) && in_array($_POST['status'], ['new', 'seen', 'done'], true)) {
            $pdo->prepare('UPDATE bug_reports SET status = ? WHERE id = ?')->execute([$_POST['status'], (int)$_POST['id']]);
        }
        $h = static fn(string $s): string => htmlspecialchars($s, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
        $rows = $pdo->query('SELECT b.*, u.nickname FROM bug_reports b LEFT JOIN users u ON u.id = b.user_id ORDER BY b.id DESC LIMIT 200')->fetchAll();
        echo '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Bug reports</title>'
            . '<style>body{font:14px system-ui;margin:16px;background:#fafafa}.c{background:#fff;border:1px solid #ddd;border-radius:8px;padding:12px;margin:0 0 12px}'
            . 'pre{white-space:pre-wrap;margin:6px 0}small{color:#666}img{max-height:160px;margin:4px;border:1px solid #ccc}</style><h1>Bug reports</h1>';
        foreach ($rows as $r) {
            echo '<div class="c"><b>#' . (int)$r['id'] . '</b> [' . $h($r['status']) . '] <small>' . $h($r['created_at']) . ' UTC · '
                . $h((string)$r['nickname']) . ' (user ' . (int)$r['user_id'] . ') · ' . $h($r['game']) . ' · v' . $h($r['app_ver'])
                . ' · ' . $h($r['platform']) . ' · ' . $h($r['lang']) . '</small>';
            if ($r['contact'] !== '') {
                echo '<br><small>contact: ' . $h($r['contact']) . '</small>';
            }
            echo '<pre>' . $h($r['message']) . '</pre>';
            foreach ((array)json_decode($r['files'], true) as $f) {
                echo '<a href="bugs/file?name=' . rawurlencode($f) . '"><img src="bugs/file?name=' . rawurlencode($f) . '"></a>';
            }
            echo '<form method="post" style="margin-top:6px">';
            echo '<input type="hidden" name="id" value="' . (int)$r['id'] . '">';
            foreach (['new', 'seen', 'done'] as $stt) {
                echo '<button name="status" value="' . $stt . '">' . $stt . '</button> ';
            }
            echo '</form></div>';
        }
        exit;

    case 'GET admin/bugs/file':
        adminAuth($cfg);
        $name = (string)($_GET['name'] ?? '');
        $dir = $cfg['bug_storage_dir'] ?? (__DIR__ . '/../../storage/bugs');
        if (!preg_match('/^\d+-[1-3]\.(jpg|png)$/', $name) || !is_file($dir . '/' . $name)) {
            fail(404, 'not_found');
        }
        header_remove('Content-Type');
        header('Content-Type: ' . (str_ends_with($name, '.png') ? 'image/png' : 'image/jpeg'));
        readfile($dir . '/' . $name);
        exit;

    case 'POST account/transfer-code':
        $u = authUser($pdo);
        if (!rateOk($pdo, 'tcg:' . $u['id'], 10, 3600)) {
            fail(429, 'rate_limited');
        }
        $alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
        $code = '';
        for ($i = 0; $i < 10; $i++) {
            $code .= $alphabet[random_int(0, 31)];
        }
        $pdo->prepare('DELETE FROM transfer_codes WHERE user_id = ? OR expires_at <= ?')->execute([$u['id'], gmdate('Y-m-d H:i:s')]);
        $pdo->prepare('INSERT INTO transfer_codes (code_hash, user_id, expires_at) VALUES (?, ?, ?)')
            ->execute([hash('sha256', $code), $u['id'], gmdate('Y-m-d H:i:s', time() + 600)]);
        out(200, ['code' => substr($code, 0, 5) . '-' . substr($code, 5), 'expires_in' => 600]);

    case 'POST account/claim':
        if (!rateOk($pdo, 'tcc:' . clientIp(), 10, 3600)) {
            fail(429, 'rate_limited');
        }
        $h = transferCodeHash((string)($input['code'] ?? ''));
        if ($h === null) {
            fail(400, 'invalid_code');
        }
        $pdo->beginTransaction();
        $st = $pdo->prepare('SELECT user_id FROM transfer_codes WHERE code_hash = ? AND expires_at > ? FOR UPDATE');
        $st->execute([$h, gmdate('Y-m-d H:i:s')]);
        $row = $st->fetch();
        if (!$row) {
            $pdo->commit();
            fail(404, 'invalid_code');
        }
        $st = $pdo->prepare('SELECT * FROM users WHERE id = ? FOR UPDATE');
        $st->execute([$row['user_id']]);
        $u = $st->fetch();
        if (!$u || (int)$u['banned'] === 1) {
            $pdo->commit();
            fail(403, 'banned');
        }
        $token = rtrim(strtr(base64_encode(random_bytes(32)), '+/', '-_'), '=');
        $pdo->prepare('UPDATE users SET token_hash = ? WHERE id = ?')->execute([hash('sha256', $token), $u['id']]);
        $pdo->prepare('DELETE FROM transfer_codes WHERE user_id = ?')->execute([$u['id']]);
        $pdo->commit();
        out(200, publicUser($u) + ['token' => $token]);

    case 'POST achievements':
        $u = authUser($pdo);
        if (!rateOk($pdo, 'ach:' . $u['id'], 60, 3600)) {
            fail(429, 'rate_limited');
        }
        $known = ['cat_100', 'cat_gold', 'chef_150', 'chef_sear', 'fire_150', 'fire_cat', 'diver_150', 'diver_full',
            'astro_150', 'astro_magnet', 'fortress_wave', 'fortress_deflect', 'maze_chest', 'maze_seal', 'boxing_ko', 'boxing_upper'];
        $items = $input['items'] ?? [];
        if (!is_array($items) || count($items) > 64) {
            fail(422, 'invalid_achievements');
        }
        $nowMs = (int)(microtime(true) * 1000);
        $ins = $pdo->prepare('INSERT INTO user_achievements (user_id, ach_id, unlocked_at) VALUES (?, ?, ?)
            ON DUPLICATE KEY UPDATE unlocked_at = LEAST(unlocked_at, VALUES(unlocked_at))');
        foreach ($items as $id => $ts) {
            if (!in_array($id, $known, true) || !is_numeric($ts)) {
                continue; // unknown ids are ignored so newer/older clients stay compatible
            }
            $ins->execute([$u['id'], $id, max(1, min((int)$ts, $nowMs))]);
        }
        $st = $pdo->prepare('SELECT ach_id, unlocked_at FROM user_achievements WHERE user_id = ?');
        $st->execute([$u['id']]);
        $res = [];
        foreach ($st->fetchAll() as $r) {
            $res[$r['ach_id']] = (int)$r['unlocked_at'];
        }
        out(200, ['items' => (object)$res]);

    case 'GET ping':
        out(200, ['ok' => true, 'time' => gmdate('c')]);

    default:
        fail(404, 'not_found');
}
