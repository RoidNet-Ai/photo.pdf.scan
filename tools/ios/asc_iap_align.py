#!/usr/bin/env python3
"""Inspect or align ASC IAP/subscription metadata with Play/RevenueCat.

Modes: inspect (read-only) | apply (idempotent writes). Never submits for review.
Auth from env only: ASC_KEY_P8, ASC_KEY_ID, ASC_ISSUER_ID, BUNDLE_ID.
"""
import json, os, sys, time
import jwt, requests

API = 'https://api.appstoreconnect.apple.com'
MODE = sys.argv[1] if len(sys.argv) > 1 else 'inspect'
BUNDLE = os.environ['BUNDLE_ID']
WEEKLY_ID = BUNDLE + '.pro_weekly'
MONTHLY_ID = BUNDLE + '.pro_monthly'
YEARLY_ID = BUNDLE + '.pro_yearly'
LIFETIME_ID = BUNDLE + '.pro_lifetime'
YEARLY_DISCOUNT_ID = BUNDLE + '.pro_yearly_discount'
LIFETIME_DISCOUNT_ID = BUNDLE + '.pro_lifetime_discount'
SUB_PERIODS = {WEEKLY_ID: 'ONE_WEEK', MONTHLY_ID: 'ONE_MONTH', YEARLY_ID: 'ONE_YEAR', YEARLY_DISCOUNT_ID: 'ONE_YEAR'}
# Pricing decision 2026-12-15: US base, Apple equalizes.
TARGET_USD = {WEEKLY_ID: 2.99, MONTHLY_ID: 4.99, YEARLY_ID: 24.99, LIFETIME_ID: 39.99, YEARLY_DISCOUNT_ID: 14.99, LIFETIME_DISCOUNT_ID: 24.99}
NAMES = {WEEKLY_ID: 'Pro Weekly', MONTHLY_ID: 'Pro Monthly', YEARLY_ID: 'Pro Yearly', LIFETIME_ID: 'Pro Lifetime', YEARLY_DISCOUNT_ID: 'Pro Yearly Discount', LIFETIME_DISCOUNT_ID: 'Pro Lifetime Discount'}
# Display name (<=30) + description (<=45 for subs, <=55 IAP) per locale,
# in ORDER sequence.
LOC = {
    'en-US': ('Pro Weekly', 'Unlock all Pro guides for a week',
              'Pro Monthly', 'Unlock all Pro guides for a month',
              'Pro Yearly', 'Unlock all Pro guides for a year',
              'Pro Lifetime', 'Unlock all Pro guides forever',
              'Pro Yearly Discount', 'All Pro guides for a year, discounted',
              'Pro Lifetime Discount', 'All Pro guides forever, discounted'),
    'ar-SA': ('Pro أسبوعي', 'افتح كل أدلة Pro لمدة أسبوع',
              'Pro شهري', 'افتح كل أدلة Pro لمدة شهر',
              'Pro سنوي', 'افتح كل أدلة Pro لمدة سنة',
              'Pro مدى الحياة', 'افتح كل أدلة Pro للأبد',
              'Pro سنوي خصم', 'كل أدلة Pro لسنة بسعر مخفض',
              'Pro مدى الحياة خصم', 'كل أدلة Pro للأبد بسعر مخفض'),
}
ORDER = [WEEKLY_ID, MONTHLY_ID, YEARLY_ID, LIFETIME_ID, YEARLY_DISCOUNT_ID, LIFETIME_DISCOUNT_ID]
SUB_IDS = set(SUB_PERIODS)

def token():
    now = int(time.time())
    return jwt.encode({'iss': os.environ['ASC_ISSUER_ID'], 'iat': now, 'exp': now + 900,
                       'aud': 'appstoreconnect-v1'}, os.environ['ASC_KEY_P8'],
                      algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})

def call(method, path, body=None, **params):
    for attempt in range(6):
        r = requests.request(method, API + path, headers={'Authorization': 'Bearer ' + token()},
                             params=params or None, json=body, timeout=60)
        if r.status_code != 429:
            break
        wait = 30 * (attempt + 1)
        print('  429 rate limit, waiting', wait, 's')
        time.sleep(wait)
    print(method, path, '->', r.status_code)
    if r.status_code >= 300:
        print('  ERROR', r.text[:800])
        return r.status_code, {}
    return r.status_code, (r.json() if r.text else {})

def getall(path, **params):
    out, url, p = [], path, dict(params, limit=200)
    while url:
        s, d = call('GET', url, **p)
        if s >= 300:
            break
        out += d.get('data', [])
        nxt = (d.get('links') or {}).get('next')
        url = nxt.replace(API, '') if nxt else None
        p = {}
    return out

def nearest_price_point(points, target):
    best = None
    for pp in points:
        price = float(pp['attributes']['customerPrice'])
        if best is None or abs(price - target) < abs(best[1] - target):
            best = (pp, price)
    return best


def upload_review_screenshot(sub_id, pid):
    import hashlib
    path = 'fastlane/screenshots/en-US/designed/01.png'
    if not os.path.exists(path):
        print(' ', pid, 'review screenshot file missing', path); return
    data = open(path, 'rb').read()
    s, d = call('POST', '/v1/subscriptionAppStoreReviewScreenshots', {'data': {
        'type': 'subscriptionAppStoreReviewScreenshots',
        'attributes': {'fileName': '01.png', 'fileSize': len(data)},
        'relationships': {'subscription': {'data': {'type': 'subscriptions', 'id': sub_id}}}}})
    if s >= 300:
        print(' ', pid, 'review screenshot reserve failed', s); return
    shot = d['data']
    for op in shot['attributes'].get('uploadOperations', []):
        off, ln = op['offset'], op['length']
        headers = {h['name']: h['value'] for h in op.get('requestHeaders', [])}
        r = requests.request(op['method'], op['url'], headers=headers,
                             data=data[off:off + ln], timeout=120)
        print(' ', pid, 'screenshot chunk', off, ln, '->', r.status_code)
    s, d = call('PATCH', f"/v1/subscriptionAppStoreReviewScreenshots/{shot['id']}", {'data': {
        'type': 'subscriptionAppStoreReviewScreenshots', 'id': shot['id'],
        'attributes': {'uploaded': True,
                       'sourceFileChecksum': hashlib.md5(data).hexdigest()}}})
    print(' ', pid, 'review screenshot commit ->', s)


def upload_iap_review_screenshot(iap_id, pid):
    import hashlib
    path = 'fastlane/screenshots/en-US/designed/01.png'
    if not os.path.exists(path):
        print(' ', pid, 'iap review screenshot file missing'); return
    data = open(path, 'rb').read()
    s, d = call('POST', '/v1/inAppPurchaseAppStoreReviewScreenshots', {'data': {
        'type': 'inAppPurchaseAppStoreReviewScreenshots',
        'attributes': {'fileName': '01.png', 'fileSize': len(data)},
        'relationships': {'inAppPurchaseV2': {'data': {'type': 'inAppPurchases', 'id': iap_id}}}}})
    if s >= 300:
        print(' ', pid, 'iap review screenshot reserve failed', s); return
    shot = d['data']
    for op in shot['attributes'].get('uploadOperations', []):
        off, ln = op['offset'], op['length']
        headers = {h['name']: h['value'] for h in op.get('requestHeaders', [])}
        r = requests.request(op['method'], op['url'], headers=headers,
                             data=data[off:off + ln], timeout=120)
        print(' ', pid, 'iap screenshot chunk', off, ln, '->', r.status_code)
    s, d = call('PATCH', f"/v1/inAppPurchaseAppStoreReviewScreenshots/{shot['id']}", {'data': {
        'type': 'inAppPurchaseAppStoreReviewScreenshots', 'id': shot['id'],
        'attributes': {'uploaded': True, 'sourceFileChecksum': hashlib.md5(data).hexdigest()}}})
    print(' ', pid, 'iap review screenshot commit ->', s)


def iap_prices(iap_id):
    """Current manual price points of an IAP schedule: {territory: price}."""
    s, d = call('GET', f"/v2/inAppPurchases/{iap_id}/iapPriceSchedule")
    if s >= 300 or not d.get('data'):
        return s, {}
    sid = d['data']['id']
    s, d = call('GET', f"/v1/inAppPurchasePriceSchedules/{sid}/manualPrices",
                include='inAppPurchasePricePoint,territory', limit=200)
    inc = {i['id']: i for i in d.get('included', [])}
    out = {}
    for mp in d.get('data', []):
        rel = mp.get('relationships', {})
        pp = inc.get(rel.get('inAppPurchasePricePoint', {}).get('data', {}).get('id'), {})
        ter = (pp.get('attributes', {}).get('territory')
               or rel.get('territory', {}).get('data', {}).get('id'))
        if ter:
            out[ter] = pp.get('attributes', {}).get('customerPrice')
    return s, out

def main():
    apps = getall('/v1/apps', **{'filter[bundleId]': BUNDLE})
    if not apps:
        print('APP NOT FOUND'); return 1
    app = apps[0]
    print('APP', app['id'], app['attributes'].get('bundleId'), app['attributes'].get('name'),
          'primaryLocale=', app['attributes'].get('primaryLocale'))

    groups = getall(f"/v1/apps/{app['id']}/subscriptionGroups")
    subs = {}
    for g in groups:
        print('SUBGROUP', g['id'], g['attributes'].get('referenceName'))
        for loc in getall(f"/v1/subscriptionGroups/{g['id']}/subscriptionGroupLocalizations"):
            a = loc['attributes']; print('  GROUPLOC', a.get('locale'), a.get('name'))
        for sub in getall(f"/v1/subscriptionGroups/{g['id']}/subscriptions"):
            a = sub['attributes']; subs[a['productId']] = (g, sub)
            print('SUB', a['productId'], a.get('state'), a.get('subscriptionPeriod'),
                  a.get('name'), 'level=', a.get('groupLevel'))
    iaps = {}
    for iap in getall(f"/v1/apps/{app['id']}/inAppPurchasesV2"):
        a = iap['attributes']; iaps[a['productId']] = iap
        print('IAP', a['productId'], a.get('state'), a.get('inAppPurchaseType'), a.get('name'))

    def inspect_sub(pid):
        if pid not in subs:
            print(pid, 'MISSING'); return
        _, sub = subs[pid]
        for loc in getall(f"/v1/subscriptions/{sub['id']}/subscriptionLocalizations"):
            a = loc['attributes']; print(' ', pid, 'LOC', a.get('locale'), a.get('name'), '|', a.get('description'))
        s, d = call('GET', f"/v1/subscriptions/{sub['id']}/prices", include='subscriptionPricePoint,territory', limit=200)
        inc = {i['id']: i for i in d.get('included', [])}
        usa_price = tur_price = None
        for pr in d.get('data', []):
            rel = pr.get('relationships', {})
            pp = inc.get(rel.get('subscriptionPricePoint', {}).get('data', {}).get('id'), {})
            ter = rel.get('territory', {}).get('data', {}).get('id')
            if ter == 'USA':
                usa_price = pp.get('attributes', {}).get('customerPrice')
            if ter == 'TUR':
                tur_price = pp.get('attributes', {}).get('customerPrice')
        print(' ', pid, 'PRICES territories=', len(d.get('data', [])), 'USA=', usa_price, 'TUR=', tur_price)
        s, d = call('GET', f"/v1/subscriptions/{sub['id']}/subscriptionAvailability",
                    include='availableTerritories', **{'limit[availableTerritories]': 50})
        if s < 300 and d.get('data'):
            print(' ', pid, 'AVAIL newTerritories=', d['data']['attributes'].get('availableInNewTerritories'),
                  'territories=', len(d.get('included', [])))
        else:
            print(' ', pid, 'AVAIL none')
        s, d = call('GET', f"/v1/subscriptions/{sub['id']}/appStoreReviewScreenshot")
        print(' ', pid, 'REVIEWSCREENSHOT', s, (d.get('data') or {}).get('id'),
              (d.get('data') or {}).get('attributes'))
        s2, d2 = call('GET', f"/v1/subscriptions/{sub['id']}")
        print(' ', pid, 'ATTRS', d2.get('data', {}).get('attributes'))
        s3, d3 = call('GET', f"/v1/subscriptions/{sub['id']}/subscriptionAvailability")
        if d3.get('data'):
            av = getall(f"/v1/subscriptionAvailabilities/{d3['data']['id']}/availableTerritories")
            print(' ', pid, 'AVAILTERR count=', len(av))
        pts = getall(f"/v1/subscriptions/{sub['id']}/pricePoints", **{'filter[territory]': 'USA'})
        best = nearest_price_point(pts, TARGET_USD[pid])
        print(' ', pid, 'USA pricePoints=', len(pts), 'nearest to', TARGET_USD[pid], '=',
              best[1] if best else None)

    def inspect_iap(pid):
        if pid not in iaps:
            print(pid, 'MISSING'); return
        iap = iaps[pid]
        for loc in getall(f"/v2/inAppPurchases/{iap['id']}/inAppPurchaseLocalizations"):
            a = loc['attributes']; print(' ', pid, 'LOC', a.get('locale'), a.get('name'), '|', a.get('description'))
        s, prices = iap_prices(iap['id'])
        print(' ', pid, 'PRICESCHEDULE', s, 'USA=', prices.get('USA'),
              'TUR=', prices.get('TUR'), 'points=', prices)
        s, d = call('GET', f"/v2/inAppPurchases/{iap['id']}/inAppPurchaseAvailability",
                    include='availableTerritories', **{'limit[availableTerritories]': 50})
        if s < 300 and d.get('data'):
            print(' ', pid, 'AVAIL newTerritories=', d['data']['attributes'].get('availableInNewTerritories'),
                  'territories=', len(d.get('included', [])))
        else:
            print(' ', pid, 'AVAIL none')
        pts = getall(f"/v2/inAppPurchases/{iap['id']}/pricePoints", **{'filter[territory]': 'USA'})
        best = nearest_price_point(pts, TARGET_USD[pid])
        print(' ', pid, 'USA pricePoints=', len(pts), 'nearest to', TARGET_USD[pid], '=',
              best[1] if best else None)

    print('--- BEFORE ---')
    for pid in ORDER:
        (inspect_sub if pid in SUB_IDS else inspect_iap)(pid)
    if MODE != 'apply':
        return 0

    print('--- APPLY ---')
    territories = [t['id'] for t in getall('/v1/territories')]
    print('territories total', len(territories))
    group = groups[0] if groups else None
    if group is None:
        s, d = call('POST', '/v1/subscriptionGroups', {'data': {
            'type': 'subscriptionGroups',
            'attributes': {'referenceName': 'Pro'},
            'relationships': {'app': {'data': {'type': 'apps', 'id': app['id']}}}}})
        print('CREATE_GROUP', s)
        if s >= 300:
            print('BLOCKER no subscription group and create failed'); return 1
        group = d['data']

    # Create any missing subscription / IAP so Apple matches Play/RevenueCat.
    for pid, period in SUB_PERIODS.items():
        if pid not in subs:
            s, d = call('POST', '/v1/subscriptions', {'data': {
                'type': 'subscriptions',
                'attributes': {'name': NAMES[pid], 'productId': pid,
                               'subscriptionPeriod': period, 'familySharable': False},
                'relationships': {'group': {'data': {'type': 'subscriptionGroups', 'id': group['id']}}}}})
            if s < 300:
                subs[pid] = (group, d['data']); print('created sub', pid, d['data']['id'])
    for pid in (LIFETIME_ID, LIFETIME_DISCOUNT_ID):
        if pid not in iaps:
            s, d = call('POST', '/v2/inAppPurchases', {'data': {
                'type': 'inAppPurchases',
                'attributes': {'name': NAMES[pid], 'productId': pid,
                               'inAppPurchaseType': 'NON_CONSUMABLE', 'familySharable': False},
                'relationships': {'app': {'data': {'type': 'apps', 'id': app['id']}}}}})
            if s < 300:
                iaps[pid] = d['data']; print('created iap', pid, d['data']['id'])

    def ensure_sub(pid, idx):
        if pid not in subs:
            print(pid, 'still missing, skip'); return
        _, sub = subs[pid]
        have = {l['attributes']['locale']: l for l in
                getall(f"/v1/subscriptions/{sub['id']}/subscriptionLocalizations")}
        for locale, vals in LOC.items():
            if locale in have:
                cur = have[locale]['attributes']
                if cur.get('name') != vals[idx][:30] or cur.get('description') != vals[idx+1][:45]:
                    s, d = call('PATCH', f"/v1/subscriptionLocalizations/{have[locale]['id']}", {'data': {
                        'type': 'subscriptionLocalizations', 'id': have[locale]['id'],
                        'attributes': {'name': vals[idx][:30], 'description': vals[idx+1][:45]}}})
                    print(' ', pid, 'patchloc', locale, s)
                continue
            name, desc = vals[idx], vals[idx + 1][:45]
            s, d = call('POST', '/v1/subscriptionLocalizations', {'data': {
                'type': 'subscriptionLocalizations',
                'attributes': {'name': name[:30], 'description': desc, 'locale': locale},
                'relationships': {'subscription': {'data': {'type': 'subscriptions', 'id': sub['id']}}}}})
            print(' ', pid, 'addloc', locale, s)
        # Availability: all territories.
        s, d = call('GET', f"/v1/subscriptions/{sub['id']}/subscriptionAvailability")
        if s < 300 and d.get('data'):
            av = getall(f"/v1/subscriptionAvailabilities/{d['data']['id']}/availableTerritories")
            if len(av) < len(territories):
                s2, _ = call('PATCH', f"/v1/subscriptionAvailabilities/{d['data']['id']}", {'data': {
                    'type': 'subscriptionAvailabilities', 'id': d['data']['id'],
                    'attributes': {'availableInNewTerritories': True},
                    'relationships': {'availableTerritories':
                        {'data': [{'type': 'territories', 'id': t} for t in territories]}}}})
                print(' ', pid, 'patch availability', len(av), '->', len(territories), s2)
        if s >= 300 or not d.get('data'):
            s, d = call('POST', '/v1/subscriptionAvailabilities', {'data': {
                'type': 'subscriptionAvailabilities',
                'attributes': {'availableInNewTerritories': True},
                'relationships': {
                    'subscription': {'data': {'type': 'subscriptions', 'id': sub['id']}},
                    'availableTerritories': {'data': [{'type': 'territories', 'id': t} for t in territories]}}}})
            print(' ', pid, 'set availability', len(territories), '->', s)

        # Price: if USA price missing, set USA nearest point then equalize all territories.
        s, d = call('GET', f"/v1/subscriptions/{sub['id']}/prices",
                    include='subscriptionPricePoint,territory', limit=200)
        have_ter = {p.get('relationships', {}).get('territory', {}).get('data', {}).get('id')
                    for p in d.get('data', [])}
        inc = {i['id']: i for i in d.get('included', [])}
        usa_now = None
        for pr in d.get('data', []):
            rel = pr.get('relationships', {})
            if rel.get('territory', {}).get('data', {}).get('id') == 'USA':
                pp = inc.get(rel.get('subscriptionPricePoint', {}).get('data', {}).get('id'), {})
                usa_now = pp.get('attributes', {}).get('customerPrice')
        reprice = usa_now is not None and abs(float(usa_now) - TARGET_USD[pid]) > 0.005
        if reprice:
            print(' ', pid, 'USA price', usa_now, '!= target', TARGET_USD[pid], '- repricing all territories (equalized)')
        if len(have_ter) < len(territories) or reprice:
            pts = getall(f"/v1/subscriptions/{sub['id']}/pricePoints", **{'filter[territory]': 'USA'})
            best = nearest_price_point(pts, TARGET_USD[pid])
            if best:
                pp, price = best
                eq = getall(f"/v1/subscriptionPricePoints/{pp['id']}/equalizations")
                print(' ', pid, 'USA price', price, 'equalizations=', len(eq))
                def ter_of(e):
                    t = (e['attributes'].get('territory') or
                         e.get('relationships', {}).get('territory', {}).get('data', {}).get('id'))
                    if not t:
                        import base64
                        try:
                            pad = '=' * (-len(e['id']) % 4)
                            t = json.loads(base64.urlsafe_b64decode(e['id'] + pad)).get('t')
                        except Exception:
                            t = None
                    return t
                if eq:
                    print(' ', pid, 'equalization sample attrs=', eq[0]['attributes'],
                          'rels=', list(eq[0].get('relationships', {}).keys()))
                targets = [(pp, 'USA')] + [(e, ter_of(e)) for e in eq if ter_of(e)]
                ok = 0
                for epp, ter in targets:
                    if ter in have_ter and not reprice:
                        continue
                    s2, _ = call('POST', '/v1/subscriptionPrices', {'data': {
                        'type': 'subscriptionPrices',
                        'attributes': {'preserveCurrentPrice': False},
                        'relationships': {
                            'subscription': {'data': {'type': 'subscriptions', 'id': sub['id']}},
                            'subscriptionPricePoint': {'data': {'type': 'subscriptionPricePoints', 'id': epp['id']}},
                            'territory': {'data': {'type': 'territories', 'id': ter}}}}})
                    ok += 1 if s2 < 300 else 0
                print(' ', pid, 'prices created', ok, '/', len(targets))
        # App Review screenshot (required to leave MISSING_METADATA).
        s, d = call('GET', f"/v1/subscriptions/{sub['id']}/appStoreReviewScreenshot")
        if s >= 300 or not d.get('data'):
            upload_review_screenshot(sub['id'], pid)
    def ensure_iap(pid, idx):
        if pid not in iaps:
            print(pid, 'still missing, skip'); return
        iap = iaps[pid]
        have = {l['attributes']['locale']: l for l in
                getall(f"/v2/inAppPurchases/{iap['id']}/inAppPurchaseLocalizations")}
        for locale, vals in LOC.items():
            if locale in have:
                cur = have[locale]['attributes']
                if cur.get('name') != vals[idx][:30] or cur.get('description') != vals[idx+1][:55]:
                    s, d = call('PATCH', f"/v1/inAppPurchaseLocalizations/{have[locale]['id']}", {'data': {
                        'type': 'inAppPurchaseLocalizations', 'id': have[locale]['id'],
                        'attributes': {'name': vals[idx][:30], 'description': vals[idx+1][:55]}}})
                    print(' ', pid, 'patchloc', locale, s)
                continue
            name, desc = vals[idx], vals[idx + 1][:55]
            s, d = call('POST', '/v1/inAppPurchaseLocalizations', {'data': {
                'type': 'inAppPurchaseLocalizations',
                'attributes': {'name': name[:30], 'description': desc, 'locale': locale},
                'relationships': {'inAppPurchaseV2': {'data': {'type': 'inAppPurchases', 'id': iap['id']}}}}})
            print(' ', pid, 'addloc', locale, s)
        s, prices = iap_prices(iap['id'])
        d = {'data': True} if prices else {}
        usa_now = prices.get('USA')
        # A schedule whose manual price is not in USA (pro_lifetime was TUR-only)
        # also needs a fresh USA-based schedule.
        reprice = usa_now is None or abs(float(usa_now) - TARGET_USD[pid]) > 0.005
        if reprice:
            print(' ', pid, 'USA price', usa_now, '!= target', TARGET_USD[pid], '- repricing')
        if s == 404 or (s < 300 and not d.get('data')) or reprice:
            pts = getall(f"/v2/inAppPurchases/{iap['id']}/pricePoints", **{'filter[territory]': 'USA'})
            best = nearest_price_point(pts, TARGET_USD[pid])
            if best:
                pp, price = best
                s, d = call('POST', '/v1/inAppPurchasePriceSchedules', {
                    'data': {'type': 'inAppPurchasePriceSchedules',
                             'relationships': {
                                 'inAppPurchase': {'data': {'type': 'inAppPurchases', 'id': iap['id']}},
                                 'baseTerritory': {'data': {'type': 'territories', 'id': 'USA'}},
                                 'manualPrices': {'data': [{'type': 'inAppPurchasePrices', 'id': '${price1}'}]}}},
                    'included': [{'type': 'inAppPurchasePrices', 'id': '${price1}',
                                  'attributes': {'startDate': None},
                                  'relationships': {'inAppPurchasePricePoint':
                                      {'data': {'type': 'inAppPurchasePricePoints', 'id': pp['id']}}}}]})
                print(' ', pid, 'set USA price', price, '->', s)
        s, d = call('GET', f"/v2/inAppPurchases/{iap['id']}/inAppPurchaseAvailability")
        if s >= 300 or not d.get('data'):
            s, d = call('POST', '/v1/inAppPurchaseAvailabilities', {'data': {
                'type': 'inAppPurchaseAvailabilities',
                'attributes': {'availableInNewTerritories': True},
                'relationships': {
                    'inAppPurchase': {'data': {'type': 'inAppPurchases', 'id': iap['id']}},
                    'availableTerritories': {'data': [{'type': 'territories', 'id': t} for t in territories]}}}})
            print(' ', pid, 'set availability', len(territories), '->', s)
        s, d = call('GET', f"/v2/inAppPurchases/{iap['id']}/appStoreReviewScreenshot")
        print(' ', pid, 'REVIEWSCREENSHOT', s, (d.get('data') or {}).get('id'))
        if s >= 300 or not d.get('data'):
            upload_iap_review_screenshot(iap['id'], pid)

    # Group localizations for all locales (name Pro).
    have_gloc = {l['attributes']['locale'] for l in
                 getall(f"/v1/subscriptionGroups/{group['id']}/subscriptionGroupLocalizations")}
    for locale in LOC:
        if locale in have_gloc:
            continue
        s, d = call('POST', '/v1/subscriptionGroupLocalizations', {'data': {
            'type': 'subscriptionGroupLocalizations',
            'attributes': {'name': 'Pro', 'locale': locale},
            'relationships': {'subscriptionGroup': {'data': {'type': 'subscriptionGroups', 'id': group['id']}}}}})
        print(' grouploc', locale, s)
    for idx, pid in enumerate(ORDER):
        (ensure_sub if pid in SUB_IDS else ensure_iap)(pid, idx * 2)

    print('--- AFTER ---')
    subs.clear(); iaps.clear()
    for g in getall(f"/v1/apps/{app['id']}/subscriptionGroups"):
        for sub in getall(f"/v1/subscriptionGroups/{g['id']}/subscriptions"):
            subs[sub['attributes']['productId']] = (g, sub)
            print('SUB', sub['attributes']['productId'], sub['attributes'].get('state'))
    for iap in getall(f"/v1/apps/{app['id']}/inAppPurchasesV2"):
        iaps[iap['attributes']['productId']] = iap
        print('IAP', iap['attributes']['productId'], iap['attributes'].get('state'))
    for pid in ORDER:
        (inspect_sub if pid in SUB_IDS else inspect_iap)(pid)
    return 0

if __name__ == '__main__':
    sys.exit(main())
