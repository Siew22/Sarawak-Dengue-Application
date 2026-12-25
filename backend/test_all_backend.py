import io
import json
import os
import urllib.error
import urllib.request
import uuid
import pymysql
from PIL import Image
from app.config import settings

BASE = "http://127.0.0.1:8000"


def req_json(method, path, body=None, token=None):
    headers = {"Accept": "application/json"}
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(f"{BASE}{path}", data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read().decode("utf-8"))


def req_raw(method, path, token=None):
    headers = {}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(f"{BASE}{path}", method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            return resp.status, resp.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


def post_multipart(path, fields, file_field, filename, file_bytes, token):
    boundary = uuid.uuid4().hex
    parts = []
    for k, v in fields.items():
        parts.append(
            (f"--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n").encode("utf-8")
        )
    parts.append(
        (
            f"--{boundary}\r\n"
            f"Content-Disposition: form-data; name=\"{file_field}\"; filename=\"{filename}\"\r\n"
            f"Content-Type: image/jpeg\r\n\r\n"
        ).encode("utf-8") + file_bytes + b"\r\n"
    )
    parts.append(f"--{boundary}--\r\n".encode("utf-8"))
    req = urllib.request.Request(
        f"{BASE}{path}",
        data=b"".join(parts),
        method="POST",
        headers={
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Authorization": f"Bearer {token}",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read().decode("utf-8"))


print("1. Testing /api/health, /api/facilities, /api/news, /api/dengue-info...")
s, h = req_json("GET", "/api/health")
assert s == 200 and h["database"] == "connected" and h["sarawak_facilities_count"] == 560, h
s, fac = req_json("GET", "/api/facilities?district=Kuching")
assert s == 200 and fac["count"] > 0, fac
s, news = req_json("GET", "/api/news")
assert s == 200 and news["count"] >= 3, news
print("   [PASS] Health, 560 Facilities & News OK")

print("2. Testing Register & Login (bcrypt + JWT)...")
test_username = f"tester_{uuid.uuid4().hex[:6]}"
s, reg = req_json("POST", "/api/auth/register", {
    "username": test_username,
    "email": f"{test_username}@test.local",
    "password": "TestUser@2026",
    "registered_district": "Kuching"
})
assert s == 201 and reg["user"]["role"] == "user", reg
user_token = reg["access_token"]
test_user_id = reg["user"]["id"]
print("   [PASS] Register & JWT OK")

print("3. Testing Photo Upload with EXIF Stripping & Geo-Fuzzing...")
img = Image.new("RGB", (64, 64), color=(15, 118, 110))
exif = img.getexif()
exif[271] = "SecretPhoneBrand"
exif[272] = "SecretModelX"
buf = io.BytesIO()
img.save(buf, format="JPEG", exif=exif)

s, rep = post_multipart(
    "/api/reports",
    {
        "district": "Kuching",
        "title": "Automated Test Stagnant Water",
        "description": "Testing EXIF stripping and anonymization pipeline.",
        "latitude": "1.5533123",
        "longitude": "110.3592456",
    },
    "photo", "camera_test.jpg", buf.getvalue(), user_token
)
assert s == 201 and rep["exif_stripped"] is True, rep
report_id = rep["report_id"]
assert rep["public_latitude"] == 1.55 and rep["public_longitude"] == 110.36, rep
print("   [PASS] Report Uploaded, EXIF Flagged Stripped, Coordinates Geo-Fuzzed (1.55, 110.36)")

print("4. Testing Public Anonymization (username blank, photo null)...")
s, pub = req_json("GET", "/api/reports")
target = next(r for r in pub["items"] if r["id"] == report_id)
assert target["author_display"] == "Anonymous", target
assert target["photo_url"] is None, target
assert "exact_latitude" not in target and "user_id" not in target, target
print("   [PASS] Public feed completely hides username, photo & exact GPS")

print("5. Testing 5-Comment Auto-Lock...")
for i in range(1, 6):
    s, c = req_json("POST", f"/api/reports/{report_id}/comments", {"comment_text": f"Test comment #{i}"}, user_token)
    assert s == 201, c
    if i == 5:
        assert c["is_locked"] is True, c
s6, c6 = req_json("POST", f"/api/reports/{report_id}/comments", {"comment_text": "Comment #6 should fail"}, user_token)
assert s6 == 400 and "locked" in c6["detail"].lower(), c6
s, clist = req_json("GET", f"/api/reports/{report_id}/comments")
assert clist["comment_count"] == 5 and all(x["author_display"] == "Anonymous" for x in clist["items"]), clist
print("   [PASS] 5 comments allowed -> auto-locked -> 6th blocked -> usernames anonymized")

print("6. Testing Risk Map & Regional Warning Alert...")
s, rmap = req_json("GET", "/api/map/risk-summary")
assert s == 200 and len(rmap["districts"]) == 12, rmap
s, alert = req_json("GET", "/api/alerts/my-region", token=user_token)
assert s == 200 and alert["checked_district"] == "Kuching" and "should_notify_warning" in alert, alert
print(f"   [PASS] Risk Map & Alert OK (Kuching risk={alert['risk_score']}/100 {alert['risk_level']})")

print("7. Testing Flag Fake Report & Admin Unmasked/Photo Access Control...")
s, flg = req_json("POST", f"/api/reports/{report_id}/flag", {"reason": "Automated test fake report check"}, user_token)
assert s == 201, flg
s_dup, _ = req_json("POST", f"/api/reports/{report_id}/flag", {"reason": "Duplicate flag"}, user_token)
assert s_dup == 400

s, adm_login = req_json("POST", "/api/auth/login", {"username_or_email": "admin_moh", "password": "Admin@Sarawak2026"})
assert s == 200 and adm_login["user"]["role"] == "admin", adm_login
admin_token = adm_login["access_token"]

s, adm_reps = req_json("GET", "/api/admin/reports", token=admin_token)
adm_target = next(r for r in adm_reps["items"] if r["id"] == report_id)
assert adm_target["reporter_username"] == test_username, adm_target
photo_url = adm_target["photo_url"]
assert photo_url is not None, adm_target

# Normal user MUST get 403 on photo_url
s_forbid, _ = req_raw("GET", photo_url, token=user_token)
assert s_forbid == 403, f"Expected 403 for normal user, got {s_forbid}"

# Admin gets 200 and downloaded JPEG has ZERO EXIF metadata!
s_ok, jpg_bytes = req_raw("GET", photo_url, token=admin_token)
assert s_ok == 200
downloaded_img = Image.open(io.BytesIO(jpg_bytes))
assert len(downloaded_img.getexif()) == 0, f"EXIF not empty: {dict(downloaded_img.getexif())}"

s, mod = req_json("POST", f"/api/admin/reports/{report_id}/moderate", {"action": "remove_fake"}, admin_token)
assert s == 200, mod
print("   [PASS] RBAC Photo Lock (403 user / 200 admin), EXIF=0 verified, Moderation OK")

# Cleanup test artifacts so DB stays clean for Flutter
conn = pymysql.connect(host=settings.DB_HOST, port=settings.DB_PORT, user=settings.DB_USER, password=settings.DB_PASSWORD, database=settings.DB_NAME)
with conn.cursor() as cur:
    cur.execute("DELETE FROM users WHERE id = %s", (test_user_id,))
conn.commit()
conn.close()
fname = os.path.basename(photo_url)
fpath = os.path.join(settings.UPLOAD_DIR, fname)
if os.path.exists(fpath):
    os.remove(fpath)

print("\nALL 7 BACKEND END-TO-END TEST SUITES PASSED 100%!")