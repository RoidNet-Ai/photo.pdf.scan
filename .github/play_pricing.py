#!/usr/bin/env python3
"""Inspect or apply Google Play product prices via the Developer API.

Usage: play_pricing.py <package> inspect
       play_pricing.py <package> apply '<targets-json>'
Targets JSON maps product suffix -> {"USD": x, "TRY": y}. US and TR
regional prices are set exactly; every other region is scaled by the
USD ratio and snapped to a local price point. Never submits anything
for review; price changes only.
"""
import json, sys
from google.oauth2 import service_account
from google.auth.transport.requests import AuthorizedSession

pkg = sys.argv[1]
mode = sys.argv[2] if len(sys.argv) > 2 else 'inspect'
targets = json.loads(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3] not in ('','{}') else {'pro_weekly':{'USD':2.99},'pro_monthly':{'USD':4.99},'pro_yearly':{'USD':24.99},'pro_lifetime':{'USD':39.99}}
c = service_account.Credentials.from_service_account_file(
    'play-sa.json', scopes=['https://www.googleapis.com/auth/androidpublisher'])
s = AuthorizedSession(c)
B = f'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{pkg}'
SUBS = ['pro_weekly', 'pro_monthly', 'pro_yearly']
OTPS = ['pro_lifetime']


def val(p):
    return int(p.get('units', '0')) + p.get('nanos', 0) / 1e9


def money(cur, v):
    u = int(v)
    n = int(round((v - u) * 1e9))
    if n >= 1_000_000_000:
        u, n = u + 1, n - 1_000_000_000
    q = {'currencyCode': cur, 'units': str(u)}
    if n:
        q['nanos'] = n
    return q


ZERO_DECIMAL = ('JPY', 'KRW', 'VND', 'IDR', 'CLP', 'COP', 'HUF', 'TWD',
                'XOF', 'XAF', 'ISK', 'UGX', 'PYG', 'KHR', 'LAK', 'MMK')


def snap(p, f):
    if f == 1.0:
        return p
    cur = p['currencyCode']
    v = val(p) * f
    if cur in ZERO_DECIMAL:
        # Play requires rounded prices in these currencies.
        v = round(v / 100) * 100 if v >= 10000 else round(v / 10) * 10 if v >= 1000 else round(v)
    elif v >= 10:
        v = round(v) - 0.01
    else:
        v = round(v, 2)
    return money(cur, max(v, 0.01))


def show_sub(x):
    for bp in x.get('basePlans', []):
        rc = {r['regionCode']: r['price'] for r in bp.get('regionalConfigs', [])}
        o = bp.get('otherRegionsConfig', {})
        print('SUB', x['productId'], bp['basePlanId'], bp.get('state'),
              'regions=', len(rc),
              'US=', val(rc['US']) if 'US' in rc else None,
              'TR=', val(rc['TR']) if 'TR' in rc else None,
              'otherUSD=', val(o['usdPrice']) if o.get('usdPrice') else None,
              'otherEUR=', val(o['eurPrice']) if o.get('eurPrice') else None)


def show_otp(x):
    for po in x.get('purchaseOptions', []):
        rc = {r['regionCode']: r['price']
              for r in po.get('regionalPricingAndAvailabilityConfigs', [])}
        n = po.get('newRegionsConfig', {})
        print('OTP', x['productId'], po.get('purchaseOptionId'), po.get('state'),
              'regions=', len(rc),
              'US=', val(rc['US']) if 'US' in rc else None,
              'TR=', val(rc['TR']) if 'TR' in rc else None,
              'newUSD=', val(n['usdPrice']) if n.get('usdPrice') else None,
              'newEUR=', val(n['eurPrice']) if n.get('eurPrice') else None)


def inspect():
    r = s.get(B + '/subscriptions')
    print('SUBS', r.status_code)
    for x in r.json().get('subscriptions', []):
        show_sub(x)
    r = s.get(B + '/oneTimeProducts')
    print('OTPS', r.status_code)
    for x in r.json().get('oneTimeProducts', []):
        show_otp(x)


def apply_sub(suffix, t):
    pid = f'{pkg}.{suffix}'
    r = s.get(f'{B}/subscriptions/{pid}')
    print(suffix, 'READ', r.status_code)
    if not r.ok:
        print(r.text[:500]); return False
    x = r.json()
    rv = (x.get('regionsVersion') or {}).get('version', '2026/01')
    for bp in x.get('basePlans', []):
        rc = {c2['regionCode']: c2 for c2 in bp.get('regionalConfigs', [])}
        old_us = val(rc['US']['price']) if 'US' in rc else None
        f = t['USD'] / old_us if old_us else 1.0
        for code, cfg in rc.items():
            if code == 'US':
                cfg['price'] = money('USD', t['USD'])
            elif code == 'TR' and 'TRY' in t:
                cfg['price'] = money('TRY', t['TRY'])
            else:
                cfg['price'] = snap(cfg['price'], f)
        o = bp.get('otherRegionsConfig') or {}
        if o.get('usdPrice'):
            o['usdPrice'] = money('USD', t['USD'])
        if o.get('eurPrice'):
            o['eurPrice'] = snap(o['eurPrice'], f)
        bp.pop('state', None)
    r = s.patch(f'{B}/subscriptions/{pid}',
                params={'updateMask': 'basePlans',
                        'regionsVersion.version': rv}, json=x)
    print(suffix, 'PATCH', r.status_code, r.text[:600] if not r.ok else '')
    return r.ok


def apply_otp(suffix, t):
    pid = f'{pkg}.{suffix}'
    r = s.get(f'{B}/oneTimeProducts/{pid}')
    print(suffix, 'READ', r.status_code)
    if not r.ok:
        print(r.text[:500]); return False
    x = r.json()
    rv = (x.get('regionsVersion') or {}).get('version', '2026/01')
    for po in x.get('purchaseOptions', []):
        rc = {c2['regionCode']: c2
              for c2 in po.get('regionalPricingAndAvailabilityConfigs', [])}
        old_us = val(rc['US']['price']) if 'US' in rc else None
        f = t['USD'] / old_us if old_us else 1.0
        for code, cfg in rc.items():
            if code == 'US':
                cfg['price'] = money('USD', t['USD'])
            elif code == 'TR' and 'TRY' in t:
                cfg['price'] = money('TRY', t['TRY'])
            else:
                cfg['price'] = snap(cfg['price'], f)
        n = po.get('newRegionsConfig') or {}
        if n.get('usdPrice'):
            n['usdPrice'] = money('USD', t['USD'])
        if n.get('eurPrice'):
            n['eurPrice'] = snap(n['eurPrice'], f)
        po.pop('state', None)
    r = s.post(B + '/oneTimeProducts:batchUpdate', json={'requests': [{
        'oneTimeProduct': x, 'updateMask': 'purchaseOptions',
        'regionsVersion': {'version': rv},
        'latencyTolerance': 'PRODUCT_UPDATE_LATENCY_TOLERANCE_LATENCY_TOLERANT'}]})
    print(suffix, 'BATCHUPDATE', r.status_code, r.text[:600] if not r.ok else '')
    return r.ok


print('--- BEFORE ---')
inspect()
if mode == 'apply':
    print('--- APPLY ---', json.dumps(targets))
    ok = True
    for suffix, t in targets.items():
        fn = apply_sub if suffix in SUBS else apply_otp
        ok = fn(suffix, t) and ok
    print('--- AFTER ---')
    inspect()
    sys.exit(0 if ok else 1)
