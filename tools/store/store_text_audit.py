#!/usr/bin/env python3
"""Read-only full store-text audit: Play + Apple. No writes (Play edit is
created only to read, then deleted). Secrets from CI env, never printed."""
import json, os, time
import jwt, requests
from google.oauth2 import service_account
import google.auth.transport.requests as gtr

PKG = os.environ["PACKAGE_NAME"]; BUNDLE = os.environ["BUNDLE_ID"]

def play():
    creds = service_account.Credentials.from_service_account_info(
        json.loads(os.environ["PLAY_SA_JSON"]),
        scopes=["https://www.googleapis.com/auth/androidpublisher"])
    creds.refresh(gtr.Request())
    s = requests.Session(); s.headers["Authorization"] = "Bearer " + creds.token
    base = f"https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PKG}"
    r = s.post(base + "/edits"); print("PLAY edit", r.status_code)
    eid = r.json()["id"]
    try:
        d = s.get(f"{base}/edits/{eid}/details")
        print("PLAY_DETAILS", d.status_code, json.dumps(d.json(), ensure_ascii=False))
        l = s.get(f"{base}/edits/{eid}/listings")
        listings = l.json().get("listings", []) if l.status_code == 200 else []
        print("PLAY_LISTINGS", l.status_code, len(listings))
        for x in listings:
            print("PLAY_LISTING", json.dumps(x, ensure_ascii=False))
            for t in ("icon", "featureGraphic", "phoneScreenshots",
                      "sevenInchScreenshots", "tenInchScreenshots"):
                im = s.get(f"{base}/edits/{eid}/listings/{x['language']}/{t}")
                n = len(im.json().get("images", [])) if im.status_code == 200 else im.status_code
                print("PLAY_IMAGES", x["language"], t, n)
        tr = s.get(f"{base}/edits/{eid}/tracks")
        print("PLAY_TRACKS", tr.status_code)
        for t in tr.json().get("tracks", []):
            for rel in t.get("releases", []):
                print("PLAY_RELEASE", t["track"], json.dumps(rel, ensure_ascii=False))
    finally:
        s.delete(f"{base}/edits/{eid}")

def asc_token():
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": int(time.time()),
         "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"},
        os.environ["ASC_KEY_P8"], algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})

def asc(path, **params):
    r = requests.get("https://api.appstoreconnect.apple.com" + path,
                     params=params or None,
                     headers={"Authorization": "Bearer " + asc_token()}, timeout=60)
    print("ASC", path, r.status_code)
    if r.status_code == 429:
        raise SystemExit("ASC 429 rate limit - stop")
    return r.json() if r.status_code == 200 else {}

def asc_all(path, **params):
    out, url, p = [], path, params
    while url:
        d = asc(url, **p); out += d.get("data", [])
        nxt = (d.get("links") or {}).get("next")
        url = nxt.split("appstoreconnect.apple.com")[1] if nxt else None
        p = {}
    return out

def apple():
    apps = asc_all("/v1/apps", **{"filter[bundleId]": BUNDLE, "limit": 5})
    if not apps:
        print("APPLE app not found"); return
    app = apps[0]; aid = app["id"]
    print("APPLE_APP", aid, json.dumps(app["attributes"], ensure_ascii=False))
    for info in asc_all(f"/v1/apps/{aid}/appInfos", limit=10):
        print("APPLE_APPINFO", info["id"], json.dumps(info["attributes"], ensure_ascii=False),
              json.dumps(info.get("relationships", {}), ensure_ascii=False)[:600])
        for loc in asc_all(f"/v1/appInfos/{info['id']}/appInfoLocalizations", limit=50):
            print("APPLE_APPINFO_LOC", json.dumps(loc["attributes"], ensure_ascii=False))
    av = asc(f"/v1/apps/{aid}/appAvailabilityV2")
    rel = ((av.get("data") or {}).get("relationships") or {})
    print("APPLE_AVAILABILITY", json.dumps(av.get("data", {}).get("attributes", {})),
          "territoryAvailabilityLink", bool(rel.get("territoryAvailabilities")))
    tas = asc_all(f"/v2/appAvailabilities/{av['data']['id']}/territoryAvailabilities", limit=200) \
        if av.get("data") else []
    avail = [t for t in tas if t["attributes"].get("available")]
    print("APPLE_TERRITORIES available", len(avail), "of", len(tas))
    for ver in asc_all(f"/v1/apps/{aid}/appStoreVersions", limit=10):
        va = ver["attributes"]
        print("APPLE_VERSION", ver["id"], json.dumps(va, ensure_ascii=False))
        if va.get("platform") != "IOS":
            continue
        rd = asc(f"/v1/appStoreVersions/{ver['id']}/appStoreReviewDetail")
        rda = (rd.get("data") or {}).get("attributes", {})
        print("APPLE_REVIEW_DETAIL", {k: (len(v) if k == "notes" and v else v)
                                      for k, v in rda.items() if k != "demoAccountPassword"})
        print("APPLE_REVIEW_NOTES_TAIL", json.dumps((rda.get("notes") or "")[-700:],
                                                    ensure_ascii=False))
        for loc in asc_all(f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations", limit=50):
            print("APPLE_VER_LOC", loc["id"], json.dumps(loc["attributes"], ensure_ascii=False))
            for ss in asc_all(f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets", limit=50):
                shots = asc_all(f"/v1/appScreenshotSets/{ss['id']}/appScreenshots", limit=50)
                states = [x["attributes"].get("assetDeliveryState", {}).get("state") for x in shots]
                dims = [(x["attributes"].get("imageAsset") or {}).get("width") for x in shots]
                print("APPLE_SHOTS", loc["attributes"].get("locale"),
                      ss["attributes"].get("screenshotDisplayType"), len(shots), states, dims)
            pl = asc(f"/v1/appStoreVersionLocalizations/{loc['id']}/placements",
                     limit=50)
            for p in pl.get("data", []):
                print("APPLE_PLACEMENT", loc["attributes"].get("locale"),
                      json.dumps(p["attributes"], ensure_ascii=False),
                      json.dumps(p.get("relationships", {}), ensure_ascii=False)[:400])

if __name__ == "__main__":
    play(); apple(); print("AUDIT_OK")
