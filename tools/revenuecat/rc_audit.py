#!/usr/bin/env python3
import json,os,urllib.error,urllib.request,hashlib
API="https://api.revenuecat.com/v2"
def call(path):
 req=urllib.request.Request(API+path,headers={"Authorization":"Bearer "+os.environ["REVENUECAT_DEV_KEY"],"Accept":"application/json"})
 try:
  with urllib.request.urlopen(req,timeout=60) as r:return r.status,json.loads(r.read() or b"{}")
 except urllib.error.HTTPError as e:
  raw=e.read().decode("utf-8","replace")
  try:return e.code,json.loads(raw)
  except Exception:return e.code,{"raw":raw[:300]}
def list_all(path):
 items,url=[],path+("&" if "?" in path else "?")+"limit=100"
 while url:
  st,data=call(url if url.startswith("/v2") else url)
  if st>=300:print("GET",url,"->",st,json.dumps(data)[:300]);break
  items+=data.get("items",[]);nxt=data.get("next_page")
  url=nxt.replace("/v2","",1) if nxt else None
 return items
def h(v):return hashlib.sha256(v.encode()).hexdigest()[:12] if v else None
ci={"android":h(os.environ.get("RC_ANDROID_KEY","")),"ios":h(os.environ.get("RC_IOS_KEY",""))}
print("CI_KEY_HASHES",ci)
st,data=call("/projects?limit=100");print("PROJECTS",st,len(data.get("items",[])))
for p in data.get("items",[]):
 name=(p.get("name") or "")
 apps=list_all(f"/projects/{p['id']}/apps")
 idents=[((a.get("app_store") or {}).get("bundle_id") or (a.get("play_store") or {}).get("package_name") or "") for a in apps]
 print("ALLPROJECT",p["id"],repr(name),idents)
 if not ("photo" in name.lower() or "pdf" in name.lower() or "scan" in name.lower() or "com.roidnet.photo.pdf.scan" in idents):continue
 print("\nPROJECT",p["id"],repr(name),"apps",len(apps))
 for a in apps:
  ident=((a.get("app_store") or {}).get("bundle_id") or (a.get("play_store") or {}).get("package_name") or "")
  flags={}
  for sec in ("app_store","play_store"):
   for k,v in (a.get(sec) or {}).items():
    if k.endswith("_configured"):flags[f"{sec}.{k}"]=v
  key=a.get("public_api_key") or a.get("api_key") or ""
  print("  APPKEYS",sorted(a.keys()))
  for suffix in ("public_api_keys","api_keys"):
   st,dd=call(f"/projects/{p['id']}/apps/{a['id']}/{suffix}")
   items=dd.get("items",[]) if isinstance(dd,dict) else []
   print("  KEYS",suffix,st,[(x.get("environment"),h(x.get("key") or x.get("public_api_key") or ""),(x.get("key") or "")[:5]) for x in items],json.dumps(dd)[:200] if st>=300 else "")
  print(" APP",a["id"],a.get("type"),repr(a.get("name")),ident,"key_hash",h(key),"key_prefix",key[:5] if key else None,flags)
 prods=list_all(f"/projects/{p['id']}/products")
 print(" PRODUCTS",len(prods),sorted(x.get("store_identifier","") for x in prods))
 ents=list_all(f"/projects/{p['id']}/entitlements");offs=list_all(f"/projects/{p['id']}/offerings")
 print(" ENTITLEMENTS",[e.get("lookup_key") for e in ents],"OFFERINGS",[(o.get("lookup_key"),o.get("is_current")) for o in offs])
 for path in [f"/projects/{p['id']}/customers",f"/projects/{p['id']}/metrics/overview"]:
  st,d=call(path+"?limit=5" if "customers" in path else path)
  print(" ",path,"->",st,("items="+str(len(d.get("items",[]))) if isinstance(d,dict) else ""),json.dumps(d)[:400] if st>=300 else "")
