import math
import os
import sys
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional
import joblib
import pandas as pd
from .rl_service import discretize_state, get_learned_policies_by_state

ML_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "ml"))
if ML_DIR not in sys.path:
    sys.path.insert(0, ML_DIR)

from train_model import MODEL_PATH, SARAWAK_DISTRICTS, train_and_evaluate  # noqa: E402

_model_bundle: Dict[str, Any] = {}


def ensure_model_loaded() -> Dict[str, Any]:
    global _model_bundle
    if not _model_bundle:
        if os.path.exists(MODEL_PATH):
            _model_bundle = joblib.load(MODEL_PATH)
        else:
            train_and_evaluate()
            _model_bundle = joblib.load(MODEL_PATH)
    return _model_bundle


def retrain_model() -> Dict[str, Any]:
    global _model_bundle
    summary = train_and_evaluate()
    _model_bundle = joblib.load(MODEL_PATH)
    return summary


def normalize_district(raw: str) -> str:
    cleaned = raw.strip().lower()
    for d in SARAWAK_DISTRICTS:
        if str(d["name"]).lower() == cleaned:
            return str(d["name"])
    valid = ", ".join(str(d["name"]) for d in SARAWAK_DISTRICTS)
    raise ValueError(f"Unsupported district '{raw}'. Valid Sarawak districts: {valid}")


def find_nearest_district(lat: float, lon: float) -> str:
    best_name = "Kuching"
    best_dist = float("inf")
    for d in SARAWAK_DISTRICTS:
        dlat = lat - float(d["lat"])
        dlon = lon - float(d["lon"])
        dist = math.sqrt(dlat * dlat + dlon * dlon)
        if dist < best_dist:
            best_dist = dist
            best_name = str(d["name"])
    return best_name


def predict_all_districts(
    active_counts: Dict[str, int],
    news_warning_counts: Optional[Dict[str, int]] = None,
) -> List[Dict[str, Any]]:
    bundle = ensure_model_loaded()
    clf = bundle["model"]
    state_to_id: Dict[str, int] = bundle["state_to_id"]
    area_to_id: Dict[str, int] = bundle.get("area_to_id", {})
    feature_cols: List[str] = bundle["feature_cols"]
    district_profiles: Dict[str, Dict[str, Any]] = bundle.get("sarawak_district_profiles", {})
    rl_policies = get_learned_policies_by_state()

    sarawak_state_id = state_to_id.get("SARAWAK", 0)
    now = datetime.now(timezone.utc)
    week_num = now.isocalendar().week
    week_sin = math.sin(2.0 * math.pi * week_num / 52.0)
    week_cos = math.cos(2.0 * math.pi * week_num / 52.0)
    is_monsoon = 1 if (week_num <= 13 or week_num >= 44) else 0

    results: List[Dict[str, Any]] = []
    for d in SARAWAK_DISTRICTS:
        name = str(d["name"])
        profile = district_profiles.get(name, {})
        avg_dur = float(profile.get("avg_duration", 14.0))
        hist_cnt = int(profile.get("hist_outbreak_count", 0))
        area_id = int(area_to_id.get(name.upper(), -1))

        row_df = pd.DataFrame(
            [
                {
                    "state_id": sarawak_state_id,
                    "area_id": area_id,
                    "is_sarawak": 1,
                    "year": now.year,
                    "week": week_num,
                    "week_sin": week_sin,
                    "week_cos": week_cos,
                    "is_monsoon": is_monsoon,
                    "duration": avg_dur,
                }
            ]
        )[feature_cols]

        probs = clf.predict_proba(row_df)[0]
        classes = list(clf.classes_)
        prob_map = {int(c): float(p) for c, p in zip(classes, probs)}

        ml_base_score = (prob_map.get(1, 0.0) * 30.0) + (prob_map.get(2, 0.0) * 55.0)
        hist_boost = min(hist_cnt * 0.4, 15.0)
        cnt = int(active_counts.get(name, 0))
        news_cnt = int((news_warning_counts or {}).get(name, 0))

        # Apply learned Q-Learning policy for this district's state
        rl_state = discretize_state(ml_base_score + hist_boost, cnt, news_cnt)
        policy = rl_policies.get(rl_state, {"action_name": "BALANCED", "report_weight": 1.0, "news_bonus": 5})
        weight = float(policy.get("report_weight", 1.0))
        news_bonus = float(policy.get("news_bonus", 5)) if news_cnt > 0 else 0.0

        community_boost = min((cnt * 12.0 * weight) + news_bonus, 45.0)
        risk_score = int(min(round(ml_base_score + hist_boost + community_boost), 100))

        if risk_score >= 65:
            risk_level = "High"
        elif risk_score >= 35:
            risk_level = "Medium"
        else:
            risk_level = "Low"

        results.append(
            {
                "district": name,
                "center_lat": float(d["lat"]),
                "center_lon": float(d["lon"]),
                "hist_outbreak_records": hist_cnt,
                "hist_avg_duration_days": avg_dur,
                "active_reports": cnt,
                "ml_baseline_score": round(ml_base_score + hist_boost, 1),
                "rl_policy_used": policy.get("action_name", "BALANCED"),
                "risk_score": risk_score,
                "risk_level": risk_level,
            }
        )
    return results