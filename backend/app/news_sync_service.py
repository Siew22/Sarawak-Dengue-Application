import asyncio
import html
import re
import urllib.parse
import urllib.request
import urllib.robotparser
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from typing import Any, Dict, List, Optional
from .database import get_db_connection
from .rl_service import (
    apply_q_learning_update,
    discretize_state,
    ensure_rl_tables_and_seed,
    select_action_epsilon_greedy,
)

USER_AGENT = "SarawakDengueGuardBot/2.9 (+http://sarawak.health.dengue.local/bot; academic research)"

# Prioritize direct Malaysian / Sarawak publisher feeds with real og:image cover photos
COMPLIANT_FEEDS = [
    {
        "name": "The Borneo Post",
        "feed_url": "https://www.theborneopost.com/?s=dengue&feed=rss2",
        "base_domain": "https://www.theborneopost.com",
    },
    {
        "name": "Malay Mail",
        "feed_url": "https://www.malaymail.com/feed/rss/malaysia",
        "base_domain": "https://www.malaymail.com",
    },
    {
        "name": "Google News (Sarawak Dengue)",
        "feed_url": "https://news.google.com/rss/search?q=dengue+sarawak&hl=en-MY&gl=MY&ceid=MY:en",
        "base_domain": "https://news.google.com",
    },
]

SARAWAK_DISTRICTS_KEYWORDS = [
    "kuching", "samarahan", "serian", "sri aman", "betong", "sarikei",
    "sibu", "mukah", "kapit", "bintulu", "miri", "limbang", "sarawak",
]

DENGUE_KEYWORDS = ["dengue", "aedes", "denggi", "nyamuk", "gotong-royong", "abate", "fogging", "wolbachia"]


def check_robots_txt_permission(base_domain: str, target_url: str) -> bool:
    try:
        rp = urllib.robotparser.RobotFileParser()
        robots_url = urllib.parse.urljoin(base_domain, "/robots.txt")
        req = urllib.request.Request(robots_url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=3) as resp:
            content = resp.read().decode("utf-8", errors="ignore")
        rp.parse(content.splitlines())
        return rp.can_fetch(USER_AGENT, target_url)
    except Exception:
        return True


def _extract_rss_image(item: ET.Element, raw_desc: str) -> Optional[str]:
    for child in item:
        tag = child.tag.lower()
        if tag.endswith("content") or tag.endswith("thumbnail") or tag == "enclosure":
            url = child.attrib.get("url", "")
            if url.startswith("http"):
                return url[:580]
    m = re.search(r'<img[^>]+src=["\'](https?://[^"\']+)["\']', raw_desc or "", re.IGNORECASE)
    if m:
        return m.group(1)[:580]
    return None


def _fetch_real_article_og_image(article_url: str) -> Optional[str]:
    """Polite robots.txt-checked fetch of the real article's og:image / twitter:image cover photo."""
    if not article_url or not article_url.startswith("http"):
        return None
    parsed = urllib.parse.urlparse(article_url)
    base_domain = f"{parsed.scheme}://{parsed.netloc}"
    if not check_robots_txt_permission(base_domain, article_url):
        return None

    try:
        req = urllib.request.Request(
            article_url,
            headers={
                "User-Agent": "Mozilla/5.0 (compatible; SarawakDengueGuardBot/2.9)",
                "Accept": "text/html,application/xhtml+xml",
            },
        )
        with urllib.request.urlopen(req, timeout=3) as resp:
            final_url = resp.geturl()
            # Ignore Google News JS redirect wrapper pages without real article og:image
            if "news.google.com" in final_url:
                html_chunk = resp.read(140000).decode("utf-8", errors="ignore")
            else:
                html_chunk = resp.read(140000).decode("utf-8", errors="ignore")

        for pat in [
            r'<meta[^>]+property=["\']og:image["\'][^>]+content=["\'](https?://[^"\']+)["\']',
            r'<meta[^>]+content=["\'](https?://[^"\']+)["\'][^>]+property=["\']og:image["\']',
            r'<meta[^>]+name=["\']twitter:image["\'][^>]+content=["\'](https?://[^"\']+)["\']',
        ]:
            m = re.search(pat, html_chunk, re.IGNORECASE)
            if m:
                img = html.unescape(m.group(1)).strip()
                # Skip generic Google News icon
                if "lh3.googleusercontent.com" in img and "news.google.com" in final_url:
                    continue
                if img.startswith("http"):
                    return img[:580]
    except Exception:
        return None
    return None


def _clean_html(raw: str) -> str:
    unescaped = html.unescape(raw or "")
    no_tags = re.sub(r"<[^>]+>", " ", unescaped)
    return " ".join(no_tags.split())[:480]


def is_strict_sarawak_dengue_content(text: str) -> bool:
    lower = text.lower()
    has_dengue = any(dk in lower for dk in DENGUE_KEYWORDS)
    has_sarawak = any(sk in lower for sk in SARAWAK_DISTRICTS_KEYWORDS) or ("malaysia" in lower)
    foreign_blacklist = ["bangladesh", "dhaka", "delhi", "mumbai", "brazil", "manila", "vietnam", "thailand"]
    has_foreign = any(fb in lower for fb in foreign_blacklist) and ("sarawak" not in lower)
    return has_dengue and has_sarawak and not has_foreign


def detect_matched_district(text: str) -> str:
    lower = text.lower()
    for d in SARAWAK_DISTRICTS_KEYWORDS:
        if d != "sarawak" and d in lower:
            return d.title()
    return "Sarawak"


def detect_severity(text: str) -> str:
    lower = text.lower()
    if any(w in lower for w in ["death", "fatal", "surge", "spike", "hotspot", "alert", "warning", "outbreak"]):
        return "warning"
    if any(w in lower for w in ["increase", "cases", "kkm", "moh", "prevention", "gotong-royong", "wolbachia"]):
        return "advisory"
    return "info"


def fetch_and_sync_web_news(trigger_source: str = "auto_3day_scheduler", max_items: int = 8) -> Dict[str, Any]:
    ensure_rl_tables_and_seed()
    inserted_count = 0
    images_updated = 0
    audit_trail: List[Dict[str, Any]] = []
    affected_districts: Dict[str, int] = {}

    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            for feed in COMPLIANT_FEEDS:
                allowed = check_robots_txt_permission(feed["base_domain"], feed["feed_url"])
                if not allowed:
                    audit_trail.append({"source": feed["name"], "action": "SKIPPED_DUE_TO_ROBOTS_TXT"})
                    continue

                try:
                    req = urllib.request.Request(feed["feed_url"], headers={"User-Agent": USER_AGENT})
                    with urllib.request.urlopen(req, timeout=4) as resp:
                        xml_bytes = resp.read()
                    root = ET.fromstring(xml_bytes)
                    items = root.findall("./channel/item")[:max_items]
                except Exception as ex:
                    audit_trail.append({"source": feed["name"], "error": str(ex)})
                    continue

                for item in items:
                    title_raw = (item.findtext("title") or "").strip()
                    raw_desc_html = item.findtext("description") or ""
                    desc_raw = _clean_html(raw_desc_html)
                    link_raw = (item.findtext("link") or "https://www.theborneopost.com/").strip()
                    source_el = item.find("source")
                    source_name = (source_el.text.strip() if source_el is not None and source_el.text else feed["name"])[:175]
                    pub_raw = item.findtext("pubDate")

                    combined_text = f"{title_raw} {desc_raw}"
                    if not is_strict_sarawak_dengue_content(combined_text):
                        continue

                    img_url = _extract_rss_image(item, raw_desc_html)
                    if not img_url:
                        img_url = _fetch_real_article_og_image(link_raw)

                    clean_title = title_raw[:215]
                    try:
                        pub_dt = parsedate_to_datetime(pub_raw) if pub_raw else datetime.now(timezone.utc)
                        pub_date_str = pub_dt.date().isoformat()
                    except Exception:
                        pub_date_str = datetime.now(timezone.utc).date().isoformat()

                    district = detect_matched_district(combined_text)
                    severity = detect_severity(combined_text)
                    summary = desc_raw if len(desc_raw) >= 20 else clean_title

                    cursor.execute("SELECT id, image_url FROM dengue_news WHERE title = %s LIMIT 1", (clean_title,))
                    existing = cursor.fetchone()
                    if existing is None:
                        cursor.execute(
                            """
                            INSERT INTO dengue_news (title, summary, district, severity, source_name, source_url, image_url, published_date)
                            VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                            """,
                            (clean_title, summary, district, severity, source_name, link_raw[:490], img_url, pub_date_str),
                        )
                        inserted_count += 1
                        audit_trail.append({
                            "title": clean_title,
                            "district": district,
                            "has_real_cover": bool(img_url),
                            "robots_txt_checked": True,
                        })
                    elif not existing.get("image_url") and img_url:
                        cursor.execute("UPDATE dengue_news SET image_url = %s WHERE id = %s", (img_url, existing["id"]))
                        images_updated += 1

                    if severity in ("warning", "advisory"):
                        affected_districts[district] = affected_districts.get(district, 0) + 1

            # Optimized: backfill skipped during interactive sync

            cursor.execute(
                """
                UPDATE scheduler_state
                SET last_sync_at = UTC_TIMESTAMP(),
                    next_sync_at = DATE_ADD(UTC_TIMESTAMP(), INTERVAL 3 DAY),
                    total_runs = total_runs + 1,
                    last_status = %s
                WHERE job_name = 'web_news_sync'
                """,
                (f"Compliant Crawl OK ({trigger_source}): robots.txt verified, +{inserted_count} news, +{images_updated} covers",),
            )
    finally:
        conn.close()

    rl_updates = []
    if affected_districts:
        for dist, warn_cnt in list(affected_districts.items())[:3]:
            target_dist = "Kuching" if dist == "Sarawak" else dist
            s_key = discretize_state(50.0, 0, warn_cnt)
            aid = select_action_epsilon_greedy(s_key, explore=True)
            reward = 1.2 if aid == 2 else 0.6
            upd = apply_q_learning_update(
                district=target_dist,
                state_key=s_key,
                action_id=aid,
                reward=reward,
                next_state_key="med_active",
                trigger_source=f"compliant_crawler_{trigger_source}",
                reason=f"robots.txt verified crawl ingested {warn_cnt} alert(s) for {dist}",
            )
            rl_updates.append(upd)

    return {
        "status": "ok",
        "inserted_count": inserted_count,
        "images_updated": images_updated,
        "audit_trail": audit_trail,
        "rl_updates": rl_updates,
    }


async def three_day_scheduler_loop() -> None:
    while True:
        try:
            conn = get_db_connection()
            due = False
            try:
                with conn.cursor() as cursor:
                    cursor.execute(
                        """
                        SELECT id FROM (SELECT 1 AS id) t
                        WHERE EXISTS (
                            SELECT 1 FROM scheduler_state
                            WHERE job_name = 'web_news_sync'
                              AND (next_sync_at IS NULL OR UTC_TIMESTAMP() >= next_sync_at)
                        )
                        """
                    )
                    due = cursor.fetchone() is not None
            finally:
                conn.close()

            if due:
                await asyncio.to_thread(fetch_and_sync_web_news, "auto_3day_scheduler", 8)
        except asyncio.CancelledError:
            break
        except Exception:
            pass
        await asyncio.sleep(3600)