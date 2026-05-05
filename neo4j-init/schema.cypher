// =====================================================================
// Neo4j Schema Initialization
// รันใน Neo4j Browser (http://localhost:7474) ครั้งเดียวหลังเริ่มระบบ
// =====================================================================

// --- Constraints (กันข้อมูลซ้ำ) ---
CREATE CONSTRAINT document_id_unique IF NOT EXISTS
FOR (d:Document) REQUIRE d.document_id IS UNIQUE;

CREATE CONSTRAINT entity_key_unique IF NOT EXISTS
FOR (e:Entity) REQUIRE e.key IS UNIQUE;

// --- Indexes (เร่งความเร็ว) ---
CREATE INDEX document_url IF NOT EXISTS
FOR (d:Document) ON (d.url);

CREATE INDEX document_category IF NOT EXISTS
FOR (d:Document) ON (d.category);

CREATE INDEX entity_name IF NOT EXISTS
FOR (e:Entity) ON (e.name);

CREATE INDEX entity_type IF NOT EXISTS
FOR (e:Entity) ON (e.type);

// Full-text index ค้นหาด้วยข้อความได้
CREATE FULLTEXT INDEX entity_search IF NOT EXISTS
FOR (e:Entity) ON EACH [e.name];

CREATE FULLTEXT INDEX document_search IF NOT EXISTS
FOR (d:Document) ON EACH [d.title, d.summary];

// =====================================================================
// Schema Reference (ไม่ต้องรัน — แค่อ้างอิง)
// =====================================================================
//
// Nodes:
//   (:Document {
//     document_id: UUID,         // ตรงกับ metadata.document_id ใน Chroma
//     url: String,
//     title: String,
//     category: String,          // policy, manual, news, ...
//     summary: String,
//     language: String,
//     ingested_at: DateTime
//   })
//
//   (:Entity {
//     key: String,               // unique key = lower(type) + ":" + lower(name)
//     name: String,
//     type: String               // Person, Organization, Project, Location, Concept, ...
//   })
//
// Relationships:
//   (:Document)-[:CONTAINS]->(:Entity)
//   (:Entity)-[:RELATED_TO {type: String, source_doc: UUID}]->(:Entity)
//
// =====================================================================
