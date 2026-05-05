# RAG Stack V2 — คู่มือติดตั้งและใช้งาน

ระบบ RAG ภายในองค์กรครบวงจร พร้อม web crawler, OCR, AI classification, hybrid retrieval (vector + graph)

## โครงสร้างโปรเจกต์

```
rag-stack-v2/
├── docker-compose.yml          # 6 services
├── .env.example                # template environment
├── .env                        # ของจริง (ห้าม commit)
│
├── doc-processor/              # Python service (สร้าง image เอง)
│   ├── Dockerfile
│   ├── requirements.txt
│   └── app.py                  # Crawler + OCR + extractor
│
├── db-init/
│   └── 01-crawler-schema.sql   # สร้าง crawler database + tables
│
├── workflows/
│   ├── workflow-D1-crawler.json
│   ├── workflow-D2-ingester.json
│   └── workflow-D3-qa.json
│
└── shared/                     # mount เข้า n8n
```

---

## ขั้นตอน 1: ติดตั้งและเริ่มระบบ

### 1.1 เตรียมไฟล์
```bash
cd ~/rag-stack-v2
cp .env.example .env
# แก้ .env ให้ครบทุกค่า
```

### 1.2 สร้างค่า secrets

**Linux/WSL/Mac:**
```bash
openssl rand -hex 32     # → N8N_ENCRYPTION_KEY
openssl rand -base64 32  # → CHROMA_AUTH_TOKEN
openssl rand -base64 24  # → POSTGRES_PASSWORD, NEO4J_PASSWORD
```

**Windows PowerShell:** ใช้ `setup.ps1` จาก v1 ได้ (ปรับให้รองรับ v2 ภายหลัง)

### 1.3 รัน
```bash
docker compose build doc-processor    # build Python image (~3-5 นาทีครั้งแรก)
docker compose pull                   # ดึง image อื่น ๆ
docker compose up -d                  # สตาร์ทระบบ
docker compose ps                     # ตรวจสถานะ
```

ทุก service ต้องเป็น `running`

### 1.4 ตรวจสอบ doc-processor
```bash
curl http://localhost:8080/health
# {"status":"ok","ocr_languages":"tha+eng"}
```

ถ้าได้คำตอบนี้แสดงว่า OCR + parser พร้อมใช้

### 1.5 ตรวจ Postgres crawler database
```bash
docker compose exec postgres psql -U n8n -d crawler -c "\dt"
```
ต้องเห็น 2 ตาราง: `discovered_urls`, `ingested_documents`

ถ้าไม่เห็น (เพราะ volume เก่าทำให้ init script ไม่รัน):
```bash
docker compose exec postgres psql -U n8n -f /docker-entrypoint-initdb.d/01-crawler-schema.sql
```

### 1.6 โหลด Ollama model (สำหรับ embedding เท่านั้น)
```bash
docker compose exec ollama ollama pull nomic-embed-text
```
**ไม่ต้องโหลด chat model** เพราะใช้ OpenRouter ตอนตอบคำถาม

### 1.7 ตั้งค่า Neo4j
เปิด http://localhost:7474 → login → รัน Cypher:
```cypher
CREATE CONSTRAINT entity_name IF NOT EXISTS
FOR (e:Entity) REQUIRE e.name IS UNIQUE;

CREATE CONSTRAINT doc_id IF NOT EXISTS
FOR (d:Document) REQUIRE d.id IS UNIQUE;

CREATE INDEX entity_type IF NOT EXISTS
FOR (e:Entity) ON (e.type);
```

---

## ขั้นตอน 2: เตรียม Credentials ใน n8n

เปิด n8n http://localhost:5678 → **Credentials** → **Create New** ทีละตัว

### 2.1 Postgres - crawler db
- Type: **Postgres**
- Host: `postgres`
- Database: `crawler`  ← **สำคัญ ใช้ crawler ไม่ใช่ n8n**
- User: `n8n`
- Password: ค่าจาก `.env` `POSTGRES_PASSWORD`
- Port: `5432`
- SSL: disable

ทดสอบ → ต้อง connection successful

### 2.2 Chroma account
- Type: **Chroma**
- Base URL: `http://chroma:8000`
- API Key: ค่าจาก `.env` `CHROMA_AUTH_TOKEN`

### 2.3 Ollama account
- Type: **Ollama**
- Base URL: `http://ollama:11434`

### 2.4 OpenRouter (OpenAI compat)
สมัครและสร้าง API key ที่ https://openrouter.ai/keys

- Type: **OpenAI**  ← ใช้ OpenAI credential เพราะ OpenRouter compatible
- API Key: `sk-or-v1-...` (จาก OpenRouter)
- Base URL: `https://openrouter.ai/api/v1`  ← **สำคัญ**
- Organization ID: เว้นว่าง

### 2.5 Neo4j Basic Auth (สำหรับเรียก HTTP API)
- Type: **Header Auth**
- Name: `Authorization`
- Value: คำนวณจาก:
  ```bash
  echo -n "neo4j:YOUR_NEO4J_PASSWORD" | base64
  # แล้วใส่ "Basic <ผลลัพธ์>"
  ```
  PowerShell:
  ```powershell
  $pair = "neo4j:YOUR_NEO4J_PASSWORD"
  "Basic " + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pair))
  ```

### 2.6 OpenRouter API Key (Header Auth - สำหรับ HTTP Request ใน D2)
- Type: **Header Auth**
- Name: `Authorization`
- Value: `Bearer sk-or-v1-xxxxxxxx...` (รวมคำว่า Bearer)

---

## ขั้นตอน 3: Import Workflows

1. **Workflows** → **▼** → **Import from File** ทีละไฟล์:
   - `workflow-D1-crawler.json`
   - `workflow-D2-ingester.json`
   - `workflow-D3-qa.json`

2. แต่ละ workflow ที่ import ทุก node ที่มี ⚠️ ให้คลิกเข้าไปเลือก credential ตาม mapping นี้:

**D1 Crawler:**
| Node | Credential |
|---|---|
| Insert to Postgres | Postgres - crawler db |

**D2 Ingester:**
| Node | Credential |
|---|---|
| Select URLs from DB | Postgres - crawler db |
| AI Classify (OpenRouter) | OpenRouter API Key (Header Auth) |
| Chroma Insert | Chroma account |
| Embeddings Ollama | Ollama account |
| Push to Neo4j | Neo4j Basic Auth |
| Save to ingested_documents | Postgres - crawler db |
| Mark URL as Fetched | Postgres - crawler db |

**D3 Q&A:**
| Node | Credential |
|---|---|
| OpenRouter Chat Model | OpenRouter (OpenAI compat) |
| Chroma Retrieve | Chroma account |
| Embeddings (Query) | Ollama account |
| OpenRouter Chat (Tool) | OpenRouter (OpenAI compat) |
| Tool: Graph Search | Neo4j Basic Auth |

---

## ขั้นตอน 4: ใช้งาน

### 4.1 Phase 1 — Crawl domain (D1)

1. เปิด **D1 Domain Crawler** → กด **Active** (มุมขวาบน)
2. คลิก node **Form: Domain Input** → คัดลอก **Production URL**
3. เปิด URL ในเบราว์เซอร์ → กรอกฟอร์ม:
   - domain: `docs.n8n.io` (ตัวอย่าง)
   - max_depth: `2`
   - max_pages: `30`
4. กด Submit รอประมาณ 30 วินาที - 2 นาที

ตรวจผล:
```sql
docker compose exec postgres psql -U n8n -d crawler -c \
  "SELECT count(*), status FROM discovered_urls GROUP BY status;"
```

### 4.2 Phase 2 — Ingest URLs (D2)

1. เปิด **D2 URL Ingester** → กด **Active**
2. คัดลอก Production URL ของ Form: Ingest Filter
3. เปิดในเบราว์เซอร์ → กรอก:
   - filter_status: `pending`
   - domain_filter: เว้นว่าง (หรือใส่ domain เพื่อจำกัด)
   - limit: `5` (ครั้งแรกเอาน้อย ๆ ก่อนเพื่อทดสอบ)
4. กด Submit

ระบบจะ:
- ดึง URL ทั้ง 5 จาก Postgres
- เรียก doc-processor ดึงเนื้อหา (PDF/HTML/รูป → OCR ตามประเภท)
- ส่งไป OpenRouter จำแนก category, entities, topics
- เก็บ vector ใน Chroma + entities ใน Neo4j
- update Postgres status='fetched'

ดู execution: เมนู **Executions** → workflow `RAG V2 - D2 URL Ingester`

ตรวจผล:
```sql
-- ดู doc ที่ ingest เข้าแล้ว
docker compose exec postgres psql -U n8n -d crawler -c \
  "SELECT url, classification->>'category', chunk_count FROM ingested_documents ORDER BY ingested_at DESC LIMIT 5;"
```

ตรวจ Neo4j:
```cypher
// ดูจำนวน entity และ document
MATCH (d:Document) RETURN count(d) AS docs;
MATCH (e:Entity) RETURN count(e) AS entities;

// ดู entity ที่ถูกอ้างถึงมากที่สุด
MATCH (e:Entity)<-[r:MENTIONS]-()
RETURN e.name, e.type, count(r) AS mentions
ORDER BY mentions DESC LIMIT 20;

// graph visualization
MATCH (d:Document)-[:MENTIONS]->(e:Entity)
RETURN d, e LIMIT 50;
```

### 4.3 Phase 3 — ถาม-ตอบ (D3)

1. เปิด **D3 Hybrid Q&A** → กด **Active**
2. คลิก **Chat Trigger** → กด **Open Chat**
3. ลองถาม:
   - "ระบบนี้ทำอะไรได้บ้าง?"
   - "อธิบาย workflow node คืออะไร"
   - คำถามที่เกี่ยวกับเอกสารที่ ingest ไป

AI Agent จะใช้ทั้ง 2 tool:
- **graph_search** → หา entity → ได้ URL ที่กล่าวถึง entity นั้น
- **knowledge_base** → semantic search ใน vector

ดู execution เพื่อเห็นว่า agent คิดยังไง เรียก tool อะไร

---

## ขั้นตอน 5: การ Monitor และตรวจสอบ

### 5.1 SQL queries ที่มีประโยชน์

ดู URL pipeline:
```sql
SELECT
  status,
  count(*),
  count(DISTINCT domain) AS domains
FROM discovered_urls
GROUP BY status;
```

ดูเอกสารที่ ingest แยกตาม category:
```sql
SELECT
  classification->>'category' AS category,
  count(*) AS docs,
  avg(text_length) AS avg_length,
  sum(neo4j_entities) AS total_entities
FROM ingested_documents
GROUP BY category
ORDER BY docs DESC;
```

หา URL ที่ ingest ล้มเหลว:
```sql
SELECT url, error_message, ingested_at
FROM ingested_documents
WHERE error_message IS NOT NULL
ORDER BY ingested_at DESC LIMIT 10;
```

### 5.2 Cypher queries สำหรับ Neo4j

หาคู่ entity ที่ปรากฏในเอกสารเดียวกัน (กราฟความสัมพันธ์):
```cypher
MATCH (e1:Entity)<-[:MENTIONS]-(d:Document)-[:MENTIONS]->(e2:Entity)
WHERE e1.name < e2.name
RETURN e1.name, e2.name, count(d) AS shared_docs
ORDER BY shared_docs DESC LIMIT 20;
```

หาเอกสารที่เกี่ยวข้องที่สุดกับ entity:
```cypher
MATCH (e:Entity {name: 'workflow'})<-[:MENTIONS]-(d:Document)
RETURN d.url, d.summary, d.category
LIMIT 10;
```

---

## การปรับแต่ง

### เปลี่ยน LLM model
ใน workflow D2 และ D3 เปลี่ยน `model` parameter:
- `anthropic/claude-3.5-sonnet` (คุณภาพสูงสุด, แพง)
- `anthropic/claude-3.5-haiku` (เร็ว, ราคากลาง)
- `google/gemini-2.0-flash-exp:free` (ฟรี, ใช้ทดสอบดี)
- `meta-llama/llama-3.3-70b-instruct` (open source ราคาถูก)
- `qwen/qwen-2.5-72b-instruct` (ทำไทยดี)

### ปรับ chunk size
ใน Splitter: `chunkSize` เปลี่ยนเป็น 500 (เล็กลง = แม่นยำ) หรือ 2000 (ใหญ่ขึ้น = บริบทมากขึ้น)

### ปรับ depth ของ crawler
ค่ามาตรฐาน 2 ลึกพอสำหรับเว็บส่วนใหญ่ ระวัง depth=4+ ที่ pages เพิ่มแบบ exponential

### เพิ่ม domain ที่ crawl ข้าม
ใน doc-processor request body เปลี่ยน `same_domain_only: false`

### ปิดการ OCR
ถ้าเอกสารส่วนใหญ่เป็น PDF text ปกติ ไม่ต้องการ OCR fallback ลด `ocr_threshold` เป็น 1 หรือ comment OCR fallback ใน `app.py`

---

## ปัญหาที่อาจเจอ

### "doc-processor build ช้ามาก / fail"
- Tesseract + Thai language pack ใหญ่ ใช้เวลา 3-5 นาทีครั้งแรก
- ถ้า fail ตรวจ network — `apt-get` ต้องเข้า ubuntu repo ได้
- ถ้าใช้ proxy ตั้งใน Dockerfile ก่อน apt-get

### "OCR ภาษาไทยตอบเป็นจุด ๆ"
- ตรวจว่า `tesseract-ocr-tha` ติดตั้งสำเร็จ
- ทดสอบ:
  ```bash
  docker compose exec doc-processor tesseract --list-langs
  # ต้องเห็น tha และ eng
  ```

### "OpenRouter return error 401"
- ตรวจว่า credential ใช้ Bearer prefix
- ตรวจว่า API key มีเงิน / ไม่หมดอายุ
- ดูที่ https://openrouter.ai/credits

### "Postgres node บอก permission denied"
- ตรวจว่า init script รันแล้ว — มี GRANT statements
- รันมือ:
  ```bash
  docker compose exec postgres psql -U postgres -d crawler -c \
    "GRANT ALL ON ALL TABLES IN SCHEMA public TO n8n;"
  ```

### "Neo4j HTTP API ตอบ 401"
- ตรวจ Header Auth: `Basic <base64>` (ต้องมีคำว่า Basic)
- ลองทดสอบใน curl:
  ```bash
  curl -u neo4j:YOURPASS http://localhost:7474/db/neo4j/tx/commit \
    -H "Content-Type: application/json" \
    -d '{"statements":[{"statement":"RETURN 1"}]}'
  ```

### "AI Agent ไม่เรียก tool"
- ตรวจว่า OpenRouter credential ใช้ได้
- บาง model ไม่รองรับ function calling ดี — ลอง `anthropic/claude-3.5-sonnet`
- ตรวจ tool description ชัดเจนพอ — ถ้าคลุมเครือ agent จะลังเล

---

## ก้าวต่อไป

เมื่อระบบใช้งานได้ลื่น พิจารณา:

1. **Auto-pipeline:** เปลี่ยน D1 และ D2 จาก Form Trigger เป็น Schedule Trigger รัน daily/weekly
2. **Re-ingest detection:** ตรวจ content_hash ก่อน insert ป้องกันซ้ำ
3. **Tag-based filtering:** เพิ่ม department/team tag ใน metadata ใช้ filter ตอน query
4. **Citation in answer:** ปรับ system message ของ Agent ให้ตอบเป็นรูปแบบ "ตามเอกสาร [1] ... [1] https://..."
5. **Web UI:** สร้างหน้าเว็บเองที่เรียก D3 webhook (n8n Chat Trigger เปิด external URL ได้)
6. **Quality eval:** สร้าง dataset คำถาม-คำตอบจริง วัดคุณภาพ RAG
7. **Multilingual fallback:** ถ้า Thai Tesseract ผลไม่ดี ใช้ EasyOCR หรือ PaddleOCR แทน
