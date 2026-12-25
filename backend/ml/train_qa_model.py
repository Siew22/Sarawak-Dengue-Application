import json
import os
from datetime import datetime, timezone
from typing import Any, Dict, List, Tuple
import joblib
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, f1_score
from sklearn.model_selection import StratifiedKFold, cross_val_score, train_test_split
from sklearn.naive_bayes import ComplementNB
from sklearn.pipeline import FeatureUnion, Pipeline

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(BASE_DIR)
HF_DIR = os.path.join(PROJECT_DIR, "datasets", "huggingface")
HF_INTENTS_PATH = os.path.join(HF_DIR, "intents.json")
MERGED_DATASET_PATH = os.path.join(HF_DIR, "merged_intent_dataset.json")
QA_MODEL_PATH = os.path.join(BASE_DIR, "qa_intent_model.joblib")
QA_REPORT_PATH = os.path.join(BASE_DIR, "qa_evaluation_report.json")

INTENT_SAMPLES: Dict[str, List[str]] = {
    "district_risk": [
        "How risky is my district today?", "Is Kuching safe right now?",
        "Check dengue risk score in Sibu", "What is the current risk level for Miri?",
        "How dangerous is Sarikei today?", "Tell me the dengue situation in Bintulu",
        "Is Samarahan high risk or low risk?", "Check Betong dengue index",
        "What is Limbang risk score?", "Should I worry about dengue in Kapit?",
        "Mukah dengue status today", "Sri Aman hazard and risk briefing",
        "Serian risk level today", "How is Kuching dengue?", "Sibu safe or not?",
        "kch risk score", "any dengue outbreak in miri", "is my area safe from dengue",
        "how many hazard reports in kuching", "dengue status in bintulu",
        "tell me risk in sarikei", "btu dengue safe tak", "sibu got dengue now?",
        "kuching got many cases?", "check my district risk", "current risk index",
        "Adakah kawasan Kuching bahaya sekarang?", "Berapa skor risiko denggi di Sibu?",
        "Tolong semak status denggi Miri", "Kawasan saya di Bintulu selamat tak?",
        "Sarikei denggi banyak ke?", "Status denggi di Kota Samarahan",
        "古晋现在安全吗", "古晋登革热风险高不高", "诗巫现在危险吗", "美里登革热情况怎么样",
        "民都鲁安全吗", "泗里街风险指数是多少", "我住的地区现在风险高吗", "检查我的地区风险",
        "sibu dangerous meh", "kuchig safe today?", "dengu risk in limbang",
    ],
    "highest_risk_ranking": [
        "Which Sarawak district has the highest risk?", "Top 3 most dangerous areas in Sarawak",
        "Compare all districts in Sarawak", "Where is the worst dengue outbreak right now?",
        "Show me the full risk ranking across Sarawak", "Which division is safest and which is highest?",
        "List the top high risk districts", "Rank Sarawak cities by dengue risk score",
        "Where are most hazard reports coming from?", "Give me a state-wide Sarawak comparison",
        "Compare Kuching Sibu and Miri risk", "compare kuching and sibu",
        "which place got highest dengue", "top hotspots in sarawak", "safest district in sarawak",
        "worst area right now", "highest risk area today", "ranking of dengue risk",
        "compare miri and bintulu", "where is the highest risk",
        "Kawasan mana paling teruk denggi di Sarawak?", "Bandingkan semua daerah di Sarawak",
        "Daerah mana paling selamat?", "Senarai kawasan risiko tinggi",
        "哪一个地区最危险", "哪里登革热最严重", "比较古晋和诗巫", "砂拉越哪个地方最安全",
        "帮我排行所有地区风险", "前三高风险地区是哪里", "which district is number 1 risk",
    ],
    "find_clinics": [
        "Nearest MOH clinics in Kuching?", "Where is the government hospital in Sibu?",
        "Any klinik kesihatan near Miri?", "Where can I go for a dengue blood test?",
        "Show public healthcare facilities in Bintulu", "List MOH clinics in Sarikei",
        "Where to seek treatment if I have dengue?", "Hospital and clinic directory for Samarahan",
        "Find medical clinics in my district", "Do you have KKM facility locations?",
        "where to check platelet count", "nearest hospital in kuching", "clinic near me",
        "find clinic in sibu", "where got doctor for dengue", "hospital list in miri",
        "klinik desa in sarikei", "where should i go for blood test", "clinc in kuching",
        "hosptial in sibu", "kch clinic list", "medical center in bintulu",
        "Mana klinik kesihatan terdekat untuk cek denggi?", "Hospital kerajaan di Kuching mana satu?",
        "Di mana boleh buat ujian darah platelet?", "Senarai klinik di Sibu",
        "Hospital dekat Miri", "古晋最近的诊所在哪里", "哪里可以验血查登革热",
        "诗巫政府医院在哪里", "帮我找附近的诊所", "美里有哪间诊所", "看医生去哪里",
        "需要去哪家医院", "哪里检查血小板",
    ],
    "symptoms_and_prevention": [
        "What are dengue warning signs?", "How do I know if fever is severe dengue?",
        "When do Aedes mosquitoes bite most?", "How to use Abate larvicide properly?",
        "How to prevent dengue breeding at home?", "What is Cari and Musnah?",
        "What should I do if someone has vomiting and abdominal pain?",
        "Can I take aspirin for dengue fever?", "Tips to avoid mosquito bites indoors",
        "I have high fever and headache", "my kid has fever and rash",
        "what are symptoms of dengue", "dengue symptoms list", "how to stop mosquito",
        "bleeding gums and nose", "stomach pain and vomiting", "when aedes active",
        "can i take ibuprofen or panadol", "how to clear stagnant water",
        "prevention tips for dengue", "how to protect my family from mosquitoes",
        "got fever feel tired body ache", "i am worried i have dengue fever",
        "what medicine to avoid for dengue", "fogging vs abate", "how long dengue fever last",
        "Tanda-tanda bahaya demam denggi", "Bila nyamuk aedes aktif menggigit?",
        "Cara guna racun abate jentik-jentik", "Simptom demam berdarah yang kritikal",
        "Cara cegah denggi di rumah", "Boleh makan aspirin kalau demam denggi?",
        "登革热有什么症状", "发烧头痛是不是登革热", "出现什么警告信号要去医院",
        "伊蚊几点最活跃咬人", "怎么预防登革热", "家里积水怎么处理", "发烧可以吃阿司匹林吗",
        "abate怎么用", "呕吐肚子痛怎么办", "怎么防蚊子", "symtom of dengu",
    ],
    "news_and_activities": [
        "Latest dengue news and tasks in Sibu?", "Show recent dengue news in Sarawak",
        "Are there any gotong-royong activities this week?", "What community clean-up events are open?",
        "Any health advisories published recently?", "Show upcoming tasks in Kuching",
        "What did Borneo Post report about dengue?", "any news today",
        "latest announcements", "upcoming community events", "clean up activity in my district",
        "any volunteer task open", "show gotong royong schedule", "recent dengue articles",
        "sarawak dengue bulletin", "what activities can i join", "community tasks in sibu",
        "Berita denggi terkini di Sarawak", "Ada aktiviti gotong-royong membersihkan longkang tak?",
        "Pengumuman kesihatan terbaru", "Aktiviti komuniti minggu ini",
        "最新登革热新闻", "最近有什么社区大扫除活动", "有什么活动可以参加",
        "古晋有什么任务", "最近的新闻公告", "诗巫有什么新闻和活动", "有没有志愿者活动",
    ],
    "rl_and_crawler_status": [
        "How does reinforcement learning update the risk?", "Explain your Q-learning policy and rewards",
        "When did the web crawler last run?", "Does your news crawler obey robots.txt?",
        "How many RL episodes have been learned?", "What is the current Q-table policy?",
        "How does the 3-day news scheduler work?", "Show reinforcement learning cumulative reward",
        "what is alpha gamma epsilon in rl", "how does the crawler fetch news",
        "show rl status", "q learning reward explanation", "why risk weight changed",
        "when is the next news sync", "auto crawler schedule", "robots.txt check",
        "explain adaptive policy", "how does q-table work",
        "强化学习怎么运作", "爬虫多久抓一次新闻", "Q-learning是什么", "爬虫有遵守robots.txt吗",
        "下一个新闻同步时间", "显示RL学习状态",
    ],
    "model_and_api_info": [
        "What is your model version?", "Are you APIs?", "What your model version and parameters?",
        "Tell me your model parameters and hyperparameters", "What parameters does GradientBoosting use?",
        "Which machine learning algorithm do you use?", "Tell me the accuracy of your AI model",
        "How was your model trained and split?", "What backend framework and database power this app?",
        "Are you using FastAPI and MySQL?", "What dataset was used to train the predictor?",
        "Show me your model evaluation metrics and F1 score",
        "Is this system using external ChatGPT or local models?",
        "How many rows of MOH data were used in training?", "What is the accuracy rate on the test set?",
        "are you using openai or gemini", "what ai algorithm is this", "show model accuracy",
        "how accurate is your prediction", "which dataset trained you", "system architecture",
        "what database do you use", "train validation test split",
        "你用的是什么AI模型", "你的准确率是多少", "你是ChatGPT还是本地模型",
        "用了什么数据集训练", "后端是什么架构", "模型参数是什么",
    ],
    "greetings_and_chitchat": [
        "Hello", "Hi there", "Hey", "Good morning", "Good afternoon", "Good evening",
        "How are you?", "How are you doing today?", "How is it going?",
        "Who are you?", "What is your name?", "What can you do?", "Help me please",
        "Tell me about yourself", "Thank you", "Thanks a lot", "Thank you very much",
        "Bye", "Goodbye", "See you later", "Okay got it", "Nice", "Great thanks",
        "Hai", "Apa khabar", "Selamat pagi", "Selamat petang", "Terima kasih",
        "Jumpa lagi", "Siapa awak",
        "你好", "嗨", "早上好", "谢谢你", "再见", "你是谁", "你能帮我做什么", "好的明白了",
    ],
    "out_of_domain": [
        "What is the capital of France?", "Write a python script for sorting numbers",
        "Who won the World Cup last year?", "How to bake a chocolate cake?",
        "What is the stock price of Apple today?", "Tell me a bedtime story",
        "Translate hello to Spanish", "What is the weather in Tokyo tomorrow?",
        "Recommend a good gaming laptop to buy", "How to play chess opening moves?",
        "Who is the president of the United States?", "Help me fix my motorcycle engine",
        "Solve this quadratic equation x^2 + 5x + 6 = 0", "Best movie to watch on Netflix",
        "How to invest in cryptocurrency bitcoin", "Recipe for fried rice and chicken",
        "Who invented the light bulb?", "What time is it in London?",
        "Write an essay about Shakespeare", "How to lose weight fast at the gym",
        "Football score Manchester United tonight", "Recommend a restaurant in Singapore",
        "How to learn guitar chords fast", "What is the distance to Mars?",
        "Tell me a funny joke about cats", "Book a flight ticket to Penang",
        "How to install Windows 11", "Best phone camera in 2026",
        "Calculate 25 times 48", "Explain photosynthesis simply",
        "帮我写一段Python代码", "明天东京天气怎么样", "推荐一部好看的电影",
        "怎么炒蛋炒饭", "比特币现在多少钱", "帮我讲个笑话",
        "谁赢了世界杯", "法国的首都是哪里", "推荐一款手机",
        "Cuaca di Kuala Lumpur esok", "Resepi nasi lemak sedap", "Skor bola sepak malam ini",
    ],
}

def load_dataset() -> Tuple[List[str], List[str], Dict[str, Any]]:
    texts: List[str] = []
    labels: List[str] = []
    for intent, samples in INTENT_SAMPLES.items():
        for s in samples:
            texts.append(s.strip())
            labels.append(intent)

    # Lightly include only clean non-health HuggingFace conversational greetings if cached
    hf_used = 0
    health_words = {"sick", "pain", "hurt", "worry", "worried", "scared", "sad", "depress", "anxious", "stress", "help", "feel", "doctor", "mental", "tired", "sleep"}
    if os.path.exists(HF_INTENTS_PATH):
        try:
            with open(HF_INTENTS_PATH, "r", encoding="utf-8") as f:
                data = json.load(f)
            for item in data.get("intents", []):
                tag = str(item.get("tag", "")).lower()
                if any(k in tag for k in ["greeting", "goodbye", "thanks"]):
                    for pat in item.get("patterns", [])[:6]:
                        pc = str(pat).strip()
                        if 2 <= len(pc) <= 40 and not any(w in pc.lower() for w in health_words):
                            texts.append(pc)
                            labels.append("greetings_and_chitchat")
                            hf_used += 1
        except Exception:
            pass

    os.makedirs(HF_DIR, exist_ok=True)
    with open(MERGED_DATASET_PATH, "w", encoding="utf-8") as f:
        json.dump([{"text": t, "intent": l} for t, l in zip(texts, labels)], f, indent=2, ensure_ascii=False)

    meta = {
        "total_samples": len(texts),
        "hf_samples_integrated": hf_used,
        "classes_count": len(set(labels)),
        "class_distribution": {k: labels.count(k) for k in sorted(set(labels))},
        "huggingface_dataset_source": "alexandreteles/mental-health-conversational-data (filtered greetings only)",
    }
    return texts, labels, meta

def make_vectorizer() -> FeatureUnion:
    return FeatureUnion([
        ("word", TfidfVectorizer(ngram_range=(1, 2), sublinear_tf=True, lowercase=True, min_df=1)),
        ("char", TfidfVectorizer(analyzer="char_wb", ngram_range=(2, 5), sublinear_tf=True, lowercase=True, min_df=1)),
    ])

def train_qa_intent_model() -> Dict[str, Any]:
    texts, labels, meta = load_dataset()
    X_train, X_test, y_train, y_test = train_test_split(
        texts, labels, test_size=0.20, random_state=42, stratify=labels
    )

    candidates = {
        "Word+Char TF-IDF + LogisticRegression (balanced, C=4.0)": Pipeline([
            ("features", make_vectorizer()),
            ("clf", LogisticRegression(max_iter=2000, C=4.0, class_weight="balanced", random_state=42)),
        ]),
        "Word+Char TF-IDF + LogisticRegression (balanced, C=8.0)": Pipeline([
            ("features", make_vectorizer()),
            ("clf", LogisticRegression(max_iter=2000, C=8.0, class_weight="balanced", random_state=42)),
        ]),
        "Word+Char TF-IDF + ComplementNB (alpha=0.3)": Pipeline([
            ("features", make_vectorizer()),
            ("clf", ComplementNB(alpha=0.3)),
        ]),
    }

    skf = StratifiedKFold(n_splits=5, shuffle=True, random_state=42)
    cv_scores = {}
    best_name = ""
    best_pipe = None
    best_cv = -1.0

    for name, pipe in candidates.items():
        scores = cross_val_score(pipe, X_train, y_train, cv=skf, scoring="f1_weighted")
        mean_f1 = round(float(scores.mean()), 4)
        cv_scores[name] = mean_f1
        if mean_f1 > best_cv:
            best_cv = mean_f1
            best_name = name
            best_pipe = pipe

    best_pipe.fit(X_train, y_train)
    preds = best_pipe.predict(X_test)
    acc = round(float(accuracy_score(y_test, preds)), 4)
    f1 = round(float(f1_score(y_test, preds, average="weighted")), 4)

    bundle = {
        "pipeline": best_pipe,
        "algorithm": best_name,
        "intents": sorted(list(set(labels))),
        "train_samples": len(X_train),
        "test_samples": len(X_test),
        "cv_weighted_f1": best_cv,
        "test_accuracy": acc,
        "test_f1": f1,
        "hf_dataset_metadata": meta,
        "trained_at": datetime.now(timezone.utc).isoformat(),
    }
    joblib.dump(bundle, QA_MODEL_PATH)

    report = {
        "algorithm": best_name,
        "cv_comparison": cv_scores,
        "dataset_integration": meta,
        "train_samples": len(X_train),
        "test_samples": len(X_test),
        "cv_weighted_f1": best_cv,
        "test_accuracy": acc,
        "test_weighted_f1": f1,
        "trained_at": bundle["trained_at"],
    }
    with open(QA_REPORT_PATH, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2, ensure_ascii=False)
    return report

if __name__ == "__main__":
    rep = train_qa_intent_model()
    print("=== UPGRADED NLP INTENT MODEL ===")
    print("Total Samples  :", rep["dataset_integration"]["total_samples"])
    print("Classes        :", rep["dataset_integration"]["class_distribution"])
    print("CV Comparison  :", rep["cv_comparison"])
    print("Selected Model :", rep["algorithm"])
    print(f"Test Accuracy  : {rep['test_accuracy'] * 100:.2f}% | Weighted F1: {rep['test_weighted_f1']}")
