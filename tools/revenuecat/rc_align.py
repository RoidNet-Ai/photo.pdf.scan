#!/usr/bin/env python3
"""Inspect or align RevenueCat for photo.pdf.scan.
Project is discovered by searching projects for the bundle/package
(RC_PROJECT_ID env may pin it); never hardcoded.
Modes: inspect | apply. Apply: push store credentials from CI secrets
(flags only printed), create missing products both platforms
(pro_weekly/monthly/yearly subscriptions, pro_lifetime non-consumable),
attach all to entitlement pro, ensure offering default packages
$rc_weekly/$rc_monthly/$rc_yearly/$rc_lifetime carry both platform
products. Never submits anything."""
import json,os,sys,urllib.error,urllib.request
API="https://api.revenuecat.com/v2"
PROJECT=os.environ.get("RC_PROJECT_ID","")
BUNDLE=os.environ.get("BUNDLE_ID","com.roidnet.photo.pdf.scan")
PACKAGE=os.environ.get("PACKAGE_NAME","com.roidnet.photo.pdf.scan")
MODE=sys.argv[1] if len(sys.argv)>1 else "inspect"
SUFFIXES=["pro_weekly","pro_monthly","pro_yearly","pro_lifetime","pro_yearly_discount","pro_lifetime_discount"]
TYPES={"pro_weekly":"subscription","pro_monthly":"subscription","pro_yearly":"subscription","pro_lifetime":"non_consumable","pro_yearly_discount":"subscription","pro_lifetime_discount":"non_consumable"}
PACKAGES={"pro_weekly":"$rc_weekly","pro_monthly":"$rc_monthly","pro_yearly":"$rc_yearly","pro_lifetime":"$rc_lifetime"}
DISCOUNT_PACKAGES={"pro_yearly_discount":"yearly_discount","pro_lifetime_discount":"lifetime_discount"}
FAILURES=[]
def call(method,path,body=None):
    url=path if path.startswith("http") else API+path
    data=json.dumps(body).encode() if body is not None else None
    req=urllib.request.Request(url,data=data,method=method,headers={"Authorization":"Bearer "+os.environ["REVENUECAT_DEV_KEY"],"Content-Type":"application/json","Accept":"application/json"})
    try:
        with urllib.request.urlopen(req,timeout=60) as resp:
            raw=resp.read().decode("utf-8","replace")
            return resp.status,(json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw=e.read().decode("utf-8","replace")
        try: parsed=json.loads(raw)
        except Exception: parsed={"raw":raw[:500]}
        return e.code,parsed
def list_all(path):
    items,url=[],path+("&" if "?" in path else "?")+"limit=100"
    while url:
        status,data=call("GET",url)
        if status>=300:
            print("GET",url,"->",status,json.dumps(data)[:500]); FAILURES.append(f"GET {path} {status}"); break
        items+=data.get("items",[])
        nxt=data.get("next_page"); url=("https://api.revenuecat.com"+nxt) if nxt else None
    return items
def flag_summary(app):
    out={}
    for section in ("app_store","play_store"):
        sub=app.get(section) or {}
        for k,v in sub.items():
            if k.endswith("_configured"): out[f"{section}.{k}"]=v
            if "vendor" in k: out[f"{section}.{k}_present"]=bool(v)
    return out
def discover_project():
    global PROJECT
    if PROJECT:
        print("RC_PROJECT pinned",PROJECT); return True
    st,data=call("GET","/projects?limit=100")
    print("KEY_PROJECTS",st,len(data.get("items",[])) if st<300 else json.dumps(data)[:500])
    if st>=300:
        FAILURES.append(f"list projects {st}"); return False
    matches=[]
    for p in data.get("items",[]):
        apps=list_all(f"/projects/{p['id']}/apps")
        for a in apps:
            ident=((a.get("app_store") or {}).get("bundle_id") or (a.get("play_store") or {}).get("package_name") or "")
            if ident in (BUNDLE,PACKAGE):
                matches.append((p["id"],p.get("name"),a.get("type"),ident))
    print("RC_PROJECT_MATCHES",matches)
    if not matches:
        FAILURES.append("no RC project contains bundle/package"); return False
    PROJECT=matches[0][0]
    print("RC_PROJECT discovered",PROJECT)
    return True
def state():
    apps=list_all(f"/projects/{PROJECT}/apps")
    products=list_all(f"/projects/{PROJECT}/products")
    entitlements=list_all(f"/projects/{PROJECT}/entitlements")
    offerings=list_all(f"/projects/{PROJECT}/offerings")
    app_type={a["id"]:a.get("type") for a in apps}
    prod_by_id={p["id"]:p for p in products}
    print("APPS")
    for a in apps:
        ident=((a.get("app_store") or {}).get("bundle_id") or (a.get("play_store") or {}).get("package_name") or "")
        print(" ",a["id"],a.get("type"),a.get("name"),ident,json.dumps(flag_summary(a)))
    print("PRODUCTS",len(products))
    for p in sorted(products,key=lambda x:(str(app_type.get(x.get("app_id"))),x.get("store_identifier",""))):
        print(" ",app_type.get(p.get("app_id")),p.get("store_identifier"),p.get("type"),p.get("state"),p["id"])
    print("ENTITLEMENTS")
    for e in entitlements:
        attached=list_all(f"/projects/{PROJECT}/entitlements/{e['id']}/products")
        ids=[x.get("id") or x.get("product_id") for x in attached]
        print(" ",e.get("lookup_key"),e["id"],"products:",sorted(f"{app_type.get(prod_by_id[i].get('app_id'))}:{prod_by_id[i].get('store_identifier')}" for i in ids if i in prod_by_id))
    print("OFFERINGS")
    offering_packages={}
    for o in offerings:
        pkgs=list_all(f"/projects/{PROJECT}/offerings/{o['id']}/packages")
        offering_packages[o.get("lookup_key")]=(o,pkgs)
        print(" ",o.get("lookup_key"),o["id"],"current=",o.get("is_current"))
        for pkg in pkgs:
            attached=list_all(f"/projects/{PROJECT}/packages/{pkg['id']}/products")
            desc=[]
            for x in attached:
                pid=(x.get("product_id") or x.get("id") or (x.get("product") or {}).get("id"))
                p=prod_by_id.get(pid,{})
                desc.append(f"{app_type.get(p.get('app_id'))}:{p.get('store_identifier')}[{x.get('eligibility_criteria')}]")
            print("    pkg",pkg.get("lookup_key"),pkg["id"],sorted(desc))
    return apps,products,entitlements,offerings,offering_packages
def normalize_pem(value):
    v=(value or "").strip().strip('"').strip("'").replace("\\n","\n").strip()
    if "BEGIN" not in v:
        body="".join(v.split()); lines=[body[i:i+64] for i in range(0,len(body),64)]
        v="-----BEGIN PRIVATE KEY-----\n"+"\n".join(lines)+"\n-----END PRIVATE KEY-----"
    return v+"\n"
def write(label,method,path,body):
    status,data=call(method,path,body)
    print(label,"->",status)
    if status>=300:
        print("  ERROR",json.dumps(data)[:600]); FAILURES.append(f"{label} {status}")
    return status,data
def suffix_of(store_id):
    for suf in sorted(SUFFIXES,key=len,reverse=True):
        if store_id==suf or store_id.endswith("."+suf) or store_id.startswith(suf+":") or ("."+suf+":") in store_id:
            return suf
    return None
def apply(apps,products,entitlements,offering_packages):
    ios=next((a for a in apps if a.get("type")=="app_store" and (a.get("app_store") or {}).get("bundle_id")==BUNDLE),None)
    play=next((a for a in apps if a.get("type")=="play_store" and (a.get("play_store") or {}).get("package_name")==PACKAGE),None)
    print("ios_app",ios and ios["id"],"play_app",play and play["id"])
    if not ios:
        status,data=write("create iOS app","POST",f"/projects/{PROJECT}/apps",{"name":"Photo to PDF & Compress","type":"app_store","app_store":{"bundle_id":BUNDLE}})
        if status<300 and data.get("id"): ios=data
    if not play:
        status,data=write("create Play app","POST",f"/projects/{PROJECT}/apps",{"name":"Photo to PDF & Compress","type":"play_store","play_store":{"package_name":PACKAGE}})
        if status<300 and data.get("id"): play=data
    if not ios: FAILURES.append("ios app missing"); return
    present={k:bool(os.environ.get(k)) for k in ("ASC_KEY_P8","ASC_KEY_ID","ASC_ISSUER_ID","ASC_SUBSCRIPTION_KEY_P8","ASC_SUBSCRIPTION_KEY_ID","ASC_SUBSCRIPTION_ISSUER_ID","GOOGLE_PLAY_SERVICE_ACCOUNT_JSON","ASC_VENDOR_NUMBER","REVENUECAT_DEV_KEY")}
    print("secret presence (names only):",json.dumps(present))
    flags=flag_summary(ios)
    app_store={"bundle_id":BUNDLE}
    if present["ASC_KEY_P8"]:
        app_store["app_store_connect_api_key"]=normalize_pem(os.environ["ASC_KEY_P8"])
        app_store["app_store_connect_api_key_id"]=os.environ["ASC_KEY_ID"]
        app_store["app_store_connect_api_key_issuer"]=os.environ["ASC_ISSUER_ID"]
    if present["ASC_SUBSCRIPTION_KEY_P8"]:
        app_store["subscription_private_key"]=normalize_pem(os.environ["ASC_SUBSCRIPTION_KEY_P8"])
        app_store["subscription_key_id"]=os.environ["ASC_SUBSCRIPTION_KEY_ID"]
        app_store["subscription_key_issuer"]=os.environ["ASC_SUBSCRIPTION_ISSUER_ID"]
    app_store["app_store_connect_vendor_number"]=os.environ.get("ASC_VENDOR_NUMBER") or "91129713"
    write("update iOS app credentials","POST",f"/projects/{PROJECT}/apps/{ios['id']}",{"app_store":app_store})
    if play:
        pflags=flag_summary(play)
        if any(v for k,v in pflags.items() if "service_account" in k):
            print("Play service account already configured; not rewriting")
        elif present["GOOGLE_PLAY_SERVICE_ACCOUNT_JSON"]:
            write("update Play app service account","POST",f"/projects/{PROJECT}/apps/{play['id']}",{"play_store":{"package_name":PACKAGE,"play_service_account_credentials_json":os.environ["GOOGLE_PLAY_SERVICE_ACCOUNT_JSON"]}})
        else:
            print("Play SA missing and no JSON secret present"); FAILURES.append("play sa missing")
    else:
        print("Play app missing in RC project"); FAILURES.append("play app missing")
    # Products both platforms. Play store_identifier: existing format wins;
    # new Play subs use bare suffix (base plan resolved by RC/Play sync),
    # lifetime bare suffix.
    by_key={(p.get("app_id"),p.get("store_identifier")):p for p in products}
    wanted={}  # (app_id, suffix) -> rc product id
    for suf in SUFFIXES:
        play_id=suf if TYPES[suf]=="non_consumable" else f"{suf}:{suf[4:].replace(chr(95),chr(45))}"
        for app,store_id in ((ios,f"{BUNDLE}.{suf}"),(play,play_id)):
            if not app: continue
            existing=None
            for p in products:
                if p.get("app_id")==app["id"] and suffix_of(p.get("store_identifier",""))==suf:
                    existing=p; break
            if existing:
                wanted[(app["id"],suf)]=existing["id"]
                print("product exists",app.get("type"),existing.get("store_identifier"),existing["id"])
            else:
                status,data=write(f"create product {app.get('type')} {store_id}","POST",f"/projects/{PROJECT}/products",{"store_identifier":store_id,"app_id":app["id"],"type":TYPES[suf],"display_name":suf})
                if status<300 and data.get("id"): wanted[(app["id"],suf)]=data["id"]
    pro=next((e for e in entitlements if e.get("lookup_key")=="pro"),None)
    # Detach the superseded legacy lifetime product (Play DRAFT) so the
    # entitlement and packages carry only the standard pro_* set.
    legacy=[p for p in products if (p.get("store_identifier") or "")=="photo_pdf_scan_lifetime"]
    if pro and legacy:
        write("detach legacy photo_pdf_scan_lifetime from entitlement pro","POST",f"/projects/{PROJECT}/entitlements/{pro['id']}/actions/detach_products",{"product_ids":[p["id"] for p in legacy]})
    if default_legacy:=offering_packages.get("default"):
        _,pkgs0=default_legacy
        for pkg0 in pkgs0:
            attached0=list_all(f"/projects/{PROJECT}/packages/{pkg0['id']}/products")
            legacy_ids=[p["id"] for p in legacy]
            hit=[x for x in attached0 if (x.get("product_id") or x.get("id") or (x.get("product") or {}).get("id")) in legacy_ids]
            if hit:
                write(f"detach legacy from pkg {pkg0.get('lookup_key')}","POST",f"/projects/{PROJECT}/packages/{pkg0['id']}/actions/detach_products",{"product_ids":[(x.get("product") or {}).get("id") or x.get("product_id") or x.get("id") for x in hit]})
    if not pro:
        status,data=write("create entitlement pro","POST",f"/projects/{PROJECT}/entitlements",{"lookup_key":"pro","display_name":"Pro"})
        pro=data if status<300 else None
    if pro and wanted:
        write("attach products to entitlement pro","POST",f"/projects/{PROJECT}/entitlements/{pro['id']}/actions/attach_products",{"product_ids":sorted(set(wanted.values()))})
    # Remove legacy empty $rc_annual package if present.
    _d=offering_packages.get("default")
    if _d:
        _off,_pkgs=_d
        for _pkg in _pkgs:
            if _pkg.get("lookup_key")=="$rc_annual":
                _att=list_all(f"/projects/{PROJECT}/packages/{_pkg['id']}/products")
                if not _att:
                    _st,_d=call("DELETE",f"/projects/{PROJECT}/packages/{_pkg['id']}")
                    print("delete empty $rc_annual package ->",_st,json.dumps(_d)[:300] if _st>=300 else "")
    default=offering_packages.get("default")
    if not default:
        status,data=write("create offering default","POST",f"/projects/{PROJECT}/offerings",{"lookup_key":"default","display_name":"Default","is_current":True})
        if status<300: default=(data,[])
    if default:
        offering,pkgs=default
        by_lookup={p.get("lookup_key"):p for p in pkgs}
        for suf,lookup in PACKAGES.items():
            pkg=by_lookup.get(lookup)
            if not pkg:
                # Reuse a package whose attached products match this suffix.
                status,data=write(f"create package {lookup}","POST",f"/projects/{PROJECT}/offerings/{offering['id']}/packages",{"lookup_key":lookup,"display_name":suf})
                if status<300: pkg=data
            if not pkg: continue
            ids=[wanted[(a["id"],suf)] for a in (ios,play) if a and (a["id"],suf) in wanted]
            if ids:
                write(f"attach {suf} to pkg {lookup}","POST",f"/projects/{PROJECT}/packages/{pkg['id']}/actions/attach_products",{"products":[{"product_id":i,"eligibility_criteria":"all"} for i in ids]})
    # Welcome (discount) offering: yearly/lifetime discount products.
    welcome=offering_packages.get("welcome")
    if not welcome:
        status,data=write("create offering welcome","POST",f"/projects/{PROJECT}/offerings",{"lookup_key":"welcome","display_name":"Welcome discount","is_current":False})
        if status<300: welcome=(data,[])
    if welcome:
        offering,pkgs=welcome
        by_lookup={p.get("lookup_key"):p for p in pkgs}
        for suf,lookup in DISCOUNT_PACKAGES.items():
            pkg=by_lookup.get(lookup)
            if not pkg:
                status,data=write(f"create welcome package {lookup}","POST",f"/projects/{PROJECT}/offerings/{offering['id']}/packages",{"lookup_key":lookup,"display_name":suf})
                if status<300: pkg=data
            if not pkg: continue
            ids=[wanted[(a["id"],suf)] for a in (ios,play) if a and (a["id"],suf) in wanted]
            if ids:
                write(f"attach {suf} to welcome pkg {lookup}","POST",f"/projects/{PROJECT}/packages/{pkg['id']}/actions/attach_products",{"products":[{"product_id":i,"eligibility_criteria":"all"} for i in ids]})
def main():
    if not os.environ.get("REVENUECAT_DEV_KEY"):
        print("REVENUECAT_DEV_KEY secret is empty/missing (org secret not reaching repo?)"); return 1
    print(f"mode={MODE} bundle={BUNDLE} package={PACKAGE}")
    if not discover_project():
        print("FAILURES:",FAILURES); return 1
    print(f"project={PROJECT}")
    print("== BEFORE ==")
    apps,products,entitlements,offerings,offering_packages=state()
    if MODE=="apply":
        print("== APPLY =="); apply(apps,products,entitlements,offering_packages)
        print("== AFTER =="); state()
    if FAILURES:
        print("FAILURES:",FAILURES); return 1
    print("OK"); return 0
if __name__=="__main__": sys.exit(main())
