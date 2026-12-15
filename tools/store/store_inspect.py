#!/usr/bin/env python3
"""Read-only store inspection: Play details/prices + Apple links/prices.

No writes. Credentials from CI secrets via env only; values never printed.
"""
import json
import os
import sys
import time

import jwt
import requests
from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account

PKG = os.environ.get("PACKAGE_NAME", "com.roidnet.photo.pdf.scan")
BUNDLE = os.environ.get("BUNDLE_ID", "com.roidnet.photo.pdf.scan")
PRODUCTS = ["pro_weekly", "pro_monthly", "pro_yearly", "pro_lifetime"]


def money(p):
    if not p:
        return None
    v = int(p.get("units", "0")) + p.get("nanos", 0) / 1e9
    return f"{v:.2f} {p.get('currencyCode')}"


def play():
    creds = service_account.Credentials.from_service_account_info(
        json.loads(os.environ["PLAY_SA_JSON"]),
        scopes=["https://www.googleapis.com/auth/androidpublisher"])
    s = AuthorizedSession(creds)
    base = ("https://androidpublisher.googleapis.com/androidpublisher/v3"
            f"/applications/{PKG}")
    e = s.post(base + "/edits", json={})
    print("PLAY edit", e.status_code)
    if e.ok:
        eid = e.json()["id"]
        d = s.get(f"{base}/edits/{eid}/details")
        print("PLAY details", d.status_code,
              json.dumps(d.json())[:600] if d.ok else d.text[:300])
        s.delete(f"{base}/edits/{eid}")
    for name in PRODUCTS:
        pid = f"{PKG}.{name}"
        r = s.get(f"{base}/subscriptions/{pid}")
        if r.ok:
            sub = r.json()
            for bp in sub.get("basePlans", []):
                regs = {rc["regionCode"]: money(rc.get("price"))
                        for rc in bp.get("regionalConfigs", [])
                        if rc["regionCode"] in ("US", "TR")}
                other = bp.get("otherRegionsConfig") or {}
                print("PLAY sub", name, bp["basePlanId"], bp.get("state"),
                      regs, "otherUSD", money(other.get("usdPrice")),
                      "regions", len(bp.get("regionalConfigs", [])))
            continue
        r = s.get(f"{base}/oneTimeProducts/{pid}")
        if r.ok:
            otp = r.json()
            for po in otp.get("purchaseOptions", []):
                regs = {rc["regionCode"]: money(rc.get("price"))
                        for rc in po.get("regionalPricingAndAvailabilityConfigs", [])
                        if rc["regionCode"] in ("US", "TR")}
                new = po.get("newRegionsConfig") or {}
                print("PLAY otp", name, po.get("purchaseOptionId"),
                      po.get("state"), regs, "newUSD",
                      money(new.get("usdPrice")),
                      "regions", len(po.get("regionalPricingAndAvailabilityConfigs", [])))
        else:
            print("PLAY product missing", name, r.status_code)


def asc_token():
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900,
         "aud": "appstoreconnect-v1"},
        os.environ["ASC_KEY_P8"], algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


ASC = "https://api.appstoreconnect.apple.com"


def asc_get(path, **params):
    r = requests.get(ASC + path, params=params or None,
                     headers={"Authorization": "Bearer " + asc_token()},
                     timeout=60)
    return r.status_code, (r.json() if r.text else {})


def asc_all(path, **params):
    out, url, p = [], path, dict(params, limit=200)
    while url:
        s, d = asc_get(url, **p)
        if s >= 300:
            print("ASC GET", url, s)
            break
        out += d.get("data", [])
        nxt = (d.get("links") or {}).get("next")
        url = nxt.replace(ASC, "") if nxt else None
        p = {}
    return out


def apple():
    apps = asc_all("/v1/apps", **{"filter[bundleId]": BUNDLE})
    if not apps:
        print("APPLE app not found")
        return
    app = apps[0]
    print("APPLE app", app["id"], app["attributes"].get("name"))
    for info in asc_all(f"/v1/apps/{app['id']}/appInfos"):
        for loc in asc_all(f"/v1/appInfos/{info['id']}/appInfoLocalizations"):
            a = loc["attributes"]
            print("APPLE appInfoLoc", a.get("locale"),
                  "privacyPolicyUrl=", a.get("privacyPolicyUrl"))
    for ver in asc_all(f"/v1/apps/{app['id']}/appStoreVersions"):
        print("APPLE version", ver["attributes"].get("versionString"),
              ver["attributes"].get("appStoreState"))
        for loc in asc_all(f"/v1/appStoreVersions/{ver['id']}"
                           "/appStoreVersionLocalizations"):
            a = loc["attributes"]
            print("APPLE versionLoc", a.get("locale"),
                  "supportUrl=", a.get("supportUrl"),
                  "marketingUrl=", a.get("marketingUrl"))
    subs = {}
    for g in asc_all(f"/v1/apps/{app['id']}/subscriptionGroups"):
        for sub in asc_all(f"/v1/subscriptionGroups/{g['id']}/subscriptions"):
            subs[sub["attributes"]["productId"]] = sub
    iaps = {i["attributes"]["productId"]: i
            for i in asc_all(f"/v1/apps/{app['id']}/inAppPurchasesV2")}
    for name in PRODUCTS:
        pid = f"{BUNDLE}.{name}"
        if pid in subs:
            sub = subs[pid]
            prices, total, url = {}, 0, f"/v1/subscriptions/{sub['id']}/prices"
            params = {"include": "subscriptionPricePoint,territory",
                      "limit": 200}
            while url:
                s, d = asc_get(url, **params)
                params = {}
                inc = {i["id"]: i for i in d.get("included", [])}
                total += len(d.get("data", []))
                for pr in d.get("data", []):
                    rel = pr.get("relationships", {})
                    pp = inc.get(rel.get("subscriptionPricePoint", {})
                                 .get("data", {}).get("id"), {})
                    ter = rel.get("territory", {}).get("data", {}).get("id")
                    if ter in ("USA", "TUR"):
                        prices.setdefault(ter, []).append(
                            (pr["attributes"].get("startDate"),
                             pp.get("attributes", {}).get("customerPrice")))
                nxt = (d.get("links") or {}).get("next")
                url = nxt.replace(ASC, "") if nxt else None
            print("APPLE sub", name, sub["attributes"].get("state"),
                  prices, "priceEntries", total)
        elif pid in iaps:
            iap = iaps[pid]
            s, d = asc_get(f"/v2/inAppPurchases/{iap['id']}/iapPriceSchedule",
                           include="baseTerritory,manualPrices")
            if s >= 300:
                print("APPLE iap schedule error", name, s,
                      json.dumps(d)[:400])
                s, d = asc_get(
                    f"/v2/inAppPurchases/{iap['id']}/iapPriceSchedule")
            inc = {i["id"]: i for i in d.get("included", [])}
            manual = []
            for item in d.get("included", []):
                if item["type"] == "inAppPurchasePrices":
                    pp_id = (item.get("relationships", {})
                             .get("inAppPurchasePricePoint", {})
                             .get("data", {}).get("id"))
                    print("APPLE iap manual item", name,
                          json.dumps(item)[:500])
                    pp = inc.get(pp_id, {})
                    if not pp and pp_id:
                        ps, pd = asc_get(
                            f"/v1/inAppPurchasePricePoints/{pp_id}")
                        pp = pd.get("data", {})
                    manual.append((pp.get("attributes", {})
                                   .get("customerPrice"),
                                   item["attributes"].get("startDate")))
            base = (d.get("data", {}).get("relationships", {})
                    .get("baseTerritory", {}).get("data", {}).get("id"))
            print("APPLE iap", name, iap["attributes"].get("state"),
                  "scheduleStatus", s, "baseTerritory", base,
                  "manualPrices", manual,
                  "includedTypes", [i["type"] for i in d.get("included", [])])
        else:
            print("APPLE product missing", name)


if __name__ == "__main__":
    play()
    apple()
    print("OK")
