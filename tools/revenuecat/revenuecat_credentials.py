#!/usr/bin/env python3
"""Push store credentials from CI secrets into RevenueCat (REST API v2).

Manual-only helper run by .github/workflows/revenuecat_credentials.yml.
Secret values arrive via environment variables mapped from Actions secrets
and are never printed; only configured-flag booleans are logged.

RevenueCat app update shape (docs: /docs/api-v2/app, "Update an app"):
  POST /v2/projects/{project_id}/apps/{app_id}
  {"app_store": {"subscription_private_key": <PEM>,
                 "subscription_key_id": ...,
                 "subscription_key_issuer": ...,
                 "app_store_connect_api_key": <PEM>,
                 "app_store_connect_api_key_id": ...,
                 "app_store_connect_api_key_issuer": ...,
                 "app_store_connect_vendor_number": ... (optional)}}
  {"play_store": {"play_service_account_credentials_json": <JSON string>}}
"""
import json
import os
import sys
import urllib.error
import urllib.request

BASE = "https://api.revenuecat.com/v2"
PROJECT_ID = os.environ.get("RC_PROJECT_ID", "")
IOS_APP_ID = os.environ.get("RC_IOS_APP_ID", "")
BUNDLE_ID = os.environ.get("BUNDLE_ID", "com.roidnet.photo.pdf.scan")
ANDROID_APP_ID = os.environ.get("RC_ANDROID_APP_ID", "")
PACKAGE_NAME = os.environ.get("PACKAGE_NAME", "com.roidnet.photo.pdf.scan")

REQUIRED = [
    "REVENUECAT_DEV_KEY",
    "ASC_KEY_P8",
    "ASC_KEY_ID",
    "ASC_ISSUER_ID",
    "ASC_SUBSCRIPTION_KEY_P8",
    "ASC_SUBSCRIPTION_KEY_ID",
    "ASC_SUBSCRIPTION_ISSUER_ID",
]
OPTIONAL = ["ASC_VENDOR_NUMBER", "PLAY_SA_JSON"]


def env(name):
    return (os.environ.get(name) or "").strip()


def scrub(text):
    """Remove any secret value that might appear in an error message."""
    out = str(text)
    for name in REQUIRED + OPTIONAL:
        value = env(name)
        if value:
            out = out.replace(value, "<redacted>")
            for line in value.splitlines():
                if len(line.strip()) >= 12:
                    out = out.replace(line.strip(), "<redacted>")
    return out[:1000]


def normalize_pem(value, label):
    """Return a well-formed PEM string from a secret value.

    Accepts a full PEM, a PEM with literal \\n escapes, or a bare base64
    body. Fails loudly (name only) when the value cannot be a key.
    """
    text = value.strip().strip('"').strip("'")
    if "\\n" in text:
        text = text.replace("\\n", "\n")
    if "BEGIN" in text and "PRIVATE KEY" in text:
        lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
        return "\n".join(lines) + "\n"
    body = "".join(text.split())
    if len(body) < 100:
        raise SystemExit(f"{label}: value too short to be a private key")
    wrapped = "\n".join(body[i:i + 64] for i in range(0, len(body), 64))
    return f"-----BEGIN PRIVATE KEY-----\n{wrapped}\n-----END PRIVATE KEY-----\n"


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        BASE + path,
        data=data,
        method=method,
        headers={
            "Authorization": "Bearer " + env("REVENUECAT_DEV_KEY"),
            "Accept": "application/json",
            "Content-Type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.status, json.loads(resp.read().decode() or "{}")
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8", "replace")
        try:
            parsed = json.loads(raw)
            detail = {k: parsed.get(k) for k in ("type", "message", "doc_url")}
        except Exception:
            detail = {"raw": raw[:500]}
        return exc.code, detail


def flags(app):
    store = app.get("app_store") or app.get("play_store") or {}
    keys = (
        "app_store_connect_api_key_configured",
        "subscription_key_configured",
        "app_store_connect_vendor_number",
        "play_service_account_credentials_configured",
    )
    return {k: store.get(k) for k in keys if k in store}


def get_app(app_id):
    status, data = call("GET", f"/projects/{PROJECT_ID}/apps/{app_id}")
    if status >= 400:
        raise SystemExit(f"GET app {app_id} failed: {status} {scrub(data)}")
    return data


def discover():
    global IOS_APP_ID, ANDROID_APP_ID, PROJECT_ID
    if not PROJECT_ID:
        status, data = call("GET", "/projects?limit=100")
        if status >= 400:
            raise SystemExit(f"list projects failed: {status} {scrub(data)}")
        for p in data.get("items", []):
            st2, d2 = call("GET", f"/projects/{p['id']}/apps?limit=100")
            for a in d2.get("items", []) if st2 < 400 else []:
                ident = ((a.get("app_store") or {}).get("bundle_id")
                         or (a.get("play_store") or {}).get("package_name") or "")
                if ident in (BUNDLE_ID, PACKAGE_NAME):
                    PROJECT_ID = p["id"]
                    print(f"discovered project={PROJECT_ID} via {a.get('type')} {ident}")
                    break
            if PROJECT_ID:
                break
        if not PROJECT_ID:
            raise SystemExit("No RevenueCat project contains bundle/package")
    if IOS_APP_ID and ANDROID_APP_ID:
        return
    status, data = call("GET", f"/projects/{PROJECT_ID}/apps?limit=100")
    if status >= 400:
        raise SystemExit(f"list apps failed: {status} {scrub(data)}")
    for a in data.get("items", []):
        if a.get("type") == "app_store" and (a.get("app_store") or {}).get("bundle_id") == BUNDLE_ID:
            IOS_APP_ID = a["id"]
        if a.get("type") == "play_store" and (a.get("play_store") or {}).get("package_name") == PACKAGE_NAME:
            ANDROID_APP_ID = a["id"]
    print(f"discovered ios={IOS_APP_ID} android={ANDROID_APP_ID}")
    if not IOS_APP_ID or not ANDROID_APP_ID:
        raise SystemExit("RevenueCat app not found for bundle/package")

def main():
    discover()
    missing = [name for name in REQUIRED if not env(name)]
    if missing:
        raise SystemExit("Missing required secret/env names: " + ", ".join(missing))

    ios_before = flags(get_app(IOS_APP_ID))
    android_before = flags(get_app(ANDROID_APP_ID))
    print(f"before ios {IOS_APP_ID}: {ios_before}")
    print(f"before android {ANDROID_APP_ID}: {android_before}")

    app_store = {
        "app_store_connect_api_key": normalize_pem(env("ASC_KEY_P8"), "ASC_KEY_P8"),
        "app_store_connect_api_key_id": env("ASC_KEY_ID"),
        "app_store_connect_api_key_issuer": env("ASC_ISSUER_ID"),
        "subscription_private_key": normalize_pem(
            env("ASC_SUBSCRIPTION_KEY_P8"), "ASC_SUBSCRIPTION_KEY_P8"
        ),
        "subscription_key_id": env("ASC_SUBSCRIPTION_KEY_ID"),
        "subscription_key_issuer": env("ASC_SUBSCRIPTION_ISSUER_ID"),
    }
    vendor = env("ASC_VENDOR_NUMBER")
    if vendor:
        app_store["app_store_connect_vendor_number"] = vendor
    else:
        print("ASC_VENDOR_NUMBER not set; skipping vendor number")

    status, data = call(
        "POST", f"/projects/{PROJECT_ID}/apps/{IOS_APP_ID}", {"app_store": app_store}
    )
    print(f"POST update ios app -> {status}")
    if status >= 400:
        raise SystemExit(f"iOS credential update failed: {status} {scrub(data)}")

    if android_before.get("play_service_account_credentials_configured") is not True:
        play_json = env("PLAY_SA_JSON")
        if play_json:
            try:
                json.loads(play_json)
            except Exception:
                raise SystemExit("PLAY_SA_JSON is not valid JSON")
            status, data = call(
                "POST",
                f"/projects/{PROJECT_ID}/apps/{ANDROID_APP_ID}",
                {"play_store": {"play_service_account_credentials_json": play_json}},
            )
            print(f"POST update android app -> {status}")
            if status >= 400:
                raise SystemExit(
                    f"Play credential update failed: {status} {scrub(data)}"
                )
        else:
            print("Play credentials not configured and PLAY_SA_JSON empty; skipping")
    else:
        print("Play credentials already configured; not touching Android app")

    ios_after = flags(get_app(IOS_APP_ID))
    android_after = flags(get_app(ANDROID_APP_ID))
    print(f"after ios {IOS_APP_ID}: {ios_after}")
    print(f"after android {ANDROID_APP_ID}: {android_after}")

    ok = (
        ios_after.get("app_store_connect_api_key_configured") is True
        and ios_after.get("subscription_key_configured") is True
        and android_after.get("play_service_account_credentials_configured") is True
    )
    if not ok:
        raise SystemExit("Credential flags not all true after update")
    print("RevenueCat credentials configured: iOS ASC key, iOS subscription key, Play SA")


if __name__ == "__main__":
    main()
