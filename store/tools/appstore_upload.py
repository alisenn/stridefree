"""Uploads the iOS build to App Store Connect and prepares the App Store version (iOS counterpart of play_upload.py).

Usage (macOS + Xcode only):
    python3 store/tools/appstore_upload.py --build            # build, upload, prepare the version (no submit)
    python3 store/tools/appstore_upload.py --build --commit   # ... and submit for Apple review
    python3 store/tools/appstore_upload.py --commit           # use the already uploaded build, just submit

What it does:
  1. --build: flutter build ios + xcodebuild archive + upload to App Store Connect
     (automatic signing with the API key; no Xcode sign-in needed)
  2. Waits for Apple to process the version/build number from pubspec.yaml (it also lands in TestFlight)
  3. Finds or creates the App Store version, fills in "What's New in This Version" from
     store/release-notes/<version>/<locale>.txt and attaches the build
  4. --commit: submits for review (released automatically once approved)
Nothing goes to review without --commit.

Credentials: same as asc.py (ASC_KEY_ID/ASC_ISSUER_ID or ~/stridefree-keys/appstore.json,
key at ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8).
"""
import argparse
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import asc  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
APP_ID = "6836717829"
TEAM_ID = "TALS74XL8C"
ARCHIVE = ROOT / "build/StrideFree.xcarchive"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
IN_FLIGHT = {"WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE", "PENDING_APPLE_RELEASE",
             "PROCESSING_FOR_APP_STORE"}


def die(msg):
    sys.exit(f"✗ {msg}")


def call(method, path, body=None, what=""):
    st, js = asc.call(method, path, body)
    if st >= 300:
        errs = js.get("errors", [{}])
        detail = "; ".join(e.get("detail") or e.get("title", "") for e in errs)
        die(f"{what or path}: HTTP {st} {detail}")
    return js


def pubspec_version():
    m = re.search(r"^version:\s*([\d.]+)\+(\d+)", (ROOT / "pubspec.yaml").read_text(), re.M)
    if not m:
        die("'version: x.y.z+n' not found in pubspec.yaml")
    return m.group(1), m.group(2)


def release_notes(version):
    """{'tr': ..., 'en': ...} — file names tr-TR.txt / en-US.txt, matched by language prefix."""
    d = ROOT / "store" / "release-notes" / version
    out = {}
    for f in sorted(d.glob("*.txt")) if d.exists() else []:
        text = f.read_text(encoding="utf-8").strip()
        if len(text) > 4000:
            die(f"{f.name} exceeds 4000 characters")
        out[f.stem.split("-")[0].lower()] = text
    return out


def run(cmd):
    print(f"• {' '.join(cmd) if isinstance(cmd, list) else cmd}")
    subprocess.run(cmd, cwd=ROOT, check=True)


def build_and_upload():
    auth = [
        "-allowProvisioningUpdates",
        "-authenticationKeyPath", asc.KEY_PATH,
        "-authenticationKeyID", asc.KEY_ID,
        "-authenticationKeyIssuerID", asc.ISSUER,
    ]
    run(["flutter", "build", "ios", "--release", "--no-codesign"])
    subprocess.run(["rm", "-rf", str(ARCHIVE)], check=True)
    run(["xcodebuild", "archive", "-quiet", "-workspace", "ios/Runner.xcworkspace", "-scheme", "Runner",
         "-configuration", "Release", "-destination", "generic/platform=iOS",
         "-archivePath", str(ARCHIVE), *auth])
    with tempfile.TemporaryDirectory() as tmp:
        opts = Path(tmp) / "ExportOptions.plist"
        opts.write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>{TEAM_ID}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
""")
        run(["xcodebuild", "-exportArchive", "-archivePath", str(ARCHIVE), "-exportOptionsPlist", str(opts),
             "-exportPath", str(Path(tmp) / "export"), *auth])
    print("✓ uploaded")


def find_build(version, number, wait):
    q = (f"/v1/builds?filter[app]={APP_ID}&filter[version]={number}"
         f"&filter[preReleaseVersion.version]={version}&fields[builds]=processingState,version")
    deadline = time.time() + (45 * 60 if wait else 0)
    while True:
        data = call("GET", q, what="build query")["data"]
        state = data[0]["attributes"]["processingState"] if data else None
        if state == "VALID":
            print(f"✓ build {version} ({number}) processed")
            return data[0]["id"]
        if state in ("FAILED", "INVALID"):
            die(f"build {version} ({number}) rejected by Apple: {state} (check your email)")
        if time.time() > deadline:
            die(f"build {version} ({number}) not found/not processed (state: {state or 'none'}). "
                "Upload it with --build or try again later")
        print(f"  … Apple is processing the build ({state or 'not visible yet'}), retrying in 30 s")
        time.sleep(30)


def prepare_version(version):
    versions = call("GET", f"/v1/apps/{APP_ID}/appStoreVersions?filter[platform]=IOS"
                           "&fields[appStoreVersions]=versionString,appStoreState&limit=20")["data"]
    for v in versions:
        a = v["attributes"]
        if a["versionString"] == version:
            if a["appStoreState"] in IN_FLIGHT | {"READY_FOR_SALE"}:
                die(f"{version} is already '{a['appStoreState']}'; bump the version in pubspec.yaml")
            print(f"• App Store version {version} exists ({a['appStoreState']})")
            return v["id"]
    busy = [v["attributes"] for v in versions if v["attributes"]["appStoreState"] in IN_FLIGHT]
    if busy:
        b = busy[0]
        die(f"{b['versionString']} is still '{b['appStoreState']}'; Apple accepts only one version at a time. "
            "The build is ready in TestFlight; run this command again once that version is released")
    editable = [v for v in versions if v["attributes"]["appStoreState"] in EDITABLE]
    if editable:
        vid = editable[0]["id"]
        call("PATCH", f"/v1/appStoreVersions/{vid}",
             {"data": {"type": "appStoreVersions", "id": vid, "attributes": {"versionString": version}}},
             "could not update version number")
        print(f"• version in preparation renamed to {version}")
        return vid
    js = call("POST", "/v1/appStoreVersions", {"data": {
        "type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": version, "releaseType": "AFTER_APPROVAL"},
        "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}}, "could not create version")
    print(f"• App Store version {version} created")
    return js["data"]["id"]


def set_whats_new(version_id, notes):
    locs = call("GET", f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations"
                       "?fields[appStoreVersionLocalizations]=locale")["data"]
    done = []
    for loc in locs:
        text = notes.get(loc["attributes"]["locale"].split("-")[0].lower())
        if not text:
            continue
        st, js = asc.call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", {"data": {
            "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": text}}})
        if st < 300:
            done.append(loc["attributes"]["locale"])
        elif "whatsNew" in str(js):
            print("• 'What's New' can't be set on the first version, skipped")
        else:
            die(f"could not write 'What's New' text: {js}")
    print(f"• what's new: {done or 'none'}")


def attach_build(version_id, build_id):
    call("PATCH", f"/v1/appStoreVersions/{version_id}/relationships/build",
         {"data": {"type": "builds", "id": build_id}}, "could not attach build to version")
    print("✓ build attached to version")


def submit(version_id):
    subs = call("GET", f"/v1/reviewSubmissions?filter[app]={APP_ID}&filter[platform]=IOS"
                       "&filter[state]=READY_FOR_REVIEW,UNRESOLVED_ISSUES")["data"]
    if subs:
        sub = subs[0]["id"]
    else:
        sub = call("POST", "/v1/reviewSubmissions", {"data": {
            "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
            "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}}, "could not create review submission")["data"]["id"]
    items = call("GET", f"/v1/reviewSubmissions/{sub}/items?include=appStoreVersion")["data"]
    has = any((i["relationships"].get("appStoreVersion", {}).get("data") or {}).get("id") == version_id
              for i in items)
    if not has:
        call("POST", "/v1/reviewSubmissionItems", {"data": {
            "type": "reviewSubmissionItems",
            "relationships": {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub}},
                              "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}}}},
             "could not add version to review submission")
    # When resubmitting a rejected review, items must be marked "resolved"
    # (what the "Update Review" button in App Store Connect does).
    for i in call("GET", f"/v1/reviewSubmissions/{sub}/items")["data"]:
        if i["attributes"].get("state") == "REJECTED":
            call("PATCH", f"/v1/reviewSubmissionItems/{i['id']}", {"data": {
                "type": "reviewSubmissionItems", "id": i["id"], "attributes": {"resolved": True}}},
                 "could not mark rejected item as resolved")
            print("• rejected review item marked 'resolved'")
    # If the build was just attached, Apple may report "not ready" for a few minutes.
    for attempt in range(20):
        st, js = asc.call("PATCH", f"/v1/reviewSubmissions/{sub}", {"data": {
            "type": "reviewSubmissions", "id": sub, "attributes": {"submitted": True}}})
        if st < 300:
            print(f"✓ submitted for Apple review ({js['data']['attributes']['state']}); "
                  "released automatically once approved")
            return
        text = str(js)
        if "not ready to be submitted yet" not in text:
            die(f"could not submit: HTTP {st} {text[:1500]}")
        print("  … version not ready to submit yet, retrying in 30 s")
        time.sleep(30)
    die("version did not become ready to submit within 10 min; App Store Connect may be missing some info")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", action="store_true", help="build and upload to App Store Connect")
    ap.add_argument("--commit", action="store_true", help="submit for Apple review")
    a = ap.parse_args()

    if not os.path.exists(asc.KEY_PATH):
        die(f"API key not found: {asc.KEY_PATH}")
    version, number = pubspec_version()
    print(f"• StrideFree {version} ({number})")
    if a.build:
        build_and_upload()
    build_id = find_build(version, number, wait=True)
    version_id = prepare_version(version)
    set_whats_new(version_id, release_notes(version))
    attach_build(version_id, build_id)
    if a.commit:
        submit(version_id)
    else:
        print("• --commit not given: version is ready but was not submitted for review")


if __name__ == "__main__":
    main()
