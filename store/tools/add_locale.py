"""Adds or updates a store listing language from store/app-store-<lang>.md.

    python3 store/tools/add_locale.py es 1.0.4

Apple only accepts listing changes on a version that is still being prepared,
so this uses the editable version (creating <version> if there is none) and
the editable app info that comes with it. Nothing is submitted for review.
"""
import pathlib, re, sys
from asc import call

APP = "6836717829"
LOCALES = {"es": ["es-ES", "es-MX"], "en": ["en-US", "en-GB"]}
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
SUPPORT = "https://alisenn.github.io/stridefree/support/"
MARKETING = "https://github.com/alisenn/stridefree"
PRIVACY = "https://github.com/alisenn/stridefree/blob/main/PRIVACY.md"


def die(msg):
    sys.exit(f"ERROR: {msg}")


def ok(st, js, what):
    if st >= 300:
        die(f"{what}: {st} {js.get('errors', js)}")
    return js


def listing(lang):
    md = pathlib.Path(__file__).parents[1].joinpath(f"app-store-{lang}.md").read_text()
    sec = lambda t: re.search(rf"## {re.escape(t)}[^\n]*\n(.*?)(?=\n## |\Z)", md, re.S).group(1).strip()
    field = lambda t: re.search(rf"\*\*{re.escape(t)}[^*]*:\*\* (.+)", md).group(1).strip()
    return {
        "name": field("Name"),
        "subtitle": field("Subtitle"),
        "promotionalText": sec("Promotional text").split("\n")[0],
        "description": sec("Description"),
        "keywords": sec("Keywords"),
    }


def editable_version(version):
    st, js = call("GET", f"/v1/apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=20")
    for v in ok(st, js, "versions")["data"]:
        if v["attributes"]["appStoreState"] in EDITABLE:
            print(f"Using version {v['attributes']['versionString']} ({v['attributes']['appStoreState']})")
            return v["id"]
    st, js = call("POST", "/v1/appStoreVersions", {"data": {
        "type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": version, "releaseType": "AFTER_APPROVAL"},
        "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})
    print(f"Created version {version}")
    return ok(st, js, "create version")["data"]["id"]


def editable_app_info():
    st, js = call("GET", f"/v1/apps/{APP}/appInfos")
    for i in ok(st, js, "app infos")["data"]:
        if i["attributes"].get("appStoreState") != "READY_FOR_SALE":
            return i["id"]
    die("no editable app info (create a version first)")


def upsert(kind, parent_rel, parent_type, parent_id, locale, attrs):
    st, js = call("GET", f"/v1/{parent_type}/{parent_id}/{kind}?limit=50")
    existing = {l["attributes"]["locale"]: l["id"] for l in ok(st, js, kind)["data"]}
    if locale in existing:
        lid = existing[locale]
        st, js = call("PATCH", f"/v1/{kind}/{lid}", {"data": {"type": kind, "id": lid, "attributes": attrs}})
        ok(st, js, f"update {kind} {locale}")
        print(f"  updated {kind} {locale}")
    else:
        st, js = call("POST", f"/v1/{kind}", {"data": {
            "type": kind, "attributes": {"locale": locale, **attrs},
            "relationships": {parent_rel: {"data": {"type": parent_type, "id": parent_id}}}}})
        ok(st, js, f"create {kind} {locale}")
        print(f"  created {kind} {locale}")


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in LOCALES:
        die(f"usage: add_locale.py <{'|'.join(LOCALES)}> <version>")
    lang, version = sys.argv[1:]
    text = listing(lang)
    vid = editable_version(version)
    info = editable_app_info()
    for loc in LOCALES[lang]:
        upsert("appInfoLocalizations", "appInfo", "appInfos", info, loc, {
            "name": text["name"], "subtitle": text["subtitle"], "privacyPolicyUrl": PRIVACY})
        upsert("appStoreVersionLocalizations", "appStoreVersion", "appStoreVersions", vid, loc, {
            "description": text["description"], "keywords": text["keywords"],
            "promotionalText": text["promotionalText"], "supportUrl": SUPPORT, "marketingUrl": MARKETING})
    print("Done. Nothing was submitted; it goes out with the next release.")


if __name__ == "__main__":
    main()
