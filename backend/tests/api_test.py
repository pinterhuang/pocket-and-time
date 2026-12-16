#!/usr/bin/env python3
"""Integration test: BASE=http://127.0.0.1:8099/api python3 tests/api_test.py (needs an empty test database)."""
import json, os, urllib.request, urllib.error, uuid

BASE = os.environ.get('BASE', 'http://127.0.0.1:8099/api') + '/v1'


def call(method, path, body=None, token=None):
    req = urllib.request.Request(BASE + path, method=method, data=json.dumps(body).encode() if body is not None else None)
    req.add_header('Content-Type', 'application/json')
    if token:
        req.add_header('Authorization', 'Bearer ' + token)
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, json.load(r)
    except urllib.error.HTTPError as e:
        return e.code, json.load(e)


def check(name, cond, extra=''):
    print(('PASS ' if cond else 'FAIL ') + name, extra if not cond else '')
    if not cond:
        check.failed += 1
check.failed = 0

users = [call('POST', '/register')[1] for _ in range(3)]
a, b, c = users
check('register returns token/nick/avatar', all(k in a for k in ('token', 'nickname', 'avatar_id', 'user_id')))

def score(u, game, s, dur=60000, mode='GAME_A', run=None):
    return call('POST', '/scores', {'game': game, 'mode': mode, 'score': s, 'duration_ms': dur, 'run_id': run or str(uuid.uuid4())}, u['token'])

check('unauthorized scores', call('POST', '/scores', {})[0] == 401)
check('bad payload', score(a, 'nope', 5)[0] == 422)
check('implausible score', score(a, 'cat', 9999, dur=2000)[0] == 422)
check('score over cap', score(a, 'cat', 10000)[0] == 422)

rid = str(uuid.uuid4())
check('first submit 201', score(a, 'cat', 100, run=rid)[0] == 201)
st, body = score(a, 'cat', 100, run=rid)
check('resend is idempotent', st == 200 and body.get('duplicate') is True)
check('a second run', score(a, 'cat', 40)[0] == 201)   # a: best 100 total 140
check('b best 100 total 100', score(b, 'cat', 100)[0] == 201)
check('c best 60 total 60', score(c, 'cat', 60)[0] == 201)

st, lb = call('GET', '/leaderboard?game=cat&period=week&metric=best')
vals = [(i['rank'], i['value']) for i in lb['items']]
check('best board: tie shares rank 1, next is 3', vals == [(1, 100), (1, 100), (3, 60)], vals)
st, lb = call('GET', '/leaderboard?game=cat&period=all&metric=total')
vals = [(i['rank'], i['value']) for i in lb['items']]
check('total board ordered', vals == [(1, 140), (2, 100), (3, 60)], vals)
st, lb = call('GET', '/leaderboard?game=cat&period=month&metric=total&limit=1&offset=2')
check('pagination keeps true rank', lb['items'][0]['rank'] == 3 and len(lb['items']) == 1, lb)
check('other game empty', call('GET', '/leaderboard?game=chef&period=all&metric=best')[1]['items'] == [])
check('invalid query', call('GET', '/leaderboard?game=cat&period=day&metric=best')[0] == 422)
st, me = call('GET', '/leaderboard/me?game=cat&period=all&metric=total', token=c['token'])
check('me rank for c is 3', me['rank'] == 3 and me['value'] == 60, me)
st, me = call('GET', '/leaderboard/me?game=chef&period=all&metric=best', token=c['token'])
check('me without plays is null', me['rank'] is None)

# profile
check('nickname too short', call('POST', '/profile', {'nickname': 'x'}, a['token'])[0] == 422)
check('nickname forbidden', call('POST', '/profile', {'nickname': 'xxADMINxx'}, a['token'])[0] == 422)
check('nickname bad chars', call('POST', '/profile', {'nickname': 'a<b>c'}, a['token'])[0] == 422)
st, p = call('POST', '/profile', {'nickname': '貓咪王 01'}, a['token'])
check('nickname change (CJK ok)', st == 200 and p['nickname'] == '貓咪王 01', p)
check('nickname cooldown', call('POST', '/profile', {'nickname': 'Another'}, a['token'])[0] == 429)
check('nickname taken', call('POST', '/profile', {'nickname': '貓咪王 01'}, b['token'])[0] == 409)
check('avatar invalid', call('POST', '/profile', {'avatar_id': 'zzz'}, b['token'])[0] == 422)
st, p = call('POST', '/profile', {'avatar_id': 's2-c3-i4'}, b['token'])
check('avatar change', st == 200 and p['avatar_id'] == 's2-c3-i4')
st, lb = call('GET', '/leaderboard?game=cat&period=all&metric=best')
check('board shows new nickname', any(i['nickname'] == '貓咪王 01' for i in lb['items']))

# report
check('report user', call('POST', '/reports/user', {'user_id': a['user_id'], 'reason': 'rude'}, c['token'])[0] == 200)
check('cannot report self', call('POST', '/reports/user', {'user_id': c['user_id']}, c['token'])[0] == 422)

# bug reports
import base64
JPG = base64.b64encode(b'\xff\xd8\xff\xe0' + b'0' * 300).decode()
PNG = base64.b64encode(b'\x89PNG\r\n\x1a\n' + b'0' * 300).decode()
check('bug: needs auth', call('POST', '/reports/bug', {'message': 'hello world'})[0] == 401)
check('bug: too short', call('POST', '/reports/bug', {'message': 'x'}, c['token'])[0] == 422)
check('bug: not an image', call('POST', '/reports/bug', {'message': 'hello world', 'screenshots': [base64.b64encode(b'<?php echo 1;' + b'0' * 300).decode()]}, c['token'])[0] == 422)
check('bug: >3 shots', call('POST', '/reports/bug', {'message': 'hello world', 'screenshots': [JPG] * 4}, c['token'])[0] == 422)
st, r = call('POST', '/reports/bug', {'message': 'Button <b>stuck</b> on boxing', 'game': 'boxing', 'app_ver': '1.0', 'platform': 'ios 18', 'lang': 'zh-Hant', 'screenshots': [JPG, PNG]}, c['token'])
check('bug: accepted', st == 200 and r.get('ok'), r)
import urllib.request as ur
def admin(path, pw='pw', data=None):
    rq = ur.Request(BASE + path, data=data)
    rq.add_header('Authorization', 'Basic ' + base64.b64encode(('admin:' + pw).encode()).decode())
    try:
        with ur.urlopen(rq) as resp:
            return resp.status, resp.read(), resp.headers.get('Content-Type')
    except urllib.error.HTTPError as e:
        return e.code, b'', ''
st, body, _ = admin('/admin/bugs')
check('admin lists report, html-escaped', st == 200 and b'&lt;b&gt;stuck' in body and b'<b>stuck' not in body)
check('admin wrong password', admin('/admin/bugs', pw='no')[0] == 401)
st, body, ct = admin('/admin/bugs/file?name=%d-1.jpg' % r['id'])
check('admin serves screenshot', st == 200 and ct == 'image/jpeg' and body[:3] == b'\xff\xd8\xff')
check('admin file traversal blocked', admin('/admin/bugs/file?name=../../config.php')[0] == 404)
st, _, _ = admin('/admin/bugs', data=b'id=%d&status=done' % r['id'])
check('admin status update', st == 200 and b'[done]' in admin('/admin/bugs')[1])
# ---- account transfer code ----
st, r = call('POST', '/account/transfer-code', {}, a['token'])
check('transfer: code issued', st == 200 and len(r.get('code', '')) == 11 and r['code'][5] == '-', r)
code = r.get('code', '')
check('transfer: needs auth', call('POST', '/account/transfer-code', {})[0] == 401)
check('transfer: bad format', call('POST', '/account/claim', {'code': 'abc'})[0] == 400)
check('transfer: wrong code', call('POST', '/account/claim', {'code': 'ZZZZZ-ZZZZZ'})[0] == 404)
st, r2 = call('POST', '/account/transfer-code', {}, a['token'])
check('transfer: new code replaces old', st == 200 and call('POST', '/account/claim', {'code': code})[0] == 404)
st, claimed = call('POST', '/account/claim', {'code': r2['code'].lower().replace('-', ' ')})
check('transfer: claim works (case/space tolerant)', st == 200 and claimed.get('user_id') == a['user_id'] and claimed.get('token') and claimed['token'] != a['token'], claimed)
check('transfer: code is single-use', call('POST', '/account/claim', {'code': r2['code']})[0] == 404)
check('transfer: old token revoked', call('GET', '/profile', token=a['token'])[0] == 401)
check('transfer: new token works, same profile', call('GET', '/profile', token=claimed['token'])[1].get('nickname') == claimed['nickname'])
a['token'] = claimed['token']

# ---- achievements sync ----
import time
now = int(time.time() * 1000)
st, r = call('POST', '/achievements', {'items': {'cat_100': now - 5000, 'bogus': now, 'chef_150': 'x'}}, b['token'])
check('ach: push stores known ids only', st == 200 and r['items'] == {'cat_100': now - 5000}, r)
st, r = call('POST', '/achievements', {'items': {'cat_100': now - 1000, 'boxing_ko': now + 10**9}}, b['token'])
check('ach: earliest time kept, future clamped', st == 200 and r['items']['cat_100'] == now - 5000 and r['items']['boxing_ko'] <= int(time.time() * 1000), r)
check('ach: pull with empty body returns set', call('POST', '/achievements', {'items': {}}, b['token'])[1]['items'].keys() >= {'cat_100', 'boxing_ko'})
check('ach: per-user isolation', call('POST', '/achievements', {'items': {}}, c['token'])[1]['items'] == {})
check('ach: needs auth', call('POST', '/achievements', {'items': {}})[0] == 401)
check('ach: bad payload', call('POST', '/achievements', {'items': 'x'}, b['token'])[0] == 422)

check('unknown route', call('GET', '/nothing')[0] == 404)
check('bad token', call('GET', '/profile', token='x' * 30)[0] == 401)
print('FAILED' if check.failed else 'ALL PASS')
raise SystemExit(1 if check.failed else 0)
