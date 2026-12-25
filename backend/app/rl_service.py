import random
from typing import Any, Dict, List, Tuple
from .database import get_db_connection

ALPHA = 0.25   # Learning rate
GAMMA = 0.85   # Discount factor
EPSILON = 0.15 # Exploration rate

STATES = ["low_quiet", "med_quiet", "med_active", "high_active"]

ACTIONS: Dict[int, Dict[str, Any]] = {
    0: {"name": "ML_CONSERVATIVE", "report_weight": 0.60, "news_bonus": 2},
    1: {"name": "BALANCED", "report_weight": 1.00, "news_bonus": 5},
    2: {"name": "COMMUNITY_NEWS_BOOST", "report_weight": 1.35, "news_bonus": 10},
}


def ensure_rl_tables_and_seed() -> None:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS rl_q_table (
                    state_key VARCHAR(64) NOT NULL,
                    action_id INT NOT NULL,
                    action_name VARCHAR(64) NOT NULL,
                    q_value DOUBLE NOT NULL DEFAULT 0.0,
                    visit_count INT NOT NULL DEFAULT 0,
                    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                    PRIMARY KEY (state_key, action_id)
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
                """
            )
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS rl_learning_logs (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    episode_num INT NOT NULL,
                    district VARCHAR(80) NOT NULL,
                    state_key VARCHAR(64) NOT NULL,
                    action_id INT NOT NULL,
                    action_name VARCHAR(64) NOT NULL,
                    reward DOUBLE NOT NULL,
                    q_before DOUBLE NOT NULL,
                    q_after DOUBLE NOT NULL,
                    trigger_source VARCHAR(64) NOT NULL,
                    reason VARCHAR(300) NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
                """
            )
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS scheduler_state (
                    job_name VARCHAR(64) PRIMARY KEY,
                    interval_days INT NOT NULL DEFAULT 3,
                    last_sync_at DATETIME NULL,
                    next_sync_at DATETIME NULL,
                    total_runs INT NOT NULL DEFAULT 0,
                    last_status VARCHAR(255) NOT NULL DEFAULT 'Pending initial sync'
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
                """
            )

            cursor.execute("SELECT COUNT(*) AS cnt FROM rl_q_table")
            if cursor.fetchone()["cnt"] == 0:
                initial_priors = {
                    ("low_quiet", 0): 0.45, ("low_quiet", 1): 0.25, ("low_quiet", 2): 0.10,
                    ("med_quiet", 0): 0.30, ("med_quiet", 1): 0.55, ("med_quiet", 2): 0.25,
                    ("med_active", 0): 0.20, ("med_active", 1): 0.50, ("med_active", 2): 0.65,
                    ("high_active", 0): 0.15, ("high_active", 1): 0.45, ("high_active", 2): 0.80,
                }
                for s in STATES:
                    for aid, ainfo in ACTIONS.items():
                        cursor.execute(
                            """
                            INSERT IGNORE INTO rl_q_table (state_key, action_id, action_name, q_value, visit_count)
                            VALUES (%s, %s, %s, %s, %s)
                            """,
                            (s, aid, ainfo["name"], initial_priors.get((s, aid), 0.2), 1),
                        )

            cursor.execute(
                """
                INSERT IGNORE INTO scheduler_state (job_name, interval_days, last_sync_at, next_sync_at, total_runs, last_status)
                VALUES ('web_news_sync', 3, NULL, UTC_TIMESTAMP(), 0, 'Scheduled every 3 days')
                """
            )
    finally:
        conn.close()


def discretize_state(ml_base_score: float, active_reports: int, news_warnings: int) -> str:
    signal = active_reports + news_warnings
    if ml_base_score >= 55 or signal >= 3:
        return "high_active" if signal >= 1 else "med_quiet"
    if ml_base_score >= 35:
        return "med_active" if signal >= 1 else "med_quiet"
    return "med_active" if signal >= 1 else "low_quiet"


def get_learned_policies_by_state() -> Dict[str, Dict[str, Any]]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM rl_q_table ORDER BY state_key ASC, q_value DESC")
            rows = cursor.fetchall()
    finally:
        conn.close()

    best_by_state: Dict[str, Dict[str, Any]] = {}
    for r in rows:
        sk = str(r["state_key"])
        if sk not in best_by_state:
            aid = int(r["action_id"])
            best_by_state[sk] = {
                "state_key": sk,
                "action_id": aid,
                "action_name": r["action_name"],
                "q_value": round(float(r["q_value"]), 4),
                "report_weight": ACTIONS[aid]["report_weight"],
                "news_bonus": ACTIONS[aid]["news_bonus"],
            }
    return best_by_state


def select_action_epsilon_greedy(state_key: str, explore: bool = True) -> int:
    if explore and random.random() < EPSILON:
        return random.choice(list(ACTIONS.keys()))
    policies = get_learned_policies_by_state()
    if state_key in policies:
        return int(policies[state_key]["action_id"])
    return 1


def apply_q_learning_update(
    district: str,
    state_key: str,
    action_id: int,
    reward: float,
    next_state_key: str,
    trigger_source: str,
    reason: str,
) -> Dict[str, Any]:
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                "SELECT q_value, visit_count FROM rl_q_table WHERE state_key = %s AND action_id = %s",
                (state_key, action_id),
            )
            row = cursor.fetchone()
            q_before = float(row["q_value"]) if row else 0.0
            visits = int(row["visit_count"]) if row else 0

            cursor.execute(
                "SELECT MAX(q_value) AS max_q FROM rl_q_table WHERE state_key = %s",
                (next_state_key,),
            )
            max_next_row = cursor.fetchone()
            max_next_q = float(max_next_row["max_q"]) if max_next_row and max_next_row["max_q"] is not None else 0.0

            q_after = q_before + ALPHA * (reward + GAMMA * max_next_q - q_before)

            cursor.execute(
                """
                UPDATE rl_q_table
                SET q_value = %s, visit_count = %s
                WHERE state_key = %s AND action_id = %s
                """,
                (q_after, visits + 1, state_key, action_id),
            )

            cursor.execute("SELECT COALESCE(MAX(episode_num), 0) + 1 AS next_ep FROM rl_learning_logs")
            ep_num = int(cursor.fetchone()["next_ep"])

            cursor.execute(
                """
                INSERT INTO rl_learning_logs (
                    episode_num, district, state_key, action_id, action_name,
                    reward, q_before, q_after, trigger_source, reason
                ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                """,
                (
                    ep_num,
                    district,
                    state_key,
                    action_id,
                    ACTIONS[action_id]["name"],
                    round(reward, 3),
                    round(q_before, 4),
                    round(q_after, 4),
                    trigger_source,
                    reason[:295],
                ),
            )
    finally:
        conn.close()

    return {
        "episode": ep_num,
        "district": district,
        "state_key": state_key,
        "action_name": ACTIONS[action_id]["name"],
        "reward": round(reward, 3),
        "q_before": round(q_before, 4),
        "q_after": round(q_after, 4),
        "trigger_source": trigger_source,
    }


def get_rl_dashboard_summary() -> Dict[str, Any]:
    ensure_rl_tables_and_seed()
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM rl_q_table ORDER BY state_key ASC, action_id ASC")
            q_rows = cursor.fetchall()
            cursor.execute("SELECT * FROM rl_learning_logs ORDER BY id DESC LIMIT 12")
            logs = cursor.fetchall()
            cursor.execute(
                "SELECT COUNT(*) AS episodes, COALESCE(SUM(reward), 0) AS total_reward FROM rl_learning_logs"
            )
            stats = cursor.fetchone()
            cursor.execute("SELECT * FROM scheduler_state WHERE job_name = 'web_news_sync'")
            sched = cursor.fetchone()
            cursor.execute("SELECT id, title, summary, district, severity, source_name, source_url, published_date FROM dengue_news ORDER BY id DESC LIMIT 10")
            news_rows = cursor.fetchall()
    finally:
        conn.close()

    for r in q_rows:
        r["q_value"] = round(float(r["q_value"]), 4)
    for l in logs:
        l["reward"] = round(float(l["reward"]), 3)
        l["q_before"] = round(float(l["q_before"]), 4)
        l["q_after"] = round(float(l["q_after"]), 4)

    for nr in news_rows:
        if nr.get("published_date") is not None:
            nr["published_date"] = str(nr["published_date"])

    return {
        "algorithm": "Tabular Q-Learning Adaptive Risk Policy",
        "hyperparameters": {"alpha": ALPHA, "gamma": GAMMA, "epsilon": EPSILON},
        "total_episodes": int(stats["episodes"]),
        "cumulative_reward": round(float(stats["total_reward"]), 3),
        "best_policies": list(get_learned_policies_by_state().values()),
        "q_table": q_rows,
        "recent_logs": logs,
        "scheduler": sched,
        "ingested_web_news": news_rows,
    }