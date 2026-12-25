import os
import re
import sys
from typing import Any, Dict, List
import joblib
from .database import get_db_connection
from .ml_service import SARAWAK_DISTRICTS, ensure_model_loaded, predict_all_districts
from .rl_service import get_rl_dashboard_summary

ML_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "ml"))
if ML_DIR not in sys.path:
    sys.path.insert(0, ML_DIR)

from train_qa_model import QA_MODEL_PATH, train_qa_intent_model  # noqa: E402

_qa_bundle: Dict[str, Any] = {}
_qa_mtime: float = 0.0

DISTRICT_ALIASES: Dict[str, List[str]] = {
    "Kuching": ["kuching", "kch", "kuchig", "古晋"],
    "Samarahan": ["samarahan", "kota samarahan", "smr", "三马拉汉"],
    "Serian": ["serian", "srn", "西连"],
    "Sri Aman": ["sri aman", "sra", "斯里阿曼"],
    "Betong": ["betong", "btg", "木中"],
    "Sarikei": ["sarikei", "srk", "泗里街"],
    "Sibu": ["sibu", "sib", "诗巫"],
    "Mukah": ["mukah", "muk", "沐胶"],
    "Kapit": ["kapit", "kpt", "加帛"],
    "Bintulu": ["bintulu", "btu", "民都鲁"],
    "Miri": ["miri", "mir", "美里"],
    "Limbang": ["limbang", "lmb", "林梦"],
}

TYPO_MAP = {
    "dengu": "dengue",
    "dengi": "dengue",
    "clinc": "clinic",
    "clinik": "klinik",
    "hosptial": "hospital",
    "hosp": "hospital",
    "symtom": "symptom",
    "simtom": "symptom",
    "kuchig": "kuching",
    "aeds": "aedes",
}


def ensure_qa_model_loaded() -> Dict[str, Any]:
    global _qa_bundle, _qa_mtime
    if not os.path.exists(QA_MODEL_PATH):
        train_qa_intent_model()
    mtime = os.path.getmtime(QA_MODEL_PATH)
    if not _qa_bundle or mtime != _qa_mtime:
        _qa_bundle = joblib.load(QA_MODEL_PATH)
        _qa_mtime = mtime
    return _qa_bundle


def _normalize_text(q: str) -> str:
    low = q.lower().strip()
    for wrong, right in TYPO_MAP.items():
        low = re.sub(rf"\b{re.escape(wrong)}\b", right, low)
    return low


def _is_chinese(q: str) -> bool:
    return bool(re.search(r"[\u4e00-\u9fff]", q))


def _extract_districts(q_norm: str) -> List[str]:
    found: List[str] = []
    for dist, aliases in DISTRICT_ALIASES.items():
        for alias in aliases:
            if re.search(r"[\u4e00-\u9fff]", alias):
                if alias in q_norm and dist not in found:
                    found.append(dist)
            elif re.search(rf"\b{re.escape(alias)}\b", q_norm) and dist not in found:
                found.append(dist)
    return found


def _safety_net_intent(q_norm: str, predicted: str, conf: float, mentioned: List[str]) -> str:
    if conf >= 0.55 and predicted != "out_of_domain":
        return predicted

    # Strong domain cues rescue real health queries from false out_of_domain
    if any(k in q_norm for k in ["clinic", "hospital", "klinik", "blood test", "platelet", "doctor", "诊所", "医院", "验血", "血小板", "看医生"]):
        return "find_clinics"
    if any(k in q_norm for k in ["fever", "vomit", "bleed", "headache", "rash", "symptom", "simptom", "abate", "larvicide", "repellent", "aspirin", "ibuprofen", "aedes", "mosquito", "bite", "prevent", "发烧", "呕吐", "出血", "症状", "防蚊", "预防", "积水", "伊蚊"]):
        return "symptoms_and_prevention"
    if any(k in q_norm for k in ["compare", "highest", "worst", "ranking", "top ", "safest", "paling teruk", "banding", "最危险", "最严重", "对比", "比较", "排行"]):
        return "highest_risk_ranking"
    if len(mentioned) >= 2:
        return "highest_risk_ranking"
    if any(k in q_norm for k in ["news", "gotong", "task", "event", "activity", "volunteer", "berita", "新闻", "活动", "大扫除", "公告"]):
        return "news_and_activities"
    if any(k in q_norm for k in ["q-learning", "q learning", "rl", "crawler", "robots.txt", "强化学习", "爬虫"]):
        return "rl_and_crawler_status"
    if any(k in q_norm for k in ["model", "accuracy", "f1", "dataset", "chatgpt", "openai", "gemini", "fastapi", "mysql", "准确率", "模型", "数据集"]):
        return "model_and_api_info"
    if mentioned and any(k in q_norm for k in ["risk", "safe", "danger", "status", "score", "ok", "dengue", "denggi", "风险", "安全", "严重", "危险", "情况"]):
        return "district_risk"
    if predicted == "out_of_domain" and any(k in q_norm for k in ["dengue", "denggi", "sarawak", "登革热", "砂拉越"]):
        return "district_risk"
    return predicted


def answer_dengue_question(question: str, user_district: str) -> Dict[str, Any]:
    q = question.strip()
    q_norm = _normalize_text(q)
    zh = _is_chinese(q)

    qa_bundle = ensure_qa_model_loaded()
    pipeline = qa_bundle["pipeline"]
    probs = pipeline.predict_proba([q_norm])[0]
    classes = list(pipeline.classes_)
    best_idx = int(probs.argmax())
    raw_intent = str(classes[best_idx])
    confidence = float(probs[best_idx])

    mentioned = _extract_districts(q_norm)
    predicted_intent = _safety_net_intent(q_norm, raw_intent, confidence, mentioned)
    used_rescue = predicted_intent != raw_intent

    risk_bundle = ensure_model_loaded()
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute(
                "SELECT district, COUNT(*) AS cnt FROM hazard_reports WHERE status IN ('active', 'under_review', 'verified') GROUP BY district"
            )
            counts = {str(r["district"]): int(r["cnt"]) for r in cursor.fetchall()}

            cursor.execute(
                "SELECT district, COUNT(*) AS cnt FROM dengue_news WHERE severity IN ('warning', 'advisory') AND published_date >= DATE_SUB(CURDATE(), INTERVAL 14 DAY) GROUP BY district"
            )
            news_warns = {str(r["district"]): int(r["cnt"]) for r in cursor.fetchall()}

            risks = predict_all_districts(counts, news_warns)
            risks_sorted = sorted(risks, key=lambda x: x["risk_score"], reverse=True)
            risk_map = {r["district"]: r for r in risks}

            target_dist = mentioned[0] if mentioned else (user_district if user_district in risk_map else "Kuching")
            dist_info = risk_map.get(target_dist, risks[0])

            cursor.execute(
                "SELECT facility_name, facility_type, district FROM sarawak_facilities WHERE district LIKE %s LIMIT 5",
                (f"%{target_dist}%",),
            )
            clinics = cursor.fetchall()

            cursor.execute(
                "SELECT title, severity, published_date FROM dengue_news WHERE district = %s OR district = 'Sarawak' ORDER BY published_date DESC LIMIT 3",
                (target_dist,),
            )
            news_items = cursor.fetchall()

            cursor.execute(
                "SELECT title, scheduled_at FROM community_tasks WHERE target_district = %s AND status IN ('open', 'claimed') ORDER BY id DESC LIMIT 2",
                (target_dist,),
            )
            tasks = cursor.fetchall()
    finally:
        conn.close()

    rl_summary = get_rl_dashboard_summary()
    conf_pct = round(confidence * 100, 1)
    rescue_tag = " + Semantic Guard" if used_rescue else ""
    qa_acc = round(float(qa_bundle.get("test_accuracy", 0.0)) * 100, 1)
    ml_acc = round(float(risk_bundle.get("cv_accuracy", 0.8093)) * 100, 2)

    if predicted_intent == "greetings_and_chitchat":
        answer = (
            f"你好！我是 Sarawak Dengue Guard 智能助手。\n"
            f"当前为你监测：{target_dist}（风险指数 {dist_info['risk_score']}/100，{dist_info['risk_level']}）。\n\n"
            f"你可以直接问我：\n• {target_dist}现在安全吗？\n• 比较古晋和诗巫的风险\n• 最近的诊所在哪里？\n• 登革热有什么症状？"
            if zh else
            f"Hi! I am the Sarawak Dengue Guard AI Advisor.\n"
            f"Currently monitoring {target_dist}: {dist_info['risk_score']}/100 ({dist_info['risk_level']} Risk).\n\n"
            f"Try asking:\n• Is {target_dist} safe today?\n• Compare Kuching and Sibu\n• Nearest clinics in {target_dist}\n• Dengue warning signs & prevention"
        )
        tag = f"NLP ({conf_pct}%{rescue_tag}) • Greetings"

    elif predicted_intent == "out_of_domain":
        answer = (
            "我专注于砂拉越登革热监测、风险查询、医院诊所和预防知识，暂时无法回答非相关话题。\n你可以试试问我某个地区的风险、症状预防或附近诊所！"
            if zh else
            "I specialize in Sarawak dengue surveillance, risk alerts, clinics, and prevention.\nAsk me about your district's risk, nearby MOH clinics, dengue symptoms, news, or our ML/RL models!"
        )
        tag = f"NLP ({conf_pct}%) • Domain Guard"

    elif predicted_intent == "model_and_api_info":
        answer = (
            f"本地自训练 AI 架构（不依赖外部 API）：\n\n"
            f"1. 风险预测模型：{risk_bundle['algorithm']}，测试准确率 {ml_acc}%（F1: {risk_bundle.get('test_weighted_f1', 0.8085)}）\n"
            f"2. 对话意图模型：{qa_bundle['algorithm']}，{len(qa_bundle.get('intents', []))} 类意图，测试准确率 {qa_acc}%\n"
            f"3. 强化学习：Tabular Q-Learning（已学习 {rl_summary['total_episodes']} 轮）\n"
            f"4. 后端：FastAPI + MySQL 8.0 + Docker"
            if zh else
            f"Self-Trained Local AI Architecture (No external LLM API):\n\n"
            f"1. Risk Predictor: {risk_bundle['algorithm']} — Test Acc {ml_acc}% (F1: {risk_bundle.get('test_weighted_f1', 0.8085)})\n"
            f"2. NLP Intent Classifier: {qa_bundle['algorithm']} — {len(qa_bundle.get('intents', []))} intents, Test Acc {qa_acc}%\n"
            f"3. Adaptive RL: Tabular Q-Learning ({rl_summary['total_episodes']} episodes, alpha={rl_summary['hyperparameters']['alpha']}, gamma={rl_summary['hyperparameters']['gamma']})\n"
            f"4. Stack: FastAPI + MySQL 8.0 in Docker"
        )
        tag = f"NLP ({conf_pct}%{rescue_tag}) • Model Info"

    elif predicted_intent == "find_clinics":
        lines = "\n".join(f"• {c['facility_name']} ({c['facility_type']})" for c in clinics) or (
            "• 请打开地图页勾选 Clinics 查看全部医疗机构。" if zh else "• Toggle 'Clinics' on the Map tab to browse all facilities."
        )
        answer = (
            f"{target_dist} 附近的官方医疗机构（来源：KKM 数据集）：\n\n{lines}\n\n若出现持续呕吐、腹痛或出血等警告症状，请立即前往医院。"
            if zh else
            f"Verified MOH Healthcare Facilities in {target_dist}:\n\n{lines}\n\nGo to a hospital immediately if warning signs appear (persistent vomiting, abdominal pain, bleeding)."
        )
        tag = f"NLP ({conf_pct}%{rescue_tag}) • KKM Facilities"

    elif predicted_intent == "symptoms_and_prevention":
        answer = (
            "登革热警示症状与预防指南：\n\n"
            "• 危险信号（立即就医）：持续呕吐、剧烈腹痛、牙龈/鼻腔出血、极度嗜睡、手脚冰冷。\n"
            "• 伊蚊活跃时间：早上 5:30–8:00 与傍晚 5:30–8:00。\n"
            "• 预防方法：每周清理积水容器（Cari & Musnah），不能倒掉的储水容器使用 Abate 1SG 杀幼虫剂。\n"
            "• 避免使用阿司匹林或布洛芬（会增加出血风险）。"
            if zh else
            "Official MOH Dengue Symptoms & Prevention Guide:\n\n"
            "• Urgent Warning Signs (Hospital Immediately):\n  1. Persistent vomiting & severe abdominal pain\n  2. Bleeding gums/nose or blood in stool/vomit\n  3. Extreme lethargy, restlessness, or cold extremities\n"
            "• Peak Aedes Biting Hours: 5:30–8:00 AM & 5:30–8:00 PM\n"
            "• Prevention: Weekly stagnant-water checks (Cari & Musnah) and Abate 1SG larvicide.\n"
            "• Avoid aspirin/ibuprofen; consult a doctor for diagnosis."
        )
        tag = f"NLP ({conf_pct}%{rescue_tag}) • MOH Guide"

    elif predicted_intent == "highest_risk_ranking":
        compare_list = [risk_map[d] for d in mentioned if d in risk_map] if len(mentioned) >= 2 else risks_sorted[:3]
        lines = "\n".join(
            f"{i+1}. {r['district']}: {r['risk_score']}/100 ({r['risk_level']}) — {r['active_reports']} 条活跃举报"
            if zh else
            f"{i+1}. {r['district']}: {r['risk_score']}/100 ({r['risk_level']}) — {r['active_reports']} active report(s)"
            for i, r in enumerate(compare_list)
        )
        title = ("指定地区对比：" if len(mentioned) >= 2 else "砂拉越实时高风险排行 Top 3：") if zh else (
            "District Comparison:" if len(mentioned) >= 2 else "Live Sarawak Risk Ranking (Top 3):"
        )
        answer = f"{title}\n\n{lines}"
        tag = f"NLP ({conf_pct}%{rescue_tag}) • Risk Ranker"

    elif predicted_intent == "news_and_activities":
        nl = "\n".join(f"• [{n['severity'].upper()}] {n['title']} ({n['published_date']})" for n in news_items) or "• 暂无最新公告"
        tl = "\n".join(f"• {t['title']} ({t['scheduled_at'] or 'Flexible'})" for t in tasks) or "• 暂无开放任务"
        answer = (
            f"{target_dist} 最新公告与社区活动：\n\n新闻：\n{nl}\n\n活动：\n{tl}"
            if zh else
            f"Latest Bulletins & Activities for {target_dist}:\n\nNews:\n{nl}\n\nUpcoming Tasks:\n{tl}"
        )
        tag = f"NLP ({conf_pct}%{rescue_tag}) • Bulletins"

    elif predicted_intent == "rl_and_crawler_status":
        sched = rl_summary.get("scheduler") or {}
        policies = ", ".join(f"{p['state_key']}->{p['action_name']}" for p in rl_summary.get("best_policies", []))
        answer = (
            f"Q-Learning 与爬虫状态：\n• 参数：α={rl_summary['hyperparameters']['alpha']}, γ={rl_summary['hyperparameters']['gamma']}, ε={rl_summary['hyperparameters']['epsilon']}\n"
            f"• 学习轮次：{rl_summary['total_episodes']}（累计奖励：{rl_summary['cumulative_reward']}）\n• 爬虫：{sched.get('last_status', 'Active')}"
            if zh else
            f"Q-Learning & 3-Day Crawler Status:\n• Hyperparams: α={rl_summary['hyperparameters']['alpha']}, γ={rl_summary['hyperparameters']['gamma']}, ε={rl_summary['hyperparameters']['epsilon']}\n"
            f"• Episodes: {rl_summary['total_episodes']} (Cumulative Reward: {rl_summary['cumulative_reward']})\n• Policies: {policies}\n• Crawler: {sched.get('last_status', 'Active')}"
        )
        tag = f"NLP ({conf_pct}%{rescue_tag}) • RL Engine"

    else:
        advice_zh = "当前为中高风险，请加强清理积水并在早晚防蚊。" if dist_info["risk_score"] >= 35 else "当前为低风险，继续保持每周例行检查即可。"
        advice_en = "High/Moderate alert — clear stagnant water and use repellent at dawn/dusk." if dist_info["risk_score"] >= 35 else "Low risk — maintain weekly Cari & Musnah checks."
        answer = (
            f"{target_dist} 实时风险简报：\n• 综合风险：{dist_info['risk_score']}/100 ({dist_info['risk_level']})\n"
            f"• ML 基线：{dist_info['ml_baseline_score']} | RL 策略：{dist_info['rl_policy_used']}\n"
            f"• 活跃举报：{dist_info['active_reports']} 条\n\n建议：{advice_zh}"
            if zh else
            f"Live AI Risk Briefing for {target_dist}:\n• Risk Index: {dist_info['risk_score']}/100 ({dist_info['risk_level']})\n"
            f"• ML Baseline: {dist_info['ml_baseline_score']} | RL Policy: {dist_info['rl_policy_used']}\n"
            f"• Active Reports: {dist_info['active_reports']}\n\nAdvice: {advice_en}"
        )
        tag = f"NLP ({conf_pct}%{rescue_tag}) • Risk ML+RL"

    return {
        "question": q,
        "predicted_intent": predicted_intent,
        "intent_confidence": round(confidence, 4),
        "target_district": target_dist,
        "risk_score": dist_info["risk_score"],
        "risk_level": dist_info["risk_level"],
        "answer": answer,
        "model_source": tag,
    }
