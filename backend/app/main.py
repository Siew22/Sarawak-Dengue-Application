import re
import asyncio
import glob
import hashlib
import io
import json
import os
import secrets
import uuid
from contextlib import asynccontextmanager
from typing import Any, Dict, List, Optional
import pandas as pd
import pymysql
from fastapi import Depends, FastAPI, File, Form, HTTPException, Query, UploadFile, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, HTMLResponse, Response
from PIL import Image, ImageOps
from pydantic import BaseModel, Field
from .config import settings
from .ai_advisor_service import answer_dengue_question, ensure_qa_model_loaded
from .analytics_service import load_historical_timeseries, load_json_report, load_live_timeseries_from_db
from .database import get_db_connection
from .payment_service import ensure_payment_tables, get_admin_payments_summary, get_wallet_overview, purchase_guard_pro, topup_wallet
from .email_service import mask_email, send_pdf_report_email, send_registration_pin_email, send_reset_pin_email, send_username_recovery_email
from .ml_service import (
    SARAWAK_DISTRICTS,
    ensure_model_loaded,
    find_nearest_district,
    normalize_district,
    predict_all_districts,
    retrain_model,
)
from .news_sync_service import fetch_and_sync_web_news, three_day_scheduler_loop
from .report_pdf_service import collect_audit_data, generate_audit_pdf
from .rl_service import (
    apply_q_learning_update,
    discretize_state,
    ensure_rl_tables_and_seed,
    get_rl_dashboard_summary,
    select_action_epsilon_greedy,
)
from .security import (
    create_access_token,
    get_current_user,
    hash_password,
    require_admin,
    verify_password,
)


def _import_real_sarawak_facilities(cursor: Any) -> None:
    cursor.execute("SELECT COUNT(*) AS cnt FROM sarawak_facilities")
    if cursor.fetchone()["cnt"] > 0:
        return

    base_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    moh_dir = os.path.join(base_dir, "datasets", "moh-data-resources")
    csv_files = glob.glob(os.path.join(moh_dir, "**", "facilities_master*.csv"), recursive=True)
    if not csv_files:
        return

    try:
        df = pd.read_csv(csv_files[0], encoding="utf-8", low_memory=False)
    except Exception:
        return

    cols_lower = {c.lower().strip(): c for c in df.columns}
    col_state = cols_lower.get("negeri") or cols_lower.get("state")
    col_name = cols_lower.get("nama_fasiliti") or cols_lower.get("facility_name") or cols_lower.get("nama")
    col_type = cols_lower.get("jenis_fasiliti") or cols_lower.get("facility_type") or cols_lower.get("kategori")
    col_district = cols_lower.get("daerah") or cols_lower.get("district")
    col_lat = cols_lower.get("latitud") or cols_lower.get("latitude") or cols_lower.get("lat")
    col_lon = cols_lower.get("longitud") or cols_lower.get("longitude") or cols_lower.get("lon") or cols_lower.get("lng")

    if not all([col_state, col_name, col_lat, col_lon]):
        return

    sarawak_df = df[df[col_state].astype(str).str.strip().str.upper() == "SARAWAK"].copy()
    sarawak_df["lat_num"] = pd.to_numeric(sarawak_df[col_lat], errors="coerce")
    sarawak_df["lon_num"] = pd.to_numeric(sarawak_df[col_lon], errors="coerce")
    sarawak_df = sarawak_df.dropna(subset=["lat_num", "lon_num"])

    rows_to_insert = []
    for _, row in sarawak_df.iterrows():
        lat_val = float(row["lat_num"])
        lon_val = float(row["lon_num"])
        if -90 <= lat_val <= 90 and -180 <= lon_val <= 180:
            rows_to_insert.append(
                (
                    str(row[col_name])[:210],
                    str(row[col_type])[:95] if col_type and pd.notna(row[col_type]) else "MOH Facility",
                    str(row[col_district])[:95] if col_district and pd.notna(row[col_district]) else "Sarawak",
                    lat_val,
                    lon_val,
                    "MoH-Malaysia/data-resources-public (facilities_master.csv)",
                )
            )

    if rows_to_insert:
        cursor.executemany(
            """
            INSERT INTO sarawak_facilities (facility_name, facility_type, district, latitude, longitude, source_name)
            VALUES (%s, %s, %s, %s, %s, %s)
            """,
            rows_to_insert,
        )


def _seed_initial_accounts() -> None:
    os.makedirs(settings.UPLOAD_DIR, exist_ok=True)
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS password_resets (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    user_id INT NOT NULL,
                    otp_hash VARCHAR(64) NOT NULL,
                    expires_at DATETIME NOT NULL,
                    used TINYINT(1) NOT NULL DEFAULT 0,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                    CONSTRAINT fk_reset_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
                """
            )
            cursor.execute("SELECT COUNT(*) AS cnt FROM users WHERE role = 'admin'")
            if cursor.fetchone()["cnt"] == 0:
                admin_hash = hash_password(settings.INITIAL_ADMIN_PASSWORD)
                cursor.execute(
                    "INSERT INTO users (username, email, password_hash, registered_district, role) VALUES (%s, %s, %s, %s, %s)",
                    (
                        settings.INITIAL_ADMIN_USERNAME,
                        settings.INITIAL_ADMIN_EMAIL.lower(),
                        admin_hash,
                        "Kuching",
                        "admin",
                    ),
                )
            cursor.execute("SELECT COUNT(*) AS cnt FROM users WHERE role = 'user'")
            if cursor.fetchone()["cnt"] == 0:
                demo_hash = hash_password("User@Sarawak2026")
                cursor.execute(
                    "INSERT IGNORE INTO users (username, email, password_hash, registered_district, role) VALUES (%s, %s, %s, %s, %s)",
                    ("ali_kuching", "ali@sarawakdengue.local", demo_hash, "Kuching", "user"),
                )
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS community_tasks (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    created_by_admin_id INT NOT NULL,
                    target_district VARCHAR(80) NOT NULL,
                    assigned_to_user_id INT NULL,
                    title VARCHAR(200) NOT NULL,
                    description TEXT NOT NULL,
                    scheduled_at DATETIME NULL,
                    priority ENUM('normal', 'urgent') NOT NULL DEFAULT 'normal',
                    status ENUM('open', 'claimed', 'submitted', 'approved_resolved') NOT NULL DEFAULT 'open',
                    claimed_by_user_id INT NULL,
                    claimed_at DATETIME NULL,
                    completion_notes TEXT NULL,
                    completion_photo_filename VARCHAR(255) NULL,
                    submitted_at DATETIME NULL,
                    approved_at DATETIME NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                    CONSTRAINT fk_tasks_admin FOREIGN KEY (created_by_admin_id) REFERENCES users(id) ON DELETE CASCADE,
                    CONSTRAINT fk_tasks_claimed FOREIGN KEY (claimed_by_user_id) REFERENCES users(id) ON DELETE SET NULL,
                    CONSTRAINT fk_tasks_assigned FOREIGN KEY (assigned_to_user_id) REFERENCES users(id) ON DELETE SET NULL
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
                """
            )
            cursor.execute(
                """
                SELECT COUNT(*) AS cnt FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = %s AND TABLE_NAME = 'community_tasks' AND COLUMN_NAME = 'scheduled_at'
                """,
                (settings.DB_NAME,),
            )
            if cursor.fetchone()["cnt"] == 0:
                cursor.execute("ALTER TABLE community_tasks ADD COLUMN scheduled_at DATETIME NULL AFTER description")
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS task_participants (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    task_id INT NOT NULL,
                    user_id INT NOT NULL,
                    response ENUM('yes', 'no') NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                    UNIQUE KEY uq_task_user_rsvp (task_id, user_id),
                    CONSTRAINT fk_part_task FOREIGN KEY (task_id) REFERENCES community_tasks(id) ON DELETE CASCADE,
                    CONSTRAINT fk_part_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
                """
            )
            cursor.execute(
                """
                SELECT COUNT(*) AS cnt FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = %s AND TABLE_NAME = 'users' AND COLUMN_NAME = 'subscription_tier'
                """,
                (settings.DB_NAME,),
            )
            if cursor.fetchone()["cnt"] == 0:
                cursor.execute("ALTER TABLE users ADD COLUMN subscription_tier ENUM('free', 'pro') NOT NULL DEFAULT 'free' AFTER role")

            cursor.execute(
                """
                SELECT COUNT(*) AS cnt FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = %s AND TABLE_NAME = 'dengue_news' AND COLUMN_NAME = 'image_url'
                """,
                (settings.DB_NAME,),
            )
            if cursor.fetchone()["cnt"] == 0:
                cursor.execute("ALTER TABLE dengue_news ADD COLUMN image_url VARCHAR(600) NULL AFTER source_url")

            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS ai_chat_logs (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    user_id INT NOT NULL,
                    question VARCHAR(500) NOT NULL,
                    target_district VARCHAR(80) NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                    CONSTRAINT fk_ai_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
                """
            )
            cursor.execute("SELECT COUNT(*) AS cnt FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=%s AND TABLE_NAME='users' AND COLUMN_NAME='avatar_filename'", (settings.DB_NAME,))
            if cursor.fetchone()["cnt"] == 0:
                cursor.execute("ALTER TABLE users ADD COLUMN avatar_filename VARCHAR(255) NULL AFTER subscription_tier")
            cursor.execute(
                "CREATE TABLE IF NOT EXISTS pending_registrations ("
                "id INT AUTO_INCREMENT PRIMARY KEY, email VARCHAR(120) NOT NULL, "
                "otp_hash VARCHAR(64) NOT NULL, expires_at DATETIME NOT NULL, "
                "used TINYINT(1) NOT NULL DEFAULT 0, created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP"
                ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4"
            )
            _import_real_sarawak_facilities(cursor)
    finally:
        conn.close()


@asynccontextmanager
async def lifespan(_: FastAPI):
    ensure_model_loaded()
    ensure_qa_model_loaded()
    _seed_initial_accounts()
    ensure_rl_tables_and_seed()
    ensure_payment_tables()
    scheduler_task = asyncio.create_task(three_day_scheduler_loop())
    try:
        yield
    finally:
        scheduler_task.cancel()
        try:
            await scheduler_task
        except asyncio.CancelledError:
            pass


app = FastAPI(
    title="Sarawak Dengue Info, ML + RL Risk Map & PDPA Reporting API",
    description="Supervised ML + Tabular Q-Learning RL, 3-day automated web news sync, MySQL, EXIF stripping, RBAC.",
    version="2.5.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["*"],
)


class RegisterRequest(BaseModel):
    username: str = Field(..., min_length=3, max_length=40)
    email: str = Field(..., min_length=5, max_length=120)
    password: str = Field(..., min_length=6, max_length=64)
    registered_district: str = Field(default="Kuching")
    otp_code: Optional[str] = Field(default=None, min_length=6, max_length=6)


class LoginRequest(BaseModel):
    username_or_email: str = Field(..., min_length=3, max_length=120)
    password: str = Field(..., min_length=6, max_length=64)


class ForgotUsernameRequest(BaseModel):
    email: str = Field(..., min_length=5, max_length=120)


class ForgotPasswordRequest(BaseModel):
    username_or_email: str = Field(..., min_length=3, max_length=120)


class ResetPasswordRequest(BaseModel):
    username_or_email: str = Field(..., min_length=3, max_length=120)
    otp_code: str = Field(..., min_length=6, max_length=6)
    new_password: str = Field(..., min_length=6, max_length=64)


class UpdateProfileRequest(BaseModel):
    new_username: Optional[str] = Field(default=None, min_length=3, max_length=40)
    registered_district: Optional[str] = Field(default=None)
    current_password: Optional[str] = Field(default=None, min_length=6, max_length=64)
    new_password: Optional[str] = Field(default=None, min_length=6, max_length=64)


class CommentRequest(BaseModel):
    comment_text: str = Field(..., min_length=2, max_length=500)


class FlagRequest(BaseModel):
    reason: str = Field(..., min_length=5, max_length=300)


class AdminModerationRequest(BaseModel):
    action: str = Field(..., description="remove_fake | restore_active | dismiss_flags | ban_user")


class AdminSetRoleRequest(BaseModel):
    username_or_email: str = Field(..., min_length=3, max_length=120)
    role: str = Field(..., description="admin | user")


def _active_counts_by_district(conn: pymysql.connections.Connection) -> Dict[str, int]:
    with conn.cursor() as cursor:
        cursor.execute(
            """
            SELECT district, COUNT(*) AS cnt
            FROM hazard_reports
            WHERE status IN ('active', 'under_review', 'verified')
            GROUP BY district
            """
        )
        rows = cursor.fetchall()
    return {str(r["district"]): int(r["cnt"]) for r in rows}


def _recent_news_warnings_by_district(conn: pymysql.connections.Connection) -> Dict[str, int]:
    with conn.cursor() as cursor:
        cursor.execute(
            """
            SELECT district, COUNT(*) AS cnt
            FROM dengue_news
            WHERE severity IN ('warning', 'advisory')
              AND published_date >= DATE_SUB(CURDATE(), INTERVAL 14 DAY)
            GROUP BY district
            """
        )
        rows = cursor.fetchall()
    return {str(r["district"]): int(r["cnt"]) for r in rows}


def _strip_exif_and_save_photo(photo: UploadFile) -> str:
    allowed_types = {"image/jpeg", "image/jpg", "image/png", "image/webp"}
    if photo.content_type not in allowed_types:
        raise HTTPException(status_code=400, detail="Only JPEG, PNG, or WEBP images are allowed.")

    raw_bytes = photo.file.read()
    if len(raw_bytes) > settings.MAX_UPLOAD_BYTES:
        raise HTTPException(status_code=400, detail="Image exceeds 5 MB size limit.")

    try:
        img = Image.open(io.BytesIO(raw_bytes))
        img = ImageOps.exif_transpose(img).convert("RGB")
        img.info.clear()
    except Exception:
        raise HTTPException(status_code=400, detail="Invalid or corrupted image file.")

    os.makedirs(settings.UPLOAD_DIR, exist_ok=True)
    filename = f"{uuid.uuid4().hex}.jpg"
    save_path = os.path.join(settings.UPLOAD_DIR, filename)
    img.save(save_path, format="JPEG", quality=85, optimize=True)
    return filename


@app.get("/")
def root() -> Dict[str, Any]:
    return {
        "service": "Sarawak Dengue ML + RL Risk & PDPA Reporting API",
        "version": "2.5.0",
        "docs": "/docs",
    }


@app.get("/api/analytics/summary")
def get_analytics_summary() -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        counts = _active_counts_by_district(conn)
        news_warns = _recent_news_warnings_by_district(conn)
        district_risks = predict_all_districts(counts, news_warns)
        with conn.cursor() as cursor:
            cursor.execute("SELECT id, title, summary, district, severity, source_name, source_url, published_date FROM dengue_news ORDER BY published_date DESC, id DESC LIMIT 15")
            ingested_news = cursor.fetchall()
    finally:
        conn.close()
    for item in ingested_news:
        if item.get("published_date") is not None:
            item["published_date"] = str(item["published_date"])
    hist = load_historical_timeseries()
    live = load_live_timeseries_from_db(hist)
    ml_eval = load_json_report("ml/training_evaluation_report.json")
    qa_eval = load_json_report("ml/qa_evaluation_report.json")
    rl_dash = get_rl_dashboard_summary()
    return {
        "status": "ok",
        "generated_at": live["generated_at"],
        "districts_comparison": district_risks,
        "historical_timeseries": hist,
        "live_timeseries": live,
        "ingested_web_news": ingested_news,
        "ml_evaluation": ml_eval,
        "qa_evaluation": qa_eval,
        "rl_summary": {
            "algorithm": rl_dash.get("algorithm"),
            "hyperparameters": rl_dash.get("hyperparameters"),
            "total_episodes": rl_dash.get("total_episodes"),
            "cumulative_reward": rl_dash.get("cumulative_reward"),
            "best_policies": rl_dash.get("best_policies"),
            "scheduler": rl_dash.get("scheduler"),
        },
    }



class WalletTopUpRequest(BaseModel):
    amount_myr: float = Field(..., ge=5.0, le=1000.0)
    payment_method: str = Field(..., description="tng_ewallet | grabpay | boost | visa | mastercard | fpx")
    card_last4: Optional[str] = Field(default=None, max_length=4)
    note: Optional[str] = Field(default=None, max_length=120)

class WalletPayRequest(BaseModel):
    payment_method: str = Field(..., description="wallet | tng_ewallet | grabpay | boost | visa | mastercard | fpx")
    card_last4: Optional[str] = Field(default=None, max_length=4)

@app.get("/api/wallet/me")
def api_wallet_me(current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    return get_wallet_overview(int(current_user["id"]))

@app.post("/api/wallet/topup")
def api_wallet_topup(payload: WalletTopUpRequest, current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    return topup_wallet(int(current_user["id"]), payload.amount_myr, payload.payment_method, payload.card_last4, payload.note)

@app.post("/api/wallet/pay-pro")
def api_wallet_pay_pro(payload: WalletPayRequest, current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    return purchase_guard_pro(int(current_user["id"]), payload.payment_method, payload.card_last4)

@app.get("/api/admin/payments")
def api_admin_payments(_: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    return get_admin_payments_summary()

@app.get("/admin", response_class=HTMLResponse)
def serve_web_admin() -> HTMLResponse:
    fp = os.path.join(os.path.dirname(__file__), "web_admin", "index.html")
    if not os.path.exists(fp):
        return HTMLResponse("<h3>Web Admin portal file missing.</h3>", status_code=404)
    with open(fp, "r", encoding="utf-8") as f:
        return HTMLResponse(f.read())

@app.get("/api/health")
def health_check() -> Dict[str, Any]:
    bundle = ensure_model_loaded()
    conn = None
    try:
        conn = get_db_connection()
        with conn.cursor() as cursor:
            cursor.execute("SELECT 1 AS ok")
            cursor.fetchone()
            cursor.execute("SELECT COUNT(*) AS cnt FROM users")
            users_cnt = cursor.fetchone()["cnt"]
            cursor.execute("SELECT COUNT(*) AS cnt FROM hazard_reports")
            reports_cnt = cursor.fetchone()["cnt"]
            cursor.execute("SELECT COUNT(*) AS cnt FROM sarawak_facilities")
            facilities_cnt = cursor.fetchone()["cnt"]
        return {
            "status": "ok",
            "database": "connected",
            "users_count": users_cnt,
            "reports_count": reports_cnt,
            "sarawak_facilities_count": facilities_cnt,
            "ml_model": bundle["algorithm"],
            "ml_test_accuracy": bundle["cv_accuracy"],
            "ml_test_f1": bundle.get("test_weighted_f1"),
            "ml_training_rows": bundle["sample_count"],
        }
    except Exception as exc:
        raise HTTPException(status_code=503, detail=f"Database unavailable: {exc}")
    finally:
        if conn is not None:
            conn.close()


@app.get("/api/ml/evaluation")
def get_ml_evaluation_report() -> Dict[str, Any]:
    base_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    report_file = os.path.join(base_dir, "ml", "training_evaluation_report.json")
    if not os.path.exists(report_file):
        return retrain_model()
    with open(report_file, "r", encoding="utf-8") as f:
        return json.load(f)


@app.get("/api/districts")
def list_sarawak_districts() -> Dict[str, Any]:
    return {"districts": [str(d["name"]) for d in SARAWAK_DISTRICTS]}


@app.get("/api/facilities")
def list_sarawak_facilities(district: Optional[str] = Query(default=None)) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            if district:
                cursor.execute(
                    "SELECT * FROM sarawak_facilities WHERE district LIKE %s ORDER BY facility_name ASC LIMIT 200",
                    (f"%{district}%",),
                )
            else:
                cursor.execute("SELECT * FROM sarawak_facilities ORDER BY district ASC, facility_name ASC LIMIT 300")
            items = cursor.fetchall()
        return {"count": len(items), "items": items}
    finally:
        conn.close()


@app.post("/api/auth/register/send-pin")
def register_send_pin(payload: RegisterRequest) -> Dict[str, Any]:
    try:
        normalize_district(payload.registered_district)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    uname = payload.username.strip()
    email = payload.email.strip().lower()
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT id FROM users WHERE username=%s OR email=%s", (uname, email))
            if cursor.fetchone():
                raise HTTPException(status_code=409, detail="Username or email is already registered.")
            otp = f"{secrets.randbelow(900000) + 100000}"
            disp = send_registration_pin_email(email, uname, otp)
            if not disp.get("sent_via_smtp"):
                raise HTTPException(status_code=503, detail=f"Failed to send email PIN: {disp.get('reason')}")
            otp_hash = hashlib.sha256(otp.encode("utf-8")).hexdigest()
            cursor.execute("UPDATE pending_registrations SET used=1 WHERE email=%s AND used=0", (email,))
            cursor.execute(
                "INSERT INTO pending_registrations (email, otp_hash, expires_at) VALUES (%s, %s, DATE_ADD(UTC_TIMESTAMP(), INTERVAL 10 MINUTE))",
                (email, otp_hash),
            )
    finally:
        conn.close()
    return {
        "message": f"6-digit PIN sent to {mask_email(email)}. Please check your inbox/spam folder.",
        "email": email,
        "masked_email": mask_email(email),
        "sent_via_smtp": True,
    }


@app.post("/api/auth/register", status_code=status.HTTP_201_CREATED)
def register(payload: RegisterRequest) -> Dict[str, Any]:
    try:
        district = normalize_district(payload.registered_district)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    if not payload.otp_code or len(payload.otp_code.strip()) != 6:
        raise HTTPException(status_code=400, detail="Please verify your email with the 6-digit PIN first.")
    uname = payload.username.strip()
    email = payload.email.strip().lower()
    otp_hash = hashlib.sha256(payload.otp_code.strip().encode("utf-8")).hexdigest()
    pw_hash = hash_password(payload.password)
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                "SELECT id FROM pending_registrations WHERE email=%s AND otp_hash=%s AND used=0 AND expires_at > UTC_TIMESTAMP() ORDER BY id DESC LIMIT 1",
                (email, otp_hash),
            )
            rr = cursor.fetchone()
            if not rr:
                raise HTTPException(status_code=400, detail="Invalid or expired 6-digit email PIN.")
            try:
                cursor.execute(
                    "INSERT INTO users (username, email, password_hash, registered_district, role) VALUES (%s, %s, %s, %s, 'user')",
                    (uname, email, pw_hash, district),
                )
                user_id = cursor.lastrowid
                cursor.execute("UPDATE pending_registrations SET used=1 WHERE id=%s", (rr["id"],))
            except pymysql.err.IntegrityError:
                raise HTTPException(status_code=409, detail="Username or email is already registered.")
    finally:
        conn.close()
    token = create_access_token(user_id=user_id, username=uname, role="user")
    return {
        "access_token": token,
        "token_type": "bearer",
        "user": {
            "id": user_id,
            "username": uname,
            "email": email,
            "registered_district": district,
            "role": "user",
            "subscription_tier": "free",
            "avatar_url": None,
        },
    }


@app.post("/api/auth/login")
def login(payload: LoginRequest) -> Dict[str, Any]:
    identifier = payload.username_or_email.strip()
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT id, username, email, password_hash, registered_district, role, subscription_tier, avatar_filename, is_banned
                FROM users
                WHERE username = %s OR email = %s
                """,
                (identifier, identifier.lower()),
            )
            user = cursor.fetchone()
    finally:
        conn.close()

    if not user or not verify_password(payload.password, user["password_hash"]):
        raise HTTPException(status_code=401, detail="Invalid credentials.")
    if user["is_banned"] == 1:
        raise HTTPException(status_code=403, detail="Account has been suspended by administrator.")

    token = create_access_token(user_id=user["id"], username=user["username"], role=user["role"])
    return {
        "access_token": token,
        "token_type": "bearer",
        "user": {
            "id": user["id"],
            "username": user["username"],
            "email": user["email"],
            "registered_district": user["registered_district"],
            "role": user["role"],
            "subscription_tier": user.get("subscription_tier", "free"),
            "avatar_url": (f"/api/uploads/avatars/{user['avatar_filename']}" if user.get("avatar_filename") else None),
        },
    }


@app.post("/api/auth/forgot-username")
def forgot_username(payload: ForgotUsernameRequest) -> Dict[str, Any]:
    target_email = payload.email.strip().lower()
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                "SELECT username, email, is_banned FROM users WHERE email = %s",
                (target_email,),
            )
            user = cursor.fetchone()
    finally:
        conn.close()

    if not user:
        raise HTTPException(status_code=404, detail="No account is registered with that email.")
    if user["is_banned"] == 1:
        raise HTTPException(status_code=403, detail="Account is suspended.")

    disp = send_username_recovery_email(user["email"], user["username"])
    if not disp.get("sent_via_smtp"):
        raise HTTPException(status_code=503, detail=f"Failed to send email: {disp.get('reason')}")

    return {
        "message": f"Your username has been sent to {mask_email(user['email'])}. Please check your inbox.",
        "email_sent": True,
    }


@app.post("/api/auth/forgot-password")
def forgot_password(payload: ForgotPasswordRequest) -> Dict[str, Any]:
    identifier = payload.username_or_email.strip()
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT id, username, email, role, is_banned
                FROM users
                WHERE username = %s OR email = %s
                """,
                (identifier, identifier.lower()),
            )
            user = cursor.fetchone()
            if not user:
                raise HTTPException(status_code=404, detail="No account matches that username or email.")
            if user["is_banned"] == 1:
                raise HTTPException(status_code=403, detail="Account is suspended.")

            otp = f"{secrets.randbelow(900000) + 100000}"
            disp = send_reset_pin_email(user["email"], user["username"], otp)
            if not disp.get("sent_via_smtp"):
                raise HTTPException(status_code=503, detail=f"Failed to send verification email: {disp.get('reason')}")

            otp_hash = hashlib.sha256(otp.encode("utf-8")).hexdigest()
            cursor.execute("UPDATE password_resets SET used = 1 WHERE user_id = %s AND used = 0", (user["id"],))
            cursor.execute(
                """
                INSERT INTO password_resets (user_id, otp_hash, expires_at)
                VALUES (%s, %s, DATE_ADD(UTC_TIMESTAMP(), INTERVAL 10 MINUTE))
                """,
                (user["id"], otp_hash),
            )
    finally:
        conn.close()

    return {
        "message": f"A 6-digit PIN has been sent to {mask_email(user['email'])}. Valid for 10 minutes.",
        "email_sent": True,
    }


@app.post("/api/auth/reset-password")
def reset_password(payload: ResetPasswordRequest) -> Dict[str, Any]:
    identifier = payload.username_or_email.strip()
    otp_hash = hashlib.sha256(payload.otp_code.strip().encode("utf-8")).hexdigest()
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                "SELECT id, username, is_banned FROM users WHERE username = %s OR email = %s",
                (identifier, identifier.lower()),
            )
            user = cursor.fetchone()
            if not user or user["is_banned"] == 1:
                raise HTTPException(status_code=400, detail="Invalid password reset request.")

            cursor.execute(
                """
                SELECT id FROM password_resets
                WHERE user_id = %s AND otp_hash = %s AND used = 0 AND expires_at > UTC_TIMESTAMP()
                ORDER BY id DESC
                LIMIT 1
                """,
                (user["id"], otp_hash),
            )
            reset_row = cursor.fetchone()
            if not reset_row:
                raise HTTPException(status_code=400, detail="Invalid or expired 6-digit verification PIN.")

            new_hash = hash_password(payload.new_password)
            cursor.execute("UPDATE users SET password_hash = %s WHERE id = %s", (new_hash, user["id"]))
            cursor.execute("UPDATE password_resets SET used = 1 WHERE id = %s", (reset_row["id"],))
    finally:
        conn.close()

    return {
        "message": "Password reset successfully. Please log in with your new password.",
        "username": user["username"],
    }




class ChangePasswordValidateRequest(BaseModel):
    email: str = Field(..., min_length=5, max_length=120)
    current_password: str = Field(..., min_length=1, max_length=64)
    new_password: str = Field(..., min_length=6, max_length=64)

class ChangePasswordSendPinRequest(BaseModel):
    email: str = Field(..., min_length=5, max_length=120)
    current_password: str = Field(..., min_length=1, max_length=64)

class ChangePasswordConfirmRequest(BaseModel):
    current_password: str = Field(..., min_length=1, max_length=64)
    otp_code: str = Field(..., min_length=6, max_length=6)
    new_password: str = Field(..., min_length=6, max_length=64)

@app.post("/api/auth/change-password/validate")
def change_password_validate(payload: ChangePasswordValidateRequest, current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    uid = int(current_user["id"])
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT email, password_hash FROM users WHERE id=%s", (uid,))
            row = cursor.fetchone()
    finally:
        conn.close()
    if not row:
        raise HTTPException(status_code=404, detail="User not found.")
    if payload.email.strip().lower() != str(row["email"]).lower():
        raise HTTPException(status_code=400, detail="Email does not match your registered account email.")
    if not verify_password(payload.current_password, row["password_hash"]):
        raise HTTPException(status_code=400, detail="Current password is incorrect.")
    if payload.new_password == payload.current_password:
        raise HTTPException(status_code=400, detail="New password must be different from current password.")
    return {"ok": True, "email": row["email"], "masked_email": mask_email(row["email"])}

@app.post("/api/auth/change-password/send-pin")
def change_password_send_pin(payload: ChangePasswordSendPinRequest, current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    uid = int(current_user["id"])
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT id, username, email, password_hash FROM users WHERE id=%s", (uid,))
            row = cursor.fetchone()
            if not row:
                raise HTTPException(status_code=404, detail="User not found.")
            if payload.email.strip().lower() != str(row["email"]).lower():
                raise HTTPException(status_code=400, detail="Email does not match your registered account email.")
            if not verify_password(payload.current_password, row["password_hash"]):
                raise HTTPException(status_code=400, detail="Current password is incorrect.")
            otp = f"{secrets.randbelow(900000) + 100000}"
            disp = send_reset_pin_email(row["email"], row["username"], otp)
            if not disp.get("sent_via_smtp"):
                raise HTTPException(status_code=503, detail=f"Failed to send email PIN: {disp.get('reason')}")
            otp_hash = hashlib.sha256(otp.encode("utf-8")).hexdigest()
            cursor.execute("UPDATE password_resets SET used=1 WHERE user_id=%s AND used=0", (uid,))
            cursor.execute("INSERT INTO password_resets (user_id, otp_hash, expires_at) VALUES (%s, %s, DATE_ADD(UTC_TIMESTAMP(), INTERVAL 10 MINUTE))", (uid, otp_hash))
    finally:
        conn.close()
    return {
        "message": f"6-digit PIN sent to {mask_email(row['email'])}. Please check your inbox/spam folder.",
        "email": row["email"],
        "masked_email": mask_email(row["email"]),
        "sent_via_smtp": True,
    }


@app.post("/api/auth/change-password/confirm")
def change_password_confirm(payload: ChangePasswordConfirmRequest, current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    uid = int(current_user["id"])
    otp_hash = hashlib.sha256(payload.otp_code.strip().encode("utf-8")).hexdigest()
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT password_hash FROM users WHERE id=%s", (uid,))
            row = cursor.fetchone()
            if not row or not verify_password(payload.current_password, row["password_hash"]):
                raise HTTPException(status_code=400, detail="Current password is incorrect.")
            cursor.execute("SELECT id FROM password_resets WHERE user_id=%s AND otp_hash=%s AND used=0 AND expires_at > UTC_TIMESTAMP() ORDER BY id DESC LIMIT 1", (uid, otp_hash))
            rr = cursor.fetchone()
            if not rr:
                raise HTTPException(status_code=400, detail="Invalid or expired 6-digit PIN.")
            cursor.execute("UPDATE users SET password_hash=%s WHERE id=%s", (hash_password(payload.new_password), uid))
            cursor.execute("UPDATE password_resets SET used=1 WHERE id=%s", (rr["id"],))
    finally:
        conn.close()
    return {"message": "Password changed securely!"}

@app.post("/api/auth/profile")
def update_my_profile(
    payload: UpdateProfileRequest,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    user_id = int(current_user["id"])
    new_username = payload.new_username.strip() if payload.new_username else current_user["username"]
    new_district = current_user["registered_district"]
    if payload.registered_district:
        try:
            new_district = normalize_district(payload.registered_district)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc))

    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT password_hash FROM users WHERE id = %s", (user_id,))
            row = cursor.fetchone()
            if not row:
                raise HTTPException(status_code=404, detail="User not found.")

            new_pw_hash = row["password_hash"]
            if payload.new_password:
                raise HTTPException(
                    status_code=400,
                    detail="Password changes require 6-digit Email PIN verification. Please use Reset Password via Email PIN.",
                )

            try:
                cursor.execute(
                    """
                    UPDATE users
                    SET username = %s, registered_district = %s, password_hash = %s
                    WHERE id = %s
                    """,
                    (new_username, new_district, new_pw_hash, user_id),
                )
            except pymysql.err.IntegrityError:
                raise HTTPException(status_code=409, detail="Username is already taken by another user.")

            cursor.execute(
                "SELECT id, username, email, registered_district, role FROM users WHERE id = %s",
                (user_id,),
            )
            updated = cursor.fetchone()
    finally:
        conn.close()

    new_token = create_access_token(
        user_id=updated["id"],
        username=updated["username"],
        role=updated["role"],
    )
    af = updated.pop("avatar_filename", None)
    updated["avatar_url"] = f"/api/uploads/avatars/{af}" if af else None
    return {
        "message": "Profile updated successfully.",
        "access_token": new_token,
        "user": updated,
    }


@app.get("/api/auth/me")
def get_me(current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    return {"user": current_user}

@app.post("/api/auth/avatar")
def upload_my_avatar(avatar: UploadFile = File(...), current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    new_name = _strip_exif_and_save_photo(avatar)
    uid = int(current_user["id"])
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT avatar_filename FROM users WHERE id=%s", (uid,))
            old = cursor.fetchone()
            cursor.execute("UPDATE users SET avatar_filename=%s WHERE id=%s", (new_name, uid))
            cursor.execute("SELECT id, username, email, registered_district, role, subscription_tier, avatar_filename FROM users WHERE id=%s", (uid,))
            updated = cursor.fetchone()
    finally:
        conn.close()
    if old and old.get("avatar_filename"):
        old_path = os.path.join(settings.UPLOAD_DIR, os.path.basename(old["avatar_filename"]))
        try:
            if os.path.exists(old_path): os.remove(old_path)
        except OSError:
            pass
    af = updated.pop("avatar_filename", None)
    updated["avatar_url"] = f"/api/uploads/avatars/{af}" if af else None
    return {"message": "Profile photo updated!", "user": updated}

@app.get("/api/uploads/avatars/{filename}")
def view_user_avatar(filename: str) -> FileResponse:
    safe = os.path.basename(filename)
    if safe != filename or not safe.endswith(".jpg"):
        raise HTTPException(status_code=400, detail="Invalid filename.")
    fp = os.path.join(settings.UPLOAD_DIR, safe)
    if not os.path.exists(fp):
        raise HTTPException(status_code=404, detail="Avatar not found.")
    return FileResponse(fp, media_type="image/jpeg")



@app.get("/api/dengue-info")
def get_dengue_info() -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM dengue_resources ORDER BY id ASC")
            items = cursor.fetchall()
        return {"count": len(items), "items": items}
    finally:
        conn.close()


@app.get("/api/prevention-guidelines")
def get_prevention_guidelines() -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM prevention_guidelines ORDER BY sort_order ASC, id ASC")
            items = cursor.fetchall()
        return {"count": len(items), "items": items}
    finally:
        conn.close()


@app.get("/api/news")
def get_dengue_news(district: Optional[str] = Query(default=None)) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            if district:
                cursor.execute(
                    """
                    SELECT * FROM dengue_news
                    WHERE district = %s OR district = 'Sarawak'
                    ORDER BY published_date DESC, id DESC
                    """,
                    (district,),
                )
            else:
                cursor.execute("SELECT * FROM dengue_news ORDER BY published_date DESC, id DESC")
            items = cursor.fetchall()
        return {"count": len(items), "items": items}
    finally:
        conn.close()


@app.get("/api/map/risk-summary")
def get_map_risk_summary() -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        counts = _active_counts_by_district(conn)
        news_warns = _recent_news_warnings_by_district(conn)
        district_risks = predict_all_districts(counts, news_warns)
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT id, district, title, public_latitude, public_longitude, status, is_locked, created_at
                FROM hazard_reports
                WHERE status IN ('active', 'under_review', 'verified')
                ORDER BY created_at DESC
                """
            )
            anonymized_pins = cursor.fetchall()
        return {
            "pdpa_note": "Map pins use rounded public grid coordinates and exclude usernames/photos.",
            "districts": district_risks,
            "anonymized_pins": anonymized_pins,
        }
    finally:
        conn.close()


@app.get("/api/alerts/my-region")
def get_my_region_alert(
    lat: Optional[float] = Query(default=None, ge=-90, le=90),
    lon: Optional[float] = Query(default=None, ge=-180, le=180),
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    if lat is not None and lon is not None:
        target_district = find_nearest_district(lat, lon)
        location_source = "gps_nearest_district"
    else:
        target_district = str(current_user["registered_district"])
        location_source = "registered_district"

    conn = get_db_connection()
    try:
        counts = _active_counts_by_district(conn)
        news_warns = _recent_news_warnings_by_district(conn)
        district_risks = predict_all_districts(counts, news_warns)
        matched = next((d for d in district_risks if d["district"] == target_district), district_risks[0])

        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT id, title, summary, district, severity, source_name, published_date
                FROM dengue_news
                WHERE (district = %s OR district = 'Sarawak') AND severity IN ('advisory', 'warning')
                ORDER BY published_date DESC
                LIMIT 3
                """,
                (target_district,),
            )
            alerts = cursor.fetchall()
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT t.id, t.title, t.scheduled_at
                FROM community_tasks t
                LEFT JOIN task_participants p ON p.task_id = t.id AND p.user_id = %s
                WHERE (t.target_district = %s OR t.target_district = 'Sarawak')
                  AND t.status IN ('open', 'claimed')
                  AND p.id IS NULL
                ORDER BY t.id DESC
                LIMIT 3
                """,
                (current_user["id"], target_district),
            )
            pending_tasks = cursor.fetchall()
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT t.id, t.title, t.scheduled_at
                FROM community_tasks t
                LEFT JOIN task_participants p ON p.task_id = t.id AND p.user_id = %s
                WHERE (t.target_district = %s OR t.target_district = 'Sarawak')
                  AND t.status IN ('open', 'claimed')
                  AND p.id IS NULL
                ORDER BY t.id DESC
                LIMIT 3
                """,
                (current_user["id"], target_district),
            )
            pending_tasks = cursor.fetchall()
    finally:
        conn.close()

    should_warn = matched["risk_level"] in ("Medium", "High") or len(pending_tasks) > 0 or any(
        a["severity"] == "warning" for a in alerts
    )
    return {
        "checked_district": target_district,
        "location_source": location_source,
        "risk_score": matched["risk_score"],
        "risk_level": matched["risk_level"],
        "active_reports": matched["active_reports"],
        "should_notify_warning": should_warn,
                "latest_task_id": pending_tasks[0]["id"] if pending_tasks else None,
        "warning_title": (
            f"New Activity in {target_district}: {pending_tasks[0]['title']}"
            if pending_tasks
            else (
                f"Dengue {matched['risk_level']} Risk Alert: {target_district}"
                if should_warn
                else f"Area Status Normal: {target_district}"
            )
        ),
        "warning_message": (
            (
                f"Scheduled: {pending_tasks[0]['scheduled_at'] or 'Soon'}. Tap Tasks & Reports to reply Yes/No! "
                if pending_tasks
                else ""
            )
            + f"Risk index in {target_district} is {matched['risk_score']}/100 ({matched['risk_level']}) "
            f"with {matched['active_reports']} active report(s)."
        ),
        "news_alerts": alerts,
        "pending_tasks_count": len(pending_tasks),
        "pending_tasks_count": len(pending_tasks),
    }


@app.post("/api/reports", status_code=status.HTTP_201_CREATED)
def create_hazard_report(
    district: str = Form(...),
    title: str = Form(..., min_length=4, max_length=180),
    description: str = Form(..., min_length=8, max_length=2000),
    latitude: float = Form(..., ge=-90, le=90),
    longitude: float = Form(..., ge=-180, le=180),
    photo: Optional[UploadFile] = File(default=None),
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    try:
        clean_district = normalize_district(district)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    saved_filename: Optional[str] = None
    if photo is not None and photo.filename:
        saved_filename = _strip_exif_and_save_photo(photo)

    if clean_district != "Kuching" and abs(latitude - 1.5533) < 0.03 and abs(longitude - 110.3592) < 0.03:
        dmatch = next((d for d in SARAWAK_DISTRICTS if str(d["name"]) == clean_district), None)
        if dmatch:
            latitude, longitude = float(dmatch["lat"]), float(dmatch["lon"])
    public_lat = round(latitude, 2)
    public_lon = round(longitude, 2)

    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO hazard_reports (
                    user_id, district, title, description,
                    exact_latitude, exact_longitude, public_latitude, public_longitude,
                    photo_filename
                ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
                """,
                (
                    current_user["id"],
                    clean_district,
                    title.strip(),
                    description.strip(),
                    latitude,
                    longitude,
                    public_lat,
                    public_lon,
                    saved_filename,
                ),
            )
            report_id = cursor.lastrowid
    finally:
        conn.close()

    return {
        "message": "Report submitted securely. Identity and photo metadata are anonymized from public users.",
        "report_id": report_id,
        "district": clean_district,
        "public_latitude": public_lat,
        "public_longitude": public_lon,
        "exif_stripped": saved_filename is not None,
    }


@app.get("/api/reports")
def list_public_reports(district: Optional[str] = Query(default=None)) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            base_sql = """
                SELECT
                    r.id, r.district, r.title, r.description,
                    r.public_latitude, r.public_longitude,
                    r.photo_filename, r.status, r.is_locked, r.created_at,
                    (SELECT COUNT(*) FROM report_comments c WHERE c.report_id = r.id) AS comment_count
                FROM hazard_reports r
                WHERE r.status IN ('active', 'under_review', 'verified')
            """
            if district:
                cursor.execute(base_sql + " AND r.district = %s ORDER BY r.created_at DESC", (district,))
            else:
                cursor.execute(base_sql + " ORDER BY r.created_at DESC")
            rows = cursor.fetchall()
    finally:
        conn.close()

    sanitized: List[Dict[str, Any]] = []
    for r in rows:
        has_photo = bool(r["photo_filename"])
        is_verified = (r["status"] == "verified")
        photo_url = f"/api/uploads/public/{r['photo_filename']}" if (has_photo and is_verified) else None
        photo_notice = ("✓ Approved Photo (EXIF Stripped)" if is_verified else "Photo pending Admin approval") if has_photo else "No photo"

        sanitized.append(
            {
                "id": r["id"],
                "author_display": "Anonymous",
                "district": r["district"],
                "title": r["title"],
                "description": r["description"],
                "public_latitude": float(r["public_latitude"]),
                "public_longitude": float(r["public_longitude"]),
                "has_photo": has_photo,
                "photo_url": photo_url,
                "photo_notice": photo_notice,
                "status": r["status"],
                "is_locked": bool(r["is_locked"]),
                "comment_count": int(r["comment_count"]),
                "max_comments": settings.MAX_COMMENTS_PER_REPORT,
                "created_at": r["created_at"],
            }
        )
    return {"count": len(sanitized), "items": sanitized}


@app.get("/api/reports/{report_id}/comments")
def list_report_comments(report_id: int) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                "SELECT id, status, is_locked FROM hazard_reports WHERE id = %s",
                (report_id,),
            )
            report = cursor.fetchone()
            if not report or report["status"] == "removed_fake":
                raise HTTPException(status_code=404, detail="Report not found.")

            cursor.execute(
                """
                SELECT id, comment_text, created_at
                FROM report_comments
                WHERE report_id = %s
                ORDER BY created_at ASC, id ASC
                """,
                (report_id,),
            )
            rows = cursor.fetchall()
    finally:
        conn.close()

    items = [
        {
            "id": row["id"],
            "author_display": "Anonymous",
            "comment_text": row["comment_text"],
            "created_at": row["created_at"],
        }
        for row in rows
    ]
    return {
        "report_id": report_id,
        "is_locked": bool(report["is_locked"]) or len(items) >= settings.MAX_COMMENTS_PER_REPORT,
        "comment_count": len(items),
        "max_comments": settings.MAX_COMMENTS_PER_REPORT,
        "items": items,
    }


@app.post("/api/reports/{report_id}/comments", status_code=status.HTTP_201_CREATED)
def add_report_comment(
    report_id: int,
    payload: CommentRequest,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    conn = get_db_connection()
    conn.autocommit(False)
    try:
        conn.begin()
        with conn.cursor() as cursor:
            cursor.execute(
                "SELECT id, status, is_locked FROM hazard_reports WHERE id = %s FOR UPDATE",
                (report_id,),
            )
            report = cursor.fetchone()
            if not report or report["status"] == "removed_fake":
                raise HTTPException(status_code=404, detail="Report not found.")
            if report["is_locked"] == 1:
                raise HTTPException(
                    status_code=400,
                    detail="Comment box is locked (maximum 5 comments reached).",
                )

            cursor.execute(
                "SELECT COUNT(*) AS cnt FROM report_comments WHERE report_id = %s",
                (report_id,),
            )
            cnt = int(cursor.fetchone()["cnt"])
            if cnt >= settings.MAX_COMMENTS_PER_REPORT:
                cursor.execute("UPDATE hazard_reports SET is_locked = 1 WHERE id = %s", (report_id,))
                conn.commit()
                raise HTTPException(
                    status_code=400,
                    detail="Comment box is locked (maximum 5 comments reached).",
                )

            cursor.execute(
                """
                INSERT INTO report_comments (report_id, user_id, comment_text)
                VALUES (%s, %s, %s)
                """,
                (report_id, current_user["id"], payload.comment_text.strip()),
            )
            comment_id = cursor.lastrowid
            new_count = cnt + 1
            locked_now = new_count >= settings.MAX_COMMENTS_PER_REPORT
            if locked_now:
                cursor.execute("UPDATE hazard_reports SET is_locked = 1 WHERE id = %s", (report_id,))
        conn.commit()
    except HTTPException:
        conn.rollback()
        raise
    except Exception as exc:
        conn.rollback()
        raise HTTPException(status_code=500, detail=f"Failed to post comment: {exc}")
    finally:
        conn.close()

    return {
        "message": "Comment posted." + (" Thread is now locked (5/5)." if locked_now else ""),
        "comment_id": comment_id,
        "comment_count": new_count,
        "is_locked": locked_now,
    }


@app.post("/api/reports/{report_id}/flag", status_code=status.HTTP_201_CREATED)
def flag_fake_report(
    report_id: int,
    payload: FlagRequest,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT id, status FROM hazard_reports WHERE id = %s", (report_id,))
            report = cursor.fetchone()
            if not report or report["status"] == "removed_fake":
                raise HTTPException(status_code=404, detail="Report not found.")

            try:
                cursor.execute(
                    """
                    INSERT INTO abuse_reports (target_report_id, reported_by_user_id, reason)
                    VALUES (%s, %s, %s)
                    """,
                    (report_id, current_user["id"], payload.reason.strip()),
                )
            except pymysql.err.IntegrityError:
                raise HTTPException(status_code=400, detail="You have already flagged this report.")

            cursor.execute(
                "UPDATE hazard_reports SET status = 'under_review' WHERE id = %s AND status = 'active'",
                (report_id,),
            )
    finally:
        conn.close()

    return {"message": "Report flagged. Administrators have been notified for review."}



class CreateTaskRequest(BaseModel):
    title: str = Field(..., min_length=4, max_length=200)
    target_district: str = Field(..., min_length=3, max_length=80)
    description: str = Field(..., min_length=8, max_length=3000)
    priority: str = Field(default="normal", description="normal | urgent")
    assigned_to_username: Optional[str] = Field(default=None)
    scheduled_at: Optional[str] = Field(default=None, description="YYYY-MM-DD HH:MM")


# -------------------- Community Action Tasks Endpoints --------------------
@app.get("/api/tasks")
def list_community_tasks(
    district: Optional[str] = Query(default=None),
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            sql = """
                SELECT t.*,
                       creator.username AS admin_creator_username,
                       assigned.username AS assigned_username,
                       claimed.username AS claimed_username,
                       (SELECT COUNT(*) FROM task_participants p WHERE p.task_id = t.id AND p.response = 'yes') AS yes_count,
                       (SELECT COUNT(*) FROM task_participants p WHERE p.task_id = t.id AND p.response = 'no') AS no_count,
                       (SELECT p.response FROM task_participants p WHERE p.task_id = t.id AND p.user_id = %s LIMIT 1) AS my_response
                FROM community_tasks t
                JOIN users creator ON t.created_by_admin_id = creator.id
                LEFT JOIN users assigned ON t.assigned_to_user_id = assigned.id
                LEFT JOIN users claimed ON t.claimed_by_user_id = claimed.id
                WHERE 1=1
            """
            my_id = int(current_user["id"])
            params: List[Any] = [my_id]
            if district and district != "All":
                sql += " AND (t.target_district = %s OR t.target_district = 'Sarawak')"
                params.append(district)

            sql += " ORDER BY CASE WHEN t.status = 'open' THEN 1 WHEN t.status = 'claimed' THEN 2 WHEN t.status = 'submitted' THEN 3 ELSE 4 END, t.id DESC"
            cursor.execute(sql, tuple(params))
            rows = cursor.fetchall()
    finally:
        conn.close()

    my_id = int(current_user["id"])
    sanitized: List[Dict[str, Any]] = []
    for r in rows:
        is_mine = r.get("claimed_by_user_id") == my_id or r.get("assigned_to_user_id") == my_id
        sanitized.append({
            "id": r["id"],
            "title": r["title"],
            "target_district": r["target_district"],
            "description": r["description"],
            "priority": r["priority"],
            "status": r["status"],
            "is_assigned_to_me": r.get("assigned_to_user_id") == my_id,
            "is_claimed_by_me": r.get("claimed_by_user_id") == my_id,
            "can_claim": r["status"] == "open" and (r.get("assigned_to_user_id") is None or r.get("assigned_to_user_id") == my_id),
            "yes_count": int(r.get("yes_count") or 0), "no_count": int(r.get("no_count") or 0), "my_response": r.get("my_response"), "claimed_display": "Claimed by You" if r.get("claimed_by_user_id") == my_id else ("Assigned/Claimed" if r.get("claimed_by_user_id") else "Open to Community"),
            "completion_notes": r["completion_notes"],
            "has_completion_photo": bool(r["completion_photo_filename"]),
            "banner_url": f"/api/uploads/public/{r['task_banner_filename']}" if r.get("task_banner_filename") else None,
            "scheduled_at": str(r["scheduled_at"]) if r.get("scheduled_at") else None,
            "submitted_at": str(r["submitted_at"]) if r["submitted_at"] else None,
            "approved_at": str(r["approved_at"]) if r["approved_at"] else None,
            "created_at": str(r["created_at"]) if r["created_at"] else None,
        })
    return {"count": len(sanitized), "items": sanitized}



class TaskRsvpRequest(BaseModel):
    response: str = Field(..., description="yes | no")


@app.post("/api/tasks/{task_id}/rsvp")
def rsvp_community_task(
    task_id: int,
    payload: TaskRsvpRequest,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    choice = payload.response.strip().lower()
    if choice not in ("yes", "no"):
        raise HTTPException(status_code=400, detail="Response must be 'yes' or 'no'.")

    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT id, title, target_district, status FROM community_tasks WHERE id = %s", (task_id,))
            task = cursor.fetchone()
            if not task:
                raise HTTPException(status_code=404, detail="Activity/task not found.")

            cursor.execute(
                """
                INSERT INTO task_participants (task_id, user_id, response)
                VALUES (%s, %s, %s)
                ON DUPLICATE KEY UPDATE response = VALUES(response), updated_at = UTC_TIMESTAMP()
                """,
                (task_id, current_user["id"], choice),
            )
            if choice == "yes":
                cursor.execute(
                    "UPDATE community_tasks SET status = 'claimed', claimed_by_user_id = %s WHERE id = %s AND status = 'open'",
                    (current_user["id"], task_id),
                )
    finally:
        conn.close()

    msg = "Confirmed! You have joined this activity." if choice == "yes" else "Recorded. You declined this activity."
    return {"message": msg, "task_id": task_id, "my_response": choice}

@app.post("/api/tasks/{task_id}/claim")
def claim_community_task(
    task_id: int,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM community_tasks WHERE id = %s", (task_id,))
            task = cursor.fetchone()
            if not task:
                raise HTTPException(status_code=404, detail="Task not found.")
            if task["status"] != "open":
                raise HTTPException(status_code=400, detail="Task has already been claimed or completed.")
            if task["assigned_to_user_id"] and task["assigned_to_user_id"] != current_user["id"]:
                raise HTTPException(status_code=403, detail="This task is specifically assigned to another volunteer.")

            cursor.execute(
                """
                UPDATE community_tasks
                SET status = 'claimed',
                    claimed_by_user_id = %s,
                    claimed_at = UTC_TIMESTAMP()
                WHERE id = %s AND status = 'open'
                """,
                (current_user["id"], task_id),
            )
    finally:
        conn.close()

    return {"message": f"Task #{task_id} successfully claimed! Please carry out the inspection/clean-up and submit completion notes."}


@app.post("/api/tasks/{task_id}/submit")
def submit_task_completion(
    task_id: int,
    completion_notes: str = Form(..., min_length=6, max_length=2000),
    photo: Optional[UploadFile] = File(default=None),
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    saved_filename: Optional[str] = None
    if photo is not None and photo.filename:
        saved_filename = _strip_exif_and_save_photo(photo)

    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM community_tasks WHERE id = %s", (task_id,))
            task = cursor.fetchone()
            if not task:
                raise HTTPException(status_code=404, detail="Task not found.")
            if task["claimed_by_user_id"] != current_user["id"]:
                raise HTTPException(status_code=403, detail="You can only submit completion for tasks you have claimed.")
            if task["status"] not in ("claimed", "open"):
                raise HTTPException(status_code=400, detail="Task is already submitted or approved.")

            cursor.execute(
                """
                UPDATE community_tasks
                SET status = 'submitted',
                    completion_notes = %s,
                    completion_photo_filename = COALESCE(%s, completion_photo_filename),
                    submitted_at = UTC_TIMESTAMP()
                WHERE id = %s
                """,
                (completion_notes.strip(), saved_filename, task_id),
            )
    finally:
        conn.close()

    return {"message": "Completion proof submitted. An MOH Administrator will review and approve your action!"}


@app.get("/api/admin/tasks")
def admin_list_community_tasks(
    current_admin: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            admin_dist = current_admin.get('registered_district', 'Kuching')
            cursor.execute(
                """
                SELECT t.*,
                       creator.username AS admin_creator_username,
                       assigned.username AS assigned_username,
                       assigned.email AS assigned_email,
                       claimed.username AS claimed_username,
                       claimed.email AS claimed_email,
                       (SELECT COUNT(*) FROM task_participants p WHERE p.task_id = t.id AND p.response = 'yes') AS yes_count,
                       (SELECT COUNT(*) FROM task_participants p WHERE p.task_id = t.id AND p.response = 'no') AS no_count,
                       (SELECT GROUP_CONCAT(u.username SEPARATOR ', ') FROM task_participants p JOIN users u ON p.user_id = u.id WHERE p.task_id = t.id AND p.response = 'yes') AS joined_users_list
                FROM community_tasks t
                JOIN users creator ON t.created_by_admin_id = creator.id
                LEFT JOIN users assigned ON t.assigned_to_user_id = assigned.id
                LEFT JOIN users claimed ON t.claimed_by_user_id = claimed.id
                WHERE (t.target_district = %s OR %s = 'Sarawak')
                ORDER BY CASE WHEN t.status = 'submitted' THEN 1 WHEN t.status = 'claimed' THEN 2 WHEN t.status = 'open' THEN 3 ELSE 4 END, t.id DESC
                """, (admin_dist, admin_dist))
            rows = cursor.fetchall()
    finally:
        conn.close()

    for r in rows:
        r["yes_count"] = int(r.get("yes_count") or 0)
        r["no_count"] = int(r.get("no_count") or 0)
        r["joined_users_list"] = r.get("joined_users_list") or ""
        r["photo_url"] = f"/api/admin/uploads/{r['completion_photo_filename']}" if r.get("completion_photo_filename") else None
        r["banner_url"] = f"/api/uploads/public/{r['task_banner_filename']}" if r.get("task_banner_filename") else None
        r["created_at"] = str(r["created_at"]) if r.get("created_at") else None
        r["claimed_at"] = str(r["claimed_at"]) if r.get("claimed_at") else None
        r["submitted_at"] = str(r["submitted_at"]) if r.get("submitted_at") else None
        r["approved_at"] = str(r["approved_at"]) if r.get("approved_at") else None

    return {"count": len(rows), "items": rows}


@app.post("/api/admin/tasks", status_code=status.HTTP_201_CREATED)
def admin_create_community_task(
    title: str = Form(..., min_length=4, max_length=200),
    target_district: str = Form(..., min_length=3, max_length=80),
    description: str = Form(..., min_length=6, max_length=3000),
    priority: str = Form(default="normal"),
    assigned_to_username: Optional[str] = Form(default=None),
    scheduled_at: Optional[str] = Form(default=None),
    banner_photo: Optional[UploadFile] = File(default=None),
    current_admin: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    admin_dist = current_admin.get('registered_district', 'Kuching')
    actual_dist = admin_dist if admin_dist != 'Sarawak' else target_district
    try:
        clean_district = normalize_district(actual_dist)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    prio = priority.strip().lower()
    if prio not in ("normal", "urgent"):
        prio = "normal"

    saved_banner: Optional[str] = None
    if banner_photo is not None and banner_photo.filename:
        saved_banner = _strip_exif_and_save_photo(banner_photo)

    assigned_user_id: Optional[int] = None
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            if assigned_to_username and assigned_to_username.strip():
                uname = assigned_to_username.strip()
                cursor.execute("SELECT id FROM users WHERE username = %s OR email = %s", (uname, uname.lower()))
                target = cursor.fetchone()
                if not target:
                    raise HTTPException(status_code=404, detail=f"Assigned staff/user '{uname}' not found.")
                assigned_user_id = int(target["id"])

            cursor.execute(
                """
                INSERT INTO community_tasks (
                    created_by_admin_id, target_district, assigned_to_user_id,
                    title, description, scheduled_at, task_banner_filename, priority, status
                ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, 'open')
                """,
                (
                    current_admin["id"],
                    clean_district,
                    assigned_user_id,
                    title.strip(),
                    description.strip(),
                    scheduled_at.strip() if scheduled_at else None,
                    saved_banner,
                    prio,
                ),
            )
            task_id = cursor.lastrowid
    finally:
        conn.close()

    return {
        "message": f"Action activity #{task_id} successfully published to {clean_district} with campaign media!",
        "task_id": task_id,
        "has_banner": saved_banner is not None,
    }


@app.post("/api/admin/tasks/{task_id}/approve")
def admin_approve_community_task(
    task_id: int,
    current_admin: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    conn = get_db_connection()
    task_district = "Kuching"
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM community_tasks WHERE id = %s", (task_id,))
            task = cursor.fetchone()
            if not task:
                raise HTTPException(status_code=404, detail="Task not found.")
            if current_admin.get("registered_district", "Kuching") != "Sarawak" and str(task["target_district"]).lower() != current_admin.get("registered_district", "Kuching").lower():
                raise HTTPException(status_code=403, detail="Cannot approve tasks from another district.")
            if task["status"] != "submitted":
                raise HTTPException(status_code=400, detail="Only submitted tasks can be approved.")

            task_district = str(task["target_district"])
            cursor.execute(
                """
                UPDATE community_tasks
                SET status = 'approved_resolved',
                    approved_at = UTC_TIMESTAMP()
                WHERE id = %s
                """,
                (task_id,),
            )
    finally:
        conn.close()

    # Reward Q-Learning agent with +1.5 for a verified community clean-up
    apply_q_learning_update(
        district=task_district,
        state_key="med_active",
        action_id=2,
        reward=1.5,
        next_state_key="low_quiet",
        trigger_source="community_task_resolved",
        reason=f"Action task #{task_id} completed & verified resolved in {task_district}; environmental hazard eliminated.",
    )

    return {"message": f"Task #{task_id} marked as APPROVED & RESOLVED! RL reward +1.5 applied."}


class HomeKitSubscribeRequest(BaseModel):
    delivery_name: str = Field(..., min_length=2, max_length=100)
    phone_number: str = Field(..., min_length=8, max_length=30)
    delivery_address: str = Field(..., min_length=6, max_length=500)
    district: str = Field(..., min_length=3, max_length=80)


@app.get("/api/subscriptions/my-kit")
def get_my_home_kit(current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                SELECT id, delivery_name, phone_number, delivery_address, district,
                       plan_type, status, next_delivery_date, items_summary, created_at
                FROM home_kit_subscriptions
                WHERE user_id = %s
                ORDER BY id DESC LIMIT 1
                """,
                (current_user["id"],),
            )
            sub = cursor.fetchone()
    finally:
        conn.close()

    if not sub:
        return {"has_subscription": False, "subscription": None}

    sub["next_delivery_date"] = str(sub["next_delivery_date"])
    sub["created_at"] = str(sub["created_at"])
    return {"has_subscription": True, "subscription": sub}


@app.post("/api/subscriptions/subscribe-kit")
def subscribe_home_kit(
    payload: HomeKitSubscribeRequest,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT id FROM home_kit_subscriptions WHERE user_id = %s", (current_user["id"],))
            existing = cursor.fetchone()
            if existing:
                cursor.execute(
                    """
                    UPDATE home_kit_subscriptions
                    SET delivery_name = %s, phone_number = %s, delivery_address = %s,
                        district = %s, status = 'active',
                        next_delivery_date = DATE_ADD(CURDATE(), INTERVAL 7 DAY)
                    WHERE id = %s
                    """,
                    (payload.delivery_name.strip(), payload.phone_number.strip(),
                     payload.delivery_address.strip(), payload.district.strip(), existing["id"]),
                )
                sub_id = existing["id"]
            else:
                cursor.execute(
                    """
                    INSERT INTO home_kit_subscriptions (
                        user_id, delivery_name, phone_number, delivery_address, district,
                        plan_type, status, next_delivery_date
                    ) VALUES (%s, %s, %s, %s, %s, 'quarterly_care_pack', 'active', DATE_ADD(CURDATE(), INTERVAL 7 DAY))
                    """,
                    (current_user["id"], payload.delivery_name.strip(), payload.phone_number.strip(),
                     payload.delivery_address.strip(), payload.district.strip()),
                )
                sub_id = cursor.lastrowid
    finally:
        conn.close()

    return {
        "message": "Dengue-Safe Home Kit subscribed (RM 19.90/quarter). First delivery scheduled within 7 days!",
        "subscription_id": sub_id,
        "items": "4x Abate 1SG larvicide, 1x Organic Repellent, 2x Drain mesh",
    }


@app.post("/api/subscriptions/cancel-kit")
def cancel_home_kit(current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("UPDATE home_kit_subscriptions SET status = 'cancelled' WHERE user_id = %s", (current_user["id"],))
    finally:
        conn.close()
    return {"message": "Home kit subscription paused/cancelled successfully."}


@app.get("/api/admin/financial-roi")
def get_admin_financial_roi(_: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM council_contracts WHERE status = 'active'")
            councils = cursor.fetchall()
            cursor.execute("SELECT COUNT(*) AS active_subs FROM home_kit_subscriptions WHERE status = 'active'")
            b2c_count = int(cursor.fetchone()["active_subs"])
    finally:
        conn.close()

    b2g_annual_revenue = sum(float(c["annual_fee"]) for c in councils)
    # Annualized B2C (RM 19.90 x 4 quarters = RM 79.60/year)
    cursor_pro_sql = 'SELECT COUNT(*) AS cnt FROM users WHERE subscription_tier = "pro"'
    conn2 = get_db_connection()
    try:
        with conn2.cursor() as c2:
            c2.execute(cursor_pro_sql)
            pro_cnt = int(c2.fetchone()['cnt'])
    finally:
        conn2.close()
    b2c_annual_revenue = (b2c_count * 79.60) + (pro_cnt * 118.80)
    total_revenue = b2g_annual_revenue + b2c_annual_revenue

    annual_operating_cost = 35000.0 # Platform infrastructure & maintenance
    net_profit = max(total_revenue - annual_operating_cost, 0.0)
    roi_percent = round((net_profit / annual_operating_cost) * 100.0, 1)

    # Social Public Value & Cost Avoidance
    total_fogging_savings = sum(float(c["estimated_fogging_savings"]) for c in councils)
    total_prevented_cases = sum(int(c["prevented_hospitalizations"]) for c in councils)
    hospital_savings = total_prevented_cases * 3500.0 # RM 3,500 govt hospital subsidy per dengue admission
    total_social_savings = total_fogging_savings + hospital_savings

    return {
        "financial_summary": {
            "total_arr_myr": round(total_revenue, 2),
            "annual_cost_myr": annual_operating_cost,
            "net_profit_myr": round(net_profit, 2),
            "financial_roi_pct": roi_percent,
            "payback_months": round((annual_operating_cost / max(total_revenue / 12, 1.0)), 1),
        },
        "revenue_streams": {
            "b2g_councils_count": len(councils),
            "b2g_annual_myr": b2g_annual_revenue,
            "b2c_subscribers_count": b2c_count,
            "b2c_annual_myr": round(b2c_annual_revenue, 2),
        },
        "social_cost_avoidance": {
            "municipal_fogging_saved_myr": total_fogging_savings,
            "hospital_subsidies_saved_myr": hospital_savings,
            "prevented_hospitalizations": total_prevented_cases,
            "total_public_savings_myr": total_social_savings,
        },
        "active_council_contracts": councils,
    }


class AiAskRequest(BaseModel):
    question: str = Field(..., min_length=2, max_length=400)


def _user_has_pro_access(cursor: Any, user: Dict[str, Any]) -> bool:
    if user.get("role") == "admin" or user.get("subscription_tier") == "pro":
        return True
    cursor.execute("SELECT COUNT(*) AS cnt FROM home_kit_subscriptions WHERE user_id = %s AND status = 'active'", (user["id"],))
    return int(cursor.fetchone()["cnt"]) > 0


@app.get("/api/ai/quota")
def get_ai_quota(current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            is_pro = _user_has_pro_access(cursor, current_user)
            cursor.execute("SELECT COUNT(*) AS cnt FROM ai_chat_logs WHERE user_id = %s", (current_user["id"],))
            used = int(cursor.fetchone()["cnt"])
    finally:
        conn.close()

    free_limit = 2
    return {
        "is_pro": is_pro,
        "subscription_tier": "pro" if is_pro else "free",
        "free_limit": free_limit,
        "used_count": used,
        "remaining_free": -1 if is_pro else max(free_limit - used, 0),
    }


@app.post("/api/ai/ask")
def ask_ai_advisor(
    payload: AiAskRequest,
    current_user: Dict[str, Any] = Depends(get_current_user),
) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            is_pro = _user_has_pro_access(cursor, current_user)
            cursor.execute("SELECT COUNT(*) AS cnt FROM ai_chat_logs WHERE user_id = %s", (current_user["id"],))
            used = int(cursor.fetchone()["cnt"])
            if not is_pro and used >= 2:
                raise HTTPException(
                    status_code=402,
                    detail="Free AI Advisor quota (2/2) reached. Subscribe to Guard Pro (RM 9.90/mo) or Home Care Kit to unlock unlimited AI Q&A!",
                )

            result = answer_dengue_question(payload.question, str(current_user.get("registered_district", "Kuching")))
            cursor.execute(
                "INSERT INTO ai_chat_logs (user_id, question, target_district) VALUES (%s, %s, %s)",
                (current_user["id"], payload.question.strip(), result["target_district"]),
            )
            new_used = used + 1
    finally:
        conn.close()

    result["is_pro"] = is_pro
    result["remaining_free"] = -1 if is_pro else max(2 - new_used, 0)
    return result


@app.post("/api/subscriptions/subscribe-pro")
def subscribe_guard_pro(current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("UPDATE users SET subscription_tier = 'pro' WHERE id = %s", (current_user["id"],))
            cursor.execute(
                "SELECT id, username, email, registered_district, role, subscription_tier, avatar_filename FROM users WHERE id = %s",
                (current_user["id"],),
            )
            updated = cursor.fetchone()
    finally:
        conn.close()

    af = updated.pop("avatar_filename", None)
    updated["avatar_url"] = f"/api/uploads/avatars/{af}" if af else None
    return {
        "message": "Welcome to Sarawak Dengue Guard Pro (RM 9.90/mo)! Unlimited AI Advisor is now unlocked.",
        "user": updated,
    }




@app.post("/api/subscriptions/cancel-pro")
def cancel_guard_pro(current_user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
    uid = int(current_user["id"])
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute("UPDATE users SET subscription_tier='free' WHERE id=%s", (uid,))
            cur.execute("SELECT id, username, email, registered_district, role, subscription_tier, avatar_filename FROM users WHERE id=%s", (uid,))
            updated = dict(cur.fetchone())
    finally:
        conn.close()
    af = updated.pop("avatar_filename", None)
    updated["avatar_url"] = f"/api/uploads/avatars/{af}" if af else None
    return {"message": "Guard Pro cancelled. Your account is now on the Free Plan (wallet balance kept).", "user": updated}

@app.get("/api/admin/official-audit-report")
def get_official_moh_audit_report(
    current_admin: Dict[str, Any] = Depends(require_admin),
) -> Dict[str, Any]:
    from datetime import datetime, timezone
    now = datetime.now(timezone.utc)
    week_num = now.isocalendar().week
    ref_no = f"KKM/JKNS/DENGGI/{now.year}/W{week_num:02d}"

    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            # 1. ??????
            cursor.execute("SELECT COUNT(*) AS total FROM hazard_reports")
            total_hazards = int(cursor.fetchone()["total"])
            cursor.execute("SELECT COUNT(*) AS active FROM hazard_reports WHERE status IN ('active', 'under_review', 'verified')")
            active_hazards = int(cursor.fetchone()["active"])
            cursor.execute("SELECT COUNT(*) AS removed_fake FROM hazard_reports WHERE status = 'removed_fake'")
            fake_hazards = int(cursor.fetchone()["removed_fake"])

            # 2. ??????????? RSVP ??
            cursor.execute("SELECT COUNT(*) AS total FROM community_tasks")
            total_tasks = int(cursor.fetchone()["total"])
            cursor.execute("SELECT COUNT(*) AS resolved FROM community_tasks WHERE status = 'approved_resolved'")
            resolved_tasks = int(cursor.fetchone()["resolved"])
            cursor.execute("SELECT COUNT(*) AS yes_total FROM task_participants WHERE response = 'yes'")
            total_rsvps = int(cursor.fetchone()["yes_total"])

            # 3. ???????????
            cursor.execute("SELECT * FROM council_contracts WHERE status = 'active'")
            councils = cursor.fetchall()
            cursor.execute("SELECT COUNT(*) AS subs FROM home_kit_subscriptions WHERE status = 'active'")
            b2c_subs = int(cursor.fetchone()["subs"])
    finally:
        conn.close()

    total_fogging_saved = sum(float(c["estimated_fogging_savings"]) for c in councils)
    total_prevented_cases = sum(int(c["prevented_hospitalizations"]) for c in councils)
    hospital_subsidies_saved = total_prevented_cases * 3500.0
    total_fiscal_avoidance = total_fogging_saved + hospital_subsidies_saved

    # ??????????? (KKM/JKNS) ???????????
    formatted_text = f"""================================================================================
KERAJAAN MALAYSIA / JABATAN KESIHATAN NEGERI SARAWAK
LAPORAN MINGGUAN AUDIT & OPERASI KAWALAN VEKTOR DENGGI
Rujukan Dokumen : {ref_no}
Tarikh Cetakan  : {now.strftime('%d-%m-%Y %H:%M UTC')}
Pegawai Pengesah: {current_admin['username']} ({current_admin.get('registered_district', 'Ibu Pejabat')})
================================================================================

1.0 RINGKASAN EKSEKUTIF SITUASI SEMASA (EXECUTIVE SUMMARY)
--------------------------------------------------------------------------------
Sistem Pengawasan Pintar Bersepadu (Sarawak Dengue Guard) mengesahkan status
pemantauan 12 bahagian di Sarawak menggunakan model hibrid Supervised ML
(GradientBoosting 80.93% ketepatan) dan Q-Learning Reinforcement Learning.

2.0 AUDIT ADUAN TAPAK PEMBIAKAN KOMUNITI (HAZARD MITIGATION)
--------------------------------------------------------------------------------
• Jumlah Aduan Diterima    : {total_hazards} lokasi
• Lokasi Dalam Pemantauan  : {active_hazards} lokasi
• Maklumat Palsu Ditolak   : {fake_hazards} kes (Integriti Audit PDPA Dipelihara)
• Pematuhan Privasi PDPA    : 100% data awam dinyah-identiti & metadata EXIF dibuang

3.0 AKTIVITI GOTONG-ROYONG & MOBILISASI PENDUDUK (COMMUNITY ACTION)
--------------------------------------------------------------------------------
• Jumlah Operasi Dilancarkan: {total_tasks} aktiviti
• Disahkan Selesai Lapangan: {resolved_tasks} operasi (Pengurangan Vektor Disahkan)
• Jumlah Penyertaan Sukarela : {total_rsvps} pengesahan kehadiran (RSVP 'Yes')
• Kadar Tindak Balas Awam   : Tingkat penglibatan komuniti menyokong PCDS 2030

4.0 PENJIMATAN FISKAL & KOS ELAKAN KERAJAAN (FISCAL SAVINGS AUDIT)
--------------------------------------------------------------------------------
• Kontrak PBT Aktif         : {len(councils)} Majlis (MBKS Kuching & SMC Sibu)
• Penjimatan Semburan Berfokus: RM {total_fogging_saved:,.2f} / tahun (Pengurangan semburan buta)
• Penjimatan Subsidi Hospital : RM {hospital_subsidies_saved:,.2f} ({total_prevented_cases} kemasukan wad dielakkan)
• JUMLAH PENJIMATAN FISKAL   : RM {total_fiscal_avoidance:,.2f} / tahun
• Langganan B2C Isi Rumah   : {b2c_subs} keluarga melanggan kit pencegahan Abate

================================================================================
LAPORAN INI DIJANA SECARA AUTOMATIK UNTUK MESYUARAT JAWATANKUASA TINDAKAN
KESIHATAN AWAM NEGERI SARAWAK DAN MEMATUHI PERUNTUKAN AKTA 154 (AKTA 1975).
================================================================================
"""

    return {
        "reference_no": ref_no,
        "generated_at": now.isoformat(),
        "officer": current_admin["username"],
        "summary": {
            "total_hazards": total_hazards,
            "active_hazards": active_hazards,
            "resolved_tasks": resolved_tasks,
            "volunteer_rsvps": total_rsvps,
            "total_fiscal_avoidance_myr": total_fiscal_avoidance,
            "b2g_councils": len(councils),
        },
        "official_formatted_report": formatted_text,
    }



class EmailReportRequest(BaseModel):
    recipient_email: str = Field(..., min_length=5, max_length=120)

@app.get("/api/admin/official-audit-report/pdf")
def download_official_audit_pdf(current_admin: Dict[str, Any] = Depends(require_admin)) -> Response:
    pdf_bytes, _, filename, _ = generate_audit_pdf(current_admin)
    return Response(content=pdf_bytes, media_type="application/pdf", headers={"Content-Disposition": f'attachment; filename="{filename}"'})

@app.post("/api/admin/official-audit-report/pdf-link")
def create_audit_pdf_download_link(current_admin: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    import jwt as _jwt
    from datetime import datetime as _dt, timedelta as _td, timezone as _tz
    tok = _jwt.encode({"sub": str(current_admin["id"]), "scope": "audit_pdf", "exp": _dt.now(_tz.utc) + _td(minutes=5)}, settings.JWT_SECRET, algorithm=settings.JWT_ALGORITHM)
    return {"download_path": f"/api/admin/official-audit-report/download?t={tok}"}

@app.get("/api/admin/official-audit-report/download")
def download_audit_pdf_signed(t: str = Query(...)) -> Response:
    import jwt as _jwt
    try:
        payload = _jwt.decode(t, settings.JWT_SECRET, algorithms=[settings.JWT_ALGORITHM])
        if payload.get("scope") != "audit_pdf": raise ValueError("bad scope")
        uid = int(payload["sub"])
    except Exception:
        raise HTTPException(status_code=401, detail="Download link expired. Please generate again.")
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT id, username, email, registered_district, role FROM users WHERE id=%s AND role='admin'", (uid,))
            adm = cur.fetchone()
    finally:
        conn.close()
    if not adm:
        raise HTTPException(status_code=403, detail="Unauthorized.")
    pdf_bytes, _, filename, _ = generate_audit_pdf(dict(adm))
    return Response(content=pdf_bytes, media_type="application/pdf", headers={"Content-Disposition": f'attachment; filename="{filename}"'})

@app.post("/api/admin/official-audit-report/email")
def email_official_audit_pdf(payload: EmailReportRequest, current_admin: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    target = payload.recipient_email.strip()
    if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", target):
        raise HTTPException(status_code=400, detail="Please enter a valid email address.")
    pdf_bytes, ref_no, filename, _ = generate_audit_pdf(current_admin)
    try:
        send_pdf_report_email(target, str(current_admin.get("username") or "Admin"), ref_no, pdf_bytes, filename)
    except Exception as exc:
        raise HTTPException(status_code=503, detail=str(exc))
    return {"message": f"PDF sent to {target} ({len(pdf_bytes)//1024} KB)!", "reference_no": ref_no, "filename": filename, "size_bytes": len(pdf_bytes)}

@app.get("/api/admin/reports")
def admin_list_reports(current_admin: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    admin_dist = current_admin.get("registered_district", "Kuching")
    is_state_hq = (admin_dist == "Sarawak")

    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            if is_state_hq:
                cursor.execute(
                    """
                    SELECT r.*, u.username AS reporter_username, u.email AS reporter_email, u.is_banned AS reporter_is_banned,
                           (SELECT COUNT(*) FROM abuse_reports a WHERE a.target_report_id = r.id AND a.status = 'pending') AS pending_flags
                    FROM hazard_reports r
                    JOIN users u ON r.user_id = u.id
                    ORDER BY pending_flags DESC, r.created_at DESC
                    """
                )
            else:
                cursor.execute(
                    """
                    SELECT r.*, u.username AS reporter_username, u.email AS reporter_email, u.is_banned AS reporter_is_banned,
                           (SELECT COUNT(*) FROM abuse_reports a WHERE a.target_report_id = r.id AND a.status = 'pending') AS pending_flags
                    FROM hazard_reports r
                    JOIN users u ON r.user_id = u.id
                    WHERE LOWER(r.district) = LOWER(%s)
                    ORDER BY pending_flags DESC, r.created_at DESC
                    """,
                    (admin_dist,),
                )
            rows = cursor.fetchall()
    finally:
        conn.close()

    for r in rows:
        r["exact_latitude"] = float(r["exact_latitude"])
        r["exact_longitude"] = float(r["exact_longitude"])
        r["public_latitude"] = float(r["public_latitude"])
        r["public_longitude"] = float(r["public_longitude"])
        r["photo_url"] = (
            f"/api/admin/uploads/{r['photo_filename']}" if r["photo_filename"] else None
        )
    return {"count": len(rows), "items": rows}


@app.get("/api/admin/flags")
def admin_list_flags(current_admin: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    admin_dist = current_admin.get("registered_district", "Kuching")
    is_state_hq = (admin_dist == "Sarawak")

    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            if is_state_hq:
                cursor.execute(
                    """
                    SELECT a.id AS flag_id, a.reason, a.status AS flag_status, a.created_at AS flagged_at,
                           r.id AS report_id, r.district, r.title AS report_title, r.status AS report_status,
                           author.username AS report_author_username, flagger.username AS flagged_by_username
                    FROM abuse_reports a
                    JOIN hazard_reports r ON a.target_report_id = r.id
                    JOIN users author ON r.user_id = author.id
                    JOIN users flagger ON a.reported_by_user_id = flagger.id
                    ORDER BY a.created_at DESC
                    """
                )
            else:
                cursor.execute(
                    """
                    SELECT a.id AS flag_id, a.reason, a.status AS flag_status, a.created_at AS flagged_at,
                           r.id AS report_id, r.district, r.title AS report_title, r.status AS report_status,
                           author.username AS report_author_username, flagger.username AS flagged_by_username
                    FROM abuse_reports a
                    JOIN hazard_reports r ON a.target_report_id = r.id
                    JOIN users author ON r.user_id = author.id
                    JOIN users flagger ON a.reported_by_user_id = flagger.id
                    WHERE LOWER(r.district) = LOWER(%s)
                    ORDER BY a.created_at DESC
                    """,
                    (admin_dist,),
                )
            rows = cursor.fetchall()
    finally:
        conn.close()
    return {"count": len(rows), "items": rows}


@app.get("/api/admin/users")
def admin_list_users(current_admin: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    ad = current_admin.get("registered_district", "Kuching")
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            if ad == "Sarawak":
                cursor.execute("SELECT id, username, email, registered_district, role, is_banned, created_at FROM users ORDER BY role ASC, created_at DESC")
            else:
                cursor.execute("SELECT id, username, email, registered_district, role, is_banned, created_at FROM users WHERE registered_district=%s ORDER BY role ASC, created_at DESC", (ad,))
            rows = cursor.fetchall()
    finally:
        conn.close()
    return {"count": len(rows), "items": rows}

@app.post("/api/admin/users/set-role")
def admin_set_user_role(payload: AdminSetRoleRequest, current_admin: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    target_role = payload.role.strip().lower()
    if target_role not in {"admin", "user"}:
        raise HTTPException(status_code=400, detail="Role must be admin or user.")
    ad = current_admin.get("registered_district", "Kuching")
    identifier = payload.username_or_email.strip()
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT id, username, registered_district, role, is_banned FROM users WHERE username=%s OR email=%s", (identifier, identifier.lower()))
            target = cursor.fetchone()
            if not target:
                raise HTTPException(status_code=404, detail=f"User {identifier} not found.")
            if ad != "Sarawak" and str(target["registered_district"]).lower() != ad.lower():
                raise HTTPException(status_code=403, detail=f"Cannot manage users outside your district ({ad}).")
            if target["id"] == current_admin["id"] and target_role != "admin":
                raise HTTPException(status_code=400, detail="Cannot revoke your own admin role.")
            if target["is_banned"] == 1 and target_role == "admin":
                raise HTTPException(status_code=400, detail="Cannot grant admin role to a banned user.")
            cursor.execute("UPDATE users SET role=%s WHERE id=%s", (target_role, target["id"]))
    finally:
        conn.close()
    return {"message": f"Updated {target['username']} ({target['registered_district']}) to {target_role}.", "username": target["username"], "role": target_role}

@app.get("/api/uploads/public/{filename}")
def public_view_verified_photo(filename: str) -> FileResponse:
    safe_name = os.path.basename(filename)
    if not safe_name.endswith(".jpg"):
        raise HTTPException(status_code=400, detail="Invalid filename")
    file_path = os.path.join(settings.UPLOAD_DIR, safe_name)
    if not os.path.exists(file_path):
        raise HTTPException(status_code=404, detail="Photo not found")
    return FileResponse(file_path, media_type="image/jpeg")

@app.get("/api/admin/uploads/{filename}")
def admin_view_uploaded_photo(filename: str, current_admin: Dict[str, Any] = Depends(require_admin)) -> FileResponse:
    safe = os.path.basename(filename)
    if safe != filename or not (safe.endswith(".jpg") or safe.endswith(".pdf")):
        raise HTTPException(status_code=400, detail="Invalid filename.")
    ad = current_admin.get("registered_district", "Kuching")
    if ad != "Sarawak":
        conn = get_db_connection()
        try:
            with conn.cursor() as cursor:
                cursor.execute(
                    "SELECT 1 FROM hazard_reports WHERE photo_filename=%s AND LOWER(district)=LOWER(%s) "
                    "UNION ALL SELECT 1 FROM community_tasks "
                    "WHERE (completion_photo_filename=%s OR task_banner_filename=%s OR task_pdf_filename=%s) "
                    "AND LOWER(target_district)=LOWER(%s) LIMIT 1",
                    (safe, ad, safe, safe, safe, ad),
                )
                if cursor.fetchone() is None:
                    raise HTTPException(status_code=403, detail=f"Access denied: belongs to another district (not {ad}).")
        finally:
            conn.close()
    fp = os.path.join(settings.UPLOAD_DIR, safe)
    if not os.path.exists(fp):
        raise HTTPException(status_code=404, detail="File not found.")
    return FileResponse(fp, media_type="application/pdf" if safe.endswith(".pdf") else "image/jpeg")

@app.post("/api/admin/reports/{report_id}/moderate")
def admin_moderate_report(report_id: int, payload: AdminModerationRequest, current_admin: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    action = payload.action.strip()
    if action not in {"remove_fake", "restore_active", "dismiss_flags", "ban_user", "approve_hazard"}:
        raise HTTPException(status_code=400, detail="Invalid moderation action.")
    ad = current_admin.get("registered_district", "Kuching")
    conn = get_db_connection()
    rd = ad
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT id, user_id, district FROM hazard_reports WHERE id=%s", (report_id,))
            rep = cursor.fetchone()
            if not rep: raise HTTPException(status_code=404, detail="Report not found.")
            rd = str(rep["district"])
            if ad != "Sarawak" and rd.lower() != ad.lower():
                raise HTTPException(status_code=403, detail=f"Only {ad} reports allowed.")
            if action == "remove_fake":
                cursor.execute("UPDATE hazard_reports SET status='removed_fake' WHERE id=%s", (report_id,))
                cursor.execute("UPDATE abuse_reports SET status='action_taken' WHERE target_report_id=%s", (report_id,))
            elif action in ("restore_active", "dismiss_flags", "approve_hazard"):
                cursor.execute("UPDATE hazard_reports SET status='verified' WHERE id=%s", (report_id,))
                cursor.execute("UPDATE abuse_reports SET status='dismissed' WHERE target_report_id=%s", (report_id,))
            elif action == "ban_user":
                cursor.execute("UPDATE users SET is_banned=1 WHERE id=%s", (rep["user_id"],))
                cursor.execute("UPDATE hazard_reports SET status='removed_fake' WHERE id=%s", (report_id,))
                cursor.execute("UPDATE abuse_reports SET status='action_taken' WHERE target_report_id=%s", (report_id,))
    finally:
        conn.close()
    apply_q_learning_update(district=rd, state_key="med_active", action_id=2 if action not in ("remove_fake","ban_user") else 0, reward=1.0 if action not in ("remove_fake","ban_user") else 0.8, next_state_key="high_active" if action not in ("remove_fake","ban_user") else "med_quiet", trigger_source=f"admin_{action}", reason=f"Admin action {action} on report #{report_id}")
    return {"message": f"Report #{report_id} approved ({action})! Now visible to users."}

@app.get("/api/admin/rl-dashboard")
def admin_rl_dashboard(_: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    return get_rl_dashboard_summary()


@app.post("/api/admin/sync-web-news")
def admin_sync_web_news(_: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    result = fetch_and_sync_web_news(trigger_source="admin_manual_sync", max_items=8)
    if result.get("status") != "ok":
        raise HTTPException(status_code=502, detail=f"Web news sync failed: {result.get('detail')}")
    count = result["inserted_count"]
    msg = (
        f"Synced: +{count} new Sarawak dengue article(s) added & RL updated!"
        if count > 0
        else "All latest media articles are already up to date in database (No duplicates)."
    )
    return {"message": msg, "sync_result": result}


@app.post("/api/admin/rl-step")
def admin_run_rl_step(_: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        counts = _active_counts_by_district(conn)
        news_warns = _recent_news_warnings_by_district(conn)
    finally:
        conn.close()

    updates = []
    for d in ["Kuching", "Sibu", "Miri", "Bintulu"]:
        cnt = counts.get(d, 0)
        nw = news_warns.get(d, 0)
        s_key = discretize_state(50.0, cnt, nw)
        aid = select_action_epsilon_greedy(s_key, explore=True)
        reward = 1.0 if (cnt + nw > 0 and aid == 2) else (0.5 if aid == 1 else -0.2)
        upd = apply_q_learning_update(
            district=d,
            state_key=s_key,
            action_id=aid,
            reward=reward,
            next_state_key=s_key,
            trigger_source="admin_rl_step",
            reason=f"RL evaluation step ({cnt} active reports, {nw} news alerts in {d})",
        )
        updates.append(upd)
    return {"message": f"Executed {len(updates)} Q-Learning updates.", "updates": updates}


@app.post("/api/admin/retrain-model")
def admin_retrain_ml_model(_: Dict[str, Any] = Depends(require_admin)) -> Dict[str, Any]:
    summary = retrain_model()
    return {"message": "Supervised ML model retrained successfully.", "model_summary": summary}