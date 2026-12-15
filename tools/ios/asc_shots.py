#!/usr/bin/env python3
"""Replace the Apple iPhone screenshot sets from the repo's finished art.

Sets and their source folders:
  APP_IPHONE_67          <- fastlane/screenshots/<locale>/designed/
  APP_IPHONE_61          <- fastlane/screenshots/<locale>/designed-1179x2556/
  APP_IPAD_PRO_3GEN_129  <- fastlane/screenshots/<locale>/ipad13/

Modes:
  verify  read only: app/version state, locales, existing sets and shot states,
          plus the local files and the display type each folder resolves to.
  apply   for each locale present (en-US, ar-SA) and each set that has local
          art: delete the shots in that set, upload the numbered files, mark
          them uploaded, then poll until every shot is COMPLETE.

Rules this script keeps:
  - It never submits anything for review, never touches the binary, never
    edits names, descriptions, keywords or prices. Screenshots only.
  - It refuses to write when the version is not in an editable state.
  - It never resizes or re-encodes art: a wrong pixel size is reported, not
    fixed, because a resized screenshot is a bad screenshot.
  - A set with no local art is skipped and said so; nothing is deleted from a
    set this run will not refill.

Env (set by the workflow, never on a command line): ASC_KEY_P8, ASC_KEY_ID,
ASC_ISSUER_ID, BUNDLE_ID.
"""
import argparse
import hashlib
import json
import os
import sys
import time

import jwt
import requests
from PIL import Image

API = "https://api.appstoreconnect.apple.com"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED",
            "METADATA_REJECTED", "INVALID_BINARY"}
LOCALES = ["en-US", "ar-SA"]
BASE = "fastlane/screenshots/%s"
SETS = [("APP_IPHONE_67", "designed"),
        ("APP_IPHONE_61", "designed-1179x2556"),
        ("APP_IPAD_PRO_3GEN_129", "ipad13")]
# Apple accepts one size per display type; these are the sizes a phone set takes.
DISPLAY = {
    (1290, 2796): "APP_IPHONE_67",
    (1320, 2868): "APP_IPHONE_67",
    (1179, 2556): "APP_IPHONE_61",
    (1206, 2622): "APP_IPHONE_61",
    (1242, 2688): "APP_IPHONE_65",
    (1284, 2778): "APP_IPHONE_65",
    (2048, 2732): "APP_IPAD_PRO_3GEN_129",
    (2064, 2752): "APP_IPAD_PRO_3GEN_129",
}


def say(kind, msg):
    print("%-9s %s" % (kind, msg), flush=True)


class Client:
    def __init__(self):
        self.key = os.environ["ASC_KEY_P8"]
        self.kid = os.environ["ASC_KEY_ID"]
        self.iss = os.environ["ASC_ISSUER_ID"]
        self._tok = None
        self._tok_exp = 0

    def token(self):
        # One token reused until shortly before it expires. Minting a token per
        # request gets the key refused mid-run with 401 NOT_AUTHORIZED, which is
        # what a run of this script hit on 2026-12-15 after ~60 requests.
        now = int(time.time())
        if self._tok and now < self._tok_exp - 60:
            return self._tok
        self._tok_exp = now + 780
        self._tok = jwt.encode({"iss": self.iss, "iat": now,
                                "exp": self._tok_exp,
                                "aud": "appstoreconnect-v1"}, self.key,
                               algorithm="ES256",
                               headers={"kid": self.kid, "typ": "JWT"})
        return self._tok

    def call(self, method, path, body=None, ok=(200, 201, 204), **params):
        for attempt in (1, 2):
            headers = {"Authorization": "Bearer " + self.token()}
            if body is not None:
                headers["Content-Type"] = "application/json"
            r = requests.request(method, API + path, headers=headers,
                                 params=params,
                                 data=None if body is None else json.dumps(body),
                                 timeout=180)
            if r.status_code == 401 and attempt == 1:
                say("reauth", "%s %s -> 401, minting a new token and retrying"
                    % (method, path))
                self._tok = None
                continue
            break
        if r.status_code not in ok:
            raise RuntimeError("%s %s -> %s %s" %
                               (method, path, r.status_code, r.text[:600]))
        return r.json() if r.content else {}

    def all(self, path, **params):
        out, url, first = [], path, True
        while url:
            if first:
                body = self.call("GET", url, **params)
                first = False
            else:
                body = requests.get(url, headers={"Authorization":
                                                  "Bearer " + self.token()},
                                    timeout=120).json()
            out += body.get("data", [])
            url = (body.get("links") or {}).get("next")
        return out


def app_and_version(c, bundle):
    apps = c.all("/v1/apps", **{"filter[bundleId]": bundle, "limit": 5})
    if not apps:
        raise RuntimeError("no app for bundle id %s" % bundle)
    app = apps[0]
    versions = c.all("/v1/apps/%s/appStoreVersions" % app["id"],
                     **{"filter[platform]": "IOS", "limit": 50})
    for v in versions:
        say("version", "%s %s (%s)" % (v["attributes"]["versionString"],
                                       v["attributes"].get("appStoreState"),
                                       v["id"]))
    editable = [v for v in versions
                if v["attributes"].get("appStoreState") in EDITABLE]
    v = editable[0] if editable else (versions[0] if versions else None)
    if v is None:
        raise RuntimeError("no iOS version on app %s" % app["id"])
    say("selected", "%s %s" % (v["attributes"]["versionString"],
                               v["attributes"].get("appStoreState")))
    return app, v


def localizations(c, version_id):
    locs = c.all("/v1/appStoreVersions/%s/appStoreVersionLocalizations"
                 % version_id, limit=50)
    return {l["attributes"]["locale"]: l["id"] for l in locs}


def screenshot_sets(c, loc_id):
    return {s["attributes"].get("screenshotDisplayType"): s["id"]
            for s in c.all("/v1/appStoreVersionLocalizations/%s/appScreenshotSets"
                           % loc_id, limit=50)}


def shots_of(c, set_id):
    return c.all("/v1/appScreenshotSets/%s/appScreenshots" % set_id, limit=50)


def local_files(locale, folder, limit):
    path = os.path.join(BASE % locale, folder)
    if not os.path.isdir(path):
        return path, []
    names = [n for n in sorted(os.listdir(path))
             if n.lower().endswith(".png") and n[0].isdigit()]
    return path, [os.path.join(path, n) for n in names][:limit]


def resolve_type(files, want):
    types = set()
    for f in files:
        w, h = Image.open(f).size
        dt = DISPLAY.get((w, h))
        say("local", "%s %sx%s -> %s" % (os.path.basename(f), w, h,
                                         dt or "UNSUPPORTED SIZE"))
        if dt is None:
            raise RuntimeError("%s is not an accepted iPhone size; fix the art, "
                               "this script will not resize it"
                               % os.path.basename(f))
        types.add(dt)
    if len(types) != 1:
        raise RuntimeError("mixed display types %s; Apple needs one size per set"
                           % sorted(types))
    got = types.pop()
    if got != want:
        raise RuntimeError("art in this folder is %s but the folder is wired to "
                           "%s; refusing to upload it to the wrong set"
                           % (got, want))
    return got


def upload(c, set_id, path):
    data = open(path, "rb").read()
    body = {"data": {"type": "appScreenshots",
                     "attributes": {"fileName": os.path.basename(path),
                                    "fileSize": len(data)},
                     "relationships": {"appScreenshotSet": {
                         "data": {"type": "appScreenshotSets",
                                  "id": set_id}}}}}
    created = c.call("POST", "/v1/appScreenshots", body)["data"]
    sid = created["id"]
    for op in created["attributes"].get("uploadOperations") or []:
        off, ln = op["offset"], op["length"]
        headers = {h["name"]: h["value"]
                   for h in op.get("requestHeaders") or []}
        r = requests.request(op["method"], op["url"],
                             data=data[off:off + ln], headers=headers,
                             timeout=300)
        if r.status_code >= 300:
            raise RuntimeError("upload part %s -> %s %s" %
                               (os.path.basename(path), r.status_code,
                                r.text[:300]))
    c.call("PATCH", "/v1/appScreenshots/%s" % sid,
           {"data": {"type": "appScreenshots", "id": sid,
                     "attributes": {"uploaded": True,
                                    "sourceFileChecksum":
                                        hashlib.md5(data).hexdigest()}}})
    say("uploaded", "%s -> %s" % (os.path.basename(path), sid))
    return sid


def report(c, locs):
    for locale, loc_id in sorted(locs.items()):
        for dtype, set_id in sorted(screenshot_sets(c, loc_id).items()):
            shots = shots_of(c, set_id)
            states = [(s["attributes"].get("assetDeliveryState") or {}).get("state")
                      for s in shots]
            say("state", "%s %s count=%d states=%s" %
                (locale, dtype, len(shots), states or "[]"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["verify", "apply"], default="verify")
    ap.add_argument("--limit", type=int, default=8)
    ap.add_argument("--locales", default=",".join(LOCALES))
    ap.add_argument("--sets", choices=["all", "iphone", "ipad"], default="all")
    args = ap.parse_args()
    locales_wanted = [l.strip() for l in args.locales.split(",") if l.strip()]

    c = Client()
    app, version = app_and_version(c, os.environ["BUNDLE_ID"])
    locs = localizations(c, version["id"])
    say("locales", ", ".join(sorted(locs)))

    if args.sets == "iphone":
        wanted_sets = [x for x in SETS if x[0].startswith("APP_IPHONE")]
    elif args.sets == "ipad":
        wanted_sets = [x for x in SETS if x[0].startswith("APP_IPAD")]
    else:
        wanted_sets = SETS
    say("sets", ", ".join(x[0] for x in wanted_sets))

    plan = {}
    for locale in locales_wanted:
        if locale not in locs:
            say("skip", "%s: no localization on this version" % locale)
            continue
        for dtype, folder in wanted_sets:
            path, files = local_files(locale, folder, args.limit)
            if not files:
                say("skip", "%s %s: no numbered PNG in %s" % (locale, dtype, path))
                continue
            try:
                resolve_type(files, dtype)
            except RuntimeError as e:
                say("failed", "%s %s: %s" % (locale, dtype, e))
                return 1
            plan[(locale, dtype)] = files
            say("plan", "%s %s %d files from %s" % (locale, dtype, len(files), path))

    if args.mode == "verify":
        report(c, locs)
        return 0

    if version["attributes"].get("appStoreState") not in EDITABLE:
        say("refused", "version %s is %s, not editable; nothing written" %
            (version["attributes"]["versionString"],
             version["attributes"].get("appStoreState")))
        return 1
    if not plan:
        say("refused", "nothing to upload")
        return 1

    failed = 0
    for (locale, dtype), files in plan.items():
        loc_id = locs[locale]
        set_id = screenshot_sets(c, loc_id).get(dtype)
        if set_id is None:
            body = {"data": {"type": "appScreenshotSets",
                             "attributes": {"screenshotDisplayType": dtype},
                             "relationships": {"appStoreVersionLocalization": {
                                 "data": {"type": "appStoreVersionLocalizations",
                                          "id": loc_id}}}}}
            set_id = c.call("POST", "/v1/appScreenshotSets", body)["data"]["id"]
            say("created", "%s %s set %s" % (locale, dtype, set_id))
        for shot in shots_of(c, set_id):
            c.call("DELETE", "/v1/appScreenshots/%s" % shot["id"])
            say("deleted", "%s %s old shot %s" % (locale, dtype, shot["id"]))
        for path in files:
            try:
                upload(c, set_id, path)
            except RuntimeError as e:
                say("failed", "%s %s %s" % (locale, dtype, e))
                failed += 1

    for attempt in range(30):
        time.sleep(20)
        pending = []
        for (locale, dtype), files in plan.items():
            set_id = screenshot_sets(c, locs[locale]).get(dtype)
            shots = shots_of(c, set_id) if set_id else []
            states = [(s["attributes"].get("assetDeliveryState") or {}).get("state")
                      for s in shots]
            say("poll", "%s %s count=%d/%d states=%s" %
                (locale, dtype, len(shots), len(files), states))
            if len(shots) != len(files) or any(st != "COMPLETE" for st in states):
                pending.append("%s %s" % (locale, dtype))
        if not pending:
            say("done", "every set is complete")
            return 0
        if attempt == 29:
            say("timeout", "not complete: %s" % ", ".join(pending))
            return 1
    return 1


if __name__ == "__main__":
    sys.exit(main())
