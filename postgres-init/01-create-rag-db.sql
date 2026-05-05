-- -- =====================================================================
-- -- RAG App Database Schema
-- -- ถูกรันอัตโนมัติเมื่อ postgres container เริ่มครั้งแรก
-- -- =====================================================================

-- CREATE DATABASE rag_app;

-- \connect rag_app;

-- CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- -- ตาราง crawl_jobs: ติดตามแต่ละ session การ crawl
-- CREATE TABLE IF NOT EXISTS crawl_jobs (
--     id SERIAL PRIMARY KEY,
--     domain TEXT NOT NULL,
--     max_depth INT NOT NULL DEFAULT 2,
--     max_urls INT NOT NULL DEFAULT 200,
--     status TEXT NOT NULL DEFAULT 'running',
--     urls_discovered INT DEFAULT 0,
--     started_at TIMESTAMPTZ DEFAULT NOW(),
--     completed_at TIMESTAMPTZ
-- );

-- -- ตาราง crawled_urls: เก็บทุก URL ที่ครอว์เลอร์เจอ
-- CREATE TABLE IF NOT EXISTS crawled_urls (
--     id SERIAL PRIMARY KEY,
--     url TEXT NOT NULL UNIQUE,
--     domain TEXT NOT NULL,
--     depth INT NOT NULL DEFAULT 0,
--     parent_url TEXT,
--     content_type TEXT,
--     http_status INT,
--     crawl_job_id INT REFERENCES crawl_jobs(id) ON DELETE SET NULL,

--     -- สถานะการประมวลผล
--     -- pending = ยังไม่ทำ, processing = กำลังทำ, processed = เสร็จ, failed = ล้มเหลว, skipped = ข้าม
--     status TEXT NOT NULL DEFAULT 'pending',
--     error_message TEXT,

--     -- ผลลัพธ์หลัง process
--     document_id UUID,                      -- UUID เชื่อม Chroma + Neo4j
--     title TEXT,
--     category TEXT,                         -- จาก AI classify
--     summary TEXT,
--     language TEXT,
--     quality TEXT,                          -- good, fair, poor
--     chunk_count INT DEFAULT 0,
--     keywords TEXT[],
--     metadata JSONB,

--     discovered_at TIMESTAMPTZ DEFAULT NOW(),
--     processed_at TIMESTAMPTZ
-- );

-- CREATE INDEX IF NOT EXISTS idx_status ON crawled_urls(status);
-- CREATE INDEX IF NOT EXISTS idx_domain ON crawled_urls(domain);
-- CREATE INDEX IF NOT EXISTS idx_doc_id ON crawled_urls(document_id);
-- CREATE INDEX IF NOT EXISTS idx_category ON crawled_urls(category);
-- CREATE INDEX IF NOT EXISTS idx_crawl_job ON crawled_urls(crawl_job_id);

-- -- ตาราง ingestion_log: ประวัติการประมวลผล (สำหรับ debug)
-- CREATE TABLE IF NOT EXISTS ingestion_log (
--     id SERIAL PRIMARY KEY,
--     crawled_url_id INT REFERENCES crawled_urls(id) ON DELETE CASCADE,
--     step TEXT NOT NULL,                    -- download, tika, classify, embed, neo4j
--     status TEXT NOT NULL,                  -- ok, failed
--     duration_ms INT,
--     message TEXT,
--     payload JSONB,
--     created_at TIMESTAMPTZ DEFAULT NOW()
-- );

-- CREATE INDEX IF NOT EXISTS idx_log_url ON ingestion_log(crawled_url_id);

-- -- View ช่วยให้ดูสถานะรวมง่าย
-- CREATE OR REPLACE VIEW crawl_status_summary AS
-- SELECT
--     domain,
--     status,
--     COUNT(*) AS count,
--     MIN(discovered_at) AS first_discovered,
--     MAX(processed_at) AS last_processed
-- FROM crawled_urls
-- GROUP BY domain, status
-- ORDER BY domain, status;


-- =====================================================================
-- RAG App Database Schema
-- ถูกรันอัตโนมัติเมื่อ postgres container เริ่มครั้งแรก
-- =====================================================================

CREATE DATABASE rag_app;
CREATE DATABASE vectoradmin;

\connect rag_app;

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ตาราง crawl_jobs: ติดตามแต่ละ session การ crawl
CREATE TABLE IF NOT EXISTS crawl_jobs (
    id SERIAL PRIMARY KEY,
    domain TEXT NOT NULL UNIQUE,  -- <==== เพิ่ม UNIQUE ตรงนี้เพื่อให้ตรงกับ DB จริง
    max_depth INT NOT NULL DEFAULT 2,
    max_urls INT NOT NULL DEFAULT 200,
    status TEXT NOT NULL DEFAULT 'running',
    urls_discovered INT DEFAULT 0,
    started_at TIMESTAMPTZ DEFAULT NOW(),
    completed_at TIMESTAMPTZ
);

-- ตาราง crawled_urls: เก็บทุก URL ที่ครอว์เลอร์เจอ
CREATE TABLE IF NOT EXISTS crawled_urls (
    id SERIAL PRIMARY KEY,
    url TEXT NOT NULL UNIQUE,
    domain TEXT NOT NULL,
    depth INT NOT NULL DEFAULT 0,
    parent_url TEXT,
    content_type TEXT,
    http_status INT,
    crawl_job_id INT REFERENCES crawl_jobs(id) ON DELETE SET NULL,

    -- สถานะการประมวลผล
    -- pending = ยังไม่ทำ, processing = กำลังทำ, processed = เสร็จ, failed = ล้มเหลว, skipped = ข้าม
    status TEXT NOT NULL DEFAULT 'pending',
    error_message TEXT,

    -- ผลลัพธ์หลัง process
    document_id UUID,                      -- UUID เชื่อม Chroma + Neo4j
    title TEXT,
    category TEXT,                         -- จาก AI classify
    summary TEXT,
    language TEXT,
    quality TEXT,                          -- good, fair, poor
    chunk_count INT DEFAULT 0,
    keywords TEXT[],
    metadata JSONB,

    discovered_at TIMESTAMPTZ DEFAULT NOW(),
    processed_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_status ON crawled_urls(status);
CREATE INDEX IF NOT EXISTS idx_domain ON crawled_urls(domain);
CREATE INDEX IF NOT EXISTS idx_doc_id ON crawled_urls(document_id);
CREATE INDEX IF NOT EXISTS idx_category ON crawled_urls(category);
CREATE INDEX IF NOT EXISTS idx_crawl_job ON crawled_urls(crawl_job_id);

-- ตาราง ingestion_log: ประวัติการประมวลผล (สำหรับ debug)
CREATE TABLE IF NOT EXISTS ingestion_log (
    id SERIAL PRIMARY KEY,
    crawled_url_id INT REFERENCES crawled_urls(id) ON DELETE CASCADE,
    step TEXT NOT NULL,                    -- download, tika, classify, embed, neo4j
    status TEXT NOT NULL,                  -- ok, failed
    duration_ms INT,
    message TEXT,
    payload JSONB,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_log_url ON ingestion_log(crawled_url_id);

-- View ช่วยให้ดูสถานะรวมง่าย
CREATE OR REPLACE VIEW crawl_status_summary AS
SELECT
    domain,
    status,
    COUNT(*) AS count,
    MIN(discovered_at) AS first_discovered,
    MAX(processed_at) AS last_processed
FROM crawled_urls
GROUP BY domain, status
ORDER BY domain, status;