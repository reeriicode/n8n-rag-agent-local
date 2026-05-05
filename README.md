# คู่มือสร้างระบบ RAG ภายในองค์กร ด้วย n8n + Chroma + Neo4j

> **เป้าหมาย:** สร้างระบบ Retrieval-Augmented Generation (RAG) ภายในองค์กรแบบ on-premise
> ที่ผสาน Vector Search (Chroma) เข้ากับ Knowledge Graph (Neo4j) — เรียกว่า **GraphRAG / Hybrid RAG**
> ใช้ n8n เป็นตัว orchestrate และ Ollama รัน LLM บนเครื่องเองเพื่อความเป็นส่วนตัวของข้อมูล

---

## สารบัญ

1. [แนวคิด RAG / GraphRAG ฉบับย่อ](#1-แนวคิด-rag--graphrag-ฉบับย่อ)
2. [ความต้องการระบบ](#2-ความต้องการระบบ)
3. [โครงสร้างโปรเจกต์](#3-โครงสร้างโปรเจกต์)
4. [ขั้นตอนการติดตั้ง](#4-ขั้นตอนการติดตั้ง)
5. [การตั้งค่าเริ่มต้นแต่ละ service](#5-การตั้งค่าเริ่มต้นแต่ละ-service)
6. [โหลด LLM และ Embedding Model ลง Ollama](#6-โหลด-llm-และ-embedding-model-ลง-ollama)
7. [สร้าง RAG Workflow ใน n8n](#7-สร้าง-rag-workflow-ใน-n8n)
8. [ตรวจสอบระบบและการดูแลรักษา](#8-ตรวจสอบระบบและการดูแลรักษา)
9. [การ scale และ harden สำหรับ production](#9-การ-scale-และ-harden-สำหรับ-production)

---

## 1. แนวคิด RAG / GraphRAG ฉบับย่อ

**RAG (Retrieval-Augmented Generation)** คือการให้ LLM ตอบคำถามโดยดึงข้อมูลจริงจากเอกสารขององค์กรมาเป็น "บริบท" ก่อนตอบ แทนที่จะให้ LLM ตอบจากความรู้เดิมที่อาจล้าสมัยหรือไม่เกี่ยวกับองค์กรเรา

ขั้นตอนพื้นฐานมี 2 phase:

**Phase 1: Ingestion (นำเข้าเอกสาร)**
1. อ่านเอกสาร (PDF, Word, Markdown ฯลฯ)
2. ตัดเป็น chunk (ก้อนเล็ก ~500-1000 token)
3. สร้าง embedding vector ของแต่ละ chunk
4. เก็บ vector + เนื้อหาลง Chroma
5. (เฉพาะ GraphRAG) สกัด entity และ relationship เก็บลง Neo4j

**Phase 2: Query (ตอบคำถาม)**
1. รับคำถามจากผู้ใช้
2. สร้าง embedding ของคำถาม
3. ค้นหา chunk ใน Chroma ที่ similarity สูงสุด (top-K)
4. (เฉพาะ GraphRAG) ดึง entity ที่เกี่ยวข้องจาก Neo4j มาเสริม
5. รวม chunk + กราฟ → ส่งให้ LLM พร้อมคำถาม
6. ส่งคำตอบกลับผู้ใช้ พร้อมอ้างอิงต้นฉบับ

**ทำไมต้อง Neo4j ด้วย?**
Vector search เก่งเรื่อง "ความหมายใกล้เคียง" แต่อ่อนเรื่อง "ความสัมพันธ์ที่ชัดเจน"
ตัวอย่าง: ถามว่า "โครงการ X อยู่ใต้ยุทธศาสตร์ใด" Neo4j ตอบได้ตรงด้วย Cypher query
แต่ Chroma จะให้ผลที่ "คล้าย" คำถามเท่านั้น

GraphRAG ช่วยให้ตอบคำถามเชิงโครงสร้าง เช่น "บุคคลใดเกี่ยวข้องกับโครงการนี้บ้าง" ได้แม่นยำขึ้น

---

## 2. ความต้องการระบบ

| รายการ | ขั้นต่ำ | แนะนำ |
|---|---|---|
| RAM | 8 GB | 16-32 GB |
| Disk | 20 GB | 100 GB+ (ขึ้นกับขนาดเอกสาร) |
| CPU | 4 cores | 8 cores+ |
| GPU | ไม่จำเป็น | NVIDIA GPU 8GB+ VRAM (เร่ง Ollama) |
| OS | Linux / macOS / Windows + WSL2 | Ubuntu 22.04 LTS |

**ซอฟต์แวร์ที่ต้องมีก่อน**
- Docker Engine 24+
- Docker Compose v2 (รวมมากับ Docker Desktop, หรือติดตั้ง `docker-compose-plugin`)
- Git (ถ้าจะ clone n8n source — แต่ stack นี้ใช้ image สำเร็จรูป ไม่ต้อง clone)

ตรวจสอบว่ามี Docker:
```bash
docker --version
docker compose version
```

---

## 3. โครงสร้างโปรเจกต์

```
rag-stack/
├── docker-compose.yml      # นิยาม service ทั้งหมด
├── .env.example            # ตัวอย่าง environment variables
├── .env                    # ของจริง (สร้างจาก .env.example, อย่า commit เข้า git)
├── shared/                 # โฟลเดอร์ที่ n8n เห็นเป็น /data/shared
│   └── (วาง PDF/Word ไว้ที่นี่ได้)
└── README.md               # ไฟล์นี้
```

> **หมายเหตุ:** เราไม่ได้ clone repo `n8n-io/n8n.git` มา build เอง เพราะใช้ Docker image ทางการ
> (`docker.n8n.io/n8nio/n8n:latest`) ซึ่งเร็วกว่า เสถียรกว่า และอัปเดตง่าย
> การ build จาก source เหมาะกับนักพัฒนาที่จะแก้ core ของ n8n เท่านั้น

---

## 4. ขั้นตอนการติดตั้ง

### 4.1 เตรียมไฟล์

```bash
# สร้างโฟลเดอร์
mkdir -p ~/rag-stack/shared && cd ~/rag-stack

# วางไฟล์ docker-compose.yml และ .env.example ในโฟลเดอร์นี้
# (จากที่ดาวน์โหลดมา)

# คัดลอก .env.example เป็น .env
cp .env.example .env
```

### 4.2 สร้างค่าความลับ (secrets)

แก้ไขไฟล์ `.env` แทนที่ทุกค่าที่มี `CHANGE_ME` ด้วยค่าที่สร้างจริง

```bash
# สร้าง encryption key สำหรับ n8n (32 bytes hex)
openssl rand -hex 32

# สร้าง random token สำหรับ Chroma
openssl rand -base64 32

# สร้างรหัสผ่านสุ่ม
openssl rand -base64 24
```

นำค่าที่ได้ไปใส่ใน `.env`:

```env
N8N_ENCRYPTION_KEY=<ค่าจาก openssl rand -hex 32>
POSTGRES_PASSWORD=<รหัสผ่านสุ่ม>
CHROMA_AUTH_TOKEN=<token สุ่ม>
NEO4J_PASSWORD=<รหัสผ่านอย่างน้อย 8 ตัว>
```

> **สำคัญ:** `N8N_ENCRYPTION_KEY` **ห้ามเปลี่ยน** หลังจากสร้าง credentials แล้ว
> มิฉะนั้น credentials เก่าจะถอดรหัสไม่ได้

### 4.3 รันระบบ

```bash
# ดึง image ทั้งหมดมาก่อน
docker compose pull

# สตาร์ทแบบ background
docker compose up -d

# ดู log แบบ realtime ทั้งหมด
docker compose logs -f

# ดู log เฉพาะ service
docker compose logs -f n8n
```

ครั้งแรก Neo4j จะใช้เวลาสตาร์ทประมาณ 30-60 วินาที ส่วน Ollama จะพร้อมเร็วแต่ยังไม่มี model

ตรวจสอบสถานะ:
```bash
docker compose ps
```

ทุก service ควรขึ้น `running` หรือ `healthy`

### 4.4 หยุดและเริ่มใหม่

```bash
# หยุดทุก service (ข้อมูลคงอยู่)
docker compose down

# หยุดและลบข้อมูลทั้งหมด (ระวัง!)
docker compose down -v

# รีสตาร์ท service เดียว
docker compose restart n8n
```

---

## 5. การตั้งค่าเริ่มต้นแต่ละ service

### 5.1 n8n

เปิดเบราว์เซอร์ไปที่ http://localhost:5678

ครั้งแรก n8n จะให้สร้างบัญชี owner — กรอก email, ชื่อ, รหัสผ่าน
หลังจากนั้นจะเข้าสู่หน้า dashboard

ไปที่ **Settings > Community Nodes** แล้วติดตั้ง node เสริมที่ใช้บ่อย:
- `@n8n/n8n-nodes-langchain` (มาตรฐาน มากับ n8n อยู่แล้ว)
- `n8n-nodes-neo4j` (ถ้าต้องการ node สำหรับ Neo4j โดยตรง)

> ถ้าไม่ใช้ community node ก็เรียก Neo4j ผ่าน HTTP Request node ได้

### 5.2 Neo4j

เปิด http://localhost:7474

- **Connect URL:** `neo4j://localhost:7687`
- **Username:** `neo4j`
- **Password:** ค่าจาก `.env` (NEO4J_PASSWORD)

ลองรัน Cypher query:
```cypher
// ทดสอบสร้าง node
CREATE (n:Test {message: "Hello GraphRAG"}) RETURN n;

// ทดสอบ APOC plugin
RETURN apoc.version();
```

ถ้าใช้งานได้ทั้งคู่แสดงว่าพร้อม

### 5.3 Chroma

Chroma ไม่มี UI built-in ทดสอบด้วย curl:

```bash
# ตรวจสอบ heartbeat
curl http://localhost:8000/api/v2/heartbeat

# สร้าง tenant และ database (ถ้าใช้ API v2)
curl -X POST http://localhost:8000/api/v2/tenants \
  -H "Authorization: Bearer YOUR_CHROMA_AUTH_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"name": "default_tenant"}'
```

> **เกี่ยวกับ Chroma API version:** Chroma ตั้งแต่ 0.5+ ใช้ API v2 ซึ่งมี tenant/database
> n8n node ของ Chroma จะจัดการให้อัตโนมัติเมื่อตั้งค่า credential

### 5.4 Ollama

```bash
# ทดสอบว่าตอบ
curl http://localhost:11434/api/tags
```

ตอนนี้ยังไม่มี model จะดาวน์โหลดในหัวข้อต่อไป

### 5.5 PostgreSQL

ปกติไม่ต้องยุ่ง n8n ใช้เอง แต่ถ้าจะเข้าไปดู:

```bash
docker compose exec postgres psql -U n8n -d n8n -c "\dt"
```

---

## 6. โหลด LLM และ Embedding Model ลง Ollama

ต้องโหลด 2 model: ตัวสร้าง embedding และตัวสร้างคำตอบ (LLM)

```bash
# Embedding model (เล็ก เร็ว)
docker compose exec ollama ollama pull nomic-embed-text

# LLM ที่รองรับภาษาไทยและขนาดพอดี
docker compose exec ollama ollama pull llama3.1:8b

# ทางเลือก: model ที่ใหญ่ขึ้น คุณภาพดีกว่า (ต้อง RAM/VRAM เยอะ)
# docker compose exec ollama ollama pull qwen2.5:14b
# docker compose exec ollama ollama pull gemma2:9b

# ดู model ที่มี
docker compose exec ollama ollama list
```

ทดสอบ embedding:
```bash
curl http://localhost:11434/api/embeddings \
  -d '{"model": "nomic-embed-text", "prompt": "สวัสดีครับ"}'
```

ทดสอบ LLM:
```bash
curl http://localhost:11434/api/generate \
  -d '{"model": "llama3.1:8b", "prompt": "สวัสดี ตอบเป็นภาษาไทย", "stream": false}'
```

> **หมายเหตุภาษาไทย:** llama3.1 ตอบไทยได้พอใช้ แต่สำหรับงานคุณภาพสูงในไทยพิจารณา
> `qwen2.5` (ทำไทยได้ดี) หรือใช้ model เฉพาะไทยเช่น `scb10x/typhoon` (ต้องดู Modelfile)

---

## 7. สร้าง RAG Workflow ใน n8n

n8n มี node ตระกูล LangChain ที่ทำให้สร้าง RAG ได้เร็วมาก จะแบ่งเป็น 2 workflow

### 7.1 Workflow A: Document Ingestion

**โครงสร้าง node ที่ต้องเรียงต่อกัน:**

```
[Manual Trigger / Schedule]
    ↓
[Read Files (Read/Write Files from Disk)]   ← อ่านจาก /data/shared
    ↓
[Default Data Loader]                        ← parse PDF/Word/Text
    ↓
[Recursive Character Text Splitter]          ← chunk size 1000, overlap 200
    ↓
[Embeddings Ollama]                          ← model: nomic-embed-text
    ↓
[Vector Store Chroma - Insert]               ← collection: org_docs
```

**ตั้งค่าหลัก ๆ:**

- **Read/Write Files:** ตั้ง path = `/data/shared/*.pdf`
- **Embeddings Ollama credential:**
  - Base URL: `http://ollama:11434` (ใช้ชื่อ service ใน docker network ไม่ใช่ localhost)
  - Model: `nomic-embed-text`
- **Chroma credential:**
  - Base URL: `http://chroma:8000`
  - API Key (Authorization header): `Bearer <CHROMA_AUTH_TOKEN>`
  - Collection: `org_docs`

> **สำคัญ:** ภายใน docker network ใช้ชื่อ service (`ollama`, `chroma`, `neo4j`) เป็น hostname
> ไม่ใช่ `localhost` เพราะ `localhost` ใน container n8n จะหมายถึงตัว container เอง

### 7.2 Workflow B: Q&A กับเอกสาร

**โครงสร้าง:**

```
[Webhook / Chat Trigger]
    ↓
[AI Agent]
    ├─ Chat Model: Ollama Chat Model (llama3.1:8b)
    ├─ Memory: Window Buffer Memory
    └─ Tool: Vector Store Tool
            └─ Vector Store: Chroma (collection: org_docs)
                └─ Embeddings: Ollama (nomic-embed-text)
    ↓
[Respond to Webhook]
```

ตัว AI Agent จะตัดสินใจเองว่าจะเรียก vector store เมื่อไหร่ ส่งกลับคำตอบพร้อมอ้างอิง

### 7.3 เพิ่ม GraphRAG ด้วย Neo4j

วิธีที่นิยม 2 แบบ:

**(ก) สกัด entity ตอน ingest แล้วเก็บลง Neo4j**

ใน Workflow A เพิ่ม branch ขนานหลัง text splitter:

```
[Text Splitter]
    ├──→ [Embeddings] → [Chroma Insert]
    └──→ [LLM Chain: Extract Entities & Relations]
            ↓
         [HTTP Request → Neo4j Cypher]
```

ใน LLM Chain ใช้ prompt เช่น:
```
จากข้อความต่อไปนี้ ให้สกัด entity (บุคคล, องค์กร, โครงการ, สถานที่)
และความสัมพันธ์ ตอบกลับเป็น JSON ตามรูปแบบ:
{
  "entities": [{"id": "e1", "type": "Person", "name": "..."}],
  "relations": [{"source": "e1", "target": "e2", "type": "WORKS_AT"}]
}

ข้อความ: {{ $json.text }}
```

แล้วใช้ HTTP Request node ยิง Cypher ไป Neo4j:
```
POST http://neo4j:7474/db/neo4j/tx/commit
Authorization: Basic <base64(neo4j:password)>
Body:
{
  "statements": [{
    "statement": "MERGE (a {id:$source}) MERGE (b {id:$target}) MERGE (a)-[:RELATES]->(b)",
    "parameters": { "source": "...", "target": "..." }
  }]
}
```

**(ข) Query graph ตอนตอบคำถาม**

ใน Workflow B เพิ่ม Tool ที่ 2 ให้ AI Agent:

```
Tool: "Knowledge Graph Query"
Description: "Use this when user asks about relationships between entities"
Action: HTTP Request → Neo4j → Cypher query
```

LLM จะเลือกเครื่องมือเองว่าคำถามไหนใช้ vector ไหนใช้ graph

### 7.4 ตัวอย่าง Cypher schema เริ่มต้น

รันใน Neo4j Browser ครั้งเดียว:

```cypher
// constraint ป้องกัน entity ซ้ำ
CREATE CONSTRAINT entity_id IF NOT EXISTS
FOR (e:Entity) REQUIRE e.id IS UNIQUE;

// index สำหรับค้นชื่อเร็วขึ้น
CREATE INDEX entity_name IF NOT EXISTS
FOR (e:Entity) ON (e.name);

// (ทางเลือก) vector index ใน Neo4j 5.11+ ทำให้ทำ vector search ใน graph ได้เลย
CREATE VECTOR INDEX entity_embedding IF NOT EXISTS
FOR (e:Entity) ON (e.embedding)
OPTIONS {indexConfig: {
  `vector.dimensions`: 768,
  `vector.similarity_function`: 'cosine'
}};
```

---

## 8. ตรวจสอบระบบและการดูแลรักษา

### 8.1 ดู log

```bash
docker compose logs -f --tail=100 n8n
docker compose logs -f --tail=100 chroma
docker compose logs -f --tail=100 neo4j
```

### 8.2 Backup ข้อมูล

```bash
# Backup ทุก volume
docker run --rm \
  -v rag-stack_postgres_data:/data \
  -v $(pwd)/backups:/backup \
  alpine tar czf /backup/postgres-$(date +%F).tar.gz -C /data .

docker run --rm \
  -v rag-stack_chroma_data:/data \
  -v $(pwd)/backups:/backup \
  alpine tar czf /backup/chroma-$(date +%F).tar.gz -C /data .

docker run --rm \
  -v rag-stack_neo4j_data:/data \
  -v $(pwd)/backups:/backup \
  alpine tar czf /backup/neo4j-$(date +%F).tar.gz -C /data .

docker run --rm \
  -v rag-stack_n8n_data:/data \
  -v $(pwd)/backups:/backup \
  alpine tar czf /backup/n8n-$(date +%F).tar.gz -C /data .
```

ทำเป็น cron job รายวัน

### 8.3 อัปเดต image

```bash
docker compose pull
docker compose up -d
```

n8n จะ auto-migrate database schema เอง

### 8.4 ดู resource usage

```bash
docker stats
```

ถ้า Neo4j กิน RAM มาก ปรับ `NEO4J_server_memory_heap_max__size` ใน compose

---

## 9. การ scale และ harden สำหรับ production

เมื่อเริ่มขึ้น production ภายในองค์กร แนะนำ:

**ความปลอดภัย**
- เปลี่ยน `N8N_PROTOCOL=https` และวาง reverse proxy (Caddy / nginx / Traefik) ทำ TLS
- ตั้ง `N8N_SECURE_COOKIE=true`
- จำกัดการเข้าถึง port 7474/7687/8000/11434 ด้วย firewall — เปิดเฉพาะ port ของ n8n (5678) ออกข้างนอก
- ใช้ Docker secrets แทน .env file สำหรับรหัสผ่านสำคัญ
- เปิด Audit log ของ Neo4j

**ประสิทธิภาพ**
- ถ้าเอกสารมาก แยก Chroma ไป server เดี่ยว มี SSD เร็ว
- ใช้ n8n queue mode (ต้องมี Redis เพิ่ม) เมื่อ workflow เยอะ
- Ollama ถ้ามี GPU จะเร็วขึ้น 10-20 เท่า

**การ monitor**
- เพิ่ม Prometheus + Grafana
- n8n มี metrics endpoint (เปิดด้วย `N8N_METRICS=true`)
- Neo4j มี metrics endpoint built-in

**การ collaborate**
- ใช้ n8n source control (Git integration) เก็บ workflow เป็นโค้ด
- แยก environment dev / staging / prod ด้วย compose project name ต่างกัน

---

## ตัวช่วยเพิ่มเติม

- เอกสาร n8n: https://docs.n8n.io
- เอกสาร Chroma: https://docs.trychroma.com
- เอกสาร Neo4j: https://neo4j.com/docs
- เอกสาร Ollama: https://github.com/ollama/ollama
- ตัวอย่าง n8n RAG templates: https://n8n.io/workflows (ค้นคำว่า "RAG" หรือ "vector store")
- Neo4j GraphRAG patterns: https://neo4j.com/labs/genai-ecosystem/

---

**คำแนะนำเชิง roadmap:**

1. ขั้นแรก ทำ Chroma-only RAG ให้ใช้งานได้ก่อน (Workflow A + B แบบ vector อย่างเดียว)
2. เมื่อเริ่มมีเอกสารและคำถามจริง สังเกตว่าคำถามไหน vector ตอบได้ไม่ดี
3. ค่อยเพิ่ม Neo4j เข้ามาเฉพาะกรณีที่ต้องการ "ความสัมพันธ์ที่ชัดเจน"
4. สุดท้าย ลงทุนกับการประเมินคุณภาพ (RAG evaluation) ด้วย dataset คำถาม-คำตอบจริงขององค์กร
