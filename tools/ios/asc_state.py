#!/usr/bin/env python3
"""Read-only ASC state: app, versions, localizations, screenshots, placements,
review detail, availability, products, prices, age rating. Never writes."""
import os,sys,time,json
import jwt,requests
API='https://api.appstoreconnect.apple.com'
BUNDLE=os.environ.get('BUNDLE_ID','com.roidnet.photo.pdf.scan')
def token():
    now=int(time.time())
    return jwt.encode({'iss':os.environ['ASC_ISSUER_ID'],'iat':now,'exp':now+900,'aud':'appstoreconnect-v1'},os.environ['ASC_KEY_P8'],algorithm='ES256',headers={'kid':os.environ['ASC_KEY_ID'],'typ':'JWT'})
def call(method,path,**params):
    r=requests.request(method,API+path,headers={'Authorization':'Bearer '+token()},params=params or None,timeout=60)
    d=r.json() if r.content else {}
    print(method,path,'->',r.status_code)
    if r.status_code>=300: print(json.dumps(d)[:1000])
    return r.status_code,d
def getall(path,**params):
    out,url,first=[],path,True
    while url:
        if first: _,d=call('GET',url,**params); first=False
        else: d=requests.get(url,headers={'Authorization':'Bearer '+token()},timeout=60).json()
        out+=d.get('data',[]); url=(d.get('links') or {}).get('next')
    return out
apps=getall('/v1/apps',**{'filter[bundleId]':BUNDLE})
if not apps: print('APP NOT FOUND',BUNDLE); sys.exit(1)
app=apps[0]; print('APP',app['id'],app['attributes'])
for info in getall(f"/v1/apps/{app['id']}/appInfos"):
    print('APPINFO',info['id'],info['attributes'])
    for loc in getall(f"/v1/appInfos/{info['id']}/appInfoLocalizations"):
        print(' APPINFO_LOC',loc['attributes'])
    st,d=call('GET',f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
    print(' AGE_RATING',st,(d.get('data') or {}).get('attributes'))
for ver in getall(f"/v1/apps/{app['id']}/appStoreVersions",**{'filter[platform]':'IOS','limit':20}):
    a=ver['attributes']; print('VERSION',a.get('versionString'),a.get('appStoreState'),a.get('appVersionState'),'releaseType=',a.get('releaseType'),'copyright=',a.get('copyright'),'id=',ver['id'])
    st,bd=call('GET',f"/v1/appStoreVersions/{ver['id']}/build")
    print(' BUILD',(bd.get('data') or {}).get('id'),((bd.get('data') or {}).get('attributes') or {}))
    st,rd=call('GET',f"/v1/appStoreVersions/{ver['id']}/appStoreReviewDetail")
    ra=(rd.get('data') or {}).get('attributes') or {}
    print(' REVIEW_DETAIL',st,{k:ra.get(k) for k in ('contactFirstName','contactLastName','contactEmail','contactPhone','demoAccountRequired')},'notes_len=',len(ra.get('notes') or ''))
    print(' REVIEW_NOTES_BEGIN'); print(ra.get('notes')); print(' REVIEW_NOTES_END')
    for loc in getall(f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations",**{'limit':50}):
        la=loc['attributes']
        desc=la.get('description') or ''
        print(' LOC',la.get('locale'),'name_desc_len=',len(desc),'has_terms_link=','app-terms' in desc,'has_privacy_link=','app-privacy' in desc,'support=',la.get('supportUrl'),'marketing=',la.get('marketingUrl'),'keywords=',la.get('keywords'),'promo_len=',len(la.get('promotionalText') or ''))
        for sset in getall(f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets",**{'limit':50}):
            shots=getall(f"/v1/appScreenshotSets/{sset['id']}/appScreenshots",**{'limit':50})
            states={}
            for sh in shots:
                stt=(sh['attributes'].get('assetDeliveryState') or {}).get('state'); states[stt]=states.get(stt,0)+1
            print('  SCREENSHOT_SET',la.get('locale'),sset['attributes'].get('screenshotDisplayType'),'count=',len(shots),states,[(sh['attributes'].get('fileName'),(sh['attributes'].get('imageAsset') or {}).get('width'),(sh['attributes'].get('imageAsset') or {}).get('height')) for sh in shots[:2]])
        pls=getall(f"/v1/appStoreVersionLocalizations/{loc['id']}/placements",**{'limit':50})
        print('  PLACEMENTS',la.get('locale'),[(p['attributes'].get('placementType'),p['attributes'].get('placementGroup')) for p in pls])
st,d=call('GET',f"/v2/appAvailabilities/{app['id']}")
print('APP_AVAILABILITY',st,(d.get('data') or {}).get('id'),(d.get('data') or {}).get('attributes'))
if (d.get('data') or {}).get('id'):
    tas=getall(f"/v2/appAvailabilities/{d['data']['id']}/territoryAvailabilities",**{'limit':200})
    print(' TERRITORIES total=',len(tas),'available=',sum(1 for t in tas if t['attributes'].get('available')))
for g in getall(f"/v1/apps/{app['id']}/subscriptionGroups"):
    print('SUBGROUP',g['id'],g['attributes'])
    for loc in getall(f"/v1/subscriptionGroups/{g['id']}/subscriptionGroupLocalizations"):
        print(' GROUPLOC',loc['attributes'])
    for sub in getall(f"/v1/subscriptionGroups/{g['id']}/subscriptions"):
        a=sub['attributes']; print('SUB',a.get('productId'),a.get('state'),a.get('subscriptionPeriod'),'level=',a.get('groupLevel'))
        for loc in getall(f"/v1/subscriptions/{sub['id']}/subscriptionLocalizations"):
            print('  LOC',loc['attributes'].get('locale'),loc['attributes'].get('name'),'|',loc['attributes'].get('description'))
        st,d=call('GET',f"/v1/subscriptions/{sub['id']}/prices",include='subscriptionPricePoint,territory',limit=200)
        inc={i['id']:i for i in d.get('included',[])}; usa=None
        for pr in d.get('data',[]):
            if (pr.get('relationships',{}).get('territory',{}).get('data') or {}).get('id')=='USA':
                usa=(inc.get((pr.get('relationships',{}).get('subscriptionPricePoint',{}).get('data') or {}).get('id'),{}).get('attributes') or {}).get('customerPrice')
        print('  PRICES territories=',len(d.get('data',[])),'USA=',usa)
for iap in getall(f"/v1/apps/{app['id']}/inAppPurchasesV2"):
    a=iap['attributes']; print('IAP',a.get('productId'),a.get('state'),a.get('inAppPurchaseType'))
    for loc in getall(f"/v2/inAppPurchases/{iap['id']}/inAppPurchaseLocalizations"):
        print('  LOC',loc['attributes'].get('locale'),loc['attributes'].get('name'),'|',loc['attributes'].get('description'))
    st,d=call('GET',f"/v2/inAppPurchases/{iap['id']}/iapPriceSchedule",include='baseTerritory,manualPrices')
    print('  PRICE_SCHEDULE',st,(d.get('data') or {}).get('id'),[i['type'] for i in d.get('included',[])])
for rs in getall(f"/v1/apps/{app['id']}/reviewSubmissions",**{'filter[platform]':'IOS','limit':20}):
    print('REVIEW_SUBMISSION',rs['id'],rs['attributes'])
print('DONE inspect')
