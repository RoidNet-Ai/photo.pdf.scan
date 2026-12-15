#!/usr/bin/env python3
"""Upload AAB and create the Play production release, sending for review.
Owner explicitly ordered submission 2026-12-15. API only."""
import glob, os, sys
from google.oauth2 import service_account
from google.auth.transport.requests import AuthorizedSession
PKG = 'com.roidnet.photo.pdf.scan'
CODE = int(sys.argv[1]); NAME = sys.argv[2]
c = service_account.Credentials.from_service_account_file(
    'play-sa.json', scopes=['https://www.googleapis.com/auth/androidpublisher'])
s = AuthorizedSession(c)
B = f'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PKG}'
e = s.post(B + '/edits', json={}); print('EDIT', e.status_code, e.text[:200] if not e.ok else '')
eid = e.json()['id']
aab = sorted(glob.glob('aab/*.aab'))[0]
print('AAB', aab, os.path.getsize(aab))
with open(aab, 'rb') as fh:
    r = s.post(f'https://androidpublisher.googleapis.com/upload/androidpublisher/v3'
               f'/applications/{PKG}/edits/{eid}/bundles',
               params={'uploadType': 'media'}, data=fh,
               headers={'Content-Type': 'application/octet-stream'})
print('BUNDLE UPLOAD', r.status_code, r.text[:500])
if not r.ok:
    # Bundle may already be uploaded from a previous edit; reuse it.
    bl = s.get(f'{B}/edits/{eid}/bundles')
    codes = [b.get('versionCode') for b in bl.json().get('bundles', [])]
    print('BUNDLES in edit', codes)
    if CODE not in codes:
        sys.exit(1)
notes = []
for lang, path in (('en-US', 'fastlane/metadata/android/en-US/changelogs/default.txt'),
                   ('ar', 'fastlane/metadata/android/ar/changelogs/default.txt'),
):
    if os.path.exists(path):
        notes.append({'language': lang, 'text': open(path).read().strip()[:500]})
body = {'track': 'production', 'releases': [{
    'name': NAME, 'versionCodes': [str(CODE)], 'status': 'draft',  # draft app: Play rejects completed (run 48994815437)
    'releaseNotes': notes}]}
r = s.put(f'{B}/edits/{eid}/tracks/production', json=body)
print('TRACK production PUT', r.status_code, r.text[:800])
if not r.ok:
    sys.exit(1)
v = s.post(f'{B}/edits/{eid}:validate')
print('VALIDATE', v.status_code, v.text[:1500])
r = s.post(f'{B}/edits/{eid}:commit',
           params={'changesNotSentForReview': 'false'})
print('COMMIT (send for review)', r.status_code, r.text[:1000])
if not r.ok and 'must not be set' in r.text:
    # Play already sends changes automatically for this app.
    e2 = s.post(B + '/edits', json={}); eid2 = e2.json()['id']
    t2 = s.get(f'{B}/edits/{eid2}/tracks/production')
    rel2 = (t2.json().get('releases') if t2.ok else None) or body['releases']
    s.put(f'{B}/edits/{eid2}/tracks/production',
          json={'track': 'production', 'releases': rel2})
    r = s.post(f'{B}/edits/{eid2}:commit')
    print('COMMIT_NO_PARAM (auto-send)', r.status_code, r.text[:1000])
if not r.ok:
    sys.exit(1)
e = s.post(B + '/edits', json={}); eid = e.json()['id']
t = s.get(f'{B}/edits/{eid}/tracks')
for tr in t.json().get('tracks', []):
    print('TRACK', tr['track'],
          [(x.get('status'), x.get('versionCodes'), x.get('name'))
           for x in tr.get('releases', [])])
s.delete(f'{B}/edits/{eid}')
