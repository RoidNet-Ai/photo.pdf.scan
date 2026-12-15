#!/usr/bin/env python3
"""ASC screenshots/localization assets.
Modes: inspect | apply-iphone | apply-ipad | apply-footer | apply-metadata
inspect: screenshot sets per locale (read-only).
apply-iphone: replace each locale iPhone screenshot set with the 10 designed
  images in repo (APP_IPHONE_67 1320x2868 from designed/, APP_IPHONE_61
  1179x2556 from designed-1179x2556/). Preflight-checks all 40 files and
  dimensions before any delete; editable version states only; idempotent
  when a set already holds exactly the designed file names in order.
apply-ipad: if APP_IPAD_PRO_3GEN_129 set missing/short per locale, generate
  2048x2732 framed images from the locale designed iPhone set (en/ar),
  upload up to the designed count (9 in repo).
apply-footer: append labeled Terms of Use (EULA)+Privacy footer to every
  version localization description missing it (EULA rejection lesson).
Never submits for review."""
import os,sys,time,json,glob,hashlib,io
import jwt,requests
MODE=sys.argv[1] if len(sys.argv)>1 else 'inspect'
API='https://api.appstoreconnect.apple.com'
BUNDLE=os.environ.get('BUNDLE_ID','com.roidnet.photo.pdf.scan')
FOOTER="\n\nTerms of Use (EULA): https://roidnet.com/links/app-terms.html\nPrivacy Policy: https://roidnet.com/links/app-privacy.html"
def token():
    now=int(time.time())
    return jwt.encode({'iss':os.environ['ASC_ISSUER_ID'],'iat':now,'exp':now+900,'aud':'appstoreconnect-v1'},os.environ['ASC_KEY_P8'],algorithm='ES256',headers={'kid':os.environ['ASC_KEY_ID'],'typ':'JWT'})
def call(method,path,body=None,**params):
    h={'Authorization':'Bearer '+token()}
    if body is not None: h['Content-Type']='application/json'
    r=requests.request(method,API+path,headers=h,params=params or None,json=body,timeout=120)
    d=r.json() if r.content else {}
    print(method,path,'->',r.status_code,flush=True)
    if r.status_code>=300: print(json.dumps(d)[:1500],flush=True)
    return r.status_code,d
def getall(path,**params):
    out,url,first=[],path,True
    while url:
        if first: _,d=call('GET',url,**params); first=False
        else: d=requests.get(url,headers={'Authorization':'Bearer '+token()},timeout=60).json()
        out+=d.get('data',[]); url=(d.get('links') or {}).get('next')
    return out
def app_version():
    app=getall('/v1/apps',**{'filter[bundleId]':BUNDLE})[0]
    vers=getall(f"/v1/apps/{app['id']}/appStoreVersions",**{'filter[platform]':'IOS','limit':20})
    ver=next((v for v in vers if v['attributes'].get('versionString')=='1.0'),vers[0] if vers else None)
    print('APP',app['id'],'VERSION',ver['attributes'].get('versionString'),ver['attributes'].get('appStoreState'),'releaseType=',ver['attributes'].get('releaseType'))
    return app,ver
def locs(ver):
    return {l['attributes']['locale']:l for l in getall(f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations",**{'limit':50})}
def sets(loc_id):
    out={}
    for s in getall(f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets",**{'limit':50}):
        shots=getall(f"/v1/appScreenshotSets/{s['id']}/appScreenshots",**{'limit':50})
        out[s['attributes'].get('screenshotDisplayType')]=(s,shots)
    return out
def inspect(app,ver):
    for locale,loc in sorted(locs(ver).items()):
        ss=sets(loc['id'])
        print('LOC',locale,{k:(len(v[1]),{ (sh['attributes'].get('assetDeliveryState') or {}).get('state') for sh in v[1]}) for k,v in ss.items()} or 'NO_SETS')
        desc=loc['attributes'].get('description') or ''
        print('FOOTER_EXACT',locale,'terms=',"Terms of Use (EULA): https://roidnet.com/links/app-terms.html" in desc,'privacy=',"Privacy Policy: https://roidnet.com/links/app-privacy.html" in desc,'desc_len=',len(desc))
def upload_shot(set_id,filename,data):
    st,d=call('POST','/v1/appScreenshots',{'data':{'type':'appScreenshots','attributes':{'fileName':filename,'fileSize':len(data)},'relationships':{'appScreenshotSet':{'data':{'type':'appScreenshotSets','id':set_id}}}}})
    if st>=300: return False
    shot=d['data']
    for op in shot['attributes'].get('uploadOperations',[]):
        off,ln=op['offset'],op['length']
        headers={h['name']:h['value'] for h in op.get('requestHeaders',[])}
        r=requests.request(op['method'],op['url'],headers=headers,data=data[off:off+ln],timeout=300)
        print(' chunk',off,ln,'->',r.status_code)
        if r.status_code>=300: print(r.text[:500]); return False
    st,d=call('PATCH',f"/v1/appScreenshots/{shot['id']}",{'data':{'type':'appScreenshots','id':shot['id'],'attributes':{'uploaded':True,'sourceFileChecksum':hashlib.md5(data).hexdigest()}}})
    return st<300
def ensure_set(loc_id,dtype):
    ss=sets(loc_id)
    if dtype in ss: return ss[dtype]
    st,d=call('POST','/v1/appScreenshotSets',{'data':{'type':'appScreenshotSets','attributes':{'screenshotDisplayType':dtype},'relationships':{'appStoreVersionLocalization':{'data':{'type':'appStoreVersionLocalizations','id':loc_id}}}}})
    if st>=300: return None,[]
    return d['data'],[]
def dtype_for(w,h):
    return {(1290,2796):'APP_IPHONE_67',(1320,2868):'APP_IPHONE_67',(1179,2556):'APP_IPHONE_61',(2048,2732):'APP_IPAD_PRO_3GEN_129',(2064,2752):'APP_IPAD_PRO_3GEN_129'}.get((w,h))
def read_meta(folder,name):
    p=f'fastlane/metadata/ios/{folder}/{name}'
    return open(p,encoding='utf-8').read().strip() if os.path.exists(p) else None
IPHONE_SETS=[('APP_IPHONE_67','designed',(1320,2868)),
             ('APP_IPHONE_61','designed-1179x2556',(1179,2556))]
EDITABLE_STATES={'PREPARE_FOR_SUBMISSION','DEVELOPER_REJECTED','REJECTED',
                 'METADATA_REJECTED','INVALID_BINARY'}
def apply_iphone(app,ver):
    from PIL import Image
    state=ver['attributes'].get('appStoreState')
    print('IPHONE version_state=',state)
    if state not in EDITABLE_STATES:
        print('BLOCKER version not editable, screenshots untouched:',state)
        return 1
    plan={}; ok=True
    for locale in ('en-US','ar-SA'):
        for dtype,folder,size in IPHONE_SETS:
            files=[f'fastlane/screenshots/{locale}/{folder}/{i:02d}.png' for i in range(1,11)]
            for f in files:
                if not os.path.exists(f):
                    print('IPHONE_SRC_MISSING',f); ok=False; continue
                with Image.open(f) as im:
                    if im.size!=size:
                        print('IPHONE_SRC_BAD_SIZE',f,im.size,'expected',size); ok=False
            plan[(locale,dtype)]=files
            print('IPHONE_SRC',locale,dtype,len(files),size)
    if not ok:
        print('BLOCKER preflight failed, nothing deleted/uploaded')
        return 1
    L=locs(ver)
    for locale in ('en-US','ar-SA'):
        if locale not in L:
            print('IPHONE missing localization',locale); ok=False; continue
        ss=sets(L[locale]['id'])
        for dtype,folder,size in IPHONE_SETS:
            files=plan[(locale,dtype)]
            expected=[f'{locale}-{dtype}-designed-{os.path.basename(f)}' for f in files]
            sset,shots=ss.get(dtype,(None,[]))
            cur=[sh['attributes'].get('fileName') for sh in shots]
            print('IPHONE',locale,dtype,'existing=',len(shots),cur)
            if cur==expected:
                print('IPHONE_SKIP already designed set',locale,dtype); continue
            if sset is None:
                sset,shots=ensure_set(L[locale]['id'],dtype)
                if sset is None:
                    print('IPHONE set create failed',locale,dtype); ok=False; continue
            deleted=True
            for sh in shots:
                st,d=call('DELETE',f"/v1/appScreenshots/{sh['id']}")
                print(' IPHONE_DELETE',locale,dtype,sh['attributes'].get('fileName'),st)
                if st>=300: deleted=False; ok=False
            if not deleted:
                print('IPHONE delete failed, upload skipped for',locale,dtype); continue
            for f,name in zip(files,expected):
                data=open(f,'rb').read()
                print(' IPHONE_UPLOAD',locale,dtype,f,len(data))
                if not upload_shot(sset['id'],name,data):
                    print('IPHONE upload failed',locale,dtype,f); ok=False; break
    complete=False
    for attempt in range(7):
        complete=True
        L=locs(ver)
        for locale in ('en-US','ar-SA'):
            ss=sets(L[locale]['id']) if locale in L else {}
            for dtype,folder,size in IPHONE_SETS:
                shots=ss.get(dtype,(None,[]))[1]
                states=[(sh['attributes'].get('assetDeliveryState') or {}).get('state') for sh in shots]
                print('IPHONE_VERIFY',locale,dtype,'count=',len(shots),'states=',states)
                if len(shots)!=10 or any(s!='COMPLETE' for s in states):
                    complete=False
        if complete: break
        if attempt<6: time.sleep(15)
    print('IPHONE_DONE ok=',ok,'complete=',complete)
    return 0 if ok and complete else 1
def apply_ipad(app,ver):
    from PIL import Image
    src={'en-US':sorted(glob.glob('fastlane/screenshots/en-US/designed/*.png')),
         'ar-SA':sorted(glob.glob('fastlane/screenshots/ar-SA/designed/*.png')),
}
    # designed dirs also contain header/search; keep numbered only
    for k in src: src[k]=[f for f in src[k] if os.path.basename(f)[0].isdigit()][:10]
    ok=True
    for locale,loc in sorted(locs(ver).items()):
        ss=sets(loc['id']); cur=len(ss.get('APP_IPAD_PRO_3GEN_129',(None,[]))[1])
        files=src.get(locale,[])
        print('IPAD',locale,'existing=',cur,'src=',len(files))
        if cur>=len(files): continue
        if not files: print('BLOCKER no ipad source for',locale); ok=False; continue
        sset,shots=ensure_set(loc['id'],'APP_IPAD_PRO_3GEN_129')
        if sset is None: ok=False; continue
        for f in files[cur:]:
            im=Image.open(f).convert('RGB')
            canvas=Image.new('RGB',(2048,2732),(13,27,42))
            scale=min(1500/im.width,2400/im.height)
            im2=im.resize((int(im.width*scale),int(im.height*scale)))
            canvas.paste(im2,((2048-im2.width)//2,(2732-im2.height)//2))
            buf=io.BytesIO(); canvas.save(buf,format='PNG')
            print(' IPAD_UPLOAD',locale,f,buf.tell())
            ok=upload_shot(sset['id'],'ipad-'+os.path.basename(f),buf.getvalue()) and ok
    inspect(app,ver)
    return 0 if ok else 1
def apply_footer(app,ver):
    ok=True
    for locale,loc in sorted(locs(ver).items()):
        desc=loc['attributes'].get('description') or ''
        print('FOOTER_CHECK',locale,'terms=','app-terms' in desc,'privacy=','app-privacy' in desc,'len=',len(desc))
        if 'app-terms' in desc and 'app-privacy' in desc: continue
        st,d=call('PATCH',f"/v1/appStoreVersionLocalizations/{loc['id']}",{'data':{'type':'appStoreVersionLocalizations','id':loc['id'],'attributes':{'description':desc.rstrip()+FOOTER}}})
        print(' FOOTER_PATCH',locale,st); ok=ok and st<300
    return 0 if ok else 1
def apply_metadata(app,ver):
    ok=True
    st,d=call('PATCH',f"/v1/appStoreVersions/{ver['id']}",{'data':{'type':'appStoreVersions','id':ver['id'],'attributes':{'copyright':'2026 RoidNet'}}})
    print('COPYRIGHT_PATCH',st); ok=ok and st<300
    for locale,folder in (('en-US','en-US'),('ar-SA','ar-SA')):
        L=locs(ver)
        if locale not in L: print('META missing loc',locale); ok=False; continue
        desc=read_meta(folder,'description.txt') or ''
        if 'app-terms' not in desc: desc+=FOOTER
        attrs={'description':desc,'keywords':read_meta(folder,'keywords.txt'),'supportUrl':'https://roidnet.com/','marketingUrl':'https://roidnet.com/'}
        promo=read_meta(folder,'promotional_text.txt')
        if promo: attrs['promotionalText']=promo
        whats=read_meta(folder,'release_notes.txt')
        if whats: attrs['whatsNew']=whats
        st,d=call('PATCH',f"/v1/appStoreVersionLocalizations/{L[locale]['id']}",{'data':{'type':'appStoreVersionLocalizations','id':L[locale]['id'],'attributes':attrs}})
        if st==409 and 'whatsNew' in attrs:
            # First version: whatsNew is not editable until a prior release.
            attrs.pop('whatsNew')
            st,d=call('PATCH',f"/v1/appStoreVersionLocalizations/{L[locale]['id']}",{'data':{'type':'appStoreVersionLocalizations','id':L[locale]['id'],'attributes':attrs}})
            print('META_PATCH_RETRY_NO_WHATSNEW',locale,st)
        print('META_PATCH',locale,st,'desc_len=',len(desc)); ok=ok and st<300
    infos=getall(f"/v1/apps/{app['id']}/appInfos")
    if infos:
        il={l['attributes']['locale']:l for l in getall(f"/v1/appInfos/{infos[0]['id']}/appInfoLocalizations",**{'limit':50})}
        print('APPINFO_LOCALES',sorted(il))
        for locale,folder in (('en-US','en-US'),('ar-SA','ar-SA')):
            attrs={'name':read_meta(folder,'name.txt'),'subtitle':read_meta(folder,'subtitle.txt'),
                   'privacyPolicyUrl':'https://roidnet.com/links/app-privacy.html'}
            if locale in il:
                st,d=call('PATCH',f"/v1/appInfoLocalizations/{il[locale]['id']}",{'data':{'type':'appInfoLocalizations','id':il[locale]['id'],'attributes':attrs}})
                print('APPINFO_PATCH',locale,st); ok=ok and st<300
            else:
                attrs['locale']=locale
                st,d=call('POST','/v1/appInfoLocalizations',{'data':{'type':'appInfoLocalizations','attributes':attrs,'relationships':{'appInfo':{'data':{'type':'appInfos','id':infos[0]['id']}}}}})
                print('APPINFO_CREATE',locale,st); ok=ok and st<300
    return 0 if ok else 1
def main():
    app,ver=app_version()
    inspect(app,ver)
    if MODE=='inspect': return 0
    if MODE=='apply-iphone': return apply_iphone(app,ver)
    if MODE=='apply-ipad': return apply_ipad(app,ver)
    if MODE=='apply-footer': return apply_footer(app,ver)
    if MODE=='apply-metadata': return apply_metadata(app,ver)
    if MODE=='apply-all':
        rc=apply_metadata(app,ver); rc=apply_footer(app,ver) or rc; return rc
    print('unknown mode',MODE); return 2
if __name__=='__main__': sys.exit(main())
