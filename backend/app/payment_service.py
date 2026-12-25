import uuid
from decimal import Decimal, ROUND_HALF_UP
from typing import Any, Dict, List, Optional
from fastapi import HTTPException
from .database import get_db_connection

VALID_METHODS = {"wallet", "tng_ewallet", "grabpay", "boost", "visa", "mastercard", "fpx"}
PRO_PRICE = Decimal("9.90")
KIT_PRICE = Decimal("19.90")
KIT_PRO_DISCOUNT_PRICE = Decimal("15.90")


def _money(val: Any) -> Decimal:
    return Decimal(str(val)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def ensure_payment_tables() -> None:
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS user_wallets (
                    user_id INT PRIMARY KEY,
                    balance_myr DECIMAL(10, 2) NOT NULL DEFAULT 0.00,
                    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                    CONSTRAINT fk_wallet_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
                """
            )
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS payment_transactions (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    user_id INT NOT NULL,
                    tx_ref VARCHAR(40) NOT NULL UNIQUE,
                    tx_type ENUM('topup', 'subscribe_pro', 'home_kit') NOT NULL,
                    payment_method VARCHAR(32) NOT NULL,
                    amount_myr DECIMAL(10, 2) NOT NULL,
                    description VARCHAR(240) NOT NULL,
                    card_last4 VARCHAR(4) NULL,
                    status ENUM('completed', 'failed') NOT NULL DEFAULT 'completed',
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                    CONSTRAINT fk_tx_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
                """
            )
    finally:
        conn.close()


def _new_ref(prefix: str = "TXN") -> str:
    return f"{prefix}-{uuid.uuid4().hex[:10].upper()}"


def _serialize_tx(row: Dict[str, Any]) -> Dict[str, Any]:
    return {
        "id": int(row["id"]),
        "tx_ref": str(row["tx_ref"]),
        "tx_type": str(row["tx_type"]),
        "payment_method": str(row["payment_method"]),
        "amount_myr": float(row["amount_myr"]),
        "description": str(row["description"]),
        "card_last4": row.get("card_last4"),
        "status": str(row["status"]),
        "created_at": str(row["created_at"]) if row.get("created_at") else "",
        "username": row.get("username"),
    }


def get_wallet_overview(user_id: int) -> Dict[str, Any]:
    ensure_payment_tables()
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute("INSERT IGNORE INTO user_wallets (user_id, balance_myr) VALUES (%s, 0.00)", (user_id,))
            cur.execute("SELECT balance_myr FROM user_wallets WHERE user_id=%s", (user_id,))
            w = cur.fetchone()
            cur.execute("SELECT subscription_tier FROM users WHERE id=%s", (user_id,))
            u = cur.fetchone() or {}
            cur.execute(
                "SELECT * FROM payment_transactions WHERE user_id=%s ORDER BY id DESC LIMIT 30",
                (user_id,),
            )
            txs = [_serialize_tx(r) for r in cur.fetchall()]
    finally:
        conn.close()
    return {
        "balance_myr": float(w["balance_myr"]) if w else 0.0,
        "currency": "MYR",
        "subscription_tier": str(u.get("subscription_tier") or "free"),
        "pro_price_myr": float(PRO_PRICE),
        "kit_price_myr": float(KIT_PRO_DISCOUNT_PRICE if u.get("subscription_tier") == "pro" else KIT_PRICE),
        "transactions": txs,
    }


def topup_wallet(
    user_id: int,
    amount: float,
    method: str,
    card_last4: Optional[str] = None,
    note: Optional[str] = None,
) -> Dict[str, Any]:
    ensure_payment_tables()
    m = method.strip().lower()
    if m not in VALID_METHODS or m == "wallet":
        raise HTTPException(status_code=400, detail="Select e-Wallet, Visa, Mastercard, or FPX for top-up.")
    amt = _money(amount)
    if amt < Decimal("5.00") or amt > Decimal("1000.00"):
        raise HTTPException(status_code=400, detail="Top-up amount must be between RM 5.00 and RM 1,000.00.")

    last4 = (card_last4 or "").strip()[-4:] if card_last4 else None
    if m in ("visa", "mastercard") and (not last4 or not last4.isdigit() or len(last4) != 4):
        raise HTTPException(status_code=400, detail="Please enter valid card digits (last 4 digits verified).")

    label = note.strip() if note else f"Wallet Top-Up via {m.replace('_', ' ').title()}"
    tx_ref = _new_ref("TOP")

    conn = get_db_connection()
    conn.autocommit(False)
    try:
        conn.begin()
        with conn.cursor() as cur:
            cur.execute("INSERT IGNORE INTO user_wallets (user_id, balance_myr) VALUES (%s, 0.00)", (user_id,))
            cur.execute("SELECT balance_myr FROM user_wallets WHERE user_id=%s FOR UPDATE", (user_id,))
            cur_bal = _money(cur.fetchone()["balance_myr"])
            new_bal = cur_bal + amt
            cur.execute("UPDATE user_wallets SET balance_myr=%s WHERE user_id=%s", (new_bal, user_id))
            cur.execute(
                """
                INSERT INTO payment_transactions
                  (user_id, tx_ref, tx_type, payment_method, amount_myr, description, card_last4, status)
                VALUES (%s, %s, 'topup', %s, %s, %s, %s, 'completed')
                """,
                (user_id, tx_ref, m, amt, label[:235], last4),
            )
            tid = cur.lastrowid
            cur.execute("SELECT * FROM payment_transactions WHERE id=%s", (tid,))
            tx = _serialize_tx(cur.fetchone())
        conn.commit()
    except HTTPException:
        conn.rollback()
        raise
    except Exception as exc:
        conn.rollback()
        raise HTTPException(status_code=500, detail=f"Top-up failed: {exc}")
    finally:
        conn.close()

    return {"message": f"Top-up RM {amt:.2f} successful!", "balance_myr": float(new_bal), "transaction": tx}


def purchase_guard_pro(user_id: int, method: str, card_last4: Optional[str] = None) -> Dict[str, Any]:
    ensure_payment_tables()
    m = method.strip().lower()
    if m not in VALID_METHODS:
        raise HTTPException(status_code=400, detail="Unsupported payment method.")
    last4 = (card_last4 or "").strip()[-4:] if (card_last4 and m in ("visa", "mastercard")) else None
    tx_ref = _new_ref("PRO")

    conn = get_db_connection()
    conn.autocommit(False)
    try:
        conn.begin()
        with conn.cursor() as cur:
            cur.execute("INSERT IGNORE INTO user_wallets (user_id, balance_myr) VALUES (%s, 0.00)", (user_id,))
            cur.execute("SELECT balance_myr FROM user_wallets WHERE user_id=%s FOR UPDATE", (user_id,))
            bal = _money(cur.fetchone()["balance_myr"])
            if m == "wallet":
                if bal < PRO_PRICE:
                    raise HTTPException(status_code=402, detail=f"Insufficient wallet balance (RM {bal:.2f}). Please top up RM {(PRO_PRICE - bal):.2f} or more.")
                bal = bal - PRO_PRICE
                cur.execute("UPDATE user_wallets SET balance_myr=%s WHERE user_id=%s", (bal, user_id))

            cur.execute("UPDATE users SET subscription_tier='pro' WHERE id=%s", (user_id,))
            cur.execute(
                """
                INSERT INTO payment_transactions
                  (user_id, tx_ref, tx_type, payment_method, amount_myr, description, card_last4, status)
                VALUES (%s, %s, 'subscribe_pro', %s, %s, 'Guard Pro Monthly Subscription (Unlimited AI)', %s, 'completed')
                """,
                (user_id, tx_ref, m, PRO_PRICE, last4),
            )
            tid = cur.lastrowid
            cur.execute("SELECT * FROM payment_transactions WHERE id=%s", (tid,))
            tx = _serialize_tx(cur.fetchone())
            cur.execute(
                "SELECT id, username, email, registered_district, role, subscription_tier, avatar_filename FROM users WHERE id=%s",
                (user_id,),
            )
            u = dict(cur.fetchone())
        conn.commit()
    except HTTPException:
        conn.rollback()
        raise
    except Exception as exc:
        conn.rollback()
        raise HTTPException(status_code=500, detail=f"Payment failed: {exc}")
    finally:
        conn.close()

    af = u.pop("avatar_filename", None)
    u["avatar_url"] = f"/api/uploads/avatars/{af}" if af else None
    return {
        "message": f"Payment RM {PRO_PRICE:.2f} successful! Guard Pro is now active.",
        "balance_myr": float(bal),
        "transaction": tx,
        "user": u,
    }


def get_admin_payments_summary() -> Dict[str, Any]:
    ensure_payment_tables()
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT t.*, u.username
                FROM payment_transactions t
                JOIN users u ON t.user_id = u.id
                ORDER BY t.id DESC
                LIMIT 60
                """
            )
            rows = [_serialize_tx(r) for r in cur.fetchall()]
            cur.execute(
                "SELECT payment_method, COUNT(*) AS cnt, SUM(amount_myr) AS total "
                "FROM payment_transactions WHERE status='completed' GROUP BY payment_method"
            )
            by_method = [
                {"method": str(r["payment_method"]), "count": int(r["cnt"]), "total_myr": float(r["total"] or 0)}
                for r in cur.fetchall()
            ]
            cur.execute("SELECT COALESCE(SUM(amount_myr), 0) AS s FROM payment_transactions WHERE tx_type='topup' AND status='completed'")
            topup_tot = float(cur.fetchone()["s"])
            cur.execute("SELECT COALESCE(SUM(amount_myr), 0) AS s FROM payment_transactions WHERE tx_type!='topup' AND status='completed'")
            rev_tot = float(cur.fetchone()["s"])
    finally:
        conn.close()
    return {
        "total_topup_myr": round(topup_tot, 2),
        "total_sales_myr": round(rev_tot, 2),
        "tx_count": len(rows),
        "by_method": by_method,
        "items": rows,
    }
