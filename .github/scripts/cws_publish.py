"""Uploads the store zip to the Chrome Web Store and submits it for review.

Usage: python3 .github/scripts/cws_publish.py dist/youre-muted-0.3.1.zip

Runs in GitHub Actions and reads three repository secrets:
  CWS_SERVICE_ACCOUNT_KEY   the JSON key of the service account added in the Developer Dashboard
  CWS_PUBLISHER_ID          from the Developer Dashboard
  CWS_EXTENSION_ID          the item's ID in the store
When a secret is missing, the step warns and stops without failing the release.
Google reviews every upload. The new version goes live when the review passes.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request

ROOT = os.environ.get("CWS_API_ROOT", "https://chromewebstore.googleapis.com")
SCOPE = "https://www.googleapis.com/auth/chromewebstore"


def access_token(key_json):
    from google.oauth2 import service_account
    import google.auth.transport.requests

    creds = service_account.Credentials.from_service_account_info(json.loads(key_json), scopes=[SCOPE])
    creds.refresh(google.auth.transport.requests.Request())
    return creds.token


def call(method, url, token, body=None, content_type=None):
    request = urllib.request.Request(url, data=body, method=method)
    request.add_header("Authorization", f"Bearer {token}")
    if content_type:
        request.add_header("Content-Type", content_type)
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            raw = response.read().decode("utf-8")
    except urllib.error.HTTPError as error:
        print(f"::error::{method} {url.split('/v2/')[0]}/… returned {error.code}: {error.read().decode('utf-8', 'replace')[:2000]}")
        sys.exit(1)
    return json.loads(raw) if raw.strip() else {}


def main():
    zip_path = sys.argv[1]
    key = os.environ.get("CWS_SERVICE_ACCOUNT_KEY", "")
    publisher = os.environ.get("CWS_PUBLISHER_ID", "")
    item = os.environ.get("CWS_EXTENSION_ID", "")
    if not (key and publisher and item):
        print("::warning::Not sent to the Chrome Web Store: the CWS secrets are not set on this repo.")
        return 0
    token = os.environ.get("CWS_ACCESS_TOKEN") or access_token(key)
    item_url = f"{ROOT}/v2/publishers/{publisher}/items/{item}"

    with open(zip_path, "rb") as f:
        upload = call("POST", f"{ROOT}/upload/v2/publishers/{publisher}/items/{item}:upload", token, f.read(), "application/zip")
    print("upload:", json.dumps(upload))
    state = str(upload.get("uploadState", ""))
    for _ in range(30):
        if "IN_PROGRESS" not in state:
            break
        time.sleep(float(os.environ.get("CWS_POLL_SECONDS", "10")))
        status = call("GET", f"{item_url}:fetchStatus", token)
        print("status:", json.dumps(status))
        state = str(status.get("lastAsyncUploadState", status.get("uploadState", "")))
    if "IN_PROGRESS" in state or "FAIL" in state or "NOT_FOUND" in state:
        print(f"::error::The upload did not finish: {state}")
        return 1

    publish = call("POST", f"{item_url}:publish", token, b"{}", "application/json")
    print("publish:", json.dumps(publish))
    print("Submitted for review.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
