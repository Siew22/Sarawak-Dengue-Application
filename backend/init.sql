CREATE DATABASE IF NOT EXISTS sarawak_dengue_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE sarawak_dengue_db;

CREATE TABLE IF NOT EXISTS users (
    id INT AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(60) NOT NULL UNIQUE,
    email VARCHAR(120) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    registered_district VARCHAR(80) NOT NULL DEFAULT 'Kuching',
    role ENUM('user', 'admin') NOT NULL DEFAULT 'user',
    is_banned TINYINT(1) NOT NULL DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS hazard_reports (
    id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    district VARCHAR(80) NOT NULL,
    title VARCHAR(180) NOT NULL,
    description TEXT NOT NULL,
    scheduled_at DATETIME NULL,
    exact_latitude DECIMAL(10, 7) NOT NULL,
    exact_longitude DECIMAL(10, 7) NOT NULL,
    public_latitude DECIMAL(6, 2) NOT NULL,
    public_longitude DECIMAL(6, 2) NOT NULL,
    photo_filename VARCHAR(255) NULL,
    status ENUM('active', 'under_review', 'verified', 'removed_fake') NOT NULL DEFAULT 'active',
    is_locked TINYINT(1) NOT NULL DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_reports_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS report_comments (
    id INT AUTO_INCREMENT PRIMARY KEY,
    report_id INT NOT NULL,
    user_id INT NOT NULL,
    comment_text VARCHAR(500) NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_comments_report FOREIGN KEY (report_id) REFERENCES hazard_reports(id) ON DELETE CASCADE,
    CONSTRAINT fk_comments_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS abuse_reports (
    id INT AUTO_INCREMENT PRIMARY KEY,
    target_report_id INT NOT NULL,
    reported_by_user_id INT NOT NULL,
    reason VARCHAR(300) NOT NULL,
    status ENUM('pending', 'dismissed', 'action_taken') NOT NULL DEFAULT 'pending',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY uq_user_flag (target_report_id, reported_by_user_id),
    CONSTRAINT fk_abuse_report FOREIGN KEY (target_report_id) REFERENCES hazard_reports(id) ON DELETE CASCADE,
    CONSTRAINT fk_abuse_user FOREIGN KEY (reported_by_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS dengue_resources (
    id INT PRIMARY KEY,
    title VARCHAR(200) NOT NULL,
    region VARCHAR(100) NOT NULL,
    summary_text TEXT NOT NULL,
    daily_cases_ref INT NULL,
    cumulative_cases_ref INT NULL,
    official_url VARCHAR(500) NOT NULL,
    source_name VARCHAR(200) NOT NULL,
    reporting_period VARCHAR(150) NOT NULL,
    data_type ENUM('official_portal', 'historical_snapshot', 'illustrative_sample') NOT NULL,
    verified_date DATE NOT NULL,
    disclaimer TEXT NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS prevention_guidelines (
    id INT PRIMARY KEY,
    category VARCHAR(100) NOT NULL,
    title VARCHAR(200) NOT NULL,
    content TEXT NOT NULL,
    source_name VARCHAR(200) NOT NULL,
    source_url VARCHAR(500) NOT NULL,
    verified_date DATE NOT NULL,
    sort_order INT NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS dengue_news (
    id INT AUTO_INCREMENT PRIMARY KEY,
    title VARCHAR(220) NOT NULL,
    summary TEXT NOT NULL,
    district VARCHAR(80) NOT NULL DEFAULT 'Sarawak',
    severity ENUM('info', 'advisory', 'warning') NOT NULL DEFAULT 'info',
    source_name VARCHAR(180) NOT NULL,
    source_url VARCHAR(500) NOT NULL,
    published_date DATE NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS sarawak_facilities (
    id INT AUTO_INCREMENT PRIMARY KEY,
    facility_name VARCHAR(220) NOT NULL,
    facility_type VARCHAR(100) NULL,
    district VARCHAR(100) NULL,
    latitude DECIMAL(10, 7) NOT NULL,
    longitude DECIMAL(10, 7) NOT NULL,
    source_name VARCHAR(180) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO dengue_resources (
    id, title, region, summary_text, daily_cases_ref, cumulative_cases_ref,
    official_url, source_name, reporting_period, data_type, verified_date, disclaimer
) VALUES
(
    1,
    'Official iDengue Portal (Live National & Sarawak Updates)',
    'Sarawak / Malaysia',
    'Access the official iDengue 3.0 portal jointly maintained by the Ministry of Health Malaysia (MOH) and Malaysian Space Agency (MYSA) for live daily state/district updates, clusters, and hotspots.',
    NULL,
    NULL,
    'https://idengue.mysa.gov.my/',
    'Ministry of Health Malaysia (MOH) & MYSA - iDengue Portal',
    'Live external portal (updated by MOH/CPRC)',
    'official_portal',
    '2026-12-09',
    'Redirects to the official external iDengue portal for live official statistics.'
),
(
    2,
    'Sarawak Verified Reference Snapshot (iDengue CPRC)',
    'Sarawak',
    'Verified state-level reference figures recorded from the official iDengue announcement table: 6 daily cases reported for Sarawak on 07 Dec 2026, and 1,283 cumulative cases from 31 Dec 2023 to 07 Dec 2026.',
    6,
    1283,
    'https://idengue.mysa.gov.my/',
    'National CPRC, Ministry of Health Malaysia (via iDengue)',
    '31 Dec 2023 - 07 Dec 2026 (Daily figure on 07 Dec 2026)',
    'historical_snapshot',
    '2026-12-09',
    'Verified historical reference snapshot used alongside real MOH GitHub outbreak datasets.'
);

INSERT IGNORE INTO prevention_guidelines (
    id, category, title, content, source_name, source_url, verified_date, sort_order
) VALUES
(
    1,
    'Breeding Site Control',
    'Eliminate Aedes Mosquito Breeding Sites Around Home',
    'Destroy containers that hold stagnant water at least once a week (basins, old tyres, flower pot plates, plastic containers, and water drums). Apply larvicide to containers that cannot be emptied.',
    'iDengue Prevention Guide & Info Sihat (MOH Malaysia)',
    'https://idengue.mysa.gov.my/',
    '2026-12-09',
    1
),
(
    2,
    'Bite Prevention',
    'Avoid Mosquito Bites During Peak Activity Hours',
    'Aedes mosquitoes bite most actively from 5:30 AM - 8:00 AM and 5:30 PM - 8:00 PM. Wear long sleeves/pants outdoors, apply repellent, and install fine mesh on windows and doors.',
    'iDengue Prevention Guide (MOH & MYSA)',
    'https://idengue.mysa.gov.my/',
    '2026-12-09',
    2
),
(
    3,
    'Warning Signs',
    'Seek Immediate Medical Care for Dengue Warning Signs',
    'Seek immediate medical care if any warning sign appears: persistent vomiting, abdominal pain, severe lethargy or seizures, breathing difficulty, pale/cold extremities, or bleeding from gums/nose.',
    'iDengue Prevention & Info Sihat (MOH Malaysia)',
    'https://infosihat.moh.gov.my/',
    '2026-12-09',
    3
);

INSERT IGNORE INTO dengue_news (
    id, title, summary, district, severity, source_name, source_url, published_date
) VALUES
(
    1,
    'Sarawak Daily Dengue Update: 6 New Cases Recorded on 07 Dec 2026',
    'According to the National CPRC daily announcement on iDengue, Sarawak recorded 6 new dengue cases on 07 Dec 2026, bringing the cumulative total since 31 Dec 2023 to 1,283 cases.',
    'Sarawak',
    'advisory',
    'iDengue (MOH & MYSA)',
    'https://idengue.mysa.gov.my/',
    '2026-12-07'
),
(
    2,
    'Northeast Monsoon Rainy Season Aedes Breeding Advisory for Kuching & Samarahan',
    'Frequent afternoon showers during the monsoon period increase stagnant water pooling in drains and open containers. Households in Kuching and Samarahan are urged to inspect surroundings weekly.',
    'Kuching',
    'warning',
    'Info Sihat - Ministry of Health Malaysia',
    'https://infosihat.moh.gov.my/',
    '2026-12-08'
),
(
    3,
    'Community Clean-Up & Larvicide Reminder for Sibu & Miri Residential Areas',
    'Local community volunteers are encouraged to report stagnant water hazards through the app and coordinate weekly gotong-royong clean-ups.',
    'Sibu',
    'advisory',
    'Info Sihat - Ministry of Health Malaysia',
    'https://infosihat.moh.gov.my/',
    '2026-12-09'
);
CREATE TABLE IF NOT EXISTS password_resets (
    id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    otp_hash VARCHAR(64) NOT NULL,
    expires_at DATETIME NOT NULL,
    used TINYINT(1) NOT NULL DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_reset_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
CREATE TABLE IF NOT EXISTS rl_q_table (
    state_key VARCHAR(64) NOT NULL,
    action_id INT NOT NULL,
    action_name VARCHAR(64) NOT NULL,
    q_value DOUBLE NOT NULL DEFAULT 0.0,
    visit_count INT NOT NULL DEFAULT 0,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (state_key, action_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS scheduler_state (
    job_name VARCHAR(64) PRIMARY KEY,
    interval_days INT NOT NULL DEFAULT 3,
    last_sync_at DATETIME NULL,
    next_sync_at DATETIME NULL,
    total_runs INT NOT NULL DEFAULT 0,
    last_status VARCHAR(255) NOT NULL DEFAULT 'Pending initial sync'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;