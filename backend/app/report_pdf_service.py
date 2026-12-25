import io
import json
import os
from datetime import datetime, timezone
from typing import Any, Dict, List, Tuple
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle
from .database import get_db_connection
from .ml_service import predict_all_districts

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEAL = colors.HexColor("#0F766E")
TEAL_LIGHT = colors.HexColor("#ECFDF5")
SLATE = colors.HexColor("#1E293B")
MUTED = colors.HexColor("#64748B")
BORDER = colors.HexColor("#CBD5E1")


def _load_json(rel: str) -> Dict[str, Any]:
    fp = os.path.join(BASE_DIR, rel)
    if os.path.exists(fp):
        with open(fp, "r", encoding="utf-8") as f:
            return json.load(f)
    return {}


def collect_audit_data(admin_user: Dict[str, Any]) -> Dict[str, Any]:
    now = datetime.now(timezone.utc)
    week_num = now.isocalendar().week
    admin_dist = str(admin_user.get("registered_district") or "Kuching")
    is_hq = admin_dist == "Sarawak"
    scope_tag = "ALL" if is_hq else admin_dist.upper().replace(" ", "_")
    ref_no = f"SDG/AUDIT/{scope_tag}/{now.year}/W{week_num:02d}"

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            if is_hq:
                cur.execute(
                    "SELECT COUNT(*) AS tot, "
                    "SUM(CASE WHEN status IN ('active','under_review') THEN 1 ELSE 0 END) AS pending, "
                    "SUM(CASE WHEN status='verified' THEN 1 ELSE 0 END) AS approved, "
                    "SUM(CASE WHEN status='removed_fake' THEN 1 ELSE 0 END) AS removed "
                    "FROM hazard_reports"
                )
            else:
                cur.execute(
                    "SELECT COUNT(*) AS tot, "
                    "SUM(CASE WHEN status IN ('active','under_review') THEN 1 ELSE 0 END) AS pending, "
                    "SUM(CASE WHEN status='verified' THEN 1 ELSE 0 END) AS approved, "
                    "SUM(CASE WHEN status='removed_fake' THEN 1 ELSE 0 END) AS removed "
                    "FROM hazard_reports WHERE LOWER(district)=LOWER(%s)",
                    (admin_dist,),
                )
            hr = cur.fetchone() or {}

            if is_hq:
                cur.execute("SELECT COUNT(*) AS tot, SUM(CASE WHEN status='approved_resolved' THEN 1 ELSE 0 END) AS res FROM community_tasks")
                tk = cur.fetchone() or {}
                cur.execute("SELECT COUNT(*) AS cnt FROM task_participants WHERE response='yes'")
                rsvps = int(cur.fetchone()["cnt"])
            else:
                cur.execute("SELECT COUNT(*) AS tot, SUM(CASE WHEN status='approved_resolved' THEN 1 ELSE 0 END) AS res FROM community_tasks WHERE LOWER(target_district)=LOWER(%s)", (admin_dist,))
                tk = cur.fetchone() or {}
                cur.execute("SELECT COUNT(*) AS cnt FROM task_participants p JOIN community_tasks t ON p.task_id=t.id WHERE p.response='yes' AND LOWER(t.target_district)=LOWER(%s)", (admin_dist,))
                rsvps = int(cur.fetchone()["cnt"])

            cur.execute("SELECT district, COUNT(*) AS cnt FROM hazard_reports WHERE status IN ('active','under_review','verified') GROUP BY district")
            counts = {str(r["district"]): int(r["cnt"]) for r in cur.fetchall()}
            cur.execute("SELECT district, COUNT(*) AS cnt FROM dengue_news WHERE severity IN ('warning','advisory') AND published_date >= DATE_SUB(CURDATE(), INTERVAL 14 DAY) GROUP BY district")
            nwarns = {str(r["district"]): int(r["cnt"]) for r in cur.fetchall()}
            risks = predict_all_districts(counts, nwarns)
            if not is_hq:
                risks = [r for r in risks if str(r["district"]).lower() == admin_dist.lower()] or risks

            cur.execute("SELECT * FROM council_contracts WHERE status='active'")
            councils = cur.fetchall()
            cur.execute("SELECT COUNT(*) AS cnt FROM home_kit_subscriptions WHERE status='active'")
            b2c_subs = int(cur.fetchone()["cnt"])
            cur.execute("SELECT COUNT(*) AS cnt FROM sarawak_facilities")
            fac_cnt = int(cur.fetchone()["cnt"])
    finally:
        conn.close()

    fogging_saved = sum(float(c.get("estimated_fogging_savings") or 0) for c in councils)
    prevented = sum(int(c.get("prevented_hospitalizations") or 0) for c in councils)
    hosp_saved = prevented * 3500.0
    ml_eval = _load_json("ml/training_evaluation_report.json")
    qa_eval = _load_json("ml/qa_evaluation_report.json")

    return {
        "ref_no": ref_no,
        "generated_at": now.strftime("%d %b %Y, %H:%M UTC"),
        "officer": str(admin_user.get("username") or "Admin"),
        "scope_district": "All Sarawak (12 Districts)" if is_hq else admin_dist,
        "hazards": {
            "total": int(hr.get("tot") or 0),
            "pending": int(hr.get("pending") or 0),
            "approved": int(hr.get("approved") or 0),
            "removed": int(hr.get("removed") or 0),
        },
        "tasks": {
            "total": int(tk.get("tot") or 0),
            "resolved": int(tk.get("res") or 0),
            "rsvp_yes": rsvps,
        },
        "fiscal": {
            "councils_count": len(councils),
            "fogging_saved": fogging_saved,
            "prevented_cases": prevented,
            "hospital_saved": hosp_saved,
            "total_avoidance": fogging_saved + hosp_saved,
            "b2c_subs": b2c_subs,
        },
        "facilities_total": fac_cnt,
        "risks": sorted(risks, key=lambda x: x["risk_score"], reverse=True),
        "ml_acc": round(float((ml_eval.get("testing_metrics") or {}).get("test_accuracy") or 0) * 100, 2),
        "ml_f1": (ml_eval.get("testing_metrics") or {}).get("test_weighted_f1") or "-",
        "ml_model": ml_eval.get("selected_best_model") or "GradientBoosting",
        "qa_acc": round(float(qa_eval.get("test_accuracy") or 0) * 100, 2),
        "qa_f1": qa_eval.get("test_weighted_f1") or "-",
    }


def generate_audit_pdf(admin_user: Dict[str, Any]) -> Tuple[bytes, str, str, Dict[str, Any]]:
    data = collect_audit_data(admin_user)
    buf = io.BytesIO()
    doc = SimpleDocTemplate(
        buf,
        pagesize=A4,
        leftMargin=16 * mm,
        rightMargin=16 * mm,
        topMargin=14 * mm,
        bottomMargin=16 * mm,
        title=f"Sarawak Dengue Audit Report {data['ref_no']}",
    )

    styles = getSampleStyleSheet()
    s_title = ParagraphStyle("t", parent=styles["Title"], textColor=colors.white, fontSize=16, leading=20, alignment=0)
    s_sub = ParagraphStyle("sub", parent=styles["Normal"], textColor=colors.HexColor("#CCFBF1"), fontSize=9, leading=13)
    s_h2 = ParagraphStyle("h2", parent=styles["Heading2"], textColor=TEAL, fontSize=11, spaceBefore=12, spaceAfter=5)
    s_body = ParagraphStyle("b", parent=styles["Normal"], textColor=SLATE, fontSize=9, leading=13)
    s_foot = ParagraphStyle("f", parent=styles["Normal"], textColor=MUTED, fontSize=7.5, leading=11, alignment=1)

    story: List[Any] = []

    # Header Banner
    banner = Table(
        [[
            Paragraph("<b>SARAWAK DENGUE GUARD</b><br/>Weekly Vector Surveillance &amp; Audit Report", s_title),
            Paragraph(
                f"<b>Ref:</b> {data['ref_no']}<br/>"
                f"<b>Date:</b> {data['generated_at']}<br/>"
                f"<b>Officer:</b> {data['officer']}<br/>"
                f"<b>Scope:</b> {data['scope_district']}",
                s_sub,
            ),
        ]],
        colWidths=[112 * mm, 66 * mm],
    )
    banner.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), TEAL),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("LEFTPADDING", (0, 0), (-1, -1), 12),
        ("RIGHTPADDING", (0, 0), (-1, -1), 12),
        ("TOPPADDING", (0, 0), (-1, -1), 12),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 12),
    ]))
    story.append(banner)
    story.append(Spacer(1, 10))

    # KPI Summary Cards
    h = data["hazards"]
    tk = data["tasks"]
    fz = data["fiscal"]
    kpi = Table(
        [
            ["TOTAL HAZARDS", "APPROVED", "PENDING REVIEW", "VOLUNTEER RSVPS"],
            [str(h["total"]), str(h["approved"]), str(h["pending"]), str(tk["rsvp_yes"])],
        ],
        colWidths=[44.5 * mm] * 4,
    )
    kpi.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), TEAL_LIGHT),
        ("TEXTCOLOR", (0, 0), (-1, 0), TEAL),
        ("FONTSIZE", (0, 0), (-1, 0), 7.5),
        ("FONTNAME", (0, 0), (-1, 0), "Helvetica-Bold"),
        ("TEXTCOLOR", (0, 1), (-1, 1), SLATE),
        ("FONTSIZE", (0, 1), (-1, 1), 17),
        ("FONTNAME", (0, 1), (-1, 1), "Helvetica-Bold"),
        ("ALIGN", (0, 0), (-1, -1), "CENTER"),
        ("BOX", (0, 0), (-1, -1), 0.7, BORDER),
        ("INNERGRID", (0, 0), (-1, -1), 0.5, BORDER),
        ("TOPPADDING", (0, 0), (-1, -1), 8),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
    ]))
    story.append(kpi)

    # Section 1: Hazard & Task Audit
    story.append(Paragraph("1. Hazard Mitigation &amp; Community Action Summary", s_h2))
    audit_tbl = Table(
        [
            ["Metric", "Value", "Notes"],
            ["Hazard Reports Received", str(h["total"]), f"Approved: {h['approved']} | Pending: {h['pending']} | Removed Fake: {h['removed']}"],
            ["Community Action Tasks", str(tk["total"]), f"Marked Approved & Resolved: {tk['resolved']}"],
            ["Volunteer Confirmations", str(tk["rsvp_yes"]), "Residents who responded Yes to activities"],
            ["Registered Healthcare Facilities", str(data["facilities_total"]), "Source: MoH-Malaysia/data-resources-public"],
        ],
        colWidths=[60 * mm, 26 * mm, 92 * mm],
    )
    audit_tbl.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), TEAL),
        ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
        ("FONTNAME", (0, 0), (-1, 0), "Helvetica-Bold"),
        ("FONTSIZE", (0, 0), (-1, -1), 8.5),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, colors.HexColor("#F8FAFC")]),
        ("GRID", (0, 0), (-1, -1), 0.4, BORDER),
        ("LEFTPADDING", (0, 0), (-1, -1), 7),
        ("TOPPADDING", (0, 0), (-1, -1), 5),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
    ]))
    story.append(audit_tbl)

    # Section 2: District Risk Table
    story.append(Paragraph("2. Live District Risk Assessment (ML + Q-Learning)", s_h2))
    risk_rows = [["District", "Risk Score", "Level", "ML Baseline", "Active Reports", "RL Policy"]]
    for r in data["risks"][:12]:
        risk_rows.append([
            str(r["district"]),
            f"{r['risk_score']}/100",
            str(r["risk_level"]).upper(),
            str(r["ml_baseline_score"]),
            str(r["active_reports"]),
            str(r["rl_policy_used"]),
        ])
    rtbl = Table(risk_rows, colWidths=[30 * mm, 24 * mm, 22 * mm, 24 * mm, 26 * mm, 52 * mm])
    rtbl.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), SLATE),
        ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
        ("FONTNAME", (0, 0), (-1, 0), "Helvetica-Bold"),
        ("FONTSIZE", (0, 0), (-1, -1), 8),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, colors.HexColor("#F8FAFC")]),
        ("GRID", (0, 0), (-1, -1), 0.4, BORDER),
        ("ALIGN", (1, 1), (4, -1), "CENTER"),
        ("TOPPADDING", (0, 0), (-1, -1), 4),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
    ]))
    story.append(rtbl)

    # Section 3: Fiscal & Model Metrics
    story.append(Paragraph("3. Fiscal Cost Avoidance &amp; AI Model Evaluation", s_h2))
    story.append(Paragraph(
        f"• Active Municipal Contracts: <b>{fz['councils_count']}</b> | Home Care Kit Subscribers: <b>{fz['b2c_subs']}</b><br/>"
        f"• Estimated Precision Fogging Savings: <b>RM {fz['fogging_saved']:,.2f} / yr</b><br/>"
        f"• Avoided Hospital Subsidies ({fz['prevented_cases']} cases): <b>RM {fz['hospital_saved']:,.2f} / yr</b><br/>"
        f"• Total Estimated Public Savings: <b>RM {fz['total_avoidance']:,.2f} / yr</b><br/>"
        f"• Risk Predictor ({data['ml_model']}): <b>{data['ml_acc']}% Accuracy</b> (Weighted F1: {data['ml_f1']})<br/>"
        f"• NLP Intent Classifier: <b>{data['qa_acc']}% Accuracy</b> (Weighted F1: {data['qa_f1']})",
        s_body,
    ))

    story.append(Spacer(1, 18))
    story.append(Paragraph(
        "Generated automatically by Sarawak Dengue Guard. Public reports are anonymized &amp; EXIF-stripped under PDPA principles. "
        "This document is a system-generated surveillance report for administrative review.",
        s_foot,
    ))

    doc.build(story)
    pdf_bytes = buf.getvalue()
    filename = f"{data['ref_no'].replace('/', '_')}.pdf"
    return pdf_bytes, data["ref_no"], filename, data
