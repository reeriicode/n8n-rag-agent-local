# คู่มือเชื่อม DBeaver กับ RAG Stack Database

คู่มือนี้สอนการเชื่อม **DBeaver** เข้ากับ PostgreSQL database ของระบบ RAG Stack เพื่อตรวจสอบและจัดการข้อมูล crawl/ingestion

---

## สารบัญ

1. [Prerequisites](#1-prerequisites)
2. [ดาวน์โหลดและติดตั้ง DBeaver](#2-ดาวน์โหลดและติดตั้ง-dbeaver)
3. [ตรวจสอบว่า PostgreSQL พร้อมรับการเชื่อมต่อ](#3-ตรวจสอบว่า-postgresql-พร้อมรับการเชื่อมต่อ)
4. [สร้าง Connection ใน DBeaver](#4-สร้าง-connection-ใน-dbeaver)
5. [โครงสร้าง Database](#5-โครงสร้าง-database)
6. [Query ที่ใช้บ่อย](#6-query-ที่ใช้บ่อย)
7. [ฟีเจอร์ DBeaver ที่ควรรู้](#7-ฟีเจอร์-dbeaver-ที่ควรรู้)
8. [การแก้ปัญหาที่พบบ่อย](#8-การแก้ปัญหาที่พบบ่อย)

---

## 1. Prerequisites

ก่อนเริ่มต้องมี:

- ✅ **Docker Desktop** ทำงานอยู่
- ✅ **RAG Stack** รันอยู่ (`docker compose up -d`)
- ✅ container `rag-postgres` ทำงาน healthy
- ✅ Port `5432` expose ไปยัง host

ตรวจสอบเร็ว ๆ:
```powershell
docker compose ps postgres
```

ต้องเห็น:
```
NAME           STATUS                  PORTS
rag-postgres   Up X minutes (healthy)  0.0.0.0:5432->5432/tcp
```

---

## 2. ดาวน์โหลดและติดตั้ง DBeaver

### 2.1 ดาวน์โหลด

ไปที่ https://dbeaver.io/download/

เลือก **DBeaver Community Edition** (ฟรี) — Windows Installer (.exe)

> มีเวอร์ชัน Pro ที่เสียเงิน แต่ Community ก็ครบเครื่องสำหรับงานทั่วไป

### 2.2 ติดตั้ง

รัน installer → กด Next ทุกขั้นตอนตามค่า default → Install

### 2.3 เปิดครั้งแรก

- ถ้าถามเลือก language → เลือก **English** (เสถียรกว่าภาษาอื่น)
- ถ้าถามจะสร้าง sample database → กด **No**

---

## 3. ตรวจสอบว่า PostgreSQL พร้อมรับการเชื่อมต่อ

### 3.1 ตรวจ container

```powershell
cd D:\work\YRU-AI-SPACE\project-n8n\rag-stack\v2
docker compose ps postgres
```

หากไม่ healthy ให้ดู log:
```powershell
docker compose logs --tail=50 postgres
```

### 3.2 ตรวจ network จาก Windows

```powershell
Test-NetConnection -ComputerName localhost -Port 5432
```

ต้องเห็น:
```
TcpTestSucceeded : True
```

### 3.3 ตรวจ database `rag_app` มีอยู่

```powershell
docker compose exec postgres psql -U n8n -l
```

ต้องเห็น:
```
   Name    | Owner | Encoding |
-----------+-------+----------+
 n8n       | n8n   | UTF8     |
 postgres  | n8n   | UTF8     |
 rag_app   | n8n   | UTF8     |   ← ต้องมี
```

ถ้าไม่มี `rag_app` → กลับไปรัน init script ก่อน:
```powershell
docker compose exec postgres psql -U n8n -f /docker-entrypoint-initdb.d/01-create-rag-db.sql
```

---

## 4. สร้าง Connection ใน DBeaver

### 4.1 เปิดหน้า New Connection

มี 3 วิธีเลือก 1:
- เมนู **Database → New Database Connection**
- กด **Ctrl + Shift + N**
- คลิกไอคอนปลั๊กไฟ "+" ที่ toolbar ซ้ายบน

### 4.2 เลือก PostgreSQL

หน้าต่าง "Connect to a database":
- ในช่อง search พิมพ์ **postgres**
- เลือกไอคอน **PostgreSQL** (ช้างสีน้ำเงิน)
- กด **Next >**

### 4.3 กรอกข้อมูล Connection

ที่ tab **Main**:

| Field | Value |
|---|---|
| **Server Host** | `localhost` |
| **Port** | `5432` |
| **Database** | `rag_app` |
| **Authentication** | `Database Native` |
| **Username** | `n8n` |
| **Password** | `n8n_pg_Strong_2026` |
| **Save password** | ✓ ติ๊ก |

> **สำคัญ:** ใช้ `localhost` ใน DBeaver ไม่ใช่ `postgres`
> เพราะ DBeaver บน Windows คุยกับ Docker port mapping (ต่างจาก n8n ที่อยู่ใน docker network)

ตั้งชื่อ connection ด้วย (มุมซ้ายบน):
- **Connection name:** `RAG App (rag_app)`

### 4.4 ทดสอบ Connection

กด **Test Connection ...** มุมซ้ายล่าง

**ครั้งแรกจะถามว่าโหลด driver ไหม** → กด **Download**

รอประมาณ 10-30 วินาที (ใช้ JDBC driver จาก Maven)

ถ้าสำเร็จจะเห็น dialog:
```
✓ Connected (xx ms)
Server: PostgreSQL 16.x ...
```

กด **OK** → กด **Finish**

### 4.5 (ทางเลือก) สร้าง connection สำรองสำหรับ n8n DB

ทำตามขั้นตอนเดียวกันแต่:
- **Database:** `n8n`
- **Connection name:** `n8n internal DB`

ใช้ดู workflow/credentials ภายใน n8n เอง (ปกติไม่ค่อยจำเป็น)

---

## 5. โครงสร้าง Database

หลังเชื่อมสำเร็จ ใน Database Navigator (ซ้ายมือ) ขยาย tree:

```
🐘 RAG App (rag_app)
└── Databases
    └── 📁 rag_app
        └── Schemas
            └── 📁 public
                ├── 📁 Tables (3)
                │   ├── 📋 crawl_jobs       ← ติดตามแต่ละ session ครอว์
                │   ├── 📋 crawled_urls     ← URLs ที่ครอว์ได้ทั้งหมด
                │   └── 📋 ingestion_log    ← log การประมวลผลแต่ละ URL
                ├── 📁 Views (1)
                │   └── 📊 crawl_status_summary
                └── 📁 Indexes, Sequences, ...
```

### ตาราง crawl_jobs

| Column | Type | คำอธิบาย |
|---|---|---|
| id | SERIAL PK | ID ของ job |
| domain | TEXT | URL เริ่มต้นของ job |
| max_depth | INT | ความลึกสูงสุด |
| max_urls | INT | จำนวน URL สูงสุด |
| status | TEXT | running / completed / failed |
| urls_discovered | INT | จำนวน URL ที่ค้นพบ |
| started_at | TIMESTAMPTZ | เวลาเริ่ม |
| completed_at | TIMESTAMPTZ | เวลาเสร็จ |

### ตาราง crawled_urls

| Column | Type | คำอธิบาย |
|---|---|---|
| id | SERIAL PK | ID ของ URL |
| url | TEXT UNIQUE | URL (unique — กันซ้ำ) |
| domain | TEXT | hostname |
| depth | INT | ระดับความลึก |
| parent_url | TEXT | URL ที่ลิงก์มา |
| content_type | TEXT | text/html, application/pdf, ... |
| http_status | INT | 200, 404, ... |
| crawl_job_id | INT FK | อ้างอิง crawl_jobs.id |
| status | TEXT | pending / processing / processed / failed / skipped |
| document_id | UUID | UUID เชื่อม Chroma + Neo4j |
| title, category, summary | TEXT | จาก AI classify |
| keywords | TEXT[] | array ของคำสำคัญ |
| metadata | JSONB | ข้อมูลเสริมแบบ JSON |

### ตาราง ingestion_log

ประวัติการประมวลผลรายขั้นตอน — สำหรับ debug

---

## 6. Query ที่ใช้บ่อย

เปิด **SQL Editor** ด้วย **Ctrl + Alt + ↓** หรือเมนู **SQL Editor → New SQL Editor**

### 6.1 Dashboard ภาพรวมระบบ

```sql
-- สถิติรวม
SELECT
  (SELECT COUNT(*) FROM crawl_jobs) AS total_jobs,
  (SELECT COUNT(*) FROM crawl_jobs WHERE status = 'running') AS running_jobs,
  (SELECT COUNT(*) FROM crawl_jobs WHERE status = 'completed') AS completed_jobs,
  (SELECT COUNT(*) FROM crawled_urls) AS total_urls,
  (SELECT COUNT(*) FROM crawled_urls WHERE status = 'pending') AS pending_urls,
  (SELECT COUNT(*) FROM crawled_urls WHERE status = 'processed') AS processed_urls,
  (SELECT COUNT(*) FROM crawled_urls WHERE status = 'failed') AS failed_urls;
```

### 6.2 Crawl jobs ล่าสุด

```sql
SELECT
  id, domain, max_depth, max_urls, status,
  urls_discovered,
  started_at,
  completed_at,
  EXTRACT(EPOCH FROM (completed_at - started_at))::int AS duration_seconds
FROM crawl_jobs
ORDER BY id DESC
LIMIT 10;
```

### 6.3 ดูสรุปตาม status

```sql
SELECT status, COUNT(*) AS total
FROM crawled_urls
GROUP BY status
ORDER BY total DESC;
```

### 6.4 ดู URL ตาม depth

```sql
SELECT
  depth,
  COUNT(*) AS total,
  COUNT(CASE WHEN status = 'pending' THEN 1 END) AS pending,
  COUNT(CASE WHEN status = 'processed' THEN 1 END) AS processed,
  COUNT(CASE WHEN status = 'failed' THEN 1 END) AS failed
FROM crawled_urls
WHERE crawl_job_id = (SELECT MAX(id) FROM crawl_jobs)
GROUP BY depth
ORDER BY depth;
```

### 6.5 ดู URL ที่ failed พร้อมเหตุผล

```sql
SELECT
  url,
  http_status,
  error_message,
  discovered_at
FROM crawled_urls
WHERE status = 'failed'
ORDER BY id DESC
LIMIT 30;
```

### 6.6 ตรวจ NULL handling ทำงานถูกต้อง

```sql
-- ค่าที่ควรเป็น NULL จริง ๆ
SELECT
  COUNT(*) AS total,
  COUNT(CASE WHEN http_status IS NULL THEN 1 END) AS null_http_status,
  COUNT(CASE WHEN parent_url IS NULL THEN 1 END) AS null_parent_url,
  COUNT(CASE WHEN error_message IS NULL THEN 1 END) AS null_error_message
FROM crawled_urls;

-- หา bad data: string "null" แทน SQL NULL
SELECT url, http_status::text, error_message
FROM crawled_urls
WHERE http_status::text = 'null'
   OR error_message IN ('null', 'undefined', ' ')
LIMIT 20;
-- ถ้าได้ 0 rows = ไม่มีปัญหา
```

### 6.7 ดู URL ล่าสุดที่ครอว์ได้

```sql
SELECT
  id, url, depth, status, http_status,
  discovered_at
FROM crawled_urls
ORDER BY id DESC
LIMIT 30;
```

### 6.8 ดู parent-child relationship

```sql
-- หา URL ที่มี child เยอะที่สุด
SELECT
  parent_url,
  COUNT(*) AS child_count
FROM crawled_urls
WHERE parent_url IS NOT NULL
GROUP BY parent_url
ORDER BY child_count DESC
LIMIT 10;
```

### 6.9 ดู domain breakdown

```sql
SELECT
  domain,
  COUNT(*) AS total_urls,
  COUNT(CASE WHEN status = 'pending' THEN 1 END) AS pending,
  COUNT(CASE WHEN status = 'failed' THEN 1 END) AS failed
FROM crawled_urls
GROUP BY domain
ORDER BY total_urls DESC;
```

### 6.10 ใช้ View ที่สร้างไว้แล้ว

```sql
SELECT * FROM crawl_status_summary;
```

### 6.11 ค้นหา URL ที่มีคำใน path

```sql
SELECT id, url, status, http_status
FROM crawled_urls
WHERE url LIKE '%news%'
   OR url LIKE '%about%'
ORDER BY id DESC
LIMIT 30;
```

### 6.12 ดู content type breakdown

```sql
SELECT
  content_type,
  COUNT(*) AS total
FROM crawled_urls
GROUP BY content_type
ORDER BY total DESC;
```

### 6.13 หา URL ซ้ำ (ไม่ควรเจอ — มี UNIQUE constraint)

```sql
SELECT url, COUNT(*) AS dup_count
FROM crawled_urls
GROUP BY url
HAVING COUNT(*) > 1;
```

---

## 7. ฟีเจอร์ DBeaver ที่ควรรู้

### 7.1 ดูข้อมูลในตาราง (Data Editor)

**ดับเบิลคลิก** ที่ตาราง → tab **Data** จะเปิดให้ดู/แก้ข้อมูล

ฟีเจอร์ที่มี:
- **Filter row** บนสุด — พิมพ์เพื่อกรองแต่ละ column
- **Sort** — คลิก column header
- **Edit** — ดับเบิลคลิก cell แก้ไข → กด **Ctrl+S** save
- **Add row** — กด **Ctrl+Shift+I**
- **Delete row** — คลิกขวา row → Delete

### 7.2 Refresh ข้อมูล

หลังรัน workflow ใน n8n เสร็จ — กด **F5** ใน Data tab เพื่อโหลดข้อมูลใหม่

### 7.3 Export ข้อมูล

คลิกขวาที่ตาราง → **Export Data**

รองรับ format:
- CSV (สำหรับ Excel)
- JSON
- XML
- HTML
- SQL INSERT statements

### 7.4 Import จาก CSV

คลิกขวาที่ตาราง → **Import Data** → CSV → ตั้งค่า column mapping → Import

### 7.5 ER Diagram (แผนผังตาราง)

คลิกขวาที่ schema **public** → **View Diagram**

จะแสดงตารางและ foreign key relationships แบบ visual

### 7.6 Bookmark queries

ใน SQL Editor:
- เขียน query → **Ctrl+S** บันทึกเป็น `.sql` file
- หรือกด **F5** ที่ query → คลิกขวา → **Save Bookmark**

ครั้งหน้าเปิด bookmark ได้จากเมนู **Bookmarks**

### 7.7 SQL Editor shortcuts

| Shortcut | Action |
|---|---|
| **Ctrl + Enter** | Execute SQL ที่ cursor อยู่ |
| **Alt + X** | Execute statement ปัจจุบัน |
| **Ctrl + \\** | Execute SQL script ทั้งไฟล์ |
| **Ctrl + Space** | Auto-complete |
| **Ctrl + Shift + F** | Format SQL |
| **F4** | View object definition |
| **F5** | Refresh tree/data |

### 7.8 Multiple results

รัน query หลายอันพร้อมกัน — DBeaver จะแสดงผลแต่ละอันใน tab แยก

### 7.9 ดูการเปลี่ยนแปลงล่าสุด

คลิกขวาที่ตาราง → **Generate SQL → SELECT** จะได้ query ที่ดูข้อมูลล่าสุด

---

## 8. การแก้ปัญหาที่พบบ่อย

### 8.1 "Connection refused" / "Cannot connect"

**สาเหตุ:** Postgres ไม่รัน หรือ port ไม่ expose

**แก้:**
```powershell
docker compose ps postgres            # ตรวจสถานะ
docker compose logs --tail=30 postgres  # ดู error
docker compose restart postgres       # restart ถ้าจำเป็น
```

### 8.2 "FATAL: password authentication failed"

**สาเหตุ:** รหัสผ่านผิด

**แก้:**
- ตรวจ `.env` — ค่า `POSTGRES_PASSWORD` ตรงกับที่ใส่ใน DBeaver?
- คัดลอกจาก `.env` ตรง ๆ ไม่ต้องพิมพ์เอง (ระวัง character พิเศษ)
- ถ้าจำเป็น reset password:
  ```powershell
  docker compose exec postgres psql -U n8n -c "ALTER USER n8n WITH PASSWORD 'new_password';"
  ```

### 8.3 "FATAL: database 'rag_app' does not exist"

**แก้:** รัน init script
```powershell
docker compose exec postgres psql -U n8n -f /docker-entrypoint-initdb.d/01-create-rag-db.sql
```

### 8.4 Driver download ค้างหรือ failed

**แก้:**
- เปลี่ยน network (ลอง mobile hotspot)
- ดาวน์โหลด JDBC driver manual:
  - ไปที่ https://jdbc.postgresql.org/download/
  - ดาวน์โหลด `postgresql-XX.jar`
  - DBeaver → Database → Driver Manager → PostgreSQL → Edit → Libraries → Add File

### 8.5 รหัสผ่านมีอักขระพิเศษทำให้เชื่อมไม่ได้

**สาเหตุ:** ค่าใน `.env` มี `$`, `&`, `!` อาจถูก shell ตีความ

**แก้:** ใน DBeaver paste ค่าตรง ๆ (ไม่ใช่จาก shell variable)

### 8.6 เห็นข้อมูลแต่ tab Data โหลดช้า

**แก้:**
- ลด page size: Right-click table → Properties → Data Editor → Result Set Size: 200
- ใช้ filter ที่ Data view เพื่อกรองก่อนโหลด

### 8.7 Auto-commit แก้ข้อมูลแล้วเปลี่ยนทันที (กลัวพลาด)

**แก้:** ปิด auto-commit
- เมนู **Window → Preferences → Connection types → Production**
- ติ๊ก **Manual commit mode**
- ใช้ connection type "Production" สำหรับ production DB

หรือเปลี่ยน connection type:
- คลิกขวา connection → Edit Connection → Connection type → **Production** (สีแดง)

### 8.8 ค้นหาข้อมูลในทุกตาราง

**Database Navigator** → คลิกขวาที่ database → **Tools → Search Database**

พิมพ์คำที่ต้องการ — DBeaver จะค้นทุก column ทุกตาราง

---

## Quick Reference Card

### Connection Settings (สำหรับเครื่องนี้)

```
Type:     PostgreSQL
Host:     localhost
Port:     5432
Database: rag_app
User:     n8n
Password: n8n_pg_Strong_2026
SSL:      disable
```

### Shortcuts ที่ใช้บ่อย

```
Ctrl + Alt + ↓     เปิด SQL Editor ใหม่
Ctrl + Enter       Execute SQL
F5                 Refresh
Ctrl + Space       Auto-complete
Ctrl + S           Save (ในไฟล์ SQL หรือบันทึกการแก้ใน Data)
F4                 ดูโครงสร้าง object
```

### Tables/Views ที่ควรรู้

```
crawl_jobs              — แต่ละ session ที่ครอว์
crawled_urls            — URLs ที่ครอว์ได้ทั้งหมด
ingestion_log           — log แต่ละขั้นตอนการประมวลผล
crawl_status_summary    — view สรุป
```

---

## ขั้นตอนเช็กระบบหลังรัน workflow

หลังรัน workflow D1 (Crawler) ใน n8n:

```sql
-- 1. ดู job ล่าสุด
SELECT * FROM crawl_jobs ORDER BY id DESC LIMIT 1;

-- 2. ดู URLs ของ job นั้น
SELECT depth, status, COUNT(*)
FROM crawled_urls
WHERE crawl_job_id = (SELECT MAX(id) FROM crawl_jobs)
GROUP BY depth, status
ORDER BY depth, status;

-- 3. ดูตัวอย่าง URL
SELECT url, depth, status
FROM crawled_urls
WHERE crawl_job_id = (SELECT MAX(id) FROM crawl_jobs)
ORDER BY depth, id
LIMIT 30;
```

หลังรัน workflow D2 (Smart Ingestion):

```sql
-- ดู URL ที่ประมวลผลแล้วพร้อม category
SELECT
  url, title, category, language, quality, processed_at
FROM crawled_urls
WHERE status = 'processed'
ORDER BY processed_at DESC
LIMIT 20;

-- ดู AI classify breakdown
SELECT category, COUNT(*) FROM crawled_urls
WHERE status = 'processed'
GROUP BY category ORDER BY COUNT(*) DESC;
```

---

## Cleanup commands (ระวัง!)

ถ้าต้อง reset ข้อมูล:

```sql
-- ลบ URLs ทั้งหมด (เก็บ jobs ไว้)
TRUNCATE crawled_urls RESTART IDENTITY CASCADE;

-- ลบ job ทั้งหมด (จะลบ crawled_urls ตามไปด้วยถ้ามี FK)
TRUNCATE crawl_jobs RESTART IDENTITY CASCADE;

-- ลบ URL ที่ failed อย่างเดียว
DELETE FROM crawled_urls WHERE status = 'failed';

-- รีเซ็ต status URL ที่ failed กลับเป็น pending (เพื่อลองใหม่)
UPDATE crawled_urls
SET status = 'pending', error_message = NULL
WHERE status = 'failed';
```

---

ติดตรงไหนแจ้งได้ครับ
