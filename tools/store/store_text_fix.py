#!/usr/bin/env python3
"""Apply store texts from fastlane metadata to Play and/or Apple, then
read back independently. Usage: store_text_fix.py play|apple|both
Play: details contact fields + en-US/ar listings, commit sent for review.
Apple: version localization description/keywords/promo/support/marketing
(+ copyright when COPYRIGHT env set). Secrets from CI env, never printed."""
import json, os, sys, time
import jwt, requests
from google.oauth2 import service_account
import google.auth.transport.requests as gtr

PKG = os.environ["PACKAGE_NAME"]; BUNDLE = os.environ["BUNDLE_ID"]
MODE = sys.argv[1] if len(sys.argv) > 1 else "both"

def rd(path):
    return open(path, encoding="utf-8").read().strip() if os.path.exists(path) else None

def play_session():
    creds = service_account.Credentials.from_service_account_info(
        json.loads(os.environ["PLAY_SA_JSON"]),
        scopes=["https://www.googleapis.com/auth/androidpublisher"])
    creds.refresh(gtr.Request())
    s = requests.Session(); s.headers["Authorization"] = "Bearer " + creds.token
    return s

def play():
    s = play_session()
    base = f"https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PKG}"
    eid = s.post(base + "/edits").json()["id"]
    details = s.get(f"{base}/edits/{eid}/details").json()
    print("PLAY details before", json.dumps(details, ensure_ascii=False))
    details.update({"contactEmail": "info@roidnet.com",
                    "contactPhone": "+905510185488",
                    "contactWebsite": "https://roidnet.com/"})
    r = s.put(f"{base}/edits/{eid}/details", json=details)
    print("PLAY details put", r.status_code, r.text[:300] if not r.ok else "")
    for code, folder in (("en-US", "en-US"), ("ar", "ar")):
        m = f"fastlane/metadata/android/{folder}"
        body = {"language": code, "title": rd(f"{m}/title.txt"),
                "shortDescription": rd(f"{m}/short_description.txt"),
                "fullDescription": rd(f"{m}/full_description.txt")}
        r = s.put(f"{base}/edits/{eid}/listings/{code}", json=body)
        print("PLAY listing put", code, r.status_code, r.text[:300] if not r.ok else "")
        if not r.ok:
            s.delete(f"{base}/edits/{eid}"); raise SystemExit("listing put failed")
    r = s.post(f"{base}/edits/{eid}:commit",
               params={"changesNotSentForReview": "false"})
    print("PLAY commit sent-for-review", r.status_code, r.text[:500])
    if not r.ok:
        s.delete(f"{base}/edits/{eid}"); raise SystemExit("commit failed")
    # independent read-back in a fresh edit
    eid = s.post(base + "/edits").json()["id"]
    try:
        print("PLAY_READBACK details",
              json.dumps(s.get(f"{base}/edits/{eid}/details").json(), ensure_ascii=False))
        for x in s.get(f"{base}/edits/{eid}/listings").json().get("listings", []):
            print("PLAY_READBACK listing", x["language"], repr(x.get("title")),
                  len(x.get("shortDescription", "")), len(x.get("fullDescription", "")))
            print("PLAY_READBACK full", x["language"],
                  json.dumps(x.get("fullDescription", ""), ensure_ascii=False))
        for t in s.get(f"{base}/edits/{eid}/tracks").json().get("tracks", []):
            for rel in t.get("releases", []):
                print("PLAY_READBACK release", t["track"],
                      json.dumps(rel, ensure_ascii=False))
    finally:
        s.delete(f"{base}/edits/{eid}")

def asc_token():
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": int(time.time()),
         "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"},
        os.environ["ASC_KEY_P8"], algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})

def asc(method, path, body=None, **params):
    r = requests.request(method, "https://api.appstoreconnect.apple.com" + path,
                         params=params or None, json=body,
                         headers={"Authorization": "Bearer " + asc_token(),
                                  "Content-Type": "application/json"}, timeout=60)
    print("ASC", method, path, r.status_code,
          r.text[:400] if r.status_code >= 400 else "")
    if r.status_code == 429:
        raise SystemExit("ASC 429 rate limit - stop")
    return r

def apple():
    apps = asc("GET", "/v1/apps", **{"filter[bundleId]": BUNDLE}).json()["data"]
    aid = apps[0]["id"]
    vers = asc("GET", f"/v1/apps/{aid}/appStoreVersions", limit=10).json()["data"]
    ver = [v for v in vers if v["attributes"].get("platform") == "IOS"][0]
    print("APPLE version", ver["attributes"].get("versionString"),
          ver["attributes"].get("appStoreState"),
          "copyright", ver["attributes"].get("copyright"))
    copyright_ = os.environ.get("COPYRIGHT", "").strip()
    if copyright_ and ver["attributes"].get("copyright") != copyright_:
        asc("PATCH", f"/v1/appStoreVersions/{ver['id']}",
            {"data": {"type": "appStoreVersions", "id": ver["id"],
                      "attributes": {"copyright": copyright_}}})
    locs = asc("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations",
               limit=50).json()["data"]
    for loc in locs:
        locale = loc["attributes"]["locale"]
        m = f"fastlane/metadata/ios/{locale}"
        attrs = {}
        for field, fn in (("description", "description.txt"),
                          ("keywords", "keywords.txt"),
                          ("promotionalText", "promotional_text.txt"),
                          ("supportUrl", "support_url.txt"),
                          ("marketingUrl", "marketing_url.txt")):
            v = rd(f"{m}/{fn}")
            if v and loc["attributes"].get(field) != v:
                attrs[field] = v
        print("APPLE loc", locale, "changes", sorted(attrs))
        if attrs:
            r = asc("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}",
                    {"data": {"type": "appStoreVersionLocalizations",
                              "id": loc["id"], "attributes": attrs}})
            if r.status_code >= 400:
                raise SystemExit(f"apple patch failed {locale} {r.status_code}")
    # independent read-back
    ver = asc("GET", f"/v1/appStoreVersions/{ver['id']}").json()["data"]
    print("APPLE_READBACK version", json.dumps(ver["attributes"], ensure_ascii=False))
    for loc in asc("GET", f"/v1/appStoreVersions/{ver['id']}/appStoreVersionLocalizations",
                   limit=50).json()["data"]:
        a = loc["attributes"]
        print("APPLE_READBACK loc", a["locale"], "desc", len(a.get("description") or ""),
              "kw", len(a.get("keywords") or ""), repr(a.get("keywords")),
              "promo", len(a.get("promotionalText") or ""),
              "support", a.get("supportUrl"), "mkt", a.get("marketingUrl"))
        print("APPLE_READBACK desc", a["locale"],
              json.dumps(a.get("description", ""), ensure_ascii=False))

if __name__ == "__main__":
    if MODE in ("play", "both"):
        play()
    if MODE in ("apple", "both"):
        apple()
    print("FIX_OK")
