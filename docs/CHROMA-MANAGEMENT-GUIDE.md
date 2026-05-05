# 📚 คู่มือจัดการ Chroma DB

**RAG Stack v2 - YRU Knowledge Base**

---

## สารบัญ

1. [ภาพรวม Chroma DB](#1-ภาพรวม-chroma-db)
2. [โครงสร้างข้อมูล](#2-โครงสร้างข้อมูล)
3. [การเชื่อมต่อ](#3-การเชื่อมต่อ)
4. [Authentication](#4-authentication)
5. [API Endpoints (v2)](#5-api-endpoints-v2)
6. [การใช้งานพื้นฐาน (CRUD)](#6-การใช้งานพื้นฐาน-crud)
7. [Vector Search](#7-vector-search)
8. [Maintenance & Monitoring](#8-maintenance--monitoring)
9. [Backup & Recovery](#9-backup--recovery)
10. [Troubleshooting](#10-troubleshooting)
11. [Code Examples](#11-code-examples)

---

## 1. ภาพรวม Chroma DB

### Chroma คืออะไร

Chroma เป็น open-source vector database สำหรับเก็บและค้นหา embedding vectors ใช้สำหรับ:
- Semantic search (ค้นหาเชิงความหมาย)
- RAG (Retrieval-Augmented Generation)
- Recommendation systems

### Chroma ในระบบของเรา

```
┌────────────────────────────────────────────────────────┐
│                   YRU RAG Stack                         │
├────────────────────────────────────────────────────────┤
│                                                          │
│   Web pages ──> Tika ──> Clean ──> AI Classify          │
│                                          │              │
│                                          ▼              │
│                          ┌──────────────────────┐        │
│   Embedding Server ◄───  │  Chunks (text)       │        │
│   (MiniLM-L12-v2)        └──────────────────────┘        │
│           │                                              │
│           ▼                                              │
│      [Vectors]                                           │
│           │                                              │
│           ▼                                              │
│   ┌──────────────────────────┐                           │
│   │       Chroma DB          │                           │
│   │  (org_docs collection)   │                           │
│   │  - 384 dim vectors       │                           │
│   │  - documents (text)      │                           │
│   │  - metadata (url/title)  │                           │
│   └──────────────────────────┘                           │
│           │                                              │
│           ▼                                              │
│      Chat Agent (D3) → Query                            │
│                                                          │
└────────────────────────────────────────────────────────┘
```

### Container Information

| Property | Value |
|---|---|
| Image | `chromadb/chroma:latest` |
| Container Name | `rag-chroma` |
| Port (Host) | `8000` |
| Port (Container) | `8000` |
| Network | `rag-network` |
| Persist Dir | `/chroma/chroma` |
| Volume | `chroma_data` |
| Auth | Token-based |
| API Version | v2 |

---

## 2. โครงสร้างข้อมูล

### Hierarchy

```
Chroma Server
├── Tenant (default_tenant)
│   └── Database (default_database)
│       └── Collection (org_docs)
│           ├── Records (chunks ของเอกสาร)
│           │   ├── id (string, unique)
│           │   ├── document (text content)
│           │   ├── embedding (vector 384 dims)
│           │   └── metadata (JSON object)
```

### Collection: `org_docs`

#### Configuration
- **Dimension:** 384 (จาก MiniLM-L12-v2)
- **Distance Metric:** L2 (Euclidean)
- **HNSW Index:**
  - ef_construction: 100
  - ef_search: 100
  - max_neighbors: 16

#### Schema ของ Records

```typescript
{
  id: string,              // เช่น "abc-uuid_chunk_0"
  document: string,        // เนื้อหา chunk (text)
  embedding: number[],     // vector 384 ตัว
  metadata: {
    document_id: string,   // UUID เอกสาร
    chunk_index: int,      // ลำดับ chunk ในเอกสาร (0, 1, 2, ...)
    url: string,           // URL ต้นทาง
    title: string,         // หัวข้อเอกสาร (จาก AI classify)
    category: string,      // policy/news/announcement/etc.
    language: string,      // th/en/mixed
    domain: string,        // เช่น "yru.ac.th"
    ingested_at: string    // ISO 8601 datetime
  }
}
```

#### ID Pattern

```
{document_id}_chunk_{chunk_index}

ตัวอย่าง:
- dd3ee8a6-4634-487c-9b87-b38bd329d3d7_chunk_0
- dd3ee8a6-4634-487c-9b87-b38bd329d3d7_chunk_1
- dd3ee8a6-4634-487c-9b87-b38bd329d3d7_chunk_2
```

---

## 3. การเชื่อมต่อ

### URL Patterns

| ใช้จากไหน | URL |
|---|---|
| Browser (host) | `http://localhost:8000` |
| Docker container ใน rag-network | `http://chroma:8000` |
| ภายนอกเครื่อง | `http://<HOST_IP>:8000` |

### Base Path ของ API v2

```
http://localhost:8000/api/v2/tenants/{tenant}/databases/{database}
```

โดย:
- `tenant` = `default_tenant`
- `database` = `default_database`

### Auth Header

ทุก request (ยกเว้น `/heartbeat`) ต้องมี:

```http
Authorization: Bearer chroma_token_2026_rag_stack
```

---

## 4. Authentication

### Configuration ใน docker-compose

```yaml
environment:
  - CHROMA_SERVER_AUTHN_PROVIDER=chromadb.auth.token_authn.TokenAuthenticationServerProvider
  - CHROMA_SERVER_AUTHN_CREDENTIALS=${CHROMA_AUTH_TOKEN}
  - CHROMA_AUTH_TOKEN_TRANSPORT_HEADER=Authorization
```

### Token ใน .env

```
CHROMA_AUTH_TOKEN=chroma_token_2026_rag_stack
```

### Production Recommendations

1. **Random token ความยาว ≥32 chars**
   ```powershell
   # PowerShell generate random token
   -join ((48..57) + (65..90) + (97..122) | Get-Random -Count 48 | %% {[char]$_})
   ```

2. **เก็บใน .env (ไม่ commit Git)**
   ```
   # .gitignore
   .env
   ```

3. **Rotate token เป็นระยะ**
   - แก้ `.env`
   - `docker compose restart chroma`
   - แก้ token ใน n8n workflow code

---

## 5. API Endpoints (v2)

### Server-level

| Method | Endpoint | Description | Auth |
|---|---|---|---|
| GET | `/api/v2/heartbeat` | Server alive check | ❌ |
| GET | `/api/v2/version` | Server version | ❌ |
| GET | `/api/v2/healthcheck` | Health status | ❌ |

### Tenant & Database

| Method | Endpoint | Description |
|---|---|---|
| POST | `/api/v2/tenants` | Create tenant |
| GET | `/api/v2/tenants/{tenant}` | Get tenant info |
| POST | `/api/v2/tenants/{tenant}/databases` | Create database |
| GET | `/api/v2/tenants/{tenant}/databases` | List databases |

### Collections

| Method | Endpoint | Description |
|---|---|---|
| GET | `.../collections` | List collections |
| POST | `.../collections` | Create collection |
| GET | `.../collections/{name_or_id}` | Get collection |
| PUT | `.../collections/{id}` | Update collection |
| DELETE | `.../collections/{name_or_id}` | Delete collection |

### Records (ภายใน collection)

| Method | Endpoint | Description |
|---|---|---|
| POST | `.../collections/{id}/add` | Add records |
| POST | `.../collections/{id}/upsert` | Upsert records |
| POST | `.../collections/{id}/update` | Update records |
| POST | `.../collections/{id}/get` | Get records (filter/peek) |
| POST | `.../collections/{id}/query` | Vector search |
| POST | `.../collections/{id}/delete` | Delete records |
| GET | `.../collections/{id}/count` | Count records |

---

## 6. การใช้งานพื้นฐาน (CRUD)

### 6.1 Health Check

```bash
curl http://localhost:8000/api/v2/heartbeat
```

Response:
```json
{"nanosecond heartbeat": 1777904953723142882}
```

### 6.2 List Collections

```bash
curl -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections
```

Response:
```json
[
  {
    "id": "2e734c83-7780-4bce-860c-4530c1e94b18",
    "name": "org_docs",
    "dimension": 384,
    "tenant": "default_tenant",
    "database": "default_database"
  }
]
```

### 6.3 Get Collection by Name

```bash
curl -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections/org_docs
```

### 6.4 Create Collection

```bash
curl -X POST \
  -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  -H "Content-Type: application/json" \
  -d '{"name":"new_collection"}' \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections
```

### 6.5 Count Records

```bash
curl -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections/org_docs/count
```

Response: `42`

### 6.6 Get Records (Peek)

```bash
curl -X POST \
  -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  -H "Content-Type: application/json" \
  -d '{
    "limit": 10,
    "include": ["documents", "metadatas"]
  }' \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections/{COLLECTION_ID}/get
```

### 6.7 Get with Filter

```bash
curl -X POST \
  -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  -H "Content-Type: application/json" \
  -d '{
    "where": {"category": "announcement"},
    "limit": 5,
    "include": ["documents", "metadatas"]
  }' \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections/{COLLECTION_ID}/get
```

### 6.8 Add Records

```bash
curl -X POST \
  -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  -H "Content-Type: application/json" \
  -d '{
    "ids": ["doc1_chunk_0", "doc1_chunk_1"],
    "embeddings": [[0.1, 0.2, ...], [0.3, 0.4, ...]],
    "documents": ["text 1", "text 2"],
    "metadatas": [{"url":"..."}, {"url":"..."}]
  }' \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections/{COLLECTION_ID}/add
```

### 6.9 Upsert (Insert or Update)

```bash
# เหมือน /add แต่ถ้า id มีอยู่แล้ว → update
POST .../collections/{ID}/upsert
```

### 6.10 Delete Records

```bash
# ลบทีละ id
curl -X POST \
  -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  -H "Content-Type: application/json" \
  -d '{"ids": ["doc1_chunk_0"]}' \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections/{COLLECTION_ID}/delete

# ลบโดย filter metadata
curl -X POST \
  -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  -H "Content-Type: application/json" \
  -d '{"where": {"document_id": "abc-123"}}' \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections/{COLLECTION_ID}/delete
```

### 6.11 Delete Collection

```bash
curl -X DELETE \
  -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections/org_docs
```

---

## 7. Vector Search

### 7.1 Query โดย Embedding

```bash
curl -X POST \
  -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  -H "Content-Type: application/json" \
  -d '{
    "query_embeddings": [[0.1, 0.2, ...]],
    "n_results": 5,
    "include": ["documents", "metadatas", "distances"]
  }' \
  http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database/collections/{COLLECTION_ID}/query
```

Response:
```json
{
  "ids": [["chunk1", "chunk2", "chunk3", "chunk4", "chunk5"]],
  "documents": [["text 1", "text 2", "..."]],
  "metadatas": [[{...}, {...}, "..."]],
  "distances": [[0.12, 0.18, 0.25, 0.31, 0.45]]
}
```

### 7.2 Query with Metadata Filter

```bash
{
  "query_embeddings": [[...]],
  "n_results": 5,
  "where": {
    "category": "announcement",
    "language": "th"
  },
  "include": ["documents", "metadatas", "distances"]
}
```

### 7.3 Similarity Calculation

Chroma คืน **distance** (L2):
```
similarity = 1 - distance
```

- distance = 0 → identical (perfect match)
- distance > 1 → very different
- ใน metadata หรือ search results ให้แสดง similarity = 1 - distance

### 7.4 Workflow ของ Vector Search

```
User Query
    │
    ▼
[Embedding Server]  ← MiniLM-L12-v2
    │
    ▼  vector (384 dims)
[Chroma /query]
    │
    ▼  top N records by distance
[Results]
    │
    ▼  format
[LLM Context]
```

---

## 8. Maintenance & Monitoring

### 8.1 ตรวจสถานะ Container

```bash
docker compose ps chroma
docker compose logs --tail=20 chroma
docker stats --no-stream rag-chroma
```

### 8.2 ดูขนาด Volume

```bash
docker exec rag-chroma du -sh /chroma/chroma
```

### 8.3 ตรวจ Disk Usage

```bash
docker system df -v | grep chroma
```

### 8.4 Restart Chroma (ไม่เสียข้อมูล)

```bash
docker compose restart chroma
```

### 8.5 Cleanup (ระวัง! เสียข้อมูลทั้งหมด)

```bash
docker compose stop chroma
docker compose rm -f chroma
docker volume rm v2_chroma_data
docker compose up -d chroma
```

### 8.6 Performance Monitoring

ใช้ `count` + เวลาที่ใช้ในการ query:

```powershell
$startTime = Get-Date
curl -X POST -H "Authorization: Bearer chroma_token_2026_rag_stack" `
  -H "Content-Type: application/json" `
  -d '{"query_embeddings":[[...]],"n_results":5}' `
  http://localhost:8000/api/v2/.../query
$elapsed = (Get-Date) - $startTime
Write-Host "Query time: $($elapsed.TotalMilliseconds) ms"
```

ค่าที่ควรได้:
- 10K records: < 50ms
- 100K records: < 200ms
- 1M records: < 1s

---

## 9. Backup & Recovery

### 9.1 Backup Volume

```bash
# สร้าง backup directory
mkdir -p backups

# Backup volume เป็น tar
docker run --rm \
  -v v2_chroma_data:/source:ro \
  -v ${PWD}/backups:/backup \
  alpine tar czf /backup/chroma-backup-$(date +%Y%m%d).tar.gz -C /source .
```

### 9.2 Restore Volume

```bash
# Stop Chroma
docker compose stop chroma

# Clear existing data
docker volume rm v2_chroma_data
docker volume create v2_chroma_data

# Restore from backup
docker run --rm \
  -v v2_chroma_data:/target \
  -v ${PWD}/backups:/backup \
  alpine sh -c "cd /target && tar xzf /backup/chroma-backup-20260504.tar.gz"

# Start
docker compose up -d chroma
```

### 9.3 Export Records as JSON

```python
# Python script - export-chroma.py
import requests
import json

base = "http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database"
headers = {"Authorization": "Bearer chroma_token_2026_rag_stack"}

# 1. Get collection ID
coll = requests.get(f"{base}/collections/org_docs", headers=headers).json()
coll_id = coll["id"]

# 2. Get all records (paginate if > 1000)
resp = requests.post(
    f"{base}/collections/{coll_id}/get",
    headers={**headers, "Content-Type": "application/json"},
    json={"limit": 10000, "include": ["documents", "metadatas", "embeddings"]}
).json()

# 3. Save to JSON
with open("chroma-export.json", "w", encoding="utf-8") as f:
    json.dump(resp, f, ensure_ascii=False, indent=2)

print(f"Exported {len(resp['ids'])} records")
```

### 9.4 Backup Strategy แนะนำ

| Frequency | Type | Retention |
|---|---|---|
| Daily | Volume tar.gz | 7 days |
| Weekly | Full volume + JSON export | 4 weeks |
| Monthly | Cold storage | 12 months |

---

## 10. Troubleshooting

### 10.1 Connection Refused

**อาการ:**
```
curl: (7) Failed to connect to localhost port 8000
```

**แก้ไข:**
```bash
# ตรวจ container
docker compose ps chroma

# ถ้าไม่ขึ้น
docker compose up -d chroma

# ดู log
docker compose logs --tail=50 chroma
```

### 10.2 401 Unauthorized

**อาการ:**
```json
{"error": "Unauthorized"}
```

**แก้ไข:**
1. ตรวจ token ใน `.env`:
   ```bash
   grep CHROMA_AUTH .env
   ```
2. ตรวจ env ใน container:
   ```bash
   docker exec rag-chroma env | grep AUTHN
   ```
3. ถ้าไม่ตรง — แก้ `.env` แล้ว:
   ```bash
   docker compose stop chroma
   docker compose rm -f chroma
   docker compose up -d chroma
   ```

### 10.3 Dimension Mismatch

**อาการ:**
```
Embedding dimension 768 does not match collection dimensionality 384
```

**สาเหตุ:** Embedding model เปลี่ยน (e.g., bge-m3 → MiniLM)

**แก้ไข:**
```bash
# ลบ collection เก่า
curl -X DELETE -H "Authorization: Bearer ..." \
  http://localhost:8000/api/v2/.../collections/org_docs

# Run workflow ใหม่ — collection จะถูกสร้างใหม่ด้วย dim ใหม่
```

### 10.4 ข้อมูลไม่หาย แม้ลบ collection

**สาเหตุ:** Chroma มี cache

**แก้ไข:**
```bash
docker compose restart chroma
```

### 10.5 Search ไม่เจอผลลัพธ์

**ตรวจ:**
1. Count > 0?
   ```bash
   curl -H "Authorization: Bearer ..." .../count
   ```
2. Embedding model ตรงกัน?
   - Insert ใช้ MiniLM (384 dim)
   - Query ก็ต้องใช้ MiniLM (384 dim)
3. Query embedding ถูก normalize?

### 10.6 Memory High

**ตรวจ:**
```bash
docker stats rag-chroma
```

**ถ้า > 80%:**
- เพิ่ม memory limit ใน docker-compose:
  ```yaml
  deploy:
    resources:
      limits:
        memory: 4G
  ```

---

## 11. Code Examples

### 11.1 PowerShell Helper Script

```powershell
# chroma-quick.ps1
$BASE = "http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database"
$TOKEN = "chroma_token_2026_rag_stack"
$HDR = @{ "Authorization" = "Bearer $TOKEN" }

# List collections
function List-Collections {
    Invoke-RestMethod -Uri "$BASE/collections" -Headers $HDR
}

# Count records
function Count-Records($collName) {
    $coll = Invoke-RestMethod -Uri "$BASE/collections/$collName" -Headers $HDR
    Invoke-RestMethod -Uri "$BASE/collections/$($coll.id)/count" -Headers $HDR
}

# Peek records
function Peek-Records($collName, $limit = 5) {
    $coll = Invoke-RestMethod -Uri "$BASE/collections/$collName" -Headers $HDR
    $body = @{ limit = $limit; include = @("documents", "metadatas") } | ConvertTo-Json
    Invoke-RestMethod -Uri "$BASE/collections/$($coll.id)/get" `
        -Method POST `
        -Headers ($HDR + @{ "Content-Type" = "application/json" }) `
        -Body $body
}

# Examples
List-Collections
Count-Records "org_docs"
Peek-Records "org_docs" 10
```

### 11.2 Python Client (chromadb-client)

```python
# pip install chromadb

import chromadb
from chromadb.config import Settings

client = chromadb.HttpClient(
    host="localhost",
    port=8000,
    headers={"Authorization": "Bearer chroma_token_2026_rag_stack"},
    tenant="default_tenant",
    database="default_database"
)

# List collections
collections = client.list_collections()
for c in collections:
    print(f"{c.name}: {c.count()} records")

# Get collection
coll = client.get_collection("org_docs")

# Search (ต้องมี embedding ก่อน)
import requests

def embed(text):
    r = requests.post(
        "http://localhost:8080/embed",
        json={"inputs": text, "normalize": True}
    )
    return r.json()[0]

query_embedding = embed("รับสมัครนักศึกษา")
results = coll.query(
    query_embeddings=[query_embedding],
    n_results=5,
    include=["documents", "metadatas", "distances"]
)

for i, doc in enumerate(results["documents"][0]):
    sim = 1 - results["distances"][0][i]
    meta = results["metadatas"][0][i]
    print(f"\n[{i+1}] Similarity: {sim:.3f}")
    print(f"    Title: {meta.get('title')}")
    print(f"    URL: {meta.get('url')}")
    print(f"    Text: {doc[:200]}...")
```

### 11.3 Node.js / n8n Code Node

```javascript
// ใช้ใน n8n Code node
const TOKEN = 'chroma_token_2026_rag_stack';
const BASE = 'http://chroma:8000/api/v2/tenants/default_tenant/databases/default_database';
const headers = {
  'Authorization': 'Bearer ' + TOKEN,
  'Content-Type': 'application/json'
};

// 1. Get collection
const coll = await this.helpers.httpRequest({
  method: 'GET',
  url: BASE + '/collections/org_docs',
  headers: headers,
  json: true
});

// 2. Search
const queryEmbedding = [/* 384 floats */];
const results = await this.helpers.httpRequest({
  method: 'POST',
  url: BASE + '/collections/' + coll.id + '/query',
  headers: headers,
  body: {
    query_embeddings: [queryEmbedding],
    n_results: 5,
    include: ['documents', 'metadatas', 'distances']
  },
  json: true
});

return [{ json: results }];
```

### 11.4 cURL Cheatsheet (PowerShell)

```powershell
$T = "Authorization: Bearer chroma_token_2026_rag_stack"
$B = "http://localhost:8000/api/v2/tenants/default_tenant/databases/default_database"

# Health
curl http://localhost:8000/api/v2/heartbeat

# List collections
curl -H $T $B/collections

# Get collection
curl -H $T $B/collections/org_docs

# Count
curl -H $T $B/collections/COLL_ID/count

# Peek
curl -X POST -H $T -H "Content-Type: application/json" `
  -d '{\"limit\":3,\"include\":[\"documents\",\"metadatas\"]}' `
  $B/collections/COLL_ID/get

# Filter
curl -X POST -H $T -H "Content-Type: application/json" `
  -d '{\"where\":{\"category\":\"announcement\"},\"limit\":5,\"include\":[\"documents\"]}' `
  $B/collections/COLL_ID/get

# Delete by metadata
curl -X POST -H $T -H "Content-Type: application/json" `
  -d '{\"where\":{\"document_id\":\"some-uuid\"}}' `
  $B/collections/COLL_ID/delete

# Delete collection
curl -X DELETE -H $T $B/collections/org_docs
```

---

## 12. Common Operations Quick Reference

### ตรวจสุขภาพระบบ
```bash
curl http://localhost:8000/api/v2/heartbeat
docker compose ps chroma
docker stats --no-stream rag-chroma
```

### ดูข้อมูลใน Chroma
```bash
# จำนวน records
curl -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  http://localhost:8000/api/v2/.../collections/org_docs/count

# Sample records
curl -X POST -H "Authorization: Bearer chroma_token_2026_rag_stack" \
  -H "Content-Type: application/json" \
  -d '{"limit":5,"include":["documents","metadatas"]}' \
  http://localhost:8000/api/v2/.../collections/COLL_ID/get
```

### Reset / Cleanup
```bash
# ลบ collection (เก็บ Chroma ไว้)
curl -X DELETE -H "Authorization: Bearer ..." \
  http://localhost:8000/api/v2/.../collections/org_docs

# Reset ทั้งหมด (เสียข้อมูล!)
docker compose stop chroma
docker volume rm v2_chroma_data
docker compose up -d chroma
```

### Filter by Metadata

| Operator | Example |
|---|---|
| Equality | `{"category": "news"}` |
| `$ne` (not equal) | `{"category": {"$ne": "other"}}` |
| `$in` | `{"language": {"$in": ["th", "en"]}}` |
| `$gt`, `$lt` | `{"chunk_index": {"$gt": 0}}` |
| `$and` | `{"$and": [{"category":"news"}, {"language":"th"}]}` |
| `$or` | `{"$or": [{"category":"news"}, {"category":"announcement"}]}` |

### Document Filter (Full Text)

```json
{
  "where_document": {
    "$contains": "นักศึกษา"
  }
}
```

---

## 13. Best Practices

### 13.1 Insert Records
- ✅ ใช้ `upsert` แทน `add` (กัน duplicate)
- ✅ Batch insert (100-1000 records ต่อครั้ง)
- ✅ Normalize embeddings ก่อนส่ง
- ✅ ID structure: `{document_id}_chunk_{index}`

### 13.2 Query
- ✅ ใช้ `n_results` ≤ 20 (มากเกินช้า)
- ✅ ใช้ metadata filter เพื่อลด search space
- ✅ Cache queries ที่ใช้บ่อย
- ❌ อย่า query โดยไม่ระบุ embedding (ต้องใส่ `query_embeddings`)

### 13.3 Maintenance
- ✅ Backup ทุกวัน
- ✅ Monitor memory (alert > 80%)
- ✅ Reindex ปีละครั้งถ้า dataset โต
- ✅ Document ทุก schema change

### 13.4 Security
- ✅ Token ≥32 chars random
- ✅ Bind port 127.0.0.1 ใน production
- ✅ Reverse proxy + HTTPS (production)
- ✅ Rotate token ทุก 6 เดือน
- ❌ อย่า commit token ใน Git
- ❌ อย่า expose port 8000 ภายนอก

---

## 14. References

### เอกสารอ้างอิง
- Official: https://docs.trychroma.com/
- API Reference: https://docs.trychroma.com/reference
- GitHub: https://github.com/chroma-core/chroma

### YRU RAG Stack
- docker-compose.yml: `D:\work\YRU-AI-SPACE\project-n8n\rag-stack\v2\`
- .env: เก็บ secrets
- n8n workflows: D1 (crawler), D2 (ingestion), D3 (chat agent)

### Embedding Model
- Current: `sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2`
- Dimension: 384
- Context: 128 tokens
- Languages: Multilingual (รวมไทย)

---

**Last Updated:** 2026-05-04
**Maintainer:** Computer Technical Officer, สำนักวิทยบริการและเทคโนโลยีสารสนเทศ (สวท.)
**Version:** 1.0
