# 오픈소스 웹 GIS 도로 형상 정비 플랫폼

> 유료 데스크톱 GIS에서 하던 **도로 형상 정비 업무**를
> **100% 오픈소스 웹 GIS**로 옮기는 프로젝트입니다.
> 이 저장소는 그 첫 단계(**Step 1**)로, DB 스키마 + 조회 API + 지도 화면 뼈대를 담고 있습니다.

| 구분 | 사용 기술 |
| --- | --- |
| 데이터베이스 | PostgreSQL 17 + **PostGIS 3.7** |
| 지도 서버 | **GeoServer** (WMS) |
| 백엔드 | **Spring Boot 3.5** (Java 17, JdbcTemplate + PostGIS SQL) |
| 프론트엔드 | **OpenLayers 10** (정적 HTML 1장, 빌드 도구 없음) |

### 설계 문서

| 문서 | 내용 |
| --- | --- |
| [docs/SPEC.md](docs/SPEC.md) | 요구사항 명세서 — 배경·목표, 역할, 기능 요구사항(FR-01~FR-09), 비기능 요구사항, Step 1~3 단계 |
| [docs/USE_CASE.md](docs/USE_CASE.md) | 유스케이스 명세서 — 액터, 유스케이스 다이어그램, UC-01~UC-05 상세 시나리오, UC-06 레이어 패널 |
| [docs/ERD.md](docs/ERD.md) | ER 다이어그램 — 테이블 2개(`road_segments`, `road_edit_history`)의 구조와 관계 |

---

## 1. 왜 만드는가

**문제.** 공간정보 품질관리(예: 주소정보기본도 정비) 업무는 지금도 유료 데스크톱 GIS에서
사람이 배경지도를 보며 도로 형상을 한 봉지씩 직접 고치는 방식으로 이루어집니다.

- 소프트웨어 라이선스 비용이 작업자 수만큼 발생합니다.
- 작업자 PC마다 프로그램 설치와 원천 데이터 복사가 필요합니다.
- 누가 무엇을 어떻게 고쳤는지(수정 이력)가 파일 단위로 흩어져 검수 근거가 남지 않습니다.

**해결.** 브라우저만 있으면 되는 웹 GIS로 같은 업무를 옮깁니다.
열람·검색은 지도 서버(GeoServer)가 캐시해서 빠르게 내려주고, 실제 **정비 대상 구간만**
백엔드 API가 화면 영역(BBOX) 단위로 내려줍니다.
화면 왼쪽의 **레이어 패널**에서 항공사진·일반지도·지적도 같은 레이어를 체크박스로 겹쳐 볼 수 있습니다.
작업 상태와 Before/After 형상은 데이터베이스에 그대로 남습니다.

**효과.** 라이선스 0원 · 데이터는 서버 한 곳 · 설치 없는 작업 환경 · 수정 이력 자동 기록.

---

## 2. 아키텍처

```
                  ┌──────────────────────────────────────────────┐
   브라우저          │  OpenLayers 10  (src/main/resources/static)  │
   (localhost:8080) │                                              │
                  │  레이어 패널 — 레이어별 체크박스 ON/OFF        │
                  │  ① OSM · VWorld 일반지도 · 항공사진 (배경)     │
                  │  ② GeoServer WMS (참고, 읽기 전용)             │
                  │  ③ 편집 레이어 ← Spring Boot /api/roads        │
                  └───────────────┬──────────────────────────────┘
                                  │  GET /api/roads?minLon=..&maxLat=..
                                  ▼
                  ┌──────────────────────────────────────────────┐
                  │  Spring Boot 3.5 (Java 17)                    │
                  │  RoadSegmentController → RoadSegmentRepository│
                  │  JdbcTemplate + PostGIS SQL (ST_AsGeoJSON)    │
                  └───────────────┬──────────────────────────────┘
                                  │ JDBC
                                  ▼
                  ┌──────────────────────────────────────────────┐
                  │  PostgreSQL 17 + PostGIS 3.7    (gis_db)      │
                  │  road_segments / road_edit_history            │
                  └──────────────────────────────────────────────┘
                                  ▲
                                  │ WMS (읽기)
                  ┌───────────────┴──────────────────────────────┐
                  │  GeoServer (localhost:8090, 작업공간 gis)      │
                  └──────────────────────────────────────────────┘
```

**역할을 나눈 이유**

| 하는 일 | 담당 | 이유 |
| --- | --- | --- |
| 넓은 지역을 배경처럼 훑어보기 | GeoServer WMS | 타일 캐시로 대량 조회를 가볍게 처리 |
| 지금 보고 있는 화면의 정비 대상 조회 | Spring Boot API | BBOX + GiST 인덱스로 필요한 구간만 JSON으로 전달 |
| 형상 수정·이력 | (Step 2에서 API로 추가) | 트랜잭션과 낙관적 락이 필요한 쓰기 작업 |

### 레이어 패널 (Layer Control)

ArcMap·QGIS의 왼쪽 레이어 패널(TOC)처럼, 화면 **왼쪽 패널에서 레이어별 체크박스를 켜고 끕니다**.
진짜 배경지도를 하나 고르는 방식이 아니라, 여러 레이어를 쌓아 두고 필요한 것만 ON 하는 구조입니다.

| 레이어 | 소스 | 단계 | 기본 표시 |
| --- | --- | --- | --- |
| OSM 일반지도 | OpenStreetMap 표준 타일 | Step 1 ✅ | ON |
| 도로 편집 레이어 (정비 대상) | Spring Boot `/api/roads` — 반투명(0.35) | Step 1 ✅ | ON |
| GeoServer WMS (`gis:road_segments`) | GeoServer WMS — 읽기 전용 | Step 1 ✅ | OFF |
| VWorld 일반지도 | VWorld 오픈API 타일 | Step 3 | — |
| VWorld 항공사진 | VWorld 오픈API 타일 (도로 경계 확인용) | Step 3 | — |

연속지적도·건물·행정경계 같은 공공 API 레이어도 같은 목록에 추가해 나갑니다(`docs/SPEC.md` FR-02).
레이어 하나가 실패해도 그 레이어만 비고 앱은 계속 동작하며, 상태줄에 안내가 뜨게 처리해 두었습니다.

---

## 3. 데이터 모델

### 3.1 `road_segments` — 정비 대상 도로 구간

| 컬럼 | 타입 | 설명 |
| --- | --- | --- |
| `id` | BIGSERIAL | 구간 고유번호 |
| `road_name` | VARCHAR(200) | 도로명 (예: `통일로`) |
| `district_name` | VARCHAR(100) | 행정구역 (시·구 단위, 예: `서울특별시 서대문구`) |
| `assigned_worker` | VARCHAR(100) | 담당 작업자 (미배정이면 NULL) |
| `status` | VARCHAR(20) | `TODO` / `IN_PROGRESS` / `DONE` |
| `geom` | **GEOMETRY(MultiPolygon, 4326)** | 도로 경계 **면** (경위도) |
| `version` | BIGINT | 수정 횟수 — 동시 수정 충돌 방지(낙관적 락) |
| `created_at` / `updated_at` | TIMESTAMP | 등록·수정 시각 |

인덱스
- `idx_road_segments_geom` — **GiST**. `ST_Intersects(geom, 화면영역)` 질의가 인덱스를 타게 함
- `idx_road_segments_status`, `idx_road_segments_worker` — 작업 목록 필터용

### 3.2 `road_edit_history` — 형상 수정 이력

| 컬럼 | 타입 | 설명 |
| --- | --- | --- |
| `id` | BIGSERIAL | 이력 고유번호 |
| `road_segment_id` | BIGINT (FK) | 어떤 구간의 이력인지 (`ON DELETE CASCADE`) |
| `editor_name` | VARCHAR(100) | 수정한 작업자 |
| `before_geom` | GEOMETRY(MultiPolygon, 4326) | 수정 전 형상 (최초 등록이면 NULL) |
| `after_geom` | GEOMETRY(MultiPolygon, 4326) | 수정 후 형상 |
| `action_type` | VARCHAR(20) | `SHAPE_EDIT` / `STATUS_CHANGE` / `REVIEW` |
| `note` | TEXT | 메모 (예: "남쪽 경계를 약 4m 넓힘") |
| `created_at` | TIMESTAMP | 기록 시각 |

### 3.3 왜 선(LineString)이 아니라 면(MultiPolygon)인가

정비 대상은 "도로 중심선"이 아니라 **도로의 경계면**입니다. 선은 폭이 없어서
경계가 배경지도와 어긋났는지, 옆 필지와 겹쳤는지, 면적이 얼마나 달라졌는지를
판단할 수 없습니다. 면으로 저장해야

- 경계 보정 결과를 눈으로 비교할 수 있고,
- 면적 변화·겹침 여부를 DB가 계산해 검수에 쓸 수 있으며,
- Before/After 형상을 그대로 보관해 되돌리기가 가능합니다.

`MultiPolygon`을 쓰는 이유는 중앙분리대·지하차도처럼 **한 구간이 여러 면으로 끊기는 경우**를
하나의 객체(한 행)로 관리하기 위해서입니다. 샘플 데이터의 `충정로`가 두 면짜리 예입니다.

### 3.4 작업 상태 흐름

```
        TODO ──배정──▶ IN_PROGRESS ──작업완료──▶ DONE
          ▲                                    │
          └──────────── 재작업 ◀──────────────┘
```

상태는 세 단계뿐입니다. `TODO`(미정비) → `IN_PROGRESS`(작업중) → `DONE`(작업완료).
재작업이 필요하면 `DONE`에서 `TODO`/`IN_PROGRESS`로 되돌립니다.

---

## 4. 폴더 구조

```
road-geometry-platform/
├─ pom.xml                       # Spring Boot 3.5 / Java 17
├─ mvnw, mvnw.cmd, .mvn/         # Maven Wrapper (Maven 설치 없이 빌드 가능)
├─ docs/                         # 설계 문서 (Mermaid 다이어그램 포함)
│  ├─ SPEC.md                    # 요구사항 명세서
│  ├─ USE_CASE.md                # 유스케이스 명세서
│  └─ ERD.md                     # ER 다이어그램
├─ sql/
│  └─ 01_schema.sql              # 테이블 + 인덱스 + 샘플 데이터 + 확인 쿼리
├─ src/main/java/com/minho/roadgis/
│  ├─ RoadGeometryApplication.java
│  ├─ controller/RoadSegmentController.java   # GET /api/roads, GET /api/health
│  └─ repository/RoadSegmentRepository.java   # PostGIS SQL (ST_AsGeoJSON)
├─ src/main/resources/
│  ├─ application.yml            # DB 접속 정보
│  └─ static/index.html          # OpenLayers 지도 화면
└─ README.md
```

---

## 5. 준비물 (이미 설치된 환경 기준)

- **JDK 17** (확인된 버전: `17.0.12`)
- **PostgreSQL 17** + **PostGIS 3.7** (DB 이름 `gis_db`)
- **GeoServer** — `http://localhost:8090/geoserver`, 작업공간 `gis`, 저장소 `gis_postgis`
- **IntelliJ IDEA** (Maven 번들이 포함되어 있음) — 별도 Maven 설치 불필요

---

## 6. 로컬 실행 순서

### 1단계 — DB 만들기 (pgAdmin)

1. pgAdmin에서 `gis_db` 데이터베이스를 선택합니다. (없으면 먼저 만듭니다)
2. 상단 **Query Tool**을 엽니다.
3. 이 저장소의 `sql/01_schema.sql` 내용을 붙여넣고 **F5**(전체 실행).
4. 마지막 두 개의 `SELECT` 결과로 확인합니다.
   - (a) 도로 구간 4건 — `독립문로(TODO)`, `통일로(IN_PROGRESS)`, `충정로(DONE)`, `천연동길(DONE)`
   - (b) BBOX 안의 구간이 GeoJSON 텍스트로 나오는지

> `sql/01_schema.sql`은 맨 위에서 테이블을 DROP 하고 다시 만들기 때문에 **몇 번 실행해도 같은 결과**가 됩니다.
> (샘플 데이터만 초기화하고 싶으면 파일의 "4) 샘플 데이터" 부분부터 다시 실행하세요.)

### 2단계 — GeoServer에 레이어 발행 (선택, 하지만 권장)

1. `http://localhost:8090/geoserver` 로그인 → **Layers → Add a new layer**
2. 저장소 `gis`:`gis_postgis` 선택 → `road_segments` **Publish**
3. 좌표계(SRS)가 `EPSG:4326` 인지 확인 → **Save**
4. **Layer Preview → OpenLayers** 로 4개 면이 보이는지 확인
5. 웹 화면(다른 포트)에서 WMS 타일을 받으려면 CORS 허용이 필요할 수 있습니다.
   `GeoServer 설치폴더/webapps/geoserver/WEB-INF/web.xml` 의 `cross-origin` 필터 주석을 풀고 재시작하세요.

> 2단계를 건너뛰어도 웹 화면은 정상 동작합니다. 레이어 패널의 WMS 체크박스는 기본 OFF이고,
> 켜서 실패해도 상태줄에 안내 문구만 뜹니다. (앱이 죽지 않도록 처리해 두었습니다.)

### 3단계 — DB 비밀번호 설정

`src/main/resources/application.yml`

```yaml
url: jdbc:postgresql://localhost:5432/gis_db
username: postgres
password: ${DB_PASSWORD:postgres}   # ← DB_PASSWORD 환경변수가 없으면 "postgres"를 씀
```

두 가지 중 하나를 고르세요.

1. `postgres` 자리에 본인 비밀번호를 그대로 적는다. (가장 간단)
2. IntelliJ **Run → Edit Configurations → Environment variables** 에 `DB_PASSWORD=본인비번` 을 넣는다.
   → 비밀번호가 소스에 남지 않으므로 이 방식을 권장합니다.

### 4단계 — Spring Boot 실행

**IntelliJ**

1. `File → Open` → 이 폴더의 `pom.xml` 선택 → **Open as Project**
2. JDK 17이 잡혀 있는지 확인 (`File → Project Structure → SDK`)
3. `RoadGeometryApplication` 의 ▶ 실행

**터미널 (Maven이 없어도 됨 — Wrapper 사용)**

```bash
# macOS / Linux
./mvnw spring-boot:run

# Windows (PowerShell 또는 cmd)
mvnw.cmd spring-boot:run
```

### 5단계 — 접속 확인

| 주소 | 확인할 것 |
| --- | --- |
| `http://localhost:8080` | 지도 위에 서대문구 도로 면 4개가 상태별 색으로 보임 |
| `http://localhost:8080/api/health` | `"status": "UP"`, `postgisVersion`, `roadSegmentCount: 4` |
| `http://localhost:8080/api/roads` | GeoJSON `FeatureCollection` |

- 지도에서 면을 **클릭**하면 도로명·담당자·상태가 뜹니다.
- 지도를 **확대/이동**하면 현재 화면 영역으로 `/api/roads`를 다시 호출합니다. (0.3초 디바운스)
- 왼쪽 **레이어 패널**에서 레이어별 체크박스를 켜고 끕니다. `GeoServer WMS`를 켜면 GeoServer가 그리는 같은 레이어를 겹쳐 볼 수 있습니다.

---

## 7. API

### `GET /api/roads`

화면 영역(BBOX)과 겹치는 도로 구간을 **GeoJSON FeatureCollection** 으로 반환합니다.

| 파라미터 | 필수 | 설명 |
| --- | --- | --- |
| `minLon` | 선택 | 최소 경도(왼쪽) |
| `minLat` | 선택 | 최소 위도(아래) |
| `maxLon` | 선택 | 최대 경도(오른쪽) |
| `maxLat` | 선택 | 최대 위도(위) |

- 네 값을 모두 주지 않으면 **서대문구 기본 영역**(`126.957, 37.568 ~ 126.963, 37.575`)을 씁니다.
- 값이 뒤집혀 와도(`minLon > maxLon`) 자동으로 바로잡습니다.

```bash
# 기본 영역
curl "http://localhost:8080/api/roads"

# 특정 영역
curl "http://localhost:8080/api/roads?minLon=126.957&minLat=37.568&maxLon=126.963&maxLat=37.575"
```

응답(요약)

```json
{
  "type": "FeatureCollection",
  "features": [
    {
      "type": "Feature",
      "id": 1,
      "geometry": { "type": "MultiPolygon", "coordinates": [[[ [126.958, 37.5734], "..." ]]] },
      "properties": {
        "id": 1,
        "roadName": "독립문로",
        "districtName": "서울특별시 서대문구",
        "assignedWorker": null,
        "status": "TODO",
        "version": 0,
        "updatedAt": "2026-11-28T18:00:00"
      }
    }
  ]
}
```

내부에서는 이 한 줄이 전부입니다. (자세한 주석은 `RoadSegmentRepository.java`)

```sql
SELECT json_build_object(
           'type', 'Feature',
           'geometry', ST_AsGeoJSON(geom)::json,
           'properties', json_build_object('roadName', road_name, 'status', status, ...)
       )::text
  FROM road_segments
 WHERE ST_Intersects(geom, ST_MakeEnvelope(?, ?, ?, ?, 4326));
```

### `GET /api/health`

```json
{ "time": "2026-11-28T18:00:00+09:00", "status": "UP", "database": "gis_db",
  "postgisVersion": "3.7.0 ...", "roadSegmentCount": 4 }
```

DB가 꺼져 있으면 `503` 과 함께 `"status": "DOWN"`, 원인 메시지를 돌려줍니다.

---

## 8. Step 1에서 하지 않은 것 (다음 단계)

- 형상 **편집**(면 그리기·버텍스 이동)과 저장 API — `version` 컬럼으로 낙관적 락 적용 예정
- 수정 이력 조회·되돌리기 화면
- 상태 변경(작업 시작·완료) 워크플로 API와 화면
- **VWorld 일반지도·항공사진 레이어 추가**와 레이어 정의를 목록으로 분리해 공공 API 레이어(연속지적도 등)를 붙이기 쉬운 구조로 개선
- 작업자 로그인 (Spring Security)
- 대용량 데이터에서 BBOX 조회 성능 측정 (`EXPLAIN ANALYZE`, GiST 인덱스 효과)
- GeoServer 캐시·타일링 튜닝

---

## 9. 자주 겪는 문제

| 증상 | 원인 / 해결 |
| --- | --- |
| `extension "postgis" is not available` | PostGIS가 설치되지 않음. PostgreSQL 설치 시 **Application Stack Builder**로 PostGIS 3.x 추가 설치 |
| `Connection refused` / `password authentication failed` | PostgreSQL 미실행, 또는 `application.yml` 의 비밀번호 불일치 |
| `relation "road_segments" does not exist` | `sql/01_schema.sql` 미실행 (또는 다른 DB에 실행) |
| 지도에 아무것도 안 보임 | 상단 상태줄 확인 → `/api/health` 호출 → F12 콘솔의 `/api/roads` 응답 확인 |
| WMS 체크 시 타일이 비어 있음 | GeoServer에 `gis:road_segments` 미발행, 또는 CORS 미설정 → 상태줄 안내 문구 참고 |
| 포트 8080이 이미 사용 중 | `application.yml` 의 `server.port` 변경 (예: 8081) |
| 한글이 깨짐 | 소스/DB 모두 UTF-8. pgAdmin에서 실행할 때 파일 인코딩이 UTF-8인지 확인 |

---

## 10. 참고

- 샘플 좌표는 서울 서대문구 독립문·천연동·충정로 부근(대략 `126.957~126.963E, 37.568~37.575N`)의
  **실제 위치 근처에 놓은 학습용 경계면**입니다. 실제 지적·도로 데이터가 아닙니다.
- Step 1은 "읽기"만 있습니다. 데이터를 바꾸는 기능은 Step 2에서 이력 테이블과 함께 추가합니다.
