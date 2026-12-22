#!/usr/bin/env python3
"""Withdraw the waiting review submission and resubmit with a fixed build.

Muhammad approved (2026-12-18): build 7 under review carries an empty
PrivacyInfo collected-data list while the published App Privacy answers
declare nine types. Build 8 (already uploaded and VALID, PrivacyInfo
verified inside the .ipa by ios-build) replaces it.

Order is fail-closed: the new build must be VALID before anything is
cancelled; the old submission is cancelled and awaited to COMPLETE; the
new build is attached; ONE new submission carries the version, the six
canonical pro_ products and the subscription group; MANUAL release and
175/175 availability are read back. Idempotent: if the version already
waits for review on the target build, nothing is touched.
"""
import os, sys, time, json
import jwt, requests

MODE = sys.argv[1] if len(sys.argv) > 1 else 'inspect'
VERSION = sys.argv[2] if len(sys.argv) > 2 else '1.0.3'
TARGET_BUILD = sys.argv[3] if len(sys.argv) > 3 else '8'
API = 'https://api.appstoreconnect.apple.com'
BUNDLE = os.environ['BUNDLE_ID']
CANONICAL = ['pro_weekly', 'pro_monthly', 'pro_yearly',
             'pro_yearly_discount', 'pro_lifetime', 'pro_lifetime_discount']
SUBMITTABLE = ('READY_TO_SUBMIT', 'PREPARE_FOR_SUBMISSION',
               'DEVELOPER_REJECTED', 'REJECTED', 'WAITING_FOR_REVIEW')


def token():
    now = int(time.time())
    return jwt.encode({'iss': os.environ['ASC_ISSUER_ID'], 'iat': now,
                       'exp': now + 900, 'aud': 'appstoreconnect-v1'},
                      os.environ['ASC_KEY_P8'], algorithm='ES256',
                      headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


def call(method, path, body=None, **params):
    h = {'Authorization': 'Bearer ' + token()}
    if body is not None:
        h['Content-Type'] = 'application/json'
    r = requests.request(method, API + path, headers=h, params=params, json=body)
    d = r.json() if r.content else {}
    print(method, path, '->', r.status_code)
    if r.status_code >= 300:
        print(json.dumps(d)[:6000])
    return r.status_code, d


def getall(path, **params):
    out, url, first = [], path, True
    while url:
        if first:
            _, d = call('GET', url, **params); first = False
        else:
            d = requests.get(url, headers={'Authorization': 'Bearer ' + token()}).json()
        out += d.get('data', [])
        url = (d.get('links') or {}).get('next')
    return out


app = getall('/v1/apps', **{'filter[bundleId]': BUNDLE})[0]['id']
print('APP', app)
ver = None
for v in getall(f'/v1/apps/{app}/appStoreVersions',
                **{'filter[platform]': 'IOS', 'limit': 20}):
    print('VERSION', v['attributes'].get('versionString'),
          v['attributes'].get('appStoreState'),
          'releaseType=', v['attributes'].get('releaseType'),
          'copyright=', v['attributes'].get('copyright'))
    if v['attributes'].get('versionString') == VERSION:
        ver = v
assert ver, 'version not found'
state = ver['attributes'].get('appStoreState')

_, bd = call('GET', f"/v1/appStoreVersions/{ver['id']}/build")
bdata = bd.get('data') or {}
attached = (bdata.get('attributes') or {}).get('version')
print('BUILD attached', attached, (bdata.get('attributes') or {}).get('processingState'))

subs = getall(f'/v1/apps/{app}/reviewSubmissions',
              **{'filter[platform]': 'IOS', 'limit': 20})
for rs in subs:
    print('REVIEW_SUBMISSION', rs['id'], rs['attributes'])
    for it in getall(f"/v1/reviewSubmissions/{rs['id']}/items", **{'limit': 50}):
        print(' ITEM', it['id'], {k: (v.get('data') or {}).get('id')
                                  for k, v in (it.get('relationships') or {}).items()})

# Target build must already be uploaded and VALID.
target = None
for b in getall('/v1/builds', **{'filter[app]': app, 'limit': 100,
                                 'sort': '-uploadedDate'}):
    if b['attributes'].get('version') != TARGET_BUILD:
        continue
    pre = call('GET', f"/v1/builds/{b['id']}/preReleaseVersion")[1].get('data') or {}
    if (pre.get('attributes') or {}).get('version') == VERSION:
        target = b
        print('TARGET_BUILD', TARGET_BUILD, b['id'],
              b['attributes'].get('processingState'))
        break
print('TARGET_BUILD_FOUND', bool(target),
      target['attributes'].get('processingState') if target else None)

if state == 'WAITING_FOR_REVIEW' and attached == TARGET_BUILD:
    print('ALREADY_RESUBMITTED version waits on target build; nothing to do')
    sys.exit(0)
if MODE != 'cancel_resubmit':
    sys.exit(0)
assert state in ('WAITING_FOR_REVIEW', 'DEVELOPER_REJECTED',
                 'PREPARE_FOR_SUBMISSION', 'REJECTED'), \
    f'unexpected state {state}; not withdrawing blindly'
assert target and target['attributes'].get('processingState') == 'VALID', \
    'target build not VALID; refusing to cancel the waiting submission'

# 1) Cancel the waiting submission and await COMPLETE (async).
for rs in subs:
    if rs['attributes'].get('state') in ('WAITING_FOR_REVIEW', 'READY_FOR_REVIEW',
                                         'UNRESOLVED_ISSUES'):
        st, d = call('PATCH', f"/v1/reviewSubmissions/{rs['id']}", {'data': {
            'type': 'reviewSubmissions', 'id': rs['id'],
            'attributes': {'canceled': True}}})
        print('CANCEL', rs['id'], st, (d.get('data') or {}).get('attributes'))
        for _ in range(60):
            _, d = call('GET', f"/v1/reviewSubmissions/{rs['id']}")
            s = (d.get('data') or {}).get('attributes', {}).get('state')
            print(' CANCEL_STATE', s)
            if s == 'COMPLETE':
                break
            time.sleep(15)
        assert s == 'COMPLETE', 'cancellation did not complete'

# 2) Attach target build, MANUAL, encryption declaration.
st, d = call('PATCH', f"/v1/appStoreVersions/{ver['id']}/relationships/build",
             {'data': {'type': 'builds', 'id': target['id']}})
print('ATTACH build', TARGET_BUILD, st)
assert st < 300
st, d = call('PATCH', f"/v1/builds/{target['id']}", {'data': {
    'type': 'builds', 'id': target['id'],
    'attributes': {'usesNonExemptEncryption': False}}})
print('USES_NON_EXEMPT_ENCRYPTION false', st)
st, d = call('PATCH', f"/v1/appStoreVersions/{ver['id']}", {'data': {
    'type': 'appStoreVersions', 'id': ver['id'],
    'attributes': {'releaseType': 'AFTER_APPROVAL'}}})
print('RELEASE_TYPE MANUAL', st, (d.get('data') or {}).get('attributes'))

# 3) Review notes + terms/privacy + availability read-back before submit.
_, rd = call('GET', f"/v1/appStoreVersions/{ver['id']}/appStoreReviewDetail")
notes = ((rd.get('data') or {}).get('attributes') or {}).get('notes') or ''
print('REVIEW_NOTES_LEN', len(notes))
assert len(notes) > 1000, 'review notes missing/short'
for loc in getall(f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations",
                  **{'limit': 50}):
    desc = loc['attributes'].get('description') or ''
    ok = ('Terms of Use (EULA)' in desc
          and 'https://roidnet.com/links/app-terms.html' in desc
          and 'https://roidnet.com/links/app-privacy.html' in desc)
    print('LOCALE', loc['attributes'].get('locale'), 'terms_privacy_ok=', ok)
    assert ok
terr = getall(f'/v2/appAvailabilities/{app}/territoryAvailabilities',
              **{'limit': 200})
avail = sum(1 for t in terr if t['attributes'].get('available'))
print('TERRITORIES total=', len(terr), 'available=', avail)
assert avail == 175

# 4) Collect exactly: version + six canonical products + group.
items = [('appStoreVersion', 'appStoreVersions', ver['id'], VERSION)]
found = []
for iap in getall(f'/v1/apps/{app}/inAppPurchasesV2'):
    pid = iap['attributes']['productId']
    short = pid[len(BUNDLE) + 1:] if pid.startswith(BUNDLE + '.') else pid
    print('IAP', pid, iap['attributes'].get('state'))
    if short not in CANONICAL:
        print(' SKIP non-canonical IAP', pid); continue
    for iv in getall(f"/v2/inAppPurchases/{iap['id']}/versions"):
        print(' IAPVERSION', iv['id'], iv['attributes'].get('state'))
        if iv['attributes'].get('state') in SUBMITTABLE:
            items.append(('inAppPurchaseVersion', 'inAppPurchaseVersions',
                          iv['id'], short)); found.append(short)
for g in getall(f'/v1/apps/{app}/subscriptionGroups'):
    for gv in getall(f"/v1/subscriptionGroups/{g['id']}/versions"):
        print('GROUPVERSION', gv['id'], gv['attributes'].get('state'))
        if gv['attributes'].get('state') in SUBMITTABLE:
            items.append(('subscriptionGroupVersion',
                          'subscriptionGroupVersions', gv['id'], 'group'))
    for sub in getall(f"/v1/subscriptionGroups/{g['id']}/subscriptions"):
        pid = sub['attributes']['productId']
        short = pid[len(BUNDLE) + 1:] if pid.startswith(BUNDLE + '.') else pid
        print('SUB', pid, sub['attributes'].get('state'))
        if short not in CANONICAL:
            print(' SKIP non-canonical SUB', pid); continue
        for sv in getall(f"/v1/subscriptions/{sub['id']}/versions"):
            print(' SUBVERSION', sv['id'], sv['attributes'].get('state'))
            if sv['attributes'].get('state') in SUBMITTABLE:
                items.append(('subscriptionVersion', 'subscriptionVersions',
                              sv['id'], short)); found.append(short)
print('ITEMS', [(i[0], i[3]) for i in items])
print('PRODUCTS_FOUND', sorted(found))
assert sorted(found) == sorted(CANONICAL), 'canonical six not all submittable'
assert len(items) == 8, f'expected 8 items, got {len(items)}'

# 5) One submission, submit, read back.
st, d = call('POST', '/v1/reviewSubmissions', {'data': {
    'type': 'reviewSubmissions', 'attributes': {'platform': 'IOS'},
    'relationships': {'app': {'data': {'type': 'apps', 'id': app}}}}})
assert st < 300
rs_id = d['data']['id']
print('CREATED reviewSubmission', rs_id)
failed = 0
for rel, typ, rid, label in items:
    st, _ = call('POST', '/v1/reviewSubmissionItems', {'data': {
        'type': 'reviewSubmissionItems',
        'relationships': {
            'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': rs_id}},
            rel: {'data': {'type': typ, 'id': rid}}}}})
    print('ADD ITEM', rel, label, st)
    failed += 1 if st >= 300 else 0
assert not failed, 'item add failed'
st, d = call('PATCH', f'/v1/reviewSubmissions/{rs_id}', {'data': {
    'type': 'reviewSubmissions', 'id': rs_id,
    'attributes': {'submitted': True}}})
print('SUBMITTED', st, (d.get('data') or {}).get('attributes'))
assert st < 300
time.sleep(10)
_, d = call('GET', f'/v1/reviewSubmissions/{rs_id}')
print('FINAL reviewSubmission', rs_id, (d.get('data') or {}).get('attributes'))
for v in getall(f'/v1/apps/{app}/appStoreVersions',
                **{'filter[platform]': 'IOS', 'limit': 20}):
    if v['attributes'].get('versionString') == VERSION:
        print('VERSION AFTER', VERSION, v['attributes'].get('appStoreState'),
              'releaseType=', v['attributes'].get('releaseType'))
_, bd = call('GET', f"/v1/appStoreVersions/{ver['id']}/build")
print('BUILD AFTER', ((bd.get('data') or {}).get('attributes') or {}).get('version'))
for iap in getall(f'/v1/apps/{app}/inAppPurchasesV2'):
    print('IAP AFTER', iap['attributes']['productId'], iap['attributes'].get('state'))
for g in getall(f'/v1/apps/{app}/subscriptionGroups'):
    for sub in getall(f"/v1/subscriptionGroups/{g['id']}/subscriptions"):
        print('SUB AFTER', sub['attributes']['productId'],
              sub['attributes'].get('state'))
print('DONE resubmit')
