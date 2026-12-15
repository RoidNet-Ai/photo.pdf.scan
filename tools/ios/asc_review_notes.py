#!/usr/bin/env python3
"""Read/apply App Review Notes (appStoreReviewDetail) for a version.

Standing rule (Muhammad, 2026-12-13): always proactively fill App Review
Notes with purpose, audience, how to access features/paid content, external
services, regional differences, and what each IAP/subscription unlocks, so
Apple does not request video/explanation under Guideline 2.1.

Modes: inspect | apply. Notes text lives in docs/store/review_notes.txt.
Never withdraws or resubmits; prints Apple errors verbatim.
"""
import os, sys, time, json
import jwt, requests

MODE = sys.argv[1] if len(sys.argv) > 1 else 'inspect'
VERSION = sys.argv[2] if len(sys.argv) > 2 else '1.0'
API = 'https://api.appstoreconnect.apple.com'
BUNDLE = os.environ['BUNDLE_ID']
CONTACT_EMAIL = 'info@roidnet.com'
CONTACT_PHONE = '+905510185488'
CONTACT_FIRST = 'Muhammad'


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
            _, d = call('GET', url, **params)
            first = False
        else:
            d = requests.get(url, headers={'Authorization': 'Bearer ' + token()}).json()
        out += d.get('data', [])
        url = (d.get('links') or {}).get('next')
    return out


notes = open('docs/store/review_notes.txt', encoding='utf-8').read().strip()
print('NOTES_CHARS', len(notes))

app = getall('/v1/apps', **{'filter[bundleId]': BUNDLE})[0]['id']
print('APP', app)
ver = None
for v in getall(f'/v1/apps/{app}/appStoreVersions',
                **{'filter[platform]': 'IOS', 'limit': 20}):
    a = v['attributes']
    print('VERSION', a.get('versionString'), a.get('appStoreState'), v['id'])
    if a.get('versionString') == VERSION:
        ver = v
if not ver:
    print('BLOCKER version not found')
    sys.exit(1)
state_before = ver['attributes'].get('appStoreState')

st, d = call('GET', f"/v1/appStoreVersions/{ver['id']}/appStoreReviewDetail")
detail = d.get('data') or {}
attrs = detail.get('attributes') or {}
print('REVIEW_DETAIL_ID', detail.get('id'))
for k in ('contactFirstName', 'contactLastName', 'contactEmail',
          'contactPhone', 'demoAccountName', 'demoAccountRequired'):
    print('DETAIL', k, '=', attrs.get(k))
print('DETAIL notes =', repr(attrs.get('notes'))[:2000])

if MODE == 'apply':
    want = {'notes': notes,
            'contactFirstName': attrs.get('contactFirstName') or CONTACT_FIRST,
            'contactEmail': CONTACT_EMAIL,
            'contactPhone': CONTACT_PHONE,
            'demoAccountRequired': False}
    if attrs.get('contactLastName'):
        want['contactLastName'] = attrs['contactLastName']
    if detail.get('id'):
        body = {'data': {'type': 'appStoreReviewDetails',
                         'id': detail['id'], 'attributes': want}}
        st, d = call('PATCH', f"/v1/appStoreReviewDetails/{detail['id']}", body)
    else:
        body = {'data': {'type': 'appStoreReviewDetails', 'attributes': want,
                         'relationships': {'appStoreVersion': {
                             'data': {'type': 'appStoreVersions',
                                      'id': ver['id']}}}}}
        st, d = call('POST', '/v1/appStoreReviewDetails', body)
    if st >= 300:
        print('BLOCKER apply rejected by Apple (verbatim above)')
        sys.exit(1)

# Read-back verification (both modes).
st, d = call('GET', f"/v1/appStoreVersions/{ver['id']}/appStoreReviewDetail")
detail = d.get('data') or {}
attrs = detail.get('attributes') or {}
print('VERIFY_DETAIL_ID', detail.get('id'))
for k in ('contactFirstName', 'contactLastName', 'contactEmail',
          'contactPhone', 'demoAccountRequired'):
    print('VERIFY', k, '=', attrs.get(k))
live_notes = (attrs.get('notes') or '').strip()
print('VERIFY notes_match =', live_notes == notes, 'live_chars =', len(live_notes))
print('VERIFY_NOTES_BEGIN')
print(live_notes)
print('VERIFY_NOTES_END')

st, d = call('GET', f"/v1/appStoreVersions/{ver['id']}")
a = (d.get('data') or {}).get('attributes') or {}
print('VERIFY_VERSION', a.get('versionString'), a.get('appStoreState'),
      'state_before =', state_before)

if MODE == 'apply' and live_notes != notes:
    print('BLOCKER notes read-back does not match')
    sys.exit(1)
print('DONE', MODE)
