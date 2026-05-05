# RAG Stack v2 - Knowledge Pipeline Guide

ระบบ RAG ครบวงจร: Crawl → Smart Ingestion (Tika+OCR) → AI Classify → Chroma+Neo4j → GraphRAG Chat (OpenRouter)

---

## ภาพรวมระบบใหม่ vs ของเดิม

| | v1 | **v2 (ฉบับนี้)** |
|---|---|---|
| Input | Manual upload | **Auto-crawl + Smart processor** |
| File handling | LangChain default | **Apache Tika** (รองรับ 1000+ format + auto OCR) |
| URL queue | ไม่มี | **PostgreSQL + status tracking** |
| AI classify ตอน insert | ไม่มี | **มี — กรองคุณภาพ + แท็ก category อัตโนมัติ** |
| Knowledge Graph | ไม่มี | **Neo4j — entity + ความสัมพันธ์** |
| LLM | Ollama (local) | **OpenRouter (cloud)** + Ollama (embedding) |
| Q&A pattern | Vector only | **GraphRAG** (graph + vector) |

---

## โครงสร้างไฟล์

```
rag-stack/v2/
├── docker-compose.yml             ← updated, +Tika
├── postgres-init/
│   └── 01-create-rag-db.sql       ← สร้าง DB rag_app + ตาราง
├── neo4j-init/
│   └── schema.cypher              ← schema graph
├── workflows/
│   ├── D1-crawler.json            ← crawl domain
│   ├── D2-smart-ingestion.json    ← Tika + AI classify + Chroma + Neo4j
│   └── D3-graphrag-chat.json      ← chat with GraphRAG
└── V2-GUIDE.md                    ← ไฟล์นี้
```

---

## Phase 1: ติดตั้ง / อัปเกรด Stack

### 1.1 ถ้ามี v1 อยู่แล้ว

```powershell
cd ~/rag-stack
docker compose down
# backup volume เก่าก่อน
docker run --rm -v rag-stack_postgres_data:/data -v ${PWD}/backups:/backup `
  alpine tar czf /backup/postgres-pre-v2.tar.gz -C /data .
```

### 1.2 อัปเดตไฟล์

แทนที่ไฟล์เดิมด้วยของ v2:
- `docker-compose.yml` → ของใหม่ (มี Tika)
- เพิ่มโฟลเดอร์ `postgres-init/` และ `neo4j-init/`

`.env` ใช้ของเดิม ไม่ต้องเพิ่มอะไร (OpenRouter key เก็บใน n8n credential)

### 1.3 รันใหม่

```powershell
docker compose pull
docker compose up -d
docker compose ps
```

ต้องเห็น service ครบ 6 ตัว: postgres, n8n, chroma, neo4j, ollama, **tika**

ตรวจ Tika:
```powershell
curl http://localhost:9998/version
# ควรขึ้น "Apache Tika 3.x.x"
```

ตรวจ database ใหม่:
```powershell
docker compose exec postgres psql -U n8n -l
# ควรเห็น "rag_app" ในรายการ
```

### 1.4 Init Neo4j schema

เปิด http://localhost:7474 → login → รันเนื้อหาในไฟล์ `neo4j-init/schema.cypher` (รันทีละ block หรือทั้งหมด)

ตรวจสอบ:
```cypher
SHOW CONSTRAINTS;
SHOW INDEXES;
```

ควรเห็น constraint `document_id_unique`, `entity_key_unique` และ index หลายตัว

---

## Phase 2: ตั้งค่า Credentials ใน n8n

เปิด http://localhost:5678 → **Credentials** → **Create Credential**

### 2.1 PostgreSQL (rag_app database)

| Field | Value |
|---|---|
| Name | `Postgres rag_app` |
| Host | `postgres` |
| Database | `rag_app` |
| User | ค่าจาก `.env` (POSTGRES_USER) |
| Password | ค่าจาก `.env` |
| Port | `5432` |
| SSL | `disable` |

> **สำคัญ:** Database ต้องเป็น `rag_app` ไม่ใช่ `n8n`

### 2.2 OpenRouter (ผ่าน OpenAI API credential)

สมัคร OpenRouter ที่ https://openrouter.ai → Get API key

ใน n8n เลือก credential type **OpenAI API**:

| Field | Value |
|---|---|
| Name | `OpenRouter` |
| API Key | OpenRouter key ของคุณ (ขึ้นต้นด้วย `sk-or-...`) |
| Organization ID | (เว้นว่าง) |
| Base URL | `https://openrouter.ai/api/v1` |

> **เทคนิค:** OpenRouter ใช้ OpenAI-compatible API ทำให้ใช้ "OpenAI Chat Model" node ใน n8n ได้เลย เพียงเปลี่ยน Base URL

### 2.3 Chroma API

ใช้ของเดิมจาก v1 — Base URL: `http://chroma:8000`, API Key = `CHROMA_AUTH_TOKEN`

### 2.4 Ollama API

ใช้ของเดิม — Base URL: `http://ollama:11434`

### 2.5 Neo4j HTTP Basic Auth

เลือก credential type **Basic Auth**:

| Field | Value |
|---|---|
| Name | `Neo4j Basic Auth` |
| Username | `neo4j` |
| Password | ค่าจาก `.env` (NEO4J_PASSWORD) |

---

## Phase 3: Import และตั้งค่า Workflow

Import ทั้ง 3 ไฟล์ตามลำดับ (D1 → D2 → D3)

วิธี: **Workflows** → ▼ → **Import from File**

หลัง import แต่ละ workflow ตรวจ node ที่มี ⚠️ และเลือก credential ตามตาราง:

### Workflow D1 (Crawler) — 5 nodes
| Node | Credential |
|---|---|
| Create Crawl Job | Postgres rag_app |
| Insert URLs to PG | Postgres rag_app |
| Mark Job Complete | Postgres rag_app |

### Workflow D2 (Smart Ingestion) — 20 nodes
| Node | Credential |
|---|---|
| Get Pending URLs | Postgres rag_app |
| Mark Processing | Postgres rag_app |
| OpenRouter LLM (Extract) | OpenRouter |
| Chroma Insert | Chroma API |
| Embeddings (Ollama) | Ollama API |
| Neo4j Insert Graph | Neo4j Basic Auth |
| Mark Processed | Postgres rag_app |
| Mark Skipped | Postgres rag_app |
| Mark Failed | Postgres rag_app |

### Workflow D3 (GraphRAG Chat) — 9 nodes
| Node | Credential |
|---|---|
| OpenRouter LLM | OpenRouter |
| Tool: Knowledge Graph | Neo4j Basic Auth |
| Chroma (Retrieve) | Chroma API |
| Embeddings (Query) | Ollama API |
| OpenRouter LLM (Tool) | OpenRouter |

---

## Phase 4: ทดสอบทีละ Workflow

### 4.1 ทดสอบ Crawler (D1)

1. เปิด workflow D1 → กด **Active**
2. คลิก node **Form Trigger** → คัดลอก **Production URL**
3. เปิด URL ในเบราว์เซอร์
4. กรอก:
   - domain: `https://docs.n8n.io` (หรือเว็บที่อยากทดสอบ)
   - max_depth: `2`
   - max_urls: `30`
   - same_domain_only: `true`
5. Submit

รอประมาณ 1-3 นาที (ขึ้นกับขนาดเว็บ)

ตรวจผลใน PostgreSQL:
```powershell
docker compose exec postgres psql -U n8n -d rag_app -c `
  "SELECT status, COUNT(*) FROM crawled_urls GROUP BY status;"
```

ควรเห็น URLs จำนวน 20-30 รายการ status='pending'

### 4.2 ทดสอบ Smart Ingestion (D2)

1. เปิด workflow D2 → กด **Active**
2. คัดลอก Production URL ของ Form Trigger
3. เปิดในเบราว์เซอร์ กรอก:
   - batch_size: `5`
   - domain_filter: เว้นว่าง (หรือใส่ domain เฉพาะ)
4. Submit

ระบบจะ:
- ดึง 5 URL ที่ pending
- Download ทีละตัว
- ส่งให้ Tika ดึงข้อความ (auto OCR ถ้าเป็น scan PDF/รูป)
- ส่งให้ Claude (OpenRouter) จัดหมวดหมู่ + สกัด entity
- ถ้า quality = poor / should_index = false → mark skipped
- ถ้าใช้ได้ → embed เข้า Chroma + สร้าง graph ใน Neo4j → mark processed

ใช้เวลา ~30-60 วินาทีต่อ URL (ขึ้นกับขนาด + ความซับซ้อน)

ตรวจผล:
```powershell
# Status ใน PG
docker compose exec postgres psql -U n8n -d rag_app -c `
  "SELECT status, COUNT(*) FROM crawled_urls GROUP BY status;"

# Documents ใน Neo4j (ใน browser http://localhost:7474)
MATCH (d:Document) RETURN count(d);
MATCH (e:Entity) RETURN e.type, count(*) as cnt ORDER BY cnt DESC;
MATCH (d:Document)-[:CONTAINS]->(e:Entity) RETURN d.title, collect(e.name) LIMIT 5;

# Chunks ใน Chroma
curl -H "Authorization: Bearer $CHROMA_AUTH_TOKEN" `
  "http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections"
```

### 4.3 ทดสอบ GraphRAG Chat (D3)

1. เปิด workflow D3 → กด **Active** (ถ้าจะ deploy เป็นบริการจริง) หรือใช้ Test
2. ที่ node **Chat Trigger** กด **Open Chat**
3. ลองถาม:
   - "n8n คืออะไร?" (ถ้า ingest n8n docs)
   - "มี workflow อะไรบ้างที่เกี่ยวข้องกับ AI?"
   - "ใครเป็นผู้พัฒนา n8n?" (เช็คว่า graph ทำงาน)

ดู execution → AI Agent จะเรียก tool ใด tool หนึ่ง (graph หรือ vector) หรือทั้งคู่

---

## Phase 5: เข้าใจการทำงานเชิงลึก

### 5.1 ข้อมูลใน Chroma (vector store)

แต่ละ chunk มี metadata:
```json
{
  "document_id": "uuid-xxxx",
  "url": "https://...",
  "title": "...",
  "category": "policy",
  "language": "th",
  "domain": "example.com",
  "ingested_at": "2026-..."
}
```

ใช้ filter ตอนค้นหา:
```python
# ตัวอย่าง: ค้นเฉพาะเอกสาร category = policy
collection.query(
    query_texts=["ระเบียบการลา"],
    where={"category": "policy"}
)
```

### 5.2 ข้อมูลใน Neo4j (knowledge graph)

โครงสร้าง:
```
(:Document {document_id, url, title, category, summary, language})
   |
   [:CONTAINS]
   |
   ↓
(:Entity {key, name, type})
   |
   [:RELATED_TO {type, source_doc}]
   |
   ↓
(:Entity)
```

Query ตัวอย่าง:
```cypher
// หาเอกสารทั้งหมดที่เกี่ยวข้องกับ entity "n8n"
MATCH (d:Document)-[:CONTAINS]->(e:Entity)
WHERE toLower(e.name) CONTAINS "n8n"
RETURN d.title, d.url, e.name, e.type;

// หา entity ที่เกี่ยวข้องกัน
MATCH (e1:Entity)-[r:RELATED_TO]-(e2:Entity)
WHERE e1.name = "Anthropic"
RETURN e1.name, r.type, e2.name;

// Graph visualization (ดูใน browser)
MATCH path = (d:Document)-[:CONTAINS]->(e:Entity)
RETURN path LIMIT 50;
```

### 5.3 GraphRAG Flow ใน D3

เมื่อมีคำถามเข้ามา AI Agent (Claude 3.5 Sonnet) จะตัดสินใจ:

**คำถามมี entity ชัดเจน** เช่น "ใครรับผิดชอบโครงการ X"
1. เรียก `knowledge_graph_search(entityName: "โครงการ X")`
2. Tool ส่ง Cypher query หา Document ที่เชื่อมโยง entity นี้
3. คืนรายการเอกสาร + URL + entity ที่เกี่ยวข้อง
4. Agent ใช้ข้อมูลนี้ตอบ

**คำถามทั่วไป** เช่น "อธิบายขั้นตอนการลาป่วย"
1. เรียก `vector_search` พร้อมคำค้น
2. Tool ดึง 6 chunk ที่ใกล้เคียง
3. LLM ย่อย (Claude Haiku) สรุปจาก chunk
4. Agent ใช้ข้อมูลนี้ตอบ

**คำถามซับซ้อน** Agent อาจเรียกทั้งสอง tool — graph หาบริบท → vector หาเนื้อหารายละเอียด

---

## ปัญหาที่อาจเจอ

### Tika ไม่ตอบ / timeout
- รัน `docker compose logs tika` ดู
- เพิ่ม memory: ใน docker-compose แก้ `memory: 4G` เป็น `8G`
- OCR ของรูปขนาดใหญ่ใช้เวลานาน → เพิ่ม timeout ของ HTTP Request node เป็น 300000 (5 นาที)

### OCR ไม่อ่านภาษาไทย
ภาษา Thai ต้องมีใน Tesseract data ของ Tika
- `apache/tika:latest-full` มีภาษาทั่วไป รวม `tha` แล้ว
- Header ที่ส่งคือ `X-Tika-OCRLanguage: tha+eng` (ตั้งใน workflow แล้ว)
- ถ้ายังไม่อ่าน ลองเปลี่ยนเป็น `eng` อย่างเดียวดูก่อน เพื่อยืนยันว่า OCR ทำงาน

### OpenRouter ตอบ error 401
- ตรวจ API key ว่าใช้ได้ที่ https://openrouter.ai/keys
- ตรวจว่ามี credit เพียงพอ (OpenRouter ต้องเติม)
- ตรวจ Base URL ใน credential ต้องเป็น `https://openrouter.ai/api/v1` (มี `/v1`)

### Neo4j Cypher error ตอน insert
- ดู log: `docker compose logs neo4j --tail=100`
- ลอง execute statement ตรง ๆ ใน Neo4j Browser ดูว่า syntax ถูกไหม
- เช็คว่า constraint `entity_key_unique` ถูกสร้างแล้ว (ถ้ายัง บางทีจะ duplicate error)

### AI Agent ไม่เรียก tool / เรียกผิดตัว
- ตรวจ description ของแต่ละ tool ใน workflow ต้องชัดเจน
- ลองเปลี่ยน model เป็น `anthropic/claude-3.5-sonnet` (ทำ tool calling ดีที่สุด)
- เพิ่มในระบบ prompt: "**ต้องใช้ tool เสมอ ก่อนตอบ**"

### URL บางตัวไม่ถูก crawl
ตรวจตาราง:
```sql
SELECT status, content_type, COUNT(*)
FROM crawled_urls
GROUP BY status, content_type;
```

- `status='skipped'` + `content_type='static'` → static file (รูป, css) ตั้งใจข้าม
- `status='failed'` → ดู `error_message`
- ถ้า HTTP 403 / 429 → เว็บบล็อก bot — เพิ่ม delay หรือเปลี่ยน User-Agent

### เนื้อหาภาษาไทยใน Chroma metadata เพี้ยน
- ตรวจ encoding ตอน Tika ส่งกลับ — ดู Header `Content-Type` ของ Tika response
- ถ้าเพี้ยนตั้งแต่ Tika ลองเพิ่ม header `Accept-Charset: utf-8`

---

## เทคนิคขั้นสูง

### เปลี่ยน LLM ตามต้นทุน

ใน OpenRouter เลือก model ได้ตามต้องการ:

| Model | คุณภาพภาษาไทย | ราคา/M tokens | ใช้กับ |
|---|---|---|---|
| `anthropic/claude-3.5-sonnet` | ดีเยี่ยม | $3 in / $15 out | คุณภาพสูงสุด |
| `anthropic/claude-3.5-haiku` | ดี | $0.80 in / $4 out | งานที่ปริมาณเยอะ |
| `openai/gpt-4o-mini` | ดี | $0.15 in / $0.60 out | ราคาถูก |
| `qwen/qwen-2.5-72b-instruct` | ดีมาก (จีน/ไทย) | $0.40 in / $0.40 out | คุ้มที่สุด |
| `google/gemini-2.0-flash-exp` | ดี (ฟรี) | $0 (ทดลอง) | ทดสอบ |

แก้ในแต่ละ node "OpenRouter LLM" → field Model

### Schedule ingestion อัตโนมัติ

ใน D2 เปลี่ยน Form Trigger เป็น **Schedule Trigger** ตั้งทุก 1 ชม.:
```
Trigger Interval: Every 1 hour
```
และ batch_size = 20 — ระบบจะดึง URL pending มา process เรื่อย ๆ

### Schedule crawler ทุกวัน

เพิ่ม workflow ใหม่ที่:
- Schedule trigger ทุกวันเวลา 02:00
- เรียก D1 ผ่าน webhook ด้วย domain list
- ระบบจะ crawl ใหม่ → URL ใหม่จะเข้าคิว pending อัตโนมัติ → D2 (ที่ schedule ทุกชั่วโมง) จะ process ต่อ

### ป้องกัน re-crawl URL เดิม

D1 มี `ON CONFLICT (url) DO NOTHING` แล้ว — URL ที่มีอยู่จะถูกข้าม

ถ้าต้อง re-crawl (ข้อมูลในเว็บเปลี่ยน) ลบจากตารางก่อน:
```sql
DELETE FROM crawled_urls WHERE domain='example.com' AND processed_at < NOW() - INTERVAL '30 days';
```
แล้วรัน D1 ใหม่

### เพิ่ม Vector index ใน Neo4j

Neo4j 5.13+ รองรับ vector index ในตัว — เก็บ embedding ของ entity ลง graph เลย ทำให้ทำ vector search **ใน graph** ได้:

```cypher
CREATE VECTOR INDEX entity_embedding IF NOT EXISTS
FOR (e:Entity) ON (e.embedding)
OPTIONS {indexConfig: {
  `vector.dimensions`: 768,
  `vector.similarity_function`: 'cosine'
}};
```

แล้วใน D2 เพิ่ม step embed entity name + เก็บใน node — ทำให้ค้น entity ที่ "คล้ายกัน" ได้ ไม่ใช่แค่ exact match

### Multi-tenant (แยกข้อมูลต่อหน่วยงาน)

เพิ่ม field `tenant_id` ใน:
- ตาราง `crawled_urls`
- metadata ของ Chroma
- property ของ Document ใน Neo4j

แล้ว filter ทุก query ด้วย tenant_id

---

## Quick Reference: คำสั่ง SQL ที่ใช้บ่อย

```sql
-- ดูสรุปสถานะ
SELECT * FROM crawl_status_summary;

-- URL ที่ failed พร้อมเหตุผล
SELECT url, error_message FROM crawled_urls WHERE status='failed';

-- รีเซ็ต URL ที่ failed กลับเป็น pending (ลองอีกครั้ง)
UPDATE crawled_urls SET status='pending', error_message=NULL
WHERE status='failed';

-- ลบเอกสารที่คุณภาพต่ำ
DELETE FROM crawled_urls WHERE quality='poor';
-- (ระวัง: ใน Chroma + Neo4j ยังมี — ต้อง cleanup เพิ่ม)

-- จำนวนเอกสารตาม category
SELECT category, COUNT(*) FROM crawled_urls
WHERE status='processed' GROUP BY category ORDER BY COUNT DESC;

-- งานที่กำลังทำ (timeout > 10 นาที = น่าจะค้าง)
SELECT * FROM crawled_urls WHERE status='processing'
AND processed_at < NOW() - INTERVAL '10 minutes';
```

---

## ก้าวต่อไป

1. ทำให้ระบบ scale ได้ — แยก Chroma/Neo4j/Tika ไป server เฉพาะ
2. เพิ่ม web UI ฝั่งผู้ใช้ — n8n form ดูสมัครเล่น สร้าง frontend แยก (React/Next.js) เรียก webhook D3 จะเป็นมืออาชีพกว่า
3. เพิ่ม **document refresh** — ตรวจ URL เก่า ๆ ว่าเนื้อหาเปลี่ยนไหม (compare hash) แล้วอัปเดต
4. เพิ่ม **citation tracking** — เก็บว่าคำตอบไหนใช้ chunk ไหน เพื่อ feedback loop
5. เพิ่ม **evaluation** — ชุดคำถาม-คำตอบจริง ใช้วัดว่าระบบตอบถูกแค่ไหน

ติดตรงไหนแจ้งได้ครับ — โดยเฉพาะตอน import workflow D2 ที่ซับซ้อนสุด อาจมี node ที่ต้อง tweak parameter



cd D:\work\YRU-AI-SPACE\project-n8n\rag-stack\v2

# ตรวจไฟล์ mount เข้าไปแล้ว
docker compose exec postgres ls -la /docker-entrypoint-initdb.d/

# รัน script
docker compose exec postgres psql -U n8n -f /docker-entrypoint-initdb.d/01-create-rag-db.sql

# ตรวจ
docker compose exec postgres psql -U n8n -l
docker compose exec postgres psql -U n8n -d rag_app -c "\dt"


Fieldค่าที่ถูกHostpostgres ← เปลี่ยนจาก localhostDatabaserag_app ← เปลี่ยนจาก n8nUsern8nPasswordn8n_pg_Strong_2026
Port5432
SSLdisable


cd D:\work\YRU-AI-SPACE\project-n8n\rag-stack\v2

docker compose exec -T postgres psql -U n8n -d rag_app -c "ALTER TABLE crawled_urls ADD COLUMN IF NOT EXISTS updated_at timestamp with time zone DEFAULT NOW();"