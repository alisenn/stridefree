"""Uploads store/screenshots/<lang>/*.png to the App Store version localizations.

Usage: python3 store/tools/upload_screens.py <lang dir> <version> <locale> [<locale> ...]
  e.g. python3 store/tools/upload_screens.py en 1.0.4 en-US en-GB

Existing screenshots of the same display type in those localizations are replaced.
Never submits anything.
"""
import hashlib, pathlib, sys, urllib.request
from asc import call

APP_ID = "6836717829"
DISPLAY = "APP_IPHONE_67"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}

if len(sys.argv) < 4:
    sys.exit(__doc__)
lang, version, locales = sys.argv[1], sys.argv[2], sys.argv[3:]
files = sorted(pathlib.Path(__file__).parents[1].joinpath("screenshots", lang).glob("*.png"))
if not files:
    sys.exit(f"no screenshots in store/screenshots/{lang}")

st, js = call("GET", f"/v1/apps/{APP_ID}/appStoreVersions?filter[versionString]={version}&filter[platform]=IOS")
vers = [v for v in js.get("data", []) if v["attributes"]["appStoreState"] in EDITABLE]
if not vers:
    sys.exit(f"no editable version {version}")
st, js = call("GET", f"/v1/appStoreVersions/{vers[0]['id']}/appStoreVersionLocalizations?limit=50")
locs = {l["attributes"]["locale"]: l["id"] for l in js["data"]}


def upload(set_id, f):
    data = f.read_bytes()
    st, js = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
        "attributes": {"fileName": f.name, "fileSize": len(data)},
        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})
    if st >= 300:
        print("  ERROR", f.name, js.get("errors")); return
    sid = js["data"]["id"]
    for op in js["data"]["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]: op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"],
                                     headers={h["name"]: h["value"] for h in op["requestHeaders"]})
        urllib.request.urlopen(req).read()
    st, js = call("PATCH", f"/v1/appScreenshots/{sid}", {"data": {"type": "appScreenshots", "id": sid,
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    print("  OK" if st < 300 else f"  ERROR {st}", f.name)


for loc in locales:
    if loc not in locs:
        print(f"{loc}: no localization on {version}, run add_locale.py first"); continue
    print(loc)
    st, js = call("GET", f"/v1/appStoreVersionLocalizations/{locs[loc]}/appScreenshotSets")
    sets = [s for s in js.get("data", []) if s["attributes"]["screenshotDisplayType"] == DISPLAY]
    if sets:
        set_id = sets[0]["id"]
        st, js = call("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")
        for old in js.get("data", []):
            call("DELETE", f"/v1/appScreenshots/{old['id']}")
            print("  removed", old["attributes"].get("fileName"))
    else:
        st, js = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
            "attributes": {"screenshotDisplayType": DISPLAY},
            "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": locs[loc]}}}}})
        if st >= 300:
            print("  could not create screenshot set", st, js.get("errors")); continue
        set_id = js["data"]["id"]
    for f in files:
        upload(set_id, f)
