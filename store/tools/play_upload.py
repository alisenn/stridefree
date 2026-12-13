"""Uploads an .aab to Google Play and creates a release on a testing/release track (Play Developer API).

Usage:
    python store/tools/play_upload.py --build                # build, upload, validate (no submit)
    python store/tools/play_upload.py --build --commit       # ... and submit for Google review
    python store/tools/play_upload.py --track internal       # other track (internal/alpha/beta/production)

Default track 'alpha' = "Closed testing - Alpha" in Play Console.
Nothing is published without --commit: the bundle is uploaded, the release validated and the edit discarded.

Credentials: service account JSON key. Path, in order:
    PLAY_SERVICE_ACCOUNT environment variable
    ~/stridefree-keys/play-service-account.json
The key is never committed; in Play Console → Users and permissions, this account must have
release permissions for the app.

Release notes: store/release-notes/<version>/<locale>.txt (e.g. 1.0.1/tr-TR.txt, 1.0.1/en-US.txt), max 500 characters.
"""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = "com.candykimy.stridefree"
API = f"https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PACKAGE}"
UPLOAD = f"https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications/{PACKAGE}"
AAB = ROOT / "build/app/outputs/bundle/release/app-release.aab"


def key_path() -> Path:
    env = os.environ.get("PLAY_SERVICE_ACCOUNT")
    return Path(env) if env else Path.home() / "stridefree-keys" / "play-service-account.json"


def session() -> AuthorizedSession:
    creds = service_account.Credentials.from_service_account_file(
        str(key_path()), scopes=["https://www.googleapis.com/auth/androidpublisher"]
    )
    return AuthorizedSession(creds)


def check(r, what):
    if r.status_code >= 300:
        sys.exit(f"✗ {what}: HTTP {r.status_code}\n{r.text[:2000]}")
    return r.json() if r.content else {}


def _pubspec_version():
    m = re.search(r"^version:\s*([\d.]+)\+(\d+)", (ROOT / "pubspec.yaml").read_text(), re.M)
    if not m:
        sys.exit("✗ 'version: x.y.z+n' not found in pubspec.yaml")
    return m.group(1), int(m.group(2))


def app_version() -> str:
    return _pubspec_version()[0]


def build_number() -> int:
    return _pubspec_version()[1]


def release_notes(version: str):
    d = ROOT / "store" / "release-notes" / version
    notes = []
    for f in sorted(d.glob("*.txt")) if d.exists() else []:
        text = f.read_text(encoding="utf-8").strip()
        if len(text) > 500:
            sys.exit(f"✗ {f.name} exceeds 500 characters ({len(text)})")
        notes.append({"language": f.stem, "text": text})
    return notes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--track", default="alpha")
    ap.add_argument("--aab", default=str(AAB))
    ap.add_argument("--build", action="store_true", help="run flutter build appbundle first")
    ap.add_argument("--commit", action="store_true", help="commit the edit = submit for review")
    a = ap.parse_args()

    version = app_version()
    if a.build:
        print("• flutter build appbundle --release")
        subprocess.run("flutter build appbundle --release", shell=True, cwd=ROOT, check=True)
    aab = Path(a.aab)
    if not aab.exists():
        sys.exit(f"✗ {aab} not found (build it with --build)")
    if not key_path().exists():
        sys.exit(f"✗ Service account key not found: {key_path()}")

    s = session()
    edit = check(s.post(f"{API}/edits"), "could not open edit")["id"]
    print(f"• edit {edit}")

    print(f"• uploading: {aab.name} ({aab.stat().st_size / 1e6:.1f} MB)")
    with open(aab, "rb") as f:
        r = s.post(
            f"{UPLOAD}/edits/{edit}/bundles?uploadType=media",
            data=f,
            headers={"Content-Type": "application/octet-stream"},
            timeout=900,
        )
    if r.status_code == 403 and "already been used" in r.text:
        # This build number already exists on Play (e.g. uploaded manually via Console): use it.
        code = build_number()
        print(f"• versionCode {code} already uploaded, using the existing bundle")
    else:
        code = check(r, "could not upload bundle")["versionCode"]
        print(f"• uploaded: versionCode {code}")

    notes = release_notes(version)
    release = {"name": f"{code} ({version})", "versionCodes": [str(code)], "status": "completed"}
    if notes:
        release["releaseNotes"] = notes
    check(
        s.put(f"{API}/edits/{edit}/tracks/{a.track}", json={"track": a.track, "releases": [release]}),
        "could not update track",
    )
    print(f"• track '{a.track}': {release['name']}, notes: {[n['language'] for n in notes] or 'none'}")

    check(s.post(f"{API}/edits/{edit}:validate"), "validation failed")
    print("✓ validated")

    if a.commit:
        check(s.post(f"{API}/edits/{edit}:commit"), "could not commit")
        print("✓ committed — submitted for Google review")
    else:
        s.delete(f"{API}/edits/{edit}")
        print("• --commit not given: edit discarded, nothing published (the bundle stays in the library)")


if __name__ == "__main__":
    main()
