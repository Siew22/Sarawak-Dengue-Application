import glob
import json
import os
from datetime import date, datetime, timedelta, timezone
from typing import Any, Dict, List, Optional
import pandas as pd
from .database import get_db_connection

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MONTH_NAMES = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

_csv_cache: Dict[str, Any] = {"mtime": 0.0, "data": None}


def _find_col(cols: List[str], cands: List[str]) -> Optional[str]:
    low = {c.lower().strip(): c for c in cols}
    for cand in cands:
        if cand.lower() in low:
            return low[cand.lower()]
    for col in cols:
        cl = col.lower()
        for cand in cands:
            if cand.lower() in cl:
                return col
    return None


def _week_to_month(w: float) -> int:
    m = int(((max(1.0, min(53.0, w)) - 1.0) / 53.0) * 12.0) + 1
    return max(1, min(12, m))


def load_historical_timeseries() -> Dict[str, Any]:
    csv_files = glob.glob(os.path.join(BASE_DIR, "datasets", "dengueshinyproject", "**", "*.csv"), recursive=True)
    if not csv_files:
        return {"available": False, "sarawak_by_year": [], "sarawak_by_month": [], "national_by_year": []}

    # Pick largest valid CSV (same logic as train_model.py)
    path = max(csv_files, key=lambda p: os.path.getsize(p))
    mtime = os.path.getmtime(path)
    if _csv_cache["data"] is not None and _csv_cache["mtime"] == mtime:
        return _csv_cache["data"]

    try:
        df = pd.read_csv(path, encoding="utf-8", low_memory=False)
    except UnicodeDecodeError:
        df = pd.read_csv(path, encoding="latin1", low_memory=False)

    cols = list(df.columns)
    c_year = _find_col(cols, ["year", "tahun"])
    c_week = _find_col(cols, ["week", "minggu"])
    c_state = _find_col(cols, ["state", "negeri"])
    c_cases = _find_col(cols, ["total_cases", "cases", "jumlah_kes"])
    c_dur = _find_col(cols, ["outbreak_duration_day", "outbreak_duration", "duration"])

    if not (c_state and c_cases):
        return {"available": False, "sarawak_by_year": [], "sarawak_by_month": [], "national_by_year": []}

    w = pd.DataFrame()
    w["state"] = df[c_state].astype(str).str.strip().str.upper()
    w["year"] = pd.to_numeric(df[c_year], errors="coerce").fillna(0).astype(int) if c_year else 0
    w["week"] = pd.to_numeric(df[c_week], errors="coerce").fillna(1).clip(1, 53) if c_week else 1
    w["month"] = w["week"].apply(_week_to_month)
    w["cases"] = pd.to_numeric(df[c_cases], errors="coerce")
    w["duration"] = pd.to_numeric(df[c_dur], errors="coerce").fillna(0) if c_dur else 0
    w = w.dropna(subset=["cases"])
    w = w[w["cases"] >= 0]

    swk = w[w["state"] == "SARAWAK"].copy()

    # Sarawak yearly aggregation
    swk_year: List[Dict[str, Any]] = []
    if c_year and len(swk) > 0:
        for yr, grp in swk[swk["year"] > 0].groupby("year"):
            swk_year.append({
                "year": int(yr),
                "total_cases": int(round(float(grp["cases"].sum()))),
                "outbreak_count": int(len(grp)),
                "avg_duration": round(float(grp["duration"].mean()), 1),
            })

    # National yearly aggregation
    nat_year: List[Dict[str, Any]] = []
    if c_year and len(w) > 0:
        for yr, grp in w[w["year"] > 0].groupby("year"):
            nat_year.append({
                "year": int(yr),
                "total_cases": int(round(float(grp["cases"].sum()))),
                "outbreak_count": int(len(grp)),
            })

    # Sarawak 12-month seasonal baseline
    swk_month: List[Dict[str, Any]] = []
    max_avg = 0.0
    raw_avgs: Dict[int, Dict[str, Any]] = {}
    for m in range(1, 13):
        grp = swk[swk["month"] == m]
        tot = float(grp["cases"].sum()) if len(grp) > 0 else 0.0
        avg = float(grp["cases"].mean()) if len(grp) > 0 else 0.0
        if tot > max_avg:
            max_avg = tot
        raw_avgs[m] = {"total_cases": int(round(tot)), "avg_cases": round(avg, 2), "outbreak_count": int(len(grp))}

    for m in range(1, 13):
        info = raw_avgs[m]
        norm = round((info["total_cases"] / max_avg) * 100.0, 1) if max_avg > 0 else 0.0
        swk_month.append({
            "month": m,
            "label": MONTH_NAMES[m - 1],
            "total_cases": info["total_cases"],
            "avg_cases": info["avg_cases"],
            "outbreak_count": info["outbreak_count"],
            "baseline_index": norm,
        })

    result = {
        "available": True,
        "csv_source_file": os.path.relpath(path, BASE_DIR),
        "total_rows": int(len(w)),
        "sarawak_rows": int(len(swk)),
        "sarawak_by_year": swk_year,
        "national_by_year": nat_year,
        "sarawak_by_month": swk_month,
    }
    _csv_cache["mtime"] = mtime
    _csv_cache["data"] = result
    return result


def load_live_timeseries_from_db(hist: Dict[str, Any]) -> Dict[str, Any]:
    today = date.today()
    start_14 = today - timedelta(days=13)
    days_map: Dict[str, Dict[str, Any]] = {}
    for i in range(14):
        d = start_14 + timedelta(days=i)
        ds = d.isoformat()
        days_map[ds] = {
            "date": ds,
            "label": d.strftime("%m/%d"),
            "reports_count": 0,
            "approved_count": 0,
            "news_count": 0,
            "tasks_resolved": 0,
        }

    live_months = {m: {"reports": 0, "news": 0} for m in range(1, 13)}
    totals: Dict[str, int] = {}

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            # 14-day live hazard reports
            cur.execute(
                """
                SELECT DATE(created_at) AS d,
                       SUM(CASE WHEN status != 'removed_fake' THEN 1 ELSE 0 END) AS rep_cnt,
                       SUM(CASE WHEN status = 'verified' THEN 1 ELSE 0 END) AS app_cnt
                FROM hazard_reports
                WHERE DATE(created_at) >= %s
                GROUP BY DATE(created_at)
                """,
                (start_14.isoformat(),),
            )
            for r in cur.fetchall():
                ds = str(r["d"])
                if ds in days_map:
                    days_map[ds]["reports_count"] = int(r["rep_cnt"] or 0)
                    days_map[ds]["approved_count"] = int(r["app_cnt"] or 0)

            # 14-day live news
            cur.execute(
                """
                SELECT published_date AS d, COUNT(*) AS cnt
                FROM dengue_news
                WHERE published_date >= %s
                GROUP BY published_date
                """,
                (start_14.isoformat(),),
            )
            for r in cur.fetchall():
                ds = str(r["d"])
                if ds in days_map:
                    days_map[ds]["news_count"] = int(r["cnt"] or 0)

            # 14-day resolved community tasks
            cur.execute(
                """
                SELECT DATE(approved_at) AS d, COUNT(*) AS cnt
                FROM community_tasks
                WHERE status = 'approved_resolved' AND approved_at IS NOT NULL AND DATE(approved_at) >= %s
                GROUP BY DATE(approved_at)
                """,
                (start_14.isoformat(),),
            )
            for r in cur.fetchall():
                ds = str(r["d"])
                if ds in days_map:
                    days_map[ds]["tasks_resolved"] = int(r["cnt"] or 0)

            # Monthly live signals (all active/verified reports & news)
            cur.execute(
                "SELECT MONTH(created_at) AS m, COUNT(*) AS cnt FROM hazard_reports WHERE status != 'removed_fake' GROUP BY MONTH(created_at)"
            )
            for r in cur.fetchall():
                m = int(r["m"] or 0)
                if 1 <= m <= 12:
                    live_months[m]["reports"] = int(r["cnt"] or 0)

            cur.execute("SELECT MONTH(published_date) AS m, COUNT(*) AS cnt FROM dengue_news GROUP BY MONTH(published_date)")
            for r in cur.fetchall():
                m = int(r["m"] or 0)
                if 1 <= m <= 12:
                    live_months[m]["news"] = int(r["cnt"] or 0)

            # Real-time DB totals
            cur.execute(
                """
                SELECT
                  COUNT(*) AS total,
                  SUM(CASE WHEN status IN ('active','under_review') THEN 1 ELSE 0 END) AS pending,
                  SUM(CASE WHEN status = 'verified' THEN 1 ELSE 0 END) AS approved,
                  SUM(CASE WHEN status = 'removed_fake' THEN 1 ELSE 0 END) AS removed
                FROM hazard_reports
                """
            )
            hr = cur.fetchone() or {}
            cur.execute("SELECT COUNT(*) AS cnt FROM dengue_news")
            news_tot = int(cur.fetchone()["cnt"])
            cur.execute("SELECT COUNT(*) AS tot, SUM(CASE WHEN status='approved_resolved' THEN 1 ELSE 0 END) AS res FROM community_tasks")
            tk = cur.fetchone() or {}
            cur.execute("SELECT COUNT(*) AS cnt FROM task_participants WHERE response='yes'")
            rsvp_tot = int(cur.fetchone()["cnt"])
            cur.execute("SELECT COUNT(*) AS cnt FROM sarawak_facilities")
            fac_tot = int(cur.fetchone()["cnt"])

            totals = {
                "reports_total": int(hr.get("total") or 0),
                "reports_pending": int(hr.get("pending") or 0),
                "reports_approved": int(hr.get("approved") or 0),
                "reports_removed": int(hr.get("removed") or 0),
                "news_total": news_tot,
                "tasks_total": int(tk.get("tot") or 0),
                "tasks_resolved": int(tk.get("res") or 0),
                "rsvp_yes_total": rsvp_tot,
                "facilities_total": fac_tot,
            }
    finally:
        conn.close()

    # Build 12-month comparison: Historical CSV baseline index vs Live MySQL activity index
    max_live = max((v["reports"] + v["news"] for v in live_months.values()), default=0)
    hist_map = {x["month"]: x for x in hist.get("sarawak_by_month", [])}
    monthly_cmp: List[Dict[str, Any]] = []
    for m in range(1, 13):
        lv = live_months[m]
        sig = lv["reports"] + lv["news"]
        live_idx = round((sig / max_live) * 100.0, 1) if max_live > 0 else 0.0
        hm = hist_map.get(m, {})
        monthly_cmp.append({
            "month": m,
            "label": MONTH_NAMES[m - 1],
            "baseline_index": float(hm.get("baseline_index", 0.0)),
            "hist_cases": int(hm.get("total_cases", 0)),
            "live_reports": lv["reports"],
            "live_news": lv["news"],
            "live_index": live_idx,
        })

    return {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "daily_14d": list(days_map.values()),
        "monthly_comparison": monthly_cmp,
        "live_totals": totals,
    }


def load_json_report(rel_path: str) -> Dict[str, Any]:
    fp = os.path.join(BASE_DIR, rel_path)
    if os.path.exists(fp):
        with open(fp, "r", encoding="utf-8") as f:
            return json.load(f)
    return {}
