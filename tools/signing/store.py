#!/usr/bin/env python3
"""Sends the App Store listing to App Store Connect (run from Actions > App Store).

  store.py listing             store text, privacy page, category, age rating, free price, all countries.
  store.py screenshots <dir>   replaces the screenshots with the PNGs in <dir> (iphone-*.png, ipad-*.png).
  store.py build               picks the newest finished build of this version for the store version.
  store.py submit              sends the version to Apple for review.

Uses the key that `asc.py pick-key` found. Each step says what Apple refused, so it can be done by hand."""
import glob, hashlib, os, re, sys, time
import requests
from asc import call, BUNDLE

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SITE = "https://accessible-game-room.leonardomachado39137.workers.dev/"
PROBLEMS = []


def text(name):
    return open(os.path.join(ROOT, "store", name + ".txt")).read().strip()


def version_string():
    return re.search(r'MARKETING_VERSION: "([0-9.]+)"', open(os.path.join(ROOT, "project.yml")).read()).group(1)


def step(what, fn):
    try:
        fn()
        print("Done:", what)
    except Exception as e:
        print(f"PROBLEM with {what}: {e}")
        PROBLEMS.append(what)


def app_id():
    return call("GET", f"/apps?filter[bundleId]={BUNDLE}")["data"][0]["id"]


def store_version(app):
    states = "PREPARE_FOR_SUBMISSION,DEVELOPER_REJECTED,REJECTED,METADATA_REJECTED,INVALID_BINARY"
    found = call("GET", f"/apps/{app}/appStoreVersions?filter[platform]=IOS&filter[appStoreState]={states}")["data"]
    want = version_string()
    if found:
        v = found[0]
        if v["attributes"]["versionString"] != want:
            call("PATCH", f"/appStoreVersions/{v['id']}", {"data": {"type": "appStoreVersions", "id": v["id"],
                                                                     "attributes": {"versionString": want}}})
        return v["id"]
    made = call("POST", "/appStoreVersions", {"data": {"type": "appStoreVersions",
                                                       "attributes": {"platform": "IOS", "versionString": want},
                                                       "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
    return made["data"]["id"]


def english(items):
    for it in items:
        if it["attributes"]["locale"].startswith("en"):
            return it
    return items[0]


def app_info(app):
    infos = call("GET", f"/apps/{app}/appInfos")["data"]
    live = ("READY_FOR_DISTRIBUTION", "READY_FOR_SALE", "REPLACED_WITH_NEW_INFO")
    for i in infos:
        if i["attributes"].get("appStoreState") not in live and i["attributes"].get("state") not in live:
            return i["id"]
    return infos[0]["id"]


# Age rating answers. Text-only games: Werewolf has mild horror and pretend attacks at night.
# No simulated gambling: Blackjack is left out of the app (Apple refused it for an individual account).
AGE = {
    "alcoholTobaccoOrDrugUseOrReferences": "NONE", "contests": "NONE", "gamblingSimulated": "NONE",
    "gunsOrOtherWeapons": "NONE", "horrorOrFearThemes": "INFREQUENT_OR_MILD", "matureOrSuggestiveThemes": "NONE",
    "medicalOrTreatmentInformation": "NONE", "profanityOrCrudeHumor": "NONE", "sexualContentGraphicAndNudity": "NONE",
    "sexualContentOrNudity": "NONE", "violenceCartoonOrFantasy": "INFREQUENT_OR_MILD", "violenceRealistic": "NONE",
    "violenceRealisticProlongedGraphicOrSadistic": "NONE",
    "gambling": False, "unrestrictedWebAccess": False, "lootBox": False, "messagingAndChat": False,
    "parentalControls": False, "ageAssurance": False, "userGeneratedContent": False, "advertising": False,
    "healthOrWellnessTopics": False, "socialMedia": False, "sharedLocation": False,
}


def listing():
    app = app_id()
    info = app_info(app)

    def info_text():
        loc = english(call("GET", f"/appInfos/{info}/appInfoLocalizations")["data"])
        call("PATCH", f"/appInfoLocalizations/{loc['id']}", {"data": {"type": "appInfoLocalizations", "id": loc["id"],
             "attributes": {"subtitle": text("subtitle"), "privacyPolicyUrl": SITE + "privacy.html"}}})
    step("subtitle and privacy policy link", info_text)

    def category():
        rel = lambda i: {"data": {"type": "appCategories", "id": i}}
        call("PATCH", f"/appInfos/{info}", {"data": {"type": "appInfos", "id": info, "relationships": {
            "primaryCategory": rel("GAMES"), "primarySubcategoryOne": rel("GAMES_BOARD"),
            "primarySubcategoryTwo": rel("GAMES_CARD")}}})
    step("category (Games: Board, Card)", category)

    def age():
        decl = call("GET", f"/appInfos/{info}/ageRatingDeclaration")["data"]
        have = decl["attributes"]
        send = {k: v for k, v in AGE.items() if k in have}
        unknown = [k for k, v in have.items() if k not in AGE and v is None]
        if unknown:
            print("  Age rating questions this script doesn't answer:", ", ".join(unknown))
        # Apple adds new questions now and then (socialMedia came in late 2026) and refuses the
        # whole answer until each required one is there. The app has no social media, dating,
        # location sharing or chat, so a required question it doesn't know is answered "no".
        for _ in range(10):
            try:
                call("PATCH", f"/ageRatingDeclarations/{decl['id']}",
                     {"data": {"type": "ageRatingDeclarations", "id": decl["id"], "attributes": send}})
                return
            except Exception as e:
                m = re.search(r'"pointer"\s*:\s*"/data/attributes/(\w+)"', str(e))
                if not m or "REQUIRED" not in str(e) and "INVALID" not in str(e):
                    raise
                key = m.group(1)
                if key not in send:
                    send[key] = False
                elif send[key] is False:
                    send[key] = "NONE"
                else:
                    raise
                print(f"  Answered no to the new question {key}")
        raise RuntimeError("too many new age rating questions")
    step("age rating answers", age)

    def rights():
        # The music, sounds and Kokoro voice are other people's free-to-use work (see CREDITS.md).
        call("PATCH", f"/apps/{app}", {"data": {"type": "apps", "id": app,
             "attributes": {"contentRightsDeclaration": "USES_THIRD_PARTY_CONTENT"}}})
    step("content rights", rights)

    version = store_version(app)

    def version_text():
        call("PATCH", f"/appStoreVersions/{version}", {"data": {"type": "appStoreVersions", "id": version,
             "attributes": {"copyright": f"{time.gmtime().tm_year} Accessible Game Room"}}})
        loc = english(call("GET", f"/appStoreVersions/{version}/appStoreVersionLocalizations")["data"])
        call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}", {"data": {
            "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {
                "description": text("description"), "keywords": text("keywords"),
                "promotionalText": text("promotional_text"), "supportUrl": SITE, "marketingUrl": SITE}}})
    step("description, keywords and support link", version_text)

    def review():
        attrs = {"notes": text("review_notes"), "demoAccountRequired": False}
        for key, env in (("contactFirstName", "REVIEW_FIRST_NAME"), ("contactLastName", "REVIEW_LAST_NAME"),
                         ("contactPhone", "REVIEW_PHONE"), ("contactEmail", "REVIEW_EMAIL")):
            if os.environ.get(env, "").strip():
                attrs[key] = os.environ[env].strip()
        try:
            got = call("GET", f"/appStoreVersions/{version}/appStoreReviewDetail")["data"]
        except RuntimeError:
            got = None
        if got:
            call("PATCH", f"/appStoreReviewDetails/{got['id']}",
                 {"data": {"type": "appStoreReviewDetails", "id": got["id"], "attributes": attrs}})
            have = got["attributes"]
        else:
            call("POST", "/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": attrs,
                 "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version}}}}})
            have = {}
        if not all(attrs.get(k) or have.get(k) for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")):
            print("  The reviewer contact (name, phone, email) is still empty. Add it in App Store Connect.")
    step("notes for the reviewer", review)

    def price():
        points = call("GET", f"/apps/{app}/appPricePoints?filter[territory]=USA&limit=200")["data"]
        free = next(p for p in points if float(p["attributes"]["customerPrice"]) == 0)
        call("POST", "/appPriceSchedules", {"data": {"type": "appPriceSchedules", "relationships": {
            "app": {"data": {"type": "apps", "id": app}},
            "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
            "manualPrices": {"data": [{"type": "appPrices", "id": "${free}"}]}}},
            "included": [{"type": "appPrices", "id": "${free}", "attributes": {"startDate": None},
                          "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": free["id"]}}}}]})
    step("price: free", price)

    def countries():
        try:
            call("GET", f"/apps/{app}/appAvailabilityV2")
            print("  Countries were already chosen; leaving them.")
            return
        except RuntimeError as e:
            if " 404 " not in str(e):
                raise
        places = call("GET", "/territories?limit=200")["data"]
        ids = [f"${{{t['id']}}}" for t in places]
        call("POST", "https://api.appstoreconnect.apple.com/v2/appAvailabilities", {"data": {
            "type": "appAvailabilities", "attributes": {"availableInNewTerritories": True},
            "relationships": {"app": {"data": {"type": "apps", "id": app}},
                              "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": i} for i in ids]}}},
            "included": [{"type": "territoryAvailabilities", "id": i, "attributes": {"available": True},
                          "relationships": {"territory": {"data": {"type": "territories", "id": t["id"]}}}}
                         for i, t in zip(ids, places)]})
    step("available in every country", countries)


DISPLAY = {"iphone": ["APP_IPHONE_67", "APP_IPHONE_69"], "ipad": ["APP_IPAD_PRO_3GEN_129", "APP_IPAD_PRO_129"]}


def screenshots(folder):
    app = app_id()
    version = store_version(app)
    loc = english(call("GET", f"/appStoreVersions/{version}/appStoreVersionLocalizations")["data"])["id"]
    sets = call("GET", f"/appStoreVersionLocalizations/{loc}/appScreenshotSets?limit=50")["data"]
    for kind, types in DISPLAY.items():
        files = sorted(glob.glob(os.path.join(folder, f"{kind}-*.png")),
                       key=lambda f: int(re.search(r"-(\d+)-", f).group(1)))
        if not files:
            PROBLEMS.append(f"{kind} screenshots (none taken)")
            continue
        found = next((s for s in sets if s["attributes"]["screenshotDisplayType"] in types), None)
        if found:
            for old in call("GET", f"/appScreenshotSets/{found['id']}/appScreenshots")["data"]:
                call("DELETE", f"/appScreenshots/{old['id']}")
            set_id = found["id"]
        else:
            set_id = None
            for t in types:
                try:
                    set_id = call("POST", "/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                        "attributes": {"screenshotDisplayType": t}, "relationships": {"appStoreVersionLocalization": {
                            "data": {"type": "appStoreVersionLocalizations", "id": loc}}}}})["data"]["id"]
                    break
                except RuntimeError as e:
                    print(f"  {t} not taken: {e}")
            if not set_id:
                PROBLEMS.append(f"{kind} screenshots")
                continue
        for path in files:
            data = open(path, "rb").read()
            shot = call("POST", "/appScreenshots", {"data": {"type": "appScreenshots",
                "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
                "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})["data"]
            for op in shot["attributes"]["uploadOperations"]:
                part = data[op["offset"]:op["offset"] + op["length"]]
                headers = {h["name"]: h["value"] for h in op.get("requestHeaders") or []}
                r = requests.request(op["method"], op["url"], data=part, headers=headers, timeout=120)
                r.raise_for_status()
            call("PATCH", f"/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
                 "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
            print("Uploaded", os.path.basename(path))
    # Apple checks each picture after upload.
    time.sleep(20)
    for s in call("GET", f"/appStoreVersionLocalizations/{loc}/appScreenshotSets?limit=50")["data"]:
        for shot in call("GET", f"/appScreenshotSets/{s['id']}/appScreenshots")["data"]:
            state = (shot["attributes"].get("assetDeliveryState") or {}).get("state")
            if state not in ("COMPLETE", "UPLOAD_COMPLETE", None):
                print("  Screenshot", shot["attributes"]["fileName"], state, shot["attributes"].get("assetDeliveryState"))


def build():
    app = app_id()
    version = store_version(app)
    want = version_string()
    q = (f"/builds?filter[app]={app}&filter[preReleaseVersion.version]={want}"
         f"&filter[processingState]=VALID&sort=-uploadedDate&limit=1")
    for _ in range(60):  # Apple can take a while to finish processing an upload
        found = call("GET", q)["data"]
        if found:
            break
        time.sleep(30)
    else:
        sys.exit(f"No finished build of version {want} yet. Run iOS release first, then this again.")
    b = found[0]
    call("PATCH", f"/appStoreVersions/{version}/relationships/build", {"data": {"type": "builds", "id": b["id"]}})
    print(f"Store version {want} uses build {b['attributes']['version']}")


def submit():
    app = app_id()
    version = store_version(app)
    open_ones = call("GET", f"/reviewSubmissions?filter[app]={app}&filter[platform]=IOS"
                            f"&filter[state]=READY_FOR_REVIEW,UNRESOLVED_ISSUES")["data"]
    if open_ones:
        sub = open_ones[0]["id"]
    else:
        sub = call("POST", "/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                   "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]["id"]
    items = call("GET", f"/reviewSubmissions/{sub}/items")["data"]
    # After Apple sends a submission back (Unresolved issues), its version is marked as fixed
    # before the same submission can go again.
    for it in items:
        state = it["attributes"].get("state")
        print("  Item in this submission:", state)
        if state in ("REJECTED", "UNRESOLVED_ISSUES"):
            call("PATCH", f"/reviewSubmissionItems/{it['id']}", {"data": {"type": "reviewSubmissionItems",
                 "id": it["id"], "attributes": {"resolved": True}}})
            print("  Marked as fixed.")
    if not items:
        call("POST", "/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
            "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub}},
            "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version}}}}})
    call("PATCH", f"/reviewSubmissions/{sub}", {"data": {"type": "reviewSubmissions", "id": sub,
         "attributes": {"submitted": True}}})
    print("Sent to Apple for review.")


if __name__ == "__main__":
    cmd = sys.argv[1]
    {"listing": listing, "screenshots": lambda: screenshots(sys.argv[2]), "build": build, "submit": submit}[cmd]()
    if PROBLEMS:
        print("\nStill to do by hand in App Store Connect:", "; ".join(PROBLEMS))
