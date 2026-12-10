#!/usr/bin/env python3
"""App Store Connect helper for the GitHub iPhone release (same setup as Accessible Backrooms).

  asc.py pick-key <folder>   finds the App Store Connect key (AuthKey_<KEYID>.p8) that works with
                             APP_STORE_CONNECT_ISSUER_ID and writes it and the team ID to $GITHUB_ENV.
  asc.py prepare             registers the bundle ID with Apple if needed, and checks the app exists
                             in App Store Connect.
  asc.py temp-cert <dir>     when Apple's cloud signing isn't allowed: makes a temporary distribution
                             certificate and App Store profile and installs them for this build.
  asc.py cleanup             revokes that certificate and deletes the profile.
  asc.py note                sets the TestFlight "What to Test" note (TESTFLIGHT_NOTE, TF_VERSION, TF_BUILD).
Never prints a key."""
import base64, glob, os, re, subprocess, sys, time
from urllib.parse import quote
import jwt, requests

BUNDLE = "com.accessiblegameroom.app"
APP_NAME = "Accessible Game Room"
PROFILE = "Game Room GitHub App Store"
API = "https://api.appstoreconnect.apple.com/v1"
PDIR = os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles")


def env(k, v):
    with open(os.environ["GITHUB_ENV"], "a") as f:
        f.write(f"{k}={v}\n")


def make_token(key_path, kid, issuer):
    now = int(time.time())
    return jwt.encode({"iss": issuer, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      open(key_path).read(), algorithm="ES256", headers={"kid": kid, "typ": "JWT"})


TOKEN = {"value": None, "made": 0}


def call(method, path, body=None):
    if time.time() - TOKEN["made"] > 900:
        TOKEN["value"] = make_token(os.environ["APP_STORE_CONNECT_PRIVATE_KEY"],
                                    os.environ["APP_STORE_CONNECT_KEY_IDENTIFIER"],
                                    os.environ["APP_STORE_CONNECT_ISSUER_ID"])
        TOKEN["made"] = time.time()
    url = path if path.startswith("http") else API + path
    for attempt in range(4):
        r = requests.request(method, url, json=body, headers={"Authorization": "Bearer " + TOKEN["value"]}, timeout=60)
        if r.status_code == 429 or r.status_code >= 500:
            time.sleep(2 ** attempt * 3)
            continue
        if r.status_code not in (200, 201, 204):
            raise RuntimeError(f"{method} {path}: {r.status_code} {r.text[:3000]}")
        return r.json() if r.text else {}
    raise RuntimeError(f"{method} {path}: Apple kept failing")


def pick_key(folder):
    issuer = os.environ.get("APP_STORE_CONNECT_ISSUER_ID", "").strip()
    if not issuer:
        sys.exit("Add the APP_STORE_CONNECT_ISSUER_ID secret to this repository first "
                 "(App Store Connect > Users and Access > Integrations > Issuer ID).")
    want = os.environ.get("APP_STORE_CONNECT_KEY_IDENTIFIER", "").strip()

    def added(path):  # newest key first
        out = subprocess.run(["git", "-C", folder, "log", "-1", "--format=%ct", "--", os.path.relpath(path, folder)],
                             capture_output=True, text=True).stdout.strip()
        return int(out or 0)
    keys = sorted(glob.glob(os.path.join(folder, "**", "AuthKey_*.p8"), recursive=True), key=added, reverse=True)
    if want:
        keys = [k for k in keys if want in os.path.basename(k)] or keys
    print("Keys found:", ", ".join(os.path.basename(k) for k in keys) or "none")
    for path in keys:
        kid = re.search(r"AuthKey_([A-Z0-9]+)\.p8", path).group(1)
        r = requests.get(API + "/bundleIds?limit=1",
                         headers={"Authorization": "Bearer " + make_token(path, kid, issuer)}, timeout=60)
        print(f"Key {kid}: {r.status_code}")
        if r.status_code == 200 and r.json()["data"]:
            team = r.json()["data"][0]["attributes"]["seedId"]
            env("APP_STORE_CONNECT_KEY_IDENTIFIER", kid)
            env("APP_STORE_CONNECT_PRIVATE_KEY", os.path.abspath(path))
            env("APPLE_TEAM_ID", team)
            print("Using key", kid, "team", team)
            return
    sys.exit("None of the keys worked with this Issuer ID. Check the APP_STORE_CONNECT_ISSUER_ID secret.")


def bundle_id():
    found = [b for b in call("GET", f"/bundleIds?filter[identifier]={BUNDLE}&limit=50")["data"]
             if b["attributes"]["identifier"] == BUNDLE]
    return found[0]["id"] if found else None


def prepare():
    bid = bundle_id()
    if bid:
        print("Bundle ID already registered:", BUNDLE)
    else:
        call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {
            "identifier": BUNDLE, "name": APP_NAME, "platform": "IOS"}}})
        print("Registered the bundle ID with Apple:", BUNDLE)
    apps = call("GET", f"/apps?filter[bundleId]={BUNDLE}")["data"]
    if not apps:
        sys.exit(f"The app isn't in App Store Connect yet. Apple doesn't let a script create it, so once: "
                 f"App Store Connect > Apps > + > New App. Platform iOS, name \"{APP_NAME}\", "
                 f"bundle ID {BUNDLE}, any SKU (for example accessiblegameroom). Then run this again.")
    print("App found in App Store Connect:", apps[0]["attributes"]["name"])


def temp_cert(work):
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import rsa
    from cryptography.hazmat.primitives.serialization import pkcs12
    from cryptography.x509.oid import NameOID
    os.makedirs(work, exist_ok=True)
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = (x509.CertificateSigningRequestBuilder()
           .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "GitHub build"),
                                    x509.NameAttribute(NameOID.COUNTRY_NAME, "US")]))
           .sign(key, hashes.SHA256()))
    try:
        cert = call("POST", "/certificates", {"data": {"type": "certificates", "attributes": {
            "certificateType": "DISTRIBUTION", "csrContent": csr.public_bytes(serialization.Encoding.PEM).decode()}}})["data"]
    except Exception as e:
        sys.exit(f"Apple refused to make a distribution certificate with this key: {e}")
    cid = cert["id"]
    env("SIGN_CERT_ID", cid)
    print("Temporary distribution certificate made:", cid)
    der = base64.b64decode(cert["attributes"]["certificateContent"])
    pw = base64.b16encode(os.urandom(12)).decode()
    p12 = pkcs12.serialize_key_and_certificates(b"gh", key, x509.load_der_x509_certificate(der), None,
                                                serialization.BestAvailableEncryption(pw.encode()))
    p12_path = os.path.join(work, "dist.p12")
    open(p12_path, "wb").write(p12)
    kc = os.path.join(work, "build.keychain-db")
    kpw = base64.b16encode(os.urandom(12)).decode()
    run = lambda *a: subprocess.run(list(a), check=True, capture_output=True)
    run("security", "create-keychain", "-p", kpw, kc)
    run("security", "set-keychain-settings", "-lut", "21600", kc)
    run("security", "unlock-keychain", "-p", kpw, kc)
    run("security", "import", p12_path, "-k", kc, "-P", pw, "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
    run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", kpw, kc)
    cur = subprocess.run(["security", "list-keychains", "-d", "user"], capture_output=True, text=True).stdout.split()
    run("security", "list-keychains", "-d", "user", "-s", kc, *[c.strip('"') for c in cur])
    os.remove(p12_path)
    for old in call("GET", f"/profiles?filter[name]={quote(PROFILE)}&limit=50")["data"]:
        call("DELETE", f"/profiles/{old['id']}")
    prof = call("POST", "/profiles", {"data": {"type": "profiles",
                                               "attributes": {"name": PROFILE, "profileType": "IOS_APP_STORE"},
                                               "relationships": {
                                                   "bundleId": {"data": {"type": "bundleIds", "id": bundle_id()}},
                                                   "certificates": {"data": [{"type": "certificates", "id": cid}]}}}})["data"]
    os.makedirs(PDIR, exist_ok=True)
    open(os.path.join(PDIR, prof["attributes"]["uuid"] + ".mobileprovision"), "wb").write(
        base64.b64decode(prof["attributes"]["profileContent"]))
    env("SIGN_PROFILE_NAME", PROFILE)
    print("App Store profile made and installed:", PROFILE)


def cleanup():
    for old in call("GET", f"/profiles?filter[name]={quote(PROFILE)}&limit=50")["data"]:
        try:
            call("DELETE", f"/profiles/{old['id']}")
        except Exception as e:
            print("could not delete profile:", e)
    cid = os.environ.get("SIGN_CERT_ID")
    if cid:
        try:
            call("DELETE", f"/certificates/{cid}")
            print("Temporary certificate revoked")
        except Exception as e:
            print("could not revoke certificate:", e)


def note():
    text = os.environ.get("TESTFLIGHT_NOTE", "").strip()
    if not text:
        return
    app = call("GET", f"/apps?filter[bundleId]={BUNDLE}")["data"][0]["id"]
    q = (f"/builds?filter[app]={app}&filter[preReleaseVersion.version]={os.environ['TF_VERSION']}"
         f"&filter[version]={os.environ['TF_BUILD']}&limit=1")
    for _ in range(40):  # Apple needs a few minutes to see the upload
        builds = call("GET", q)["data"]
        if builds:
            break
        time.sleep(30)
    else:
        sys.exit("The build didn't show up in App Store Connect in time; add the note by hand.")
    build = builds[0]["id"]
    locs = call("GET", f"/builds/{build}/betaBuildLocalizations")["data"]
    if locs:
        call("PATCH", f"/betaBuildLocalizations/{locs[0]['id']}",
             {"data": {"type": "betaBuildLocalizations", "id": locs[0]["id"], "attributes": {"whatsNew": text}}})
    else:
        call("POST", "/betaBuildLocalizations", {"data": {"type": "betaBuildLocalizations",
                                                          "attributes": {"locale": "en-US", "whatsNew": text},
                                                          "relationships": {"build": {"data": {"type": "builds", "id": build}}}}})
    print("TestFlight note set")


def certificates():
    """Every signing certificate on the team, oldest first."""
    found = call("GET", "/certificates?limit=200&fields[certificates]=name,displayName,certificateType,expirationDate")["data"]
    return sorted(found, key=lambda c: c["attributes"]["expirationDate"] or "")


def list_certs():
    for c in certificates():
        a = c["attributes"]
        print(f"{a['certificateType']:<22} expires {a['expirationDate'][:10]}  {a['displayName'] or ''}  |  {a['name']}")


def prune_ci_certs():
    """Each build on a fresh GitHub Mac makes Xcode create a new development certificate, which is
    useless once that Mac is gone. Apple allows only a few, so revoke the ones Xcode made through the
    API (named "Created via API") that are more than two hours old. Certificates made on a real Mac
    have the person's or computer's name and are never touched."""
    import datetime
    now = datetime.datetime.now(datetime.timezone.utc)
    for c in certificates():
        a = c["attributes"]
        if a["certificateType"] not in ("DEVELOPMENT", "IOS_DEVELOPMENT"):
            continue
        if "Created via API" not in (a.get("displayName") or "") + (a.get("name") or ""):
            continue
        expires = datetime.datetime.fromisoformat(a["expirationDate"].replace("Z", "+00:00"))
        made = expires - datetime.timedelta(days=365)
        if now - made < datetime.timedelta(hours=2):
            continue
        try:
            call("DELETE", f"/certificates/{c['id']}")
            print("Revoked old build certificate:", a["name"], "made about", made.date())
        except Exception as e:
            print("could not revoke:", e)


if __name__ == "__main__":
    cmd = sys.argv[1]
    {"pick-key": lambda: pick_key(sys.argv[2]), "prepare": prepare, "temp-cert": lambda: temp_cert(sys.argv[2]),
     "cleanup": cleanup, "note": note, "certs": list_certs, "prune-ci-certs": prune_ci_certs}[cmd]()
