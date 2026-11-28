# ER 다이어그램 (ERD)

> **오픈소스 웹 GIS 도로 형상 정비 플랫폼**
> 이 문서의 ERD는 [`sql/01_schema.sql`](../sql/01_schema.sql)의 **실제 DDL과 1:1로 일치**합니다.
> (기준 커밋 `9f4d9b7` — "Simplify workflow status to 3 steps…")

| 항목 | 내용 |
| --- | --- |
| 문서명 | ER 다이어그램 및 데이터 모델 명세 |
| 버전 | v1.0 |
| 작성일 | 2026-11-28 |
| DB | PostgreSQL 17 + PostGIS 3.7 (`gis_db`) |
| 대상 테이블 | `road_segments`, `road_edit_history` (2개) |
| 관련 문서 | [요구사항 명세서](SPEC.md) · [유스케이스 명세서](USE_CASE.md) |

---

## 1. 모델링 원칙

이 스키마는 세 가지 결정 위에 서 있습니다. 각 결정은 업무 현장의 제약에서 나왔습니다.

| 결정 | 내용 | 이유 |
| --- | --- | --- |
| **선이 아니라 면** | 도로 객체를 `LineString`이 아니라 `GEOMETRY(MultiPolygon, 4326)`으로 저장 | 정비 대상은 "도로 중심선"이 아니라 **도로의 경계면**이다. 선은 폭이 없어 배경지도와 어긋났는지, 이웃 필지와 겹쳤는지, 면적이 얼마나 달라졌는지 판단할 수 없다. 면이어야 `ST_Area`·`ST_Overlaps`로 검수 근거를 계산할 수 있다. |
| **MultiPolygon** | 한 행이 여러 면을 가질 수 있다 | 중앙분리대·지하차도처럼 **한 구간이 여러 면으로 끊기는 경우**를 하나의 객체로 관리한다. 샘플 데이터의 `충정로`가 두 면짜리 예다. |
| **3단계 상태** | `TODO` / `IN_PROGRESS` / `DONE` | 검수 대기·승인·반려를 상태로 두면 상태 기계가 복잡해지고 아무도 갱신하지 않는 상태가 생긴다. 검수는 `DONE` 건에 대한 **사람의 판단 절차**로 두고, 시스템에는 3단계만 남긴다. |
| **전체 스냅샷 이력** | 변경마다 `before_geom`/`after_geom`을 통째로 저장 | 델타(변경분) 저장은 복원·비교 로직이 복잡하고 한 번 틀리면 연쇄적으로 어긋난다. 스냅샷은 저장 공간을 더 쓰지만 **검수와 되돌리기가 단순**하다. |

---

## 2. ER 다이어그램

```mermaid
erDiagram
    road_segments ||--o{ road_edit_history : "1개 구간에 여러 이력 (ON DELETE CASCADE)"

    road_segments {
        bigserial id PK "구간 고유번호"
        varchar road_name "도로명, NOT NULL (예: 통일로)"
        varchar district_name "행정구역 시·구, NOT NULL (예: 서울특별시 서대문구)"
        varchar assigned_worker "담당 작업자, NULL 허용 (미배정)"
        varchar status "TODO / IN_PROGRESS / DONE, 기본 TODO"
        geometry geom "MultiPolygon, SRID 4326, NOT NULL"
        bigint version "낙관적 락용 수정 횟수, 기본 0"
        timestamp created_at "등록 시각, 기본 now()"
        timestamp updated_at "마지막 수정 시각, 기본 now()"
    }

    road_edit_history {
        bigserial id PK "이력 고유번호"
        bigint road_segment_id FK "road_segments.id, NOT NULL, ON DELETE CASCADE"
        varchar editor_name "수정한 작업자, NOT NULL"
        geometry before_geom "수정 전 형상, NULL 허용 (최초 등록이면 NULL)"
        geometry after_geom "수정 후 형상"
        varchar action_type "SHAPE_EDIT / STATUS_CHANGE / REVIEW, NOT NULL"
        text note "메모 (선택)"
        timestamp created_at "기록 시각, 기본 now()"
    }
```

**관계 요약**

| 관계 | 카디널리티 | 설명 |
| --- | --- | --- |
| `road_segments` → `road_edit_history` | **1 : N** (0..N) | 한 구간은 이력이 없을 수도 있고(아직 수정 전), 여러 건일 수 있다. |
| 참조 동작 | `ON DELETE CASCADE` | 구간이 삭제되면 그 이력도 함께 삭제된다(고아 행 방지). **정상 운영에서는 구간을 삭제하지 않는다** — 이력이 검수 근거이기 때문. |

---

## 3. 테이블 상세

### 3.1 `road_segments` — 정비 대상 도로 구간

> 한 행 = 한 도로 구간(면). 업무의 중심 테이블.

| # | 컬럼 | 타입 | NULL | 기본값 | 제약 | 설명 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `id` | `BIGSERIAL` | NO | 시퀀스 | **PK** | 구간 고유번호 |
| 2 | `road_name` | `VARCHAR(200)` | NO | — | | 도로명 (예: `통일로`, `독립문로`) |
| 3 | `district_name` | `VARCHAR(100)` | NO | — | | 행정구역. **시·구 단위** (`서울특별시 서대문구`). 동 단위로 나누지 않음 |
| 4 | `assigned_worker` | `VARCHAR(100)` | YES | NULL | | 담당 작업자 이름. NULL이면 미배정 |
| 5 | `status` | `VARCHAR(20)` | NO | `'TODO'` | `ck_road_segments_status`: `IN ('TODO','IN_PROGRESS','DONE')` | 작업 상태 |
| 6 | `geom` | `GEOMETRY(MultiPolygon, 4326)` | NO | — | 컬럼 타입이 타입·SRID를 강제 | 도로 경계면 (WGS84 경위도) |
| 7 | `version` | `BIGINT` | NO | `0` | | 수정 횟수. 낙관적 락 비교값 |
| 8 | `created_at` | `TIMESTAMP` | NO | `now()` | | 등록 시각 |
| 9 | `updated_at` | `TIMESTAMP` | NO | `now()` | | 마지막 수정 시각 (애플리케이션이 갱신) |

**제약 이름과 의미**

| 제약 | 정의 | 막는 것 |
| --- | --- | --- |
| `road_segments_pkey` | `PRIMARY KEY (id)` | 중복 구간 번호 |
| `ck_road_segments_status` | `CHECK (status IN ('TODO','IN_PROGRESS','DONE'))` | 오타·엉뚱한 상태 값(`REVIEWING`, `DONE ` 등)이 들어오는 것 |

**설계 메모**
- `assigned_worker`는 Step 1~2에서 **이름 문자열**입니다. Step 3에서 로그인·권한을 붙일 때 `users(id)`를 참조하는 `assigned_worker_id`로 정규화할 예정입니다(9장).
- `updated_at`은 트리거가 아니라 **애플리케이션의 UPDATE 문**에서 `now()`로 갱신합니다. 트리거를 두지 않은 이유는 변경 경로를 SQL 한 곳으로 모아 동작을 읽기 쉽게 하기 위해서입니다.
- `geom`에 `NOT NULL`이 걸려 있어 **면 없는 구간은 존재할 수 없습니다**.

### 3.2 `road_edit_history` — 형상 수정 이력 (Before / After)

> 한 행 = 한 번의 변경. "누가, 언제, 무엇을, 어떻게 바꿨는지"를 남기는 **검수 근거 테이블**.

| # | 컬럼 | 타입 | NULL | 기본값 | 제약 | 설명 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `id` | `BIGSERIAL` | NO | 시퀀스 | **PK** | 이력 고유번호 |
| 2 | `road_segment_id` | `BIGINT` | NO | — | **FK** → `road_segments(id)` `ON DELETE CASCADE` | 어떤 구간의 이력인지 |
| 3 | `editor_name` | `VARCHAR(100)` | NO | — | | 수정한 작업자 이름 |
| 4 | `before_geom` | `GEOMETRY(MultiPolygon, 4326)` | YES | NULL | | **수정 전** 형상. 최초 등록이면 NULL |
| 5 | `after_geom` | `GEOMETRY(MultiPolygon, 4326)` | YES | NULL | | **수정 후** 형상 |
| 6 | `action_type` | `VARCHAR(20)` | NO | — | `ck_road_edit_history_action`: `IN ('SHAPE_EDIT','STATUS_CHANGE','REVIEW')` | 변경 종류 |
| 7 | `note` | `TEXT` | YES | NULL | | 메모 (예: "배경지도 대조 후 도로 남쪽 경계를 약 4m 넓힘") |
| 8 | `created_at` | `TIMESTAMP` | NO | `now()` | | 기록 시각 |

**`action_type` 값의 의미**

| 값 | 언제 기록되는가 | `before_geom` / `after_geom` |
| --- | --- | --- |
| `SHAPE_EDIT` | 형상 수정(꼭짓점 이동), 면 분할 | 서로 다른 두 형상 |
| `STATUS_CHANGE` | `TODO → IN_PROGRESS → DONE`, 재작업 지시 | **같은 형상**(형상 변경 없음)을 양쪽에 넣어 명시 |
| `REVIEW` | 검수자가 `DONE` 건을 확인하고 판정 | 같은 형상 + `note`에 판정 내용 |

**설계 메모**
- `after_geom`은 DDL상 NULL을 허용하지만, **현재 애플리케이션은 모든 이력에 값을 채웁니다.** `before_geom`만 "최초 등록"을 위해 NULL을 허용합니다. (`after_geom`까지 NOT NULL로 조이려면 기존 경로를 먼저 확인해야 하므로 Step 2에서 함께 정리할 항목)
- `editor_name`은 Step 3에서 세션 사용자로부터 채워 **요청 본문 위조를 막습니다**(FR-09).
- 이력은 삭제·수정 API를 제공하지 않습니다. **append-only**가 감사(audit)의 전제입니다.
- CASCADE는 "구간 삭제"라는 예외적 상황을 위한 것이며, 정상 운영에서는 구간을 지우지 않고 상태로 관리합니다.

---

## 4. 이력 한 건이 남기까지 (데이터 흐름)

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 300}}}%%
flowchart LR
    A["작업자가 저장<br/>PUT /api/roads/12/geometry"] --> B["트랜잭션 시작"]
    B --> C["SELECT geom, version<br/>FROM road_segments<br/>WHERE id = 12"]
    C --> D["검증<br/>ST_IsValid · ST_Overlaps"]
    D -->|"차단"| X["400 · 롤백"]
    D -->|"통과"| E["UPDATE road_segments<br/>geom = 새 형상<br/>version = version + 1<br/>WHERE id = 12 AND version = 3"]
    E -->|"0 rows"| Y["409 Conflict · 롤백"]
    E -->|"1 row"| F["INSERT road_edit_history<br/>before_geom = C에서 읽은 geom<br/>after_geom = 새 형상<br/>action_type = SHAPE_EDIT"]
    F --> G["COMMIT"]
```

핵심은 **`before_geom`을 요청 본문이 아니라 DB에서 읽은 값으로 채운다**는 점입니다. 클라이언트가 보낸 "수정 전"은 신뢰할 수 없으므로, 서버가 직접 읽어 이력을 만듭니다.

---

## 5. 인덱스 전략

### 5.1 인덱스 목록 (DDL과 동일)

| 인덱스 | 테이블 | 컬럼 | 방식 | 목적 |
| --- | --- | --- | --- | --- |
| `idx_road_segments_geom` | `road_segments` | `geom` | **GiST** | BBOX·공간 조건 조회 (`ST_Intersects`) |
| `idx_road_segments_status` | `road_segments` | `status` | B-Tree (기본) | 상태별 필터(작업 목록 화면) |
| `idx_road_segments_worker` | `road_segments` | `assigned_worker` | B-Tree (기본) | 담당자별 작업 목록 |
| `idx_road_edit_history_segment` | `road_edit_history` | `road_segment_id` | B-Tree (기본) | 한 구간의 이력 조회, FK CASCADE 삭제 |
| `idx_road_edit_history_created` | `road_edit_history` | `created_at` | B-Tree (기본) | 기간별 이력 조회·정렬 |

### 5.2 왜 `geom`만 GiST인가

**B-Tree는 1차원 정렬만 압니다.** 2차원 도형을 한 컬럼에 넣으면 "x가 작은 것부터" 같은 비교만 가능하고, "이 사각형과 겹치는가"라는 질문에는 답할 수 없습니다. 그래서 공간 컬럼은 B-Tree가 아니라 **GiST(Generalized Search Tree)** 를 씁니다.

| 항목 | B-Tree | GiST |
| --- | --- | --- |
| 다루는 차원 | 1차원 (스칼라 정렬) | 다차원 (사각형 트리) |
| 지원 연산자 | `=`, `<`, `>`, `BETWEEN`, `LIKE 'abc%'` | `&&`(바운딩박스 겹침), `ST_Intersects`, `ST_Contains`, `ST_DWithin` 등 |
| `ST_Intersects(geom, 사각형)` | **인덱스 사용 불가** → 전건 스캔 | 가능: 후보 집합을 바운딩박스로 먼저 좁힘 |

`ST_Intersects`는 내부적으로 `&&`(바운딩박스 겹침)로 후보를 줄인 뒤 정밀 계산을 합니다. GiST 인덱스가 있으면 **"화면 영역과 겹칠 만한 구간"만** 디스크에서 읽습니다. 인덱스가 없으면 구역이 커질수록 매 조회가 전체 테이블 스캔이 되어, 지도를 조금 움직일 때마다 수만 건을 읽게 됩니다.

```sql
-- 이 질의가 GiST 인덱스를 타는 형태
SELECT id, road_name, status
  FROM road_segments
 WHERE ST_Intersects(geom, ST_MakeEnvelope(126.957, 37.568, 126.963, 37.575, 4326));
```

**주의 — 연산자와 함수 인덱스**: `ST_Intersects(geom, 상수)`는 `geom`이 그대로 비교 대상이므로 일반 GiST 인덱스로 동작합니다. 반대로 `ST_Transform(geom, 3857)`처럼 **컬럼을 함수로 감싸면** 인덱스를 타지 못합니다. 그래서 저장 좌표계를 4326으로 고정하고, 변환은 화면(클라이언트)에서 합니다.

**GiST의 비용**: B-Tree보다 삽입·갱신이 느리고 인덱스 크기가 큽니다. 형상 정비는 읽기가 압도적으로 많고 쓰기는 사람 손 속도에 묶여 있으므로(초당 수 건), 이 비용은 문제가 되지 않습니다. 반대로 **읽기 최적화의 이득은 지도 조작마다 반복**됩니다.

### 5.3 왜 `status`·`assigned_worker`는 B-Tree인가

두 컬럼은 **공간 조건이 아니라 값 비교**로 필터링합니다. "`DONE`인 것만", "김현우 담당만" 같은 질의이므로 1차원 정렬 인덱스인 B-Tree가 정확히 맞는 도구입니다. GiST를 쓸 이유가 없고(공간 연산자를 지원하지 않음), 쓸 수도 없습니다.

**`status`는 값이 3개뿐인데 인덱스가 의미 있나?**
- 선택도(selectivity)만 보면 낮습니다. 전체의 1/3을 고르는 질의라면 PostgreSQL 플래너는 **Seq Scan을 선택**할 수 있고, 그게 옳습니다.
- 그런데 실제 화면은 "`DONE`만 보기"(검수), "`TODO`만 보기"(배정)처럼 **부분 집합**을 자주 봅니다. 진행률이 90%라면 `TODO`는 10%뿐이므로 인덱스가 유리합니다.
- 또한 `WHERE status = 'TODO' ORDER BY id LIMIT 50` 같은 **목록 페이징**에서 인덱스가 정렬 비용을 줄입니다.
- 통계가 갱신되면 플래너가 상황에 따라 인덱스/Seq Scan을 스스로 고르므로, **인덱스를 두고 판단을 맡기는 것**이 합리적입니다.

**`assigned_worker`는 더 확실합니다.** 작업자는 수십 명, 구간은 수만 건이므로 평균 선택도가 1/수십입니다. "내 작업 목록"을 여는 것은 이 시스템에서 가장 잦은 화면 중 하나입니다.

**앞으로 고려할 인덱스 (현재 DDL에는 없음)**

| 후보 | 형태 | 기대 효과 | 도입 시점 |
| --- | --- | --- | --- |
| 부분 인덱스 | `CREATE INDEX ... ON road_segments (district_name) WHERE status <> 'DONE'` | 미완료 구간만 담아 크기를 줄임 | 데이터 10만 건 이상 확인 후 |
| 복합 인덱스 | `(district_name, status)` | 구역 + 상태 필터를 한 번에 | 구역 선택 UI(FR-01) 도입 후 |
| 이력 최신순 | `(road_segment_id, created_at DESC)` | 구간별 최신 이력 조회 | 이력 조회 API(FR-08) 구현 시 |

> 인덱스는 **측정 후** 추가하는 것이 원칙입니다. 지금은 5.1의 5개로 시작하고, `EXPLAIN ANALYZE` 결과와 함께 판단합니다.

### 5.4 지금 인덱스 효과를 측정할 수 있는가 (솔직한 한계)

샘플 데이터는 **4건**입니다. 이 규모에서는 PostgreSQL이 인덱스를 쓰지 않고 Seq Scan을 선택하는 것이 정상이며 더 빠릅니다. 따라서 "GiST 인덱스 덕분에 빨라졌다"를 지금 수치로 보여 줄 수는 없습니다. 측정은 Step 3에서 **가상 데이터 10만 건을 생성한 뒤** `EXPLAIN (ANALYZE, BUFFERS)`로 인덱스 사용 전/후를 비교하는 방식으로 진행할 계획입니다. (요구사항 NFR-P-01의 검증 절차)

측정 절차 예시:

```sql
-- 1) 가상 데이터 생성 (서대문구 일대에 격자 형태로 흩뿌리기)
INSERT INTO road_segments (road_name, district_name, status, geom)
SELECT '샘플로' || g,
       '서울특별시 서대문구',
       (ARRAY['TODO','IN_PROGRESS','DONE'])[1 + g % 3],
       ST_Multi(ST_MakeEnvelope(
         126.957 + (g % 300) * 0.00002,
         37.568  + (g / 300) * 0.00002,
         126.957 + (g % 300) * 0.00002 + 0.000015,
         37.568  + (g / 300) * 0.00002 + 0.000008, 4326))
  FROM generate_series(1, 100000) AS g;
ANALYZE road_segments;

-- 2) 실행 계획 비교
EXPLAIN (ANALYZE, BUFFERS)
SELECT id FROM road_segments
 WHERE ST_Intersects(geom, ST_MakeEnvelope(126.960, 37.570, 126.962, 37.572, 4326));

-- 3) 인덱스를 잠시 지우고 같은 질의 (비교용 — 실험 후 반드시 다시 생성)
DROP INDEX idx_road_segments_geom;
```

---

## 6. 주요 질의

### 6.1 화면 영역 구간 조회 (UC-01, FR-01)

```sql
SELECT json_build_object(
         'type', 'Feature',
         'id', id,
         'geometry', ST_AsGeoJSON(geom)::json,
         'properties', json_build_object(
             'roadName', road_name,
             'districtName', district_name,
             'assignedWorker', assigned_worker,
             'status', status,
             'version', version,
             'updatedAt', updated_at))
       )::text AS feature
  FROM road_segments
 WHERE ST_Intersects(geom, ST_MakeEnvelope(?, ?, ?, ?, 4326))
 ORDER BY id;
```

### 6.2 구간별 이력 조회 (UC-04, FR-08)

```sql
SELECT h.id,
       h.editor_name,
       h.action_type,
       h.note,
       h.created_at,
       ST_AsGeoJSON(h.before_geom) AS before_geojson,   -- NULL이면 최초 등록
       ST_AsGeoJSON(h.after_geom)  AS after_geojson,
       ROUND(ST_Area(ST_SymDifference(h.before_geom, h.after_geom)::geography)::numeric, 1) AS changed_area_m2
  FROM road_edit_history h
 WHERE h.road_segment_id = ?
 ORDER BY h.created_at DESC;
```

`ST_SymDifference`(대칭 차집합)는 **두 형상이 겹치지 않는 부분의 합**입니다. 즉 "얼마나 달라졌는가"를 면적으로 보여 주는 값이며, 검수 화면의 변경 면적 표시에 그대로 씁니다. `::geography` 캐스팅은 4326의 도(degree) 단위 면적을 **㎡**로 바꿔 줍니다.

### 6.3 낙관적 락 저장 (UC-02, FR-06)

```sql
UPDATE road_segments
   SET geom = ST_GeomFromGeoJSON(?),
       version = version + 1,
       updated_at = now()
 WHERE id = ?
   AND version = ?;        -- 0행이면 409 Conflict
```

### 6.4 겹침 검사 (UC-02, FR-06)

```sql
SELECT s.id, s.road_name,
       ROUND(ST_Area(ST_Intersection(s.geom, ?)::geography)::numeric, 1) AS overlap_m2
  FROM road_segments s
 WHERE s.district_name = ?              -- 같은 구역 안에서만
   AND s.id <> ?                        -- 자기 자신 제외
   AND ST_Overlaps(s.geom, ?);          -- 경계만 닿은 경우(ST_Touches)는 제외
```

### 6.5 샘플 데이터 확인 (Step 1 검증)

```sql
SELECT id, road_name, district_name, assigned_worker, status, version,
       ST_GeometryType(geom) AS geom_type,
       ST_SRID(geom)         AS srid,
       ROUND(ST_Area(geom::geography)::numeric, 1) AS area_m2
  FROM road_segments
 ORDER BY id;
```

기대 결과: 4건 — `독립문로`(TODO, 미배정), `통일로`(IN_PROGRESS, 김현우), `충정로`(DONE, 이서연, **두 면짜리 MultiPolygon**), `천연동길`(DONE, 박정민).

---

## 7. 샘플 데이터와 이력의 관계

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 300}}}%%
flowchart LR
    S1["독립문로<br/>TODO · 미배정<br/>이력 0건"]
    S2["통일로<br/>IN_PROGRESS · 김현우<br/>이력 0건"]
    S3["충정로<br/>DONE · 이서연<br/>MultiPolygon 2면"]
    S4["천연동길<br/>DONE · 박정민"]
    H3["STATUS_CHANGE<br/>IN_PROGRESS → DONE<br/>before = after"]
    H4["SHAPE_EDIT<br/>남쪽 경계 약 4m 확장<br/>before ≠ after"]

    S3 --- H3
    S4 --- H4
```

| 구간 | 이력 | 무엇을 보여 주는가 |
| --- | --- | --- |
| `천연동길` | `SHAPE_EDIT` 1건 | **형상이 실제로 바뀐 경우** — `before_geom`이 지금보다 좁은 면. 검수 화면에서 빨강(전) / 파랑(후)으로 겹쳐 보인다. |
| `충정로` | `STATUS_CHANGE` 1건 | **형상은 그대로, 상태만 바뀐 경우** — 양쪽 형상이 같다. 검수 화면은 "상태 변경"으로만 표시한다. |
| `독립문로`, `통일로` | 이력 없음 | 아직 저장된 변경이 없는 구간. `before_geom`이 NULL인 최초 등록 전 상태와 구분된다. |

---

## 8. 무결성 규칙 요약

| 규칙 | 강제 위치 | 위반 시 |
| --- | --- | --- |
| 형상은 `MultiPolygon` + `SRID 4326` | 컬럼 타입 `GEOMETRY(MultiPolygon, 4326)` | INSERT/UPDATE 거부 |
| 형상은 반드시 존재 | `geom NOT NULL` | 거부 |
| 저장 형상은 유효해야 함 | 애플리케이션 `ST_IsValid` (트리거 아님) | `400` 차단 |
| 상태는 3개 값만 | `ck_road_segments_status` | 거부 |
| 변경 종류는 3개 값만 | `ck_road_edit_history_action` | 거부 |
| 이력은 실제 구간을 참조 | FK `road_segment_id` | 거부 |
| 구간 삭제 시 이력 정리 | `ON DELETE CASCADE` | 이력 자동 삭제 |
| 동시 수정 덮어쓰기 방지 | 애플리케이션 `WHERE version = ?` | 갱신 0행 → `409` |

> **`ST_IsValid`를 DB 제약이 아니라 애플리케이션에서 하는 이유** — PostgreSQL의 `CHECK` 제약은 `ST_IsValid` 같은 휘발성 함수를 허용하지 않고, 트리거로 강제하면 **오류 메시지에 "어디가 꼬였는지"** 를 담아 주기 어렵습니다. 검증을 애플리케이션에 두면 `ST_IsValidReason`의 사유를 사용자 메시지로 그대로 전달할 수 있습니다. 대신 검증을 우회하는 경로가 생기지 않도록 **모든 쓰기는 저장 API 한 곳**을 지나게 합니다.

---

## 9. 다음 단계의 스키마 확장 (현재 없음)

Step 3에서 아래가 추가될 예정이며, **지금 DDL에는 존재하지 않습니다**.

| 추가 대상 | 형태 | 목적 |
| --- | --- | --- |
| `users` | `id`, `username`(unique), `password_hash`, `display_name`, `role`, `created_at` | Spring Security 로그인(FR-09) |
| `road_segments.assigned_worker_id` | `BIGINT REFERENCES users(id)` | `assigned_worker` 문자열을 사용자 참조로 정규화 |
| `road_edit_history.editor_id` | `BIGINT REFERENCES users(id)` | `editor_name` 위조 방지, 퇴사자 이름 변경에도 이력 유지 |
| `road_edit_history.review_result` | `VARCHAR(20)` CHECK (`PASS`/`FAIL`) | 검수 판정을 구조화 (현재는 `note` 텍스트) |

정규화 시에도 `editor_name`은 **당시 이름을 보존하는 스냅샷 컬럼으로 남깁니다.** 사용자 테이블을 조인해 이름을 보여 주면 개명·퇴사 시 과거 이력의 표시가 바뀌어 감사 기록이 흔들리기 때문입니다.

---

## 10. 이 문서와 DDL의 일치 확인

문서가 실제 스키마와 어긋나지 않았는지는 아래 질의로 언제든 확인할 수 있습니다.

```sql
-- 컬럼·타입·NULL 여부
SELECT table_name, column_name, data_type, udt_name,
       character_maximum_length, is_nullable, column_default
  FROM information_schema.columns
 WHERE table_name IN ('road_segments', 'road_edit_history')
 ORDER BY table_name, ordinal_position;

-- 제약(CHECK·FK·PK)
SELECT conrelid::regclass AS table_name, conname, pg_get_constraintdef(oid) AS definition
  FROM pg_constraint
 WHERE conrelid IN ('road_segments'::regclass, 'road_edit_history'::regclass)
 ORDER BY 1, 2;

-- 인덱스
SELECT tablename, indexname, indexdef
  FROM pg_indexes
 WHERE tablename IN ('road_segments', 'road_edit_history')
 ORDER BY tablename, indexname;

-- 공간 컬럼의 타입·SRID
SELECT f_table_name, f_geometry_column, coord_dimension, srid, type
  FROM geometry_columns
 WHERE f_table_name IN ('road_segments', 'road_edit_history');
```

---

## 11. 변경 이력

| 버전 | 날짜 | 변경 내용 |
| --- | --- | --- |
| v1.0 | 2026-11-28 | 최초 작성. `sql/01_schema.sql`(커밋 `9f4d9b7`) 기준 2개 테이블·5개 인덱스·4개 제약을 그대로 문서화. 인덱스 선택 근거와 실행 계획 측정 계획 포함 |
| v0.9 (초안) | 2026-11-27 | 선형(`LineString`) + 4단계 상태 + `review_comment` 구상 → v1.0에서 폐기 (면·3단계로 확정) |
