import glob
import json
import os
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple
import joblib
import numpy as np
import pandas as pd
from sklearn.ensemble import GradientBoostingClassifier, RandomForestClassifier
from sklearn.metrics import accuracy_score, classification_report, confusion_matrix, f1_score
from sklearn.model_selection import train_test_split

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(BASE_DIR)
DATASETS_DIR = os.path.join(PROJECT_DIR, "datasets")
SPLITS_DIR = os.path.join(BASE_DIR, "splits")
MODEL_PATH = os.path.join(BASE_DIR, "dengue_risk_model.joblib")
REPORT_PATH = os.path.join(BASE_DIR, "training_evaluation_report.json")

SARAWAK_DISTRICTS: List[Dict[str, object]] = [
    {"id": 0, "name": "Kuching", "lat": 1.5533, "lon": 110.3592},
    {"id": 1, "name": "Samarahan", "lat": 1.4628, "lon": 110.4917},
    {"id": 2, "name": "Serian", "lat": 1.1670, "lon": 110.5670},
    {"id": 3, "name": "Sri Aman", "lat": 1.2376, "lon": 111.4621},
    {"id": 4, "name": "Betong", "lat": 1.4119, "lon": 111.5256},
    {"id": 5, "name": "Sarikei", "lat": 2.1292, "lon": 111.5225},
    {"id": 6, "name": "Sibu", "lat": 2.2873, "lon": 111.8305},
    {"id": 7, "name": "Mukah", "lat": 2.8982, "lon": 112.0933},
    {"id": 8, "name": "Kapit", "lat": 2.0156, "lon": 112.9331},
    {"id": 9, "name": "Bintulu", "lat": 3.1713, "lon": 113.0419},
    {"id": 10, "name": "Miri", "lat": 4.3995, "lon": 113.9914},
    {"id": 11, "name": "Limbang", "lat": 4.7506, "lon": 115.0081},
]


def _find_col(columns: List[str], candidates: List[str]) -> Optional[str]:
    lower_map = {c.lower().strip(): c for c in columns}
    for cand in candidates:
        if cand.lower() in lower_map:
            return lower_map[cand.lower()]
    for col in columns:
        cl = col.lower()
        for cand in candidates:
            if cand.lower() in cl:
                return col
    return None


def load_real_dengue_outbreak_csv() -> Tuple[pd.DataFrame, str]:
    repo_dir = os.path.join(DATASETS_DIR, "dengueshinyproject")
    csv_files = glob.glob(os.path.join(repo_dir, "**", "*.csv"), recursive=True)
    if not csv_files:
        raise FileNotFoundError(f"No CSV files found in {repo_dir}.")

    best_df: Optional[pd.DataFrame] = None
    best_path = ""
    for path in csv_files:
        try:
            df = pd.read_csv(path, encoding="utf-8", low_memory=False)
        except UnicodeDecodeError:
            df = pd.read_csv(path, encoding="latin1", low_memory=False)
        cols = list(df.columns)
        has_state = _find_col(cols, ["State", "Negeri"]) is not None
        has_cases = _find_col(cols, ["Total_Cases", "Cases", "Jumlah_Kes", "Outbreak_Duration"]) is not None
        if has_state and has_cases and len(df) > 100:
            if best_df is None or len(df) > len(best_df):
                best_df = df
                best_path = path

    if best_df is None:
        raise ValueError(f"No valid dengue outbreak CSV found in {csv_files}")
    return best_df, best_path


def prepare_features_from_real_data(
    raw_df: pd.DataFrame,
) -> Tuple[pd.DataFrame, pd.Series, Dict[str, Any]]:
    cols = list(raw_df.columns)
    col_year = _find_col(cols, ["year", "tahun"])
    col_week = _find_col(cols, ["week", "minggu"])
    col_state = _find_col(cols, ["state", "negeri"])
    col_district = _find_col(cols, ["area", "district.mukim.zone", "district", "daerah"])
    col_cases = _find_col(cols, ["total_cases", "cases", "jumlah_kes"])
    col_duration = _find_col(cols, ["outbreak_duration_day", "outbreak_duration", "duration", "tempoh"])

    if not col_state or not col_cases:
        raise ValueError(f"Required columns not found. Available: {cols}")

    work = pd.DataFrame()
    work["state_raw"] = raw_df[col_state].astype(str).str.strip().str.upper()
    work["year"] = pd.to_numeric(raw_df[col_year], errors="coerce").fillna(2015) if col_year else 2015
    work["week"] = pd.to_numeric(raw_df[col_week], errors="coerce").fillna(1).clip(1, 53) if col_week else 26
    work["cases"] = pd.to_numeric(raw_df[col_cases], errors="coerce")
    work["duration"] = (
        pd.to_numeric(raw_df[col_duration], errors="coerce").fillna(14).clip(0, 365)
        if col_duration
        else 14
    )
    work["district_raw"] = (
        raw_df[col_district].astype(str).str.strip().str.upper()
        if col_district
        else "UNKNOWN"
    )
    work = work.dropna(subset=["cases"])
    work = work[work["cases"] >= 0].copy()

    state_categories = sorted(work["state_raw"].unique().tolist())
    state_to_id = {s: idx for idx, s in enumerate(state_categories)}
    work["state_id"] = work["state_raw"].map(state_to_id)

    area_categories = sorted(work["district_raw"].unique().tolist())
    area_to_id = {a: idx for idx, a in enumerate(area_categories)}
    work["area_id"] = work["district_raw"].map(area_to_id)

    work["is_sarawak"] = (work["state_raw"] == "SARAWAK").astype(int)
    work["week_sin"] = np.sin(2 * np.pi * work["week"] / 52.0)
    work["week_cos"] = np.cos(2 * np.pi * work["week"] / 52.0)
    work["is_monsoon"] = work["week"].apply(lambda w: 1 if (w <= 13 or w >= 44) else 0)

    sarawak_only = work[work["state_raw"] == "SARAWAK"]
    state_avg_dur = float(sarawak_only["duration"].mean()) if len(sarawak_only) > 0 else float(work["duration"].mean())
    state_avg_cases = float(sarawak_only["cases"].mean()) if len(sarawak_only) > 0 else float(work["cases"].mean())

    district_profiles: Dict[str, Dict[str, Any]] = {}
    for d in SARAWAK_DISTRICTS:
        dname_str = str(d["name"])
        dname_upper = dname_str.upper()
        matched = sarawak_only[sarawak_only["district_raw"].str.contains(dname_upper, na=False, regex=False)]
        district_profiles[dname_str] = {
            "hist_outbreak_count": int(len(matched)),
            "avg_duration": round(float(matched["duration"].mean()), 2) if len(matched) > 0 else round(state_avg_dur, 2),
            "avg_cases": round(float(matched["cases"].mean()), 2) if len(matched) > 0 else round(state_avg_cases, 2),
        }

    def label_risk(c: float) -> int:
        if c <= 3:
            return 0
        if c <= 10:
            return 1
        return 2

    y = work["cases"].apply(label_risk)
    feature_cols = [
        "state_id", "area_id", "is_sarawak", "year", "week",
        "week_sin", "week_cos", "is_monsoon", "duration",
    ]
    X = work[feature_cols].copy()

    meta = {
        "state_to_id": state_to_id,
        "area_to_id": area_to_id,
        "feature_cols": feature_cols,
        "sarawak_district_profiles": district_profiles,
        "total_clean_rows": int(len(work)),
        "sarawak_rows": int(len(sarawak_only)),
        "sarawak_unique_areas": sorted(sarawak_only["district_raw"].unique().tolist()),
        "class_distribution": {str(k): int(v) for k, v in y.value_counts().sort_index().items()},
        "columns_detected": {
            "year": col_year,
            "week": col_week,
            "state": col_state,
            "district": col_district,
            "cases": col_cases,
            "duration": col_duration,
        },
    }
    return X, y, meta


def train_and_evaluate() -> Dict[str, Any]:
    raw_df, source_csv_path = load_real_dengue_outbreak_csv()
    X, y, meta = prepare_features_from_real_data(raw_df)

    X_train, X_temp, y_train, y_temp = train_test_split(
        X, y, test_size=0.30, random_state=42, stratify=y
    )
    X_val, X_test, y_val, y_test = train_test_split(
        X_temp, y_temp, test_size=0.50, random_state=42, stratify=y_temp
    )

    os.makedirs(SPLITS_DIR, exist_ok=True)
    X_train.assign(risk_class=y_train).to_csv(os.path.join(SPLITS_DIR, "train_70.csv"), index=False)
    X_val.assign(risk_class=y_val).to_csv(os.path.join(SPLITS_DIR, "validation_15.csv"), index=False)
    X_test.assign(risk_class=y_test).to_csv(os.path.join(SPLITS_DIR, "testing_15.csv"), index=False)

    candidates = {
        "RandomForest (n=120, depth=10)": RandomForestClassifier(
            n_estimators=120, max_depth=10, class_weight="balanced", random_state=42, n_jobs=-1
        ),
        "RandomForest (n=200, depth=14)": RandomForestClassifier(
            n_estimators=200, max_depth=14, class_weight="balanced", random_state=42, n_jobs=-1
        ),
        "GradientBoosting (n=100, depth=4)": GradientBoostingClassifier(
            n_estimators=100, max_depth=4, random_state=42
        ),
    }

    val_results: Dict[str, Dict[str, float]] = {}
    best_name = ""
    best_model = None
    best_val_f1 = -1.0

    for name, model in candidates.items():
        model.fit(X_train, y_train)
        val_pred = model.predict(X_val)
        acc = float(accuracy_score(y_val, val_pred))
        f1 = float(f1_score(y_val, val_pred, average="weighted"))
        val_results[name] = {"val_accuracy": round(acc, 4), "val_weighted_f1": round(f1, 4)}
        if f1 > best_val_f1:
            best_val_f1 = f1
            best_name = name
            best_model = model

    test_pred = best_model.predict(X_test)
    test_acc = round(float(accuracy_score(y_test, test_pred)), 4)
    test_f1 = round(float(f1_score(y_test, test_pred, average="weighted")), 4)
    cm = confusion_matrix(y_test, test_pred).tolist()
    cls_report = classification_report(
        y_test, test_pred, target_names=["Low (0)", "Medium (1)", "High (2)"], output_dict=True
    )

    report_summary = {
        "dataset_source": os.path.relpath(source_csv_path, PROJECT_DIR),
        "saved_splits": {
            "train": "ml/splits/train_70.csv",
            "validation": "ml/splits/validation_15.csv",
            "testing": "ml/splits/testing_15.csv",
        },
        "split_sizes": {
            "train_70pct": int(len(X_train)),
            "validation_15pct": int(len(X_val)),
            "testing_15pct": int(len(X_test)),
        },
        "data_summary": meta,
        "validation_model_comparison": val_results,
        "selected_best_model": best_name,
        "testing_metrics": {
            "test_accuracy": test_acc,
            "test_weighted_f1": test_f1,
            "confusion_matrix": cm,
            "classification_report": cls_report,
        },
        "trained_at": datetime.now(timezone.utc).isoformat(),
    }

    bundle = {
        "model": best_model,
        "algorithm": best_name,
        "state_to_id": meta["state_to_id"],
        "area_to_id": meta["area_to_id"],
        "feature_cols": meta["feature_cols"],
        "sarawak_district_profiles": meta["sarawak_district_profiles"],
        "cv_accuracy": test_acc,
        "test_weighted_f1": test_f1,
        "sample_count": meta["total_clean_rows"],
        "sarawak_rows": meta["sarawak_rows"],
        "trained_at": report_summary["trained_at"],
    }
    joblib.dump(bundle, MODEL_PATH)

    with open(REPORT_PATH, "w", encoding="utf-8") as f:
        json.dump(report_summary, f, indent=2)

    return report_summary


if __name__ == "__main__":
    summary = train_and_evaluate()
    print("\n=== REAL DATASET & SARAWAK AREAS ===")
    print("Detected Columns :", summary["data_summary"]["columns_detected"])
    print("Sarawak Areas    :", summary["data_summary"]["sarawak_unique_areas"])
    print("Sarawak District Profiles from Real CSV:")
    for dist, info in summary["data_summary"]["sarawak_district_profiles"].items():
        print(f"  - {dist:10s}: outbreaks={info['hist_outbreak_count']:3d}, avg_duration={info['avg_duration']} days, avg_cases={info['avg_cases']}")
    print("\nValidation Scores:", summary["validation_model_comparison"])
    print("Selected Model   :", summary["selected_best_model"])
    print("Testing Accuracy :", summary["testing_metrics"]["test_accuracy"])
    print("Testing F1 Score :", summary["testing_metrics"]["test_weighted_f1"])
    print("Confusion Matrix :", summary["testing_metrics"]["confusion_matrix"])