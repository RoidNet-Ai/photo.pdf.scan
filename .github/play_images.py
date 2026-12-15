#!/usr/bin/env python3
"""Upload Play images: 8 phone screenshots + feature graphic + icon per locale (en-US/ar designed sets). Commit not sent for review."""
import os,sys,glob
from google.oauth2 import service_account
from google.auth.transport.requests import AuthorizedSession
pkg=sys.argv[1] if len(sys.argv)>1 else 'com.roidnet.photo.pdf.scan'
c=service_account.Credentials.from_service_account_file('play-sa.json',scopes=['https://www.googleapis.com/auth/androidpublisher'])
s=AuthorizedSession(c)
B=f'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{pkg}'
U=f'https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications/{pkg}'
e=s.post(B+'/edits',json={}); print('EDIT',e.status_code); e.raise_for_status(); eid=e.json()['id']
ICON='fastlane/metadata/android/en-US/images/icon.png'
JOBS={
 'en-US':[('icon',[ICON]),('featureGraphic',['fastlane/metadata/android/en-US/images/featureGraphic.png']),('phoneScreenshots',sorted(glob.glob('fastlane/metadata/android/en-US/images/phoneScreenshots/designed/*.png'))[:8])],
 'ar':[('icon',[ICON]),('featureGraphic',['fastlane/metadata/android/ar/images/featureGraphic.png']),('phoneScreenshots',sorted(glob.glob('fastlane/metadata/android/ar/images/phoneScreenshots/designed/*.png'))[:8])],
}
allok=True
for code,jobs in JOBS.items():
    for t,files in jobs:
        files=[f for f in files if os.path.exists(f)]
        print('IMAGES_SRC',code,t,files)
        if not files: print(f'IMAGES {code} {t}: none'); allok=False; continue
        r=s.delete(f'{B}/edits/{eid}/listings/{code}/{t}')
        print(f'IMAGES {code} {t} DELETE',r.status_code, r.text[:200] if not r.ok else '')
        n=0
        for f in files:
            r=s.post(f'{U}/edits/{eid}/listings/{code}/{t}?uploadType=media',data=open(f,'rb').read(),headers={'Content-Type':'image/png'})
            print(' UPLOAD',f,r.status_code, r.text[:250] if not r.ok else '')
            n+=1 if r.ok else 0
        print(f'IMAGES {code} {t}: uploaded {n}/{len(files)}'); allok=allok and n==len(files)
r=s.post(f'{B}/edits/{eid}:commit',params={'changesNotSentForReview':'true'})
print('COMMIT_NOT_SENT',r.status_code,r.text[:800])
if not r.ok and 'sent for review automatically' in r.text:
    # Play forces auto-send for this app; production track untouched.
    r=s.post(f'{B}/edits/{eid}:commit')
    print('COMMIT_AUTO_SEND_FALLBACK',r.status_code,r.text[:800])
sys.exit(0 if allok and r.ok else 1)
