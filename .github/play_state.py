#!/usr/bin/env python3
"""Read-only Play state: details, listings, images, tracks, bundles, products+prices."""
import json,sys
from google.oauth2 import service_account
from google.auth.transport.requests import AuthorizedSession
pkg=sys.argv[1] if len(sys.argv)>1 else 'com.roidnet.photo.pdf.scan'
c=service_account.Credentials.from_service_account_file('play-sa.json',scopes=['https://www.googleapis.com/auth/androidpublisher'])
s=AuthorizedSession(c)
B=f'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{pkg}'
def money(p):
    if not p: return None
    return f"{int(p.get('units','0'))+p.get('nanos',0)/1e9:.2f} {p.get('currencyCode')}"
e=s.post(B+'/edits',json={}); print('EDIT',e.status_code, e.text[:500] if not e.ok else '')
if e.ok:
    eid=e.json()['id']
    d=s.get(f'{B}/edits/{eid}/details'); print('DETAILS',d.status_code,json.dumps(d.json())[:800] if d.ok else d.text[:500])
    lst=s.get(f'{B}/edits/{eid}/listings'); print('LISTINGS',lst.status_code)
    for item in lst.json().get('listings',[]) if lst.ok else []:
        print('LISTING',item.get('language'),'title=',repr(item.get('title')),'short_len=',len(item.get('shortDescription') or ''),'full_len=',len(item.get('fullDescription') or ''))
        fd=item.get('fullDescription') or ''
        print('FOOTER_EXACT',item.get('language'),'terms=',"Terms of Use (EULA): https://roidnet.com/links/app-terms.html" in fd,'privacy=',"Privacy Policy: https://roidnet.com/links/app-privacy.html" in fd)
        for t in ('icon','featureGraphic','phoneScreenshots','sevenInchScreenshots','tenInchScreenshots'):
            r=s.get(f'{B}/edits/{eid}/listings/{item.get("language")}/{t}')
            print(' IMAGE',item.get('language'),t,r.status_code,'count=',len(r.json().get('images',[])) if r.ok else r.text[:200])
    t=s.get(f'{B}/edits/{eid}/tracks'); print('TRACKS',t.status_code)
    for tr in t.json().get('tracks',[]) if t.ok else []:
        print('TRACK',tr['track'],[(r.get('status'),r.get('versionCodes'),r.get('name')) for r in tr.get('releases',[])])
        for r in tr.get('releases',[]):
            for n in r.get('releaseNotes',[]): print('RELEASE_NOTE',tr['track'],n.get('language'),repr(n.get('text')))
    b=s.get(f'{B}/edits/{eid}/bundles'); print('BUNDLES',b.status_code,[x.get('versionCode') for x in b.json().get('bundles',[])] if b.ok else b.text[:300])
    v=s.post(f'{B}/edits/{eid}:validate'); print('VALIDATE',v.status_code,v.text[:1500])
    s.delete(B+f'/edits/{eid}')
r=s.get(B+'/subscriptions'); print('SUBS',r.status_code, r.text[:500] if not r.ok else '')
for x in (r.json().get('subscriptions',[]) if r.ok and r.content else []):
    print('SUB',x['productId'],'listings=',[(l.get('languageCode'),l.get('title')) for l in x.get('listings',[])])
    for bp in x.get('basePlans',[]):
        rc={c2['regionCode']:money(c2.get('price')) for c2 in bp.get('regionalConfigs',[]) if c2['regionCode'] in ('US','ES','TR')}
        print(' BASEPLAN',bp['basePlanId'],bp.get('state'),bp.get('autoRenewingBasePlanType') or bp.get('prepaidBasePlanType'),'regions=',len(bp.get('regionalConfigs',[])),rc,'otherUSD=',money((bp.get('otherRegionsConfig') or {}).get('usdPrice')))
r=s.get(B+'/oneTimeProducts'); print('OTPS',r.status_code, r.text[:500] if not r.ok else '')
for x in (r.json().get('oneTimeProducts',[]) if r.ok and r.content else []):
    print('OTP',x['productId'],'listings=',[(l.get('languageCode'),l.get('title')) for l in x.get('listings',[])])
    for po in x.get('purchaseOptions',[]):
        rc={c2['regionCode']:money(c2.get('price')) for c2 in po.get('regionalPricingAndAvailabilityConfigs',[]) if c2['regionCode'] in ('US','ES','TR')}
        print(' PURCHASE_OPTION',po.get('purchaseOptionId'),po.get('state'),'regions=',len(po.get('regionalPricingAndAvailabilityConfigs',[])),rc,'newUSD=',money((po.get('newRegionsConfig') or {}).get('usdPrice')))
