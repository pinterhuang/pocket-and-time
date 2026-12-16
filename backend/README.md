> **已淘汰**：後端已改由獨立的通用服務 **Game Center**（`../gamecenter`，Node + PostgreSQL，網址 https://gamecenter.bancheng.tech）取代，此 PHP 版從未上線，僅留作參考。

# Pocket & Time backend (PHP 8 + MySQL)

Deploy on the shared host:
1. Create a MySQL database and import `schema.sql`.
2. Copy `config/config.sample.php` to `config/config.php` **outside the web root** and fill in DB credentials (or set env `PT_CONFIG` to its path).
3. Upload `public_html/api/` to `public_html/api/` (keeps `.htaccess`, which routes everything to `index.php`). HTTPS is required in production.
4. Build the app with `--dart-define=API_BASE=https://your.host/api`.

Local test: start a MySQL/MariaDB, import the schema, then
`PT_CONFIG=/path/config.php php -S 127.0.0.1:8099 -t public_html public_html/api/index.php` and run `python3 tests/api_test.py`.

Endpoints (`/v1`): `POST register`, `GET|POST profile`, `POST scores`, `GET leaderboard`, `GET leaderboard/me`, `POST reports/user`, `POST reports/bug`, `POST account/transfer-code`, `POST account/claim`, `POST achievements`, `GET ping`.
Periods are UTC (ISO week starting Monday, calendar month, all-time). Bug reports: `POST reports/bug` (JSON, up to 3 base64 JPEG/PNG, stored in `bug_storage_dir`); review them at `/api/v1/admin/bugs` (HTTP Basic, user `admin`, password hash in `admin_password_hash`). Device transfer: the old device calls `account/transfer-code` (auth) for a one-time 10-char code valid 10 minutes (stored hashed in `transfer_codes`); the new device calls `account/claim` with it, the server rotates the user's token (old device gets 401) and returns the new one. Limits: 10 codes/hour/user, 10 claims/hour/IP. If upgrading an existing DB, run the new `CREATE TABLE transfer_codes` from `schema.sql`.

Achievements: `POST achievements` with `{items:{id:unlockedAtMs}}` upserts (earliest time kept, future times clamped, unknown ids ignored) and returns the full server set; the app merges it as a union. Upgrading an existing DB also needs the `user_achievements` table from `schema.sql`.
