#!/usr/bin/env python3
"""Clean duplicate/extra products for photo.pdf.scan, safely.

Canonical set (code lib/iap_config.dart + RevenueCat offerings):
  Play (plain):  pro_weekly pro_monthly pro_yearly pro_yearly_discount
                 pro_lifetime pro_lifetime_discount
  Apple (prefixed): com.roidnet.photo.pdf.scan.pro_* (same six suffixes)
Duplicates/extras handled here:
  Play prefixed ACTIVE copies (weekly/monthly/yearly/lifetime) -> deactivate
    base plans / purchase option (stops new purchases; canonical untouched).
  Apple legacy photo_pdf_scan_lifetime READY_TO_SUBMIT, never submitted ->
    delete via ASC API if Apple allows; log verbatim if refused.
  RevenueCat legacy photo_pdf_scan_lifetime (detached from entitlement and
    offerings) -> archive if the API allows; log verbatim if refused.
Guards: canonical Play six must be ACTIVE before any deactivation; Apple
legacy is only deleted while READY_TO_SUBMIT; RC legacy only archived while
attached to no entitlement/offering. Modes: inspect | apply. Idempotent.
Never touches prices, canonical products, versions or submissions.
"""
import json, os, sys, time, urllib.error, urllib.request

MODE = sys.argv[1] if len(sys.argv) > 1 else "inspect"
PKG = "com.roidnet.photo.pdf.scan"
CANON = ["pro_weekly", "pro_monthly", "pro_yearly", "pro_yearly_discount",
         "pro_lifetime", "pro_lifetime_discount"]
DUP_PLAY = [f"{PKG}.pro_weekly", f"{PKG}.pro_monthly",
            f"{PKG}.pro_yearly", f"{PKG}.pro_lifetime"]
LEGACY = "photo_pdf_scan_lifetime"
FAIL = []

# ---------- Google Play ----------
def play():
    from google.oauth2 import service_account
    from google.auth.transport.requests import AuthorizedSession
    open("play-sa.json", "w").write(os.environ["PLAY_SA_JSON"])
    creds = service_account.Credentials.from_service_account_file(
        "play-sa.json",
        scopes=["https://www.googleapis.com/auth/androidpublisher"])
    s = AuthorizedSession(creds)
    B = f"https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PKG}"

    def state():
        subs, otps = {}, {}
        r = s.get(B + "/subscriptions"); print("PLAY SUBS", r.status_code)
        for x in (r.json().get("subscriptions", []) if r.ok else []):
            subs[x["productId"]] = x
            for bp in x.get("basePlans", []):
                print(" SUB", x["productId"], bp["basePlanId"], bp.get("state"))
        r = s.get(B + "/oneTimeProducts"); print("PLAY OTPS", r.status_code)
        for x in (r.json().get("oneTimeProducts", []) if r.ok else []):
            otps[x["productId"]] = x
            for po in x.get("purchaseOptions", []):
                print(" OTP", x["productId"], po.get("purchaseOptionId"), po.get("state"))
        return subs, otps

    subs, otps = state()
    canon_ok = True
    for pid in CANON[:4]:
        bps = subs.get(pid, {}).get("basePlans", [])
        if not bps or any(bp.get("state") != "ACTIVE" for bp in bps):
            canon_ok = False; print("GUARD canonical sub not ACTIVE:", pid)
    for pid in CANON[4:]:
        pos = otps.get(pid, {}).get("purchaseOptions", [])
        if not pos or any(po.get("state") != "ACTIVE" for po in pos):
            canon_ok = False; print("GUARD canonical otp not ACTIVE:", pid)
    print("PLAY canonical_ok", canon_ok)
    if MODE != "apply":
        return
    if not canon_ok:
        FAIL.append("play canonical guard"); return
    for pid in DUP_PLAY[:3]:
        for bp in subs.get(pid, {}).get("basePlans", []):
            if bp.get("state") == "ACTIVE":
                r = s.post(f"{B}/subscriptions/{pid}/basePlans/{bp['basePlanId']}:deactivate",
                           json={})
                print("DEACTIVATE", pid, bp["basePlanId"], "->", r.status_code,
                      "" if r.ok else r.text[:400])
                if not r.ok: FAIL.append(f"deactivate {pid} {r.status_code}")
    for po in otps.get(DUP_PLAY[3], {}).get("purchaseOptions", []):
        if po.get("state") == "ACTIVE":
            r = s.post(f"{B}/oneTimeProducts/{DUP_PLAY[3]}/purchaseOptions:batchUpdateStates",
                       json={"requests": [{"deactivatePurchaseOptionRequest": {
                           "packageName": PKG, "productId": DUP_PLAY[3],
                           "purchaseOptionId": po["purchaseOptionId"]}}]})
            print("DEACTIVATE", DUP_PLAY[3], po["purchaseOptionId"], "->",
                  r.status_code, "" if r.ok else r.text[:400])
            if not r.ok: FAIL.append(f"deactivate otp {r.status_code}")
    print("PLAY after:")
    state()

# ---------- Apple ----------
def apple():
    import jwt, requests
    API = "https://api.appstoreconnect.apple.com"
    now = int(time.time())
    tok = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now,
                      "exp": now + 900, "aud": "appstoreconnect-v1"},
                     os.environ["ASC_KEY_P8"], algorithm="ES256",
                     headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
    H = {"Authorization": f"Bearer {tok}", "Content-Type": "application/json"}

    def call(method, path, body=None):
        r = requests.request(method, API + path, headers=H, json=body, timeout=60)
        try: data = r.json() if r.content else {}
        except Exception: data = {"raw": r.text[:400]}
        return r.status_code, data

    def getall(path):
        items, url = [], path + "?limit=200"
        while url:
            st, d = call("GET", url)
            if st >= 300:
                print("GET", url, "->", st, json.dumps(d)[:400]); break
            items += d.get("data", [])
            url = (d.get("links") or {}).get("next")
            if url: url = url.replace(API, "")
        return items

    st, d = call("GET", f"/v1/apps?filter[bundleId]={PKG}")
    app = d["data"][0]; print("APPLE app", app["id"])
    subs = []
    for g in getall(f"/v1/apps/{app['id']}/subscriptionGroups"):
        subs += getall(f"/v1/subscriptionGroups/{g['id']}/subscriptions")
    for x in subs:
        a = x["attributes"]; print(" SUB", a.get("productId"), a.get("state"))
    iaps = getall(f"/v1/apps/{app['id']}/inAppPurchasesV2")
    legacy = None
    for x in iaps:
        a = x["attributes"]; print(" IAP", a.get("productId"), a.get("state"), x["id"])
        if a.get("productId") == LEGACY: legacy = x
    # confirm legacy is in no review submission
    in_sub = False
    for rs in getall(f"/v1/apps/{app['id']}/reviewSubmissions"):
        for it in getall(f"/v1/reviewSubmissions/{rs['id']}/items"):
            rel = (it.get("relationships") or {})
            for k, v in rel.items():
                data = (v or {}).get("data") or {}
                if legacy and data.get("id") == legacy["id"]:
                    in_sub = True
                    print("LEGACY in submission", rs["id"], rs["attributes"].get("state"))
    print("APPLE legacy_in_submission", in_sub)
    if MODE != "apply" or not legacy:
        return
    if legacy["attributes"].get("state") != "READY_TO_SUBMIT" or in_sub:
        print("GUARD legacy not deletable: state",
              legacy["attributes"].get("state"), "in_sub", in_sub)
        FAIL.append("apple legacy guard"); return
    st, d = call("DELETE", f"/v2/inAppPurchases/{legacy['id']}")
    print("DELETE legacy IAP ->", st, "" if st < 300 else json.dumps(d)[:600])
    if st >= 300: FAIL.append(f"apple delete legacy {st}")
    iaps = getall(f"/v1/apps/{app['id']}/inAppPurchasesV2")
    print("APPLE iaps after:",
          [(x["attributes"].get("productId"), x["attributes"].get("state")) for x in iaps])

# ---------- RevenueCat ----------
def rc():
    API = "https://api.revenuecat.com/v2"
    def call(method, path, body=None):
        req = urllib.request.Request(
            API + path, method=method,
            data=json.dumps(body).encode() if body is not None else None,
            headers={"Authorization": "Bearer " + os.environ["REVENUECAT_DEV_KEY"],
                     "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                raw = resp.read().decode()
                return resp.status, (json.loads(raw) if raw else {})
        except urllib.error.HTTPError as e:
            raw = e.read().decode(errors="replace")
            try: return e.code, json.loads(raw)
            except Exception: return e.code, {"raw": raw[:400]}

    def list_all(path):
        items, url = [], path + "?limit=100"
        while url:
            st, d = call("GET", url)
            if st >= 300:
                print("GET", url, "->", st, json.dumps(d)[:300]); break
            items += d.get("items", [])
            nxt = d.get("next_page")
            url = nxt.replace("/v2", "", 1) if nxt else None
        return items

    proj = None
    for p in list_all("/projects"):
        for a in list_all(f"/projects/{p['id']}/apps"):
            ident = ((a.get("app_store") or {}).get("bundle_id")
                     or (a.get("play_store") or {}).get("package_name") or "")
            if ident == PKG: proj = p["id"]
    print("RC project", proj)
    if not proj:
        FAIL.append("rc project not found"); return
    products = list_all(f"/projects/{proj}/products")
    legacy = None
    for p in products:
        print(" PRODUCT", p.get("store_identifier"), p.get("state"), p["id"])
        if p.get("store_identifier") == LEGACY: legacy = p
    attached = set()
    for e in list_all(f"/projects/{proj}/entitlements"):
        for x in list_all(f"/projects/{proj}/entitlements/{e['id']}/products"):
            attached.add(x.get("id") or x.get("product_id"))
    for o in list_all(f"/projects/{proj}/offerings"):
        for pkg in list_all(f"/projects/{proj}/offerings/{o['id']}/packages"):
            for x in list_all(f"/projects/{proj}/packages/{pkg['id']}/products"):
                attached.add(x.get("product_id") or x.get("id")
                             or (x.get("product") or {}).get("id"))
    print("RC legacy attached", bool(legacy and legacy["id"] in attached))
    if MODE != "apply" or not legacy:
        return
    if legacy["id"] in attached:
        print("GUARD rc legacy attached; not archiving")
        FAIL.append("rc legacy attached"); return
    if legacy.get("state") == "archived":
        print("RC legacy already archived"); return
    st, d = call("POST", f"/projects/{proj}/products/{legacy['id']}",
                 {"state": "archived"})
    print("ARCHIVE rc legacy (update state) ->", st,
          "" if st < 300 else json.dumps(d)[:400])
    if st >= 300:
        st, d = call("POST", f"/projects/{proj}/products/{legacy['id']}/archive", {})
        print("ARCHIVE rc legacy (archive endpoint) ->", st,
              "" if st < 300 else json.dumps(d)[:400])
    if st >= 300: FAIL.append(f"rc archive legacy {st}")
    products = list_all(f"/projects/{proj}/products")
    print("RC products after:",
          [(p.get("store_identifier"), p.get("state")) for p in products])

play(); apple(); rc()
print("FAILURES", FAIL)
sys.exit(1 if FAIL else 0)
