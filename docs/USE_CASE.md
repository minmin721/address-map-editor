# 유스케이스 명세서 (USE CASE)

> **오픈소스 웹 GIS 도로 형상 정비 플랫폼**
> "누가, 무엇을 하려고, 시스템이 어떻게 응답하는가"를 시나리오 단위로 정리한 문서입니다.

| 항목 | 내용 |
| --- | --- |
| 문서명 | 유스케이스 명세서 |
| 버전 | v1.2 |
| 작성일 | 2026-11-28 |
| 관련 문서 | [요구사항 명세서](SPEC.md) · [ER 다이어그램](ERD.md) |
| 상세 명세 대상 | UC-01 ~ UC-05 (UC-06 ~ UC-09은 7장 요약) |

---

## 1. 개요

이 문서는 요구사항이 **실제 업무 장면에서 어떻게 일어나는지**를 시나리오 단위로 정의합니다.
업무는 크게 네 마디로 이어집니다.

1. **조회** — 구역의 도로 면을 지도에서 확인한다. (UC-01)
2. **정비** — 레이어 패널에서 켠 항공사진과 대조해 형상을 고치고, 필요하면 면을 자른다. (UC-02, UC-03)
3. **완료** — 작업 상태를 올린다. (UC-05)
4. **검수** — 수정 전/후를 겹쳐 보고, 틀렸으면 되돌려 재작업시킨다. (UC-04, UC-05)

---

## 2. 액터 정의

액터는 사람 둘(작업자·검수자)과 외부 지도 소스 하나입니다.

| 액터 | 유형 | 설명 | 시스템과 만나는 지점 |
| --- | --- | --- | --- |
| **작업자 (Worker)** | 사람 · 주 액터 | 배정받은 **시·구 구역**의 도로 형상을 정비하는 실무자. 공간정보 업무 경험이 있으며 ArcMap 등 데스크톱 GIS 사용 경험이 있다. | 지도 화면, 왼쪽 레이어 패널, 편집 도구(Modify/Snap/Draw/Split), 상태 변경 버튼 |
| **검수자 (Reviewer)** | 사람 · 주 액터 | 작업 결과의 품질을 판정하는 관리자·선임. `DONE` 건의 전/후 형상을 비교해 적합 여부를 결정하고, 오류 시 작업자를 직접 교육한 뒤 재작업을 지시한다. | 검수 화면(전/후 겹쳐 보기), 상태 되돌리기 |
| **외부 지도 소스 (External Map Source)** | 외부 시스템 · 보조 액터 | 레이어 패널에서 참고용으로 켜는 지도 레이어. GeoServer WMS(`gis:road_segments` 참고 레이어, 읽기 전용) · OSM(개발용 배경) · VWorld 오픈API(일반지도·항공사진) · 추후 연속지적도 등 공공 API. **레이어 패널**에서 레이어별로 켜고 꺼서 겹쳐 보며, 편집 대상이 아니라 **눈으로 대조하는 기준**이다. 이 소스가 실패해도 편집 레이어와 앱은 계속 동작한다. | 레이어 패널 체크박스 (WMS 타일·배경 타일 요청) |

---

## 3. 유스케이스 다이어그램

액터별 유스케이스와, 유스케이스가 함께 수행하는 내부 처리를 봅니다. UC-01·UC-05·UC-06·UC-07은 두 역할이 함께 씁니다.

### 3.1 작업자 관점

```mermaid
flowchart LR
    W(("작업자"))
    U1["UC-01 구역 도로 조회"]
    U2["UC-02 도로 면 형상 수정·저장"]
    U3["UC-03 도로 면 분할"]
    U5["UC-05 작업 상태 변경"]
    U6["UC-06 레이어 패널 제어 (ON/OFF)"]
    U7["UC-07 로그인·권한 (Step 3)"]
    U9["UC-09 실폭도로–도로구간 정합성 판정 (Step 3)"]
    W --- U1
    W --- U2
    W --- U3
    W --- U5
    W --- U6
    W --- U7
    W --- U9
```

### 3.2 검수자 관점

```mermaid
flowchart LR
    R(("검수자"))
    V1["UC-01 구역 도로 조회"]
    V4["UC-04 수정 이력 전/후 비교"]
    V5["UC-05 작업 상태 변경 (재작업 지시)"]
    V6["UC-06 레이어 패널 제어 (ON/OFF)"]
    V7["UC-07 로그인·권한 (Step 3)"]
    R --- V1
    R --- V4
    R --- V5
    R --- V6
    R --- V7
```

검수자는 정합성 판정(UC-09) 결과를 **UC-04 전/후 비교 검수** 화면에서 함께 확인합니다.

### 3.3 유스케이스가 함께 수행하는 동작 (include)

유스케이스가 **항상 함께 수행하는** 내부 처리입니다. 점선 화살표는 `include` 관계입니다.

```mermaid
flowchart LR
    subgraph UC["유스케이스 (액터가 시작)"]
        U1["UC-01 구역 도로 조회"]
        U2["UC-02 도로 면 형상 수정·저장"]
        U3["UC-03 도로 면 분할"]
        U4["UC-04 수정 이력 전/후 비교"]
        U5["UC-05 작업 상태 변경"]
        U9["UC-09 정합성 판정 (Step 3)"]
    end
    subgraph P["내부 처리"]
        P1["공간 조회<br/>BBOX · GiST 인덱스"]
        P2["위상 검증<br/>ST_IsValid · ST_Overlaps"]
        P3["이력 기록<br/>road_edit_history"]
        P4["실폭도로–도로구간 판정<br/>ST_Contains · ST_Intersects"]
    end
    U1 -.->|include| P1
    U2 -.->|include| P2
    U2 -.->|include| P3
    U2 -.->|include| P4
    U3 -.->|include| P2
    U3 -.->|include| P3
    U4 -.->|include| P3
    U5 -.->|include| P3
    U9 -.->|include| P4
```

| 관계 | 의미 | 해당 유스케이스 |
| --- | --- | --- |
| **include** | 해당 유스케이스가 **항상** 함께 수행하는 동작 | 형상 수정(UC-02)·분할(UC-03)은 반드시 위상 검증과 이력 기록을 포함한다. 전/후 비교(UC-04)·상태 변경(UC-05)은 이력 기록을 포함한다. 조회(UC-01)는 GiST 인덱스 조회를 포함한다. (Step 3) 형상 수정(UC-02)은 실폭도로–도로구간 정합성 판정(UC-09, FR-10)을 포함한다. |
| **extend** | 조건에 따라 덧붙는 동작 | 분할(UC-03)은 "면을 나눠야 할 때만" 형상 수정에 덧붙는다. 로그인·권한(UC-07)은 Step 3에서 모든 쓰기 유스케이스에 적용된다. |

---

## 4. 전체 업무 흐름

정비 업무의 한 주기입니다. 검수에서 떨어지면 교육 후 재작업으로 돌아옵니다.

```mermaid
flowchart TD
    Start(["업무 시작"]) --> Assign["구역(시·구) 배정<br/>assigned_worker 기록"]
    Assign --> View["UC-01 구역 도로 조회<br/>TODO·IN_PROGRESS 구간 확인"]
    View --> Pick["정비할 구간 선택"]
    Pick --> Begin["UC-05 작업 시작<br/>TODO → IN_PROGRESS"]
    Begin --> Compare["레이어 패널에서 켠 항공사진과<br/>도로 경계 대조"]
    Compare --> Decision{"경계가<br/>맞는가?"}
    Decision -->|"아니오"| Edit["UC-02 꼭짓점 수정<br/>Modify · Snap · F3"]
    Decision -->|"면을 나눠야 함"| Split["UC-03 면 분할<br/>Split · F2"]
    Edit --> Save["저장 요청<br/>PUT /api/roads/{id}/geometry"]
    Split --> Save
    Save --> Validate{"자동 위상 검증<br/>ST_IsValid<br/>ST_Overlaps"}
    Validate -->|"유효하지 않음"| Reject["400 차단<br/>꼬인 위치 표시"]
    Reject --> Edit
    Validate -->|"겹침 경고"| Warn{"작업자 확인"}
    Warn -->|"취소"| Edit
    Warn -->|"계속"| Commit["트랜잭션 커밋<br/>version+1 · 이력 기록"]
    Validate -->|"통과"| Commit
    Commit --> Done["UC-05 작업 완료<br/>IN_PROGRESS → DONE"]
    Done --> Review["UC-04 전/후 비교 검수<br/>검수자"]
    Review --> Verdict{"적합한가?"}
    Verdict -->|"적합"| Finish(["구간 정비 완료"])
    Verdict -->|"부적합"| Feedback["검수자가 작업자에게<br/>직접 교육"]
    Feedback --> Reopen["UC-05 재작업 지시<br/>DONE → IN_PROGRESS"]
    Reopen --> Compare
```

---

## 5. 유스케이스 목록

| ID | 유스케이스 | 주 액터 | 관련 요구사항 | 단계 | 상세 명세 |
| --- | --- | --- | --- | --- | --- |
| UC-01 | 구역 도로 조회 | 작업자, 검수자 | FR-01 | Step 1 ✅ | [6.1](#uc-01--구역-도로-조회) |
| UC-02 | 도로 면 형상 수정 및 저장 | 작업자 | FR-03, FR-05, FR-06 | Step 2 | [6.2](#uc-02--도로-면-형상-수정-및-저장) |
| UC-03 | 도로 면 분할 | 작업자 | FR-04, FR-06 | Step 2 | [6.3](#uc-03--도로-면-분할) |
| UC-04 | 수정 이력 전/후 비교 확인 | 검수자 | FR-08 | Step 2~3 | [6.4](#uc-04--수정-이력-전후-비교-확인) |
| UC-05 | 작업 상태 변경 | 작업자, 검수자 | FR-07 | Step 2 | [6.5](#uc-05--작업-상태-변경) |
| UC-06 | 레이어 패널 표시 제어 (ON/OFF) | 작업자, 검수자 | FR-02 | Step 1(OSM·WMS) / Step 3(VWorld) | 요약만 (7장) |
| UC-07 | 로그인 및 권한 확인 | 작업자, 검수자 | FR-09 | Step 3 | 요약만 (7장) |
| UC-08 | 상태별 구간 필터·진행률 확인 | 작업자, 검수자 | FR-01, FR-07 | Step 2 | 요약만 (7장) |
| UC-09 | 실폭도로–도로구간 정합성 판정 | 작업자 | FR-10 | Step 3 | 요약만 (7장) |

---

## 6. 상세 유스케이스 명세

### 공통 표기

- **주 흐름(기본 흐름)**: 정상적으로 끝까지 진행되는 경로.
- **대안 흐름**: 정상 범위 안에서 다른 경로를 택하는 경우(사용자의 선택, 데이터 상태 차이).
- **예외 흐름**: 오류·충돌로 주 흐름이 중단되는 경우와 시스템의 응답.
- 모든 쓰기 유스케이스는 **낙관적 락**(`version` 조건)과 **이력 기록**(`road_edit_history`)을 포함합니다.

---

### UC-01 · 구역 도로 조회

**개요** — 사용자가 작업 구역(시·구)의 도로 면을 지도에서 확인한다. 현재 보이는 화면 영역만 서버에서 받아 그린다.

| 항목 | 내용 |
| --- | --- |
| 액터 | 작업자(주), 검수자(주) |
| 관련 요구사항 | FR-01, FR-02, NFR-P-01, NFR-P-04 |
| 사전조건 | ① `sql/01_schema.sql`이 실행되어 `road_segments`가 존재한다. ② Spring Boot와 PostgreSQL이 실행 중이다. |
| 트리거 | 사용자가 `http://localhost:8080`에 접속하거나, 지도를 이동·확대한다. |

**주 흐름**

1. 사용자가 지도 화면을 연다. OpenLayers가 기본 구역(서대문구, `126.957, 37.568 ~ 126.963, 37.575`)으로 지도를 초기화한다.
2. 화면이 현재 뷰의 BBOX(`minLon`, `minLat`, `maxLon`, `maxLat`)를 계산해 `GET /api/roads`를 호출한다.
3. `RoadSegmentController`가 네 값을 검증하고, 하나라도 없거나 뒤집혀 있으면 기본 영역으로 보정한다.
4. `RoadSegmentRepository`가 아래 SQL을 실행한다. `geom`의 **GiST 인덱스**를 타는 부분이다.

   ```sql
   SELECT json_build_object(
            'type','Feature',
            'id', id,
            'geometry', ST_AsGeoJSON(geom)::json,
            'properties', json_build_object(
              'roadName', road_name, 'districtName', district_name,
              'assignedWorker', assigned_worker, 'status', status,
              'version', version, 'updatedAt', updated_at))
     FROM road_segments
    WHERE ST_Intersects(geom, ST_MakeEnvelope(?, ?, ?, ?, 4326))
    ORDER BY id;
   ```

5. PostGIS가 면(MultiPolygon)을 GeoJSON으로 변환해 돌려준다.
6. API가 Feature들을 `FeatureCollection`으로 묶어 응답한다.
7. OpenLayers가 Feature를 편집 레이어에 **반투명 면**으로 그리고, `status`에 따라 색을 정한다 (`TODO` 회색 / `IN_PROGRESS` 주황 / `DONE` 초록).
8. 상태줄에 "구간 N건 표시"와 마지막 갱신 시각을 표시한다.

**대안 흐름**

- **A1. 파라미터 없이 호출** → 서버가 서대문구 기본 영역을 사용한다. (`curl http://localhost:8080/api/roads`)
- **A2. `minLon > maxLon`처럼 값이 뒤집힘** → `Math.min`/`Math.max`로 바로잡아 조회한다. 오류로 처리하지 않는다.
- **A3. 넓은 지역을 빠르게 훑고 싶음** → 레이어 패널에서 GeoServer WMS 체크박스를 켜 타일 캐시 레이어를 겹쳐 본다. WMS가 실패해도 편집 레이어는 그대로 동작한다.
- **A4. 면을 클릭** → 팝업에 도로명·행정구역·담당자·상태·최종 수정 시각이 표시된다(조회 전용).

**예외 흐름**

| ID | 상황 | 시스템 응답 |
| --- | --- | --- |
| E1 | DB가 꺼져 있거나 테이블이 없음 | `503` + `{"error": "DB 조회에 실패했습니다…"}`. 화면은 죽지 않고 상태줄에 안내를 띄운다. |
| E2 | 좌표 범위가 경도 ±180 / 위도 ±90을 벗어남 | `400` + "BBOX 범위가 올바르지 않습니다." |
| E3 | 지도 이동이 매우 빠름 | 0.3초 디바운스 + 진행 중 요청 취소로 마지막 요청만 유효하다. |
| E4 | 배경 레이어 타일 로딩 실패(키 없음·CORS 미설정 포함) | 그 레이어만 비고 편집 레이어는 표시된다. 상태줄에 안내. |

**사후조건** — 지도에 구역 도로 면이 상태별 색으로 표시되고, DB는 변경되지 않는다.

---

### UC-02 · 도로 면 형상 수정 및 저장

**개요** — 작업자가 레이어 패널에서 켠 항공사진을 보며 도로 면의 꼭짓점을 옮겨 경계를 맞추고, 검증을 통과하면 저장한다. 저장과 동시에 수정 전/후 형상이 이력에 남는다.

| 항목 | 내용 |
| --- | --- |
| 액터 | 작업자(주) |
| 관련 요구사항 | FR-03, FR-05, FR-06, FR-08(이력 기록), NFR-C-01, NFR-D-02 |
| 사전조건 | ① UC-01로 구간이 조회되어 있다. ② 대상 구간의 상태가 `TODO` 또는 `IN_PROGRESS`다. ③ (Step 3부터) 로그인 사용자가 해당 구간의 `assigned_worker`다. |
| 트리거 | 사용자가 구간을 선택하고 `F3`를 눌러 수정 모드에 들어간 뒤, 꼭짓점을 옮기고 **저장**을 누른다. |

**주 흐름**

1. 사용자가 지도에서 구간을 클릭한다. 선택된 면이 강조되고 편집 대상이 된다.
2. `F3`를 누르면 `Modify` + `Snap` 인터랙션이 켜진다. 상태줄에 "수정 모드 (F3로 종료)"가 표시된다.
3. 사용자가 꼭짓점을 끌어 옮긴다. 이동 중 이웃 구간의 꼭짓점·경계선에 가까워지면 `Snap`이 좌표를 붙여 준다.
4. 면이 즉시 다시 그려지고, 저장 버튼이 활성화된다. 변경 이력은 **클라이언트 실행취소 스택**에 쌓인다.
5. 사용자가 **저장**을 누른다.
6. OpenLayers가 선택된 Feature의 형상을 GeoJSON `MultiPolygon`으로 직렬화하고, 화면에서 읽은 `version`과 함께 보낸다.

   ```http
   PUT /api/roads/12/geometry
   Content-Type: application/json

   { "geometry": { "type": "MultiPolygon", "coordinates": [ ... ] },
     "version": 3,
     "editorName": "김현우",
     "note": "항공사진 대조 후 서쪽 경계 보정" }
   ```

7. API가 형식을 검사한다: `MultiPolygon`인지(아니면 `ST_Multi`로 정규화), 좌표가 경위도 범위 안인지, `SRID`가 4326인지.
8. API가 **위상 검증**을 수행한다.
   - `SELECT ST_IsValid(?)` → 거짓이면 `ST_IsValidReason`으로 사유를 받아 **E1**.
   - 같은 `district_name`의 다른 구간과 `ST_Overlaps(?, geom)` → 참이면 겹친 구간 목록을 받아 **E2**(경고).
9. API가 트랜잭션을 연다.
10. `UPDATE road_segments SET geom = ST_GeomFromGeoJSON(?), version = version + 1, updated_at = now() WHERE id = ? AND version = ?` 를 실행한다.
11. 갱신 행 수가 1이면, 같은 트랜잭션에서 `road_edit_history`에 `before_geom`(DB의 기존 형상), `after_geom`(새 형상), `editor_name`, `note`, `action_type='SHAPE_EDIT'`을 INSERT한다.
12. 커밋하고 `200 OK`와 새 `version`을 반환한다.
13. 화면이 새 `version`을 반영하고, 실행취소 스택을 비우며, 상태줄에 "저장 완료 (v4)"를 표시한다.

**시퀀스 다이어그램**

```mermaid
sequenceDiagram
    autonumber
    actor W as 작업자
    participant OL as OpenLayers
    participant API as Spring Boot
    participant DB as PostGIS

    W->>OL: 구간 선택 후 F3 (Modify + Snap)
    W->>OL: 꼭짓점 드래그 (이웃 경계에 스냅)
    W->>OL: 저장 클릭
    OL->>API: PUT /api/roads/12/geometry (geometry, version=3)
    Note over API: 형식 검사 (MultiPolygon · SRID 4326 · 좌표 범위)
    API->>DB: ST_IsValid(새 형상)
    DB-->>API: true
    API->>DB: ST_Overlaps(새 형상, 같은 구역 다른 구간)
    DB-->>API: false (겹침 없음)
    API->>DB: BEGIN
    API->>DB: UPDATE road_segments SET geom=..., version=version+1 WHERE id=12 AND version=3
    DB-->>API: 1 row
    API->>DB: INSERT road_edit_history (before_geom, after_geom, SHAPE_EDIT)
    API->>DB: COMMIT
    API-->>OL: 200 OK (newVersion = 4)
    OL-->>W: 상태줄 "저장 완료 (v4)", 실행취소 스택 초기화
```

**대안 흐름**

- **A1. 스냅으로 이웃 구간과 경계를 공유** → 두 면이 선을 공유하므로 `ST_Overlaps`는 거짓이다(겹침 경고 없음).
- **A2. 저장 전 실수** → `Ctrl+Z`로 직전 편집을 되돌린다(FR-05). 여러 번 되돌릴 수 있다.
- **A3. 형상을 바꾸지 않고 저장** → 좌표가 동일하면 DB 갱신·이력 기록을 생략하고 `200 OK`("변경 없음")로 응답한다.
- **A4. 저장하지 않고 구간 선택을 바꿈** → "저장하지 않은 변경이 있습니다" 확인 창을 띄운다.
- **A5. 일부만 고치고 나중에 이어서** → 저장 후 상태를 바꾸지 않으면 `IN_PROGRESS`가 유지되어 다음에 이어서 작업할 수 있다.

**예외 흐름**

| ID | 상황 | 시스템 응답 | 사용자가 할 일 |
| --- | --- | --- | --- |
| E1 | 형상이 스스로 꼬임(자기교차) | `400` + `ST_IsValidReason` 사유. 꼬인 지점을 지도에 표시 | 꼭짓점을 조정해 다시 저장 |
| E2 | 다른 구간과 면적이 겹침 | `409` 대신 **경고 응답**(겹친 구간 목록). 화면은 "○○로와 겹칩니다. 계속할까요?" 확인 창 | 실제 겹침이면 수정, 고가·지하차도처럼 정상이면 계속 |
| E3 | 그 사이 다른 사람이 먼저 저장 (`version` 불일치, 갱신 행 0) | `409 Conflict` + "다른 사람이 먼저 저장했습니다(현재 v4)." | 최신 형상을 다시 불러온 뒤 작업 내용을 재적용 |
| E4 | GeoJSON 파싱 실패 / 타입·SRID 불일치 | `400` + 구체적 사유 | 브라우저 새로고침 후 재시도 |
| E5 | DB 연결 끊김 | `503` + 안내. **트랜잭션 롤백**으로 형상·이력 모두 원상 복구 | 잠시 후 다시 저장 |
| E6 | (Step 3) 다른 작업자의 구역 | `403` | 배정받은 구역만 편집 |

**사후조건**
- `road_segments`의 `geom`, `version`(+1), `updated_at`이 갱신된다.
- `road_edit_history`에 `SHAPE_EDIT` 이력 1건이 남는다(전/후 형상 포함).
- (Step 3) 실폭도로(면)–도로구간(선) 정합성 판정 결과(중첩/인접·속성 일치 여부)가 저장 응답과 이력 `note`에 함께 남는다(FR-10).
- 실패한 경우 형상·버전·이력 모두 변경 전과 같다.

---

### UC-03 · 도로 면 분할

**개요** — 한 구간을 두 구간으로 나눠야 할 때(도로명이 바뀌는 교차로, 구역 경계 통과 지점 등) 면을 자른다.

| 항목 | 내용 |
| --- | --- |
| 액터 | 작업자(주) |
| 관련 요구사항 | FR-04, FR-06, NFR-C-03 |
| 사전조건 | ① 대상 구간이 선택되어 있다. ② 상태가 `IN_PROGRESS`다. |
| 트리거 | 사용자가 `F2`를 눌러 분할 도구를 켜고, 면을 가로지르는 선을 그은 뒤 확인한다. |

**주 흐름**

1. 사용자가 구간을 선택하고 `F2`를 누른다. 분할 도구가 활성화되고 상태줄에 "분할: 면을 가로지르는 선을 그으세요"가 표시된다.
2. 사용자가 면을 완전히 가로지르는 선을 긋는다. 미리보기로 잘린 두 조각이 점선으로 보인다.
3. 사용자가 **확인**을 누른다.
4. 화면이 `POST /api/roads/{id}/split`에 분할선 좌표와 `version`을 보낸다.
5. API가 분할선이 면을 실제로 두 조각으로 나누는지 확인한다(`ST_Split`, 결과가 2개 이상인지).
6. 두 조각 각각에 대해 위상 검증(`ST_IsValid`)을 수행한다.
7. 트랜잭션을 연다.
   - 기존 구간(A): `geom`을 한쪽 조각으로 갱신, `version+1`, `updated_at` 갱신.
   - 새 구간(B): 같은 `road_name`·`district_name`·`assigned_worker`로 INSERT, `status='IN_PROGRESS'`, `version=0`.
   - 이력: A에 대해 `SHAPE_EDIT`(before = 원래 면, after = A 조각). note에 "면 분할: 구간 B 신규 생성".
8. 커밋하고 두 구간의 id·version을 반환한다.
9. 화면이 두 면을 다시 그리고 새 구간을 선택 상태로 둔다.

**대안 흐름**

- **A1. 분할 결과가 3조각 이상** → 가장 큰 조각을 A로 두고, 나머지를 각각 새 구간(B, C…)으로 만든다. 이력에는 생성된 구간 수를 note로 남긴다.
- **A2. 한쪽 조각이 지나치게 작음**(예: 면적 1㎡ 미만) → "분할 결과가 너무 작은 조각을 만듭니다" 경고 후 계속/취소 선택.
- **A3. 분할을 취소** → `Ctrl+Z` 또는 도구 종료. 서버 요청은 나가지 않는다.

**예외 흐름**

| ID | 상황 | 시스템 응답 |
| --- | --- | --- |
| E1 | 분할선이 면을 완전히 가로지르지 않음 | `400` + "선이 면을 가로지르지 않습니다. 면의 양쪽 경계를 넘도록 그어 주세요." |
| E2 | 조각 중 하나가 유효하지 않음(꼬임) | `400` + 사유. **UPDATE·INSERT 모두 롤백** |
| E3 | `version` 불일치 | `409 Conflict`. 분할 취소, 최신 상태로 다시 로드 |
| E4 | 상태가 `DONE`인 구간을 분할 시도 | `409` + "완료된 구간입니다. 검수자에게 재작업을 요청하세요." |

**사후조건**
- 구간이 1개 → 2개(또는 그 이상)로 늘어난다.
- 두 구간은 서로 **경계만 접하고**(`ST_Touches` = true) **면적은 겹치지 않는다**(`ST_Overlaps` = false).
- 두 구간의 면적 합 = 분할 전 면적(오차 0.1% 이내).
- 분할 이력이 `road_edit_history`에 남는다.

---

### UC-04 · 수정 이력 전/후 비교 확인

**개요** — 검수자가 `DONE`이 된 구간의 **수정 전 형상과 수정 후 형상을 같은 지도에 겹쳐** 보고 적합 여부를 판정한다.

| 항목 | 내용 |
| --- | --- |
| 액터 | 검수자(주), 작업자(열람, 본인 구역) |
| 관련 요구사항 | FR-08, FR-07(되돌리기), NFR-D-03 |
| 사전조건 | ① 대상 구간의 상태가 `DONE`이다. ② `road_edit_history`에 해당 구간 이력이 1건 이상 있다. |
| 트리거 | 검수자가 상태 필터를 `DONE`으로 두고 구간을 선택해 **검수** 버튼을 누른다. |

**주 흐름**

1. 검수자가 `DONE` 구간 목록(또는 지도)에서 구간을 선택한다.
2. 검수 화면이 `GET /api/roads/{id}/history`를 호출한다. 각 이력은 편집자·시각·`action_type`·`note`·전/후 GeoJSON으로 구성된다.
3. 화면이 이력 목록을 최신순으로 보여 주고, 가장 최근 `SHAPE_EDIT`을 기본 선택한다.
4. 지도에 두 형상을 겹쳐 그린다.
   - **수정 전**: 빨간 점선 윤곽 (채움 없음)
   - **수정 후**: 파란 반투명 면
   - **차이 영역**: `ST_SymDifference(before_geom, after_geom)` 를 노란색으로 강조
5. 화면 하단에 변경 정보를 수치로 표시한다: 변경 면적(㎡), 경계 이동 최대 거리(m), 겹침 경고 여부.
6. 검수자가 확대·이동하며 **레이어 패널에서 켠 항공사진과도 대조**한다.
7. 판정한다.
   - **적합** → 이력에 `action_type='REVIEW'`, `note="검수 완료 — 이상 없음"`을 기록한다. 구간은 `DONE`으로 유지된다.
   - **부적합** → **UC-05**로 이동해 `DONE → IN_PROGRESS`로 되돌리고, 작업자에게 **직접 교육**한다.

**대안 흐름**

- **A1. 이력이 여러 건** → "최초 상태 ↔ 현재", "직전 상태 ↔ 현재", "특정 이력 ↔ 현재" 중 기준을 선택한다.
- **A2. 최초 등록 건(`before_geom IS NULL`)** → "비교 대상 없음(최초 등록)"으로 표시하고 수정 후 형상만 보여 준다.
- **A3. 상태 변경 이력(`STATUS_CHANGE`)** → 형상이 같으므로 겹쳐 보기 대신 "상태 변경: IN_PROGRESS → DONE"만 표시한다.
- **A4. 작업자가 본인 구역 이력을 열람** → 전/후 비교는 볼 수 있지만 판정 버튼은 보이지 않는다(Step 3 권한).

**예외 흐름**

| ID | 상황 | 시스템 응답 |
| --- | --- | --- |
| E1 | 해당 구간 이력이 없음(`before_geom`도 없음) | "이 구간에는 수정 이력이 없습니다. 최초 등록 상태입니다." |
| E2 | 형상 GeoJSON 변환 실패 | `500` + 안내. 이력 원본은 DB에 그대로 남아 있어 데이터 손실 없음 |
| E3 | (Step 3) 검수 권한 없음 | `403` |

**사후조건**
- 판정 결과가 `road_edit_history`에 `REVIEW` 이력으로 남는다(누가·언제·무엇을 판정했는지).
- 부적합이면 구간 상태가 `IN_PROGRESS`로 바뀌고 `assigned_worker`에게 재작업이 배정된다.

---

### UC-05 · 작업 상태 변경

**개요** — 구간의 진행 상태를 `TODO` → `IN_PROGRESS` → `DONE` 3단계로 옮긴다. 검수자는 `DONE`을 되돌려 재작업을 지시한다.

| 항목 | 내용 |
| --- | --- |
| 액터 | 작업자(시작·완료·취소), 검수자(되돌리기) |
| 관련 요구사항 | FR-07, NFR-D-04 |
| 사전조건 | ① 구간이 조회되어 있다. ② 요청한 전이가 허용된 전이다(아래 표). |
| 트리거 | 사용자가 상세 패널에서 **작업 시작 / 작업 완료 / 작업 취소 / 재작업** 버튼을 누른다. |

**허용 전이**

| 현재 상태 | 다음 상태 | 누가 | 의미 |
| --- | --- | --- | --- |
| `TODO` | `IN_PROGRESS` | 작업자 | 작업 시작. `assigned_worker`에 본인 이름 기록 |
| `IN_PROGRESS` | `TODO` | 작업자 | 작업 취소(다른 구간으로 이동 등) |
| `IN_PROGRESS` | `DONE` | 작업자 | 작업 완료 → 검수 대기 |
| `DONE` | `IN_PROGRESS` | 검수자 | 재작업 지시 |
| `DONE` | `TODO` | 검수자 | 전면 재작업(형상 폐기하지 않고 상태만 초기화) |
| 그 외 | — | — | `409` 거부 |

**주 흐름 (작업 완료 예시)**

1. 작업자가 상세 패널에서 **작업 완료**를 누른다.
2. 화면이 `PATCH /api/roads/{id}/status`에 `{ "status": "DONE", "version": 4, "actorName": "김현우" }`를 보낸다.
3. API가 전이 규칙을 검사한다(`IN_PROGRESS → DONE` 허용).
4. 트랜잭션에서 `UPDATE road_segments SET status='DONE', version=version+1, updated_at=now() WHERE id=? AND version=?` 실행.
5. 갱신 행이 1이면 `road_edit_history`에 `action_type='STATUS_CHANGE'`, `before_geom = after_geom = geom`, `note="IN_PROGRESS → DONE (작업 완료)"`를 INSERT.
6. `200 OK`와 새 `version` 반환. 화면의 면 색이 초록으로 바뀌고 범례·진행률이 갱신된다.

**대안 흐름**

- **A1. 작업 시작 시 이미 다른 작업자가 배정됨** → "이미 김현우 님이 작업 중입니다. 그래도 시작할까요?" 확인 후 진행하면 `assigned_worker`가 바뀐다.
- **A2. 같은 상태로 다시 요청** → 아무 것도 바꾸지 않고 `200 OK`("변경 없음"). 이력을 남기지 않는다.
- **A3. 검수자가 `DONE → TODO`** → 재작업 사유는 시스템 필드가 아니라 교육으로 전달. `note`에는 "검수자 재작업 지시"만 남긴다.

**예외 흐름**

| ID | 상황 | 시스템 응답 |
| --- | --- | --- |
| E1 | 허용되지 않는 전이(예: `TODO → DONE`) | `409` + 현재 상태와 허용 전이 목록 |
| E2 | `version` 불일치 | `409` + 최신 상태 안내. 화면을 새로 고친다 |
| E3 | (Step 3) 작업자가 `DONE`을 되돌리려 함 | `403` |
| E4 | 존재하지 않는 구간 id | `404` |

**사후조건** — 상태·`version`·`updated_at`이 갱신되고, `STATUS_CHANGE` 이력 1건이 남는다.

---

## 7. 보조 유스케이스 (요약)

| ID | 유스케이스 | 주 흐름 요약 | 단계 |
| --- | --- | --- | --- |
| UC-06 | 레이어 패널 표시 제어 (ON/OFF) | 왼쪽 레이어 패널에 레이어를 쌓인 순서대로 나열하고, 체크박스로 각 레이어를 켜고 끈다. 기본 구성은 정비 대상 도로(편집·참고)·OSM·VWorld 일반지도·VWorld 항공사진. 편집 레이어는 반투명(0.35)으로 아래 레이어를 비추게 하고, 항공사진은 도로 경계·중앙분리대 확인용으로 쓴다. 레이어 하나가 실패해도 그 레이어만 비고 나머지는 동작하며, 체크 상태는 브라우저에 기억된다. 추후 연속지적도 등 공공 API 레이어를 같은 목록에 추가한다. | Step 1(OSM·WMS) / Step 3(VWorld) |
| UC-07 | 로그인 및 권한 확인 | 아이디·비밀번호로 로그인하면 역할(`ROLE_WORKER`/`ROLE_REVIEWER`)이 세션에 담긴다. 이후 모든 API 요청은 세션의 사용자로 처리되고 `editor_name`은 요청 본문이 아니라 세션에서 온다. | Step 3 |
| UC-08 | 상태별 필터·진행률 | 상태 체크박스로 `TODO`/`IN_PROGRESS`/`DONE`을 켜고 끈다. 구역 단위로 "전체 N건 / 완료 M건 / 진행률 %"를 표시한다. | Step 2 |
| UC-09 | 실폭도로–도로구간 정합성 판정 | 작업자가 실폭도로(면)를 저장할 때, 같은 도로명의 **도로구간(선)** 과 ① 핵심 속성(도로명·행정구역) 일치 여부를 비교하고 ② 공간 관계를 자동 판정한다. 선이 면 안에 포함·통과하면 **중첩**(`ST_Intersects`, 완전 포함은 `ST_Contains`) · 면 밖이면 **인접**(`ST_DWithin`, 기본 5m) · 반경 안에 비교할 선이 없으면 **미대응**으로 분류한다. 판정 결과와 근거(함수·최소 거리·대응 선 id)는 저장 응답·상세 패널·이력 `note`에 남기고, 도로구간(선) 레이어는 레이어 패널에서 참고 레이어로 켜 겹쳐 본다. 판정은 형상을 바꾸지 않는 읽기 전용 계산이다. | Step 3 |

---

## 8. 유스케이스 ↔ 요구사항 ↔ 데이터 대응

| 유스케이스 | 요구사항 | 읽는 테이블 | 쓰는 테이블 | 핵심 공간 연산 |
| --- | --- | --- | --- | --- |
| UC-01 | FR-01 | `road_segments` | — | `ST_Intersects`, `ST_MakeEnvelope`, `ST_AsGeoJSON` |
| UC-02 | FR-03·05·06 | `road_segments` | `road_segments`, `road_edit_history` | `ST_IsValid`, `ST_IsValidReason`, `ST_Overlaps`, `ST_GeomFromGeoJSON` |
| UC-03 | FR-04·06 | `road_segments` | `road_segments` (UPDATE+INSERT), `road_edit_history` | `ST_Split`, `ST_IsValid`, `ST_Touches` |
| UC-04 | FR-08 | `road_edit_history`, `road_segments` | `road_edit_history`(REVIEW) | `ST_SymDifference`, `ST_Area`, `ST_Distance` |
| UC-05 | FR-07 | `road_segments` | `road_segments`, `road_edit_history` | — |
| UC-06 | FR-02 | — (외부 타일·WMS) | — | — |
| UC-09 | FR-10 | `road_segments`, (Step 3) 도로구간 선 테이블(가칭 `road_centerlines`) | — (판정 결과는 이력 `note`, 통계가 필요하면 별도 링크 테이블) | `ST_Contains`, `ST_Intersects`, `ST_DWithin`, GiST |

---

## 9. 변경 이력

| 버전 | 날짜 | 변경 내용 |
| --- | --- | --- |
| v1.2 | 2026-11-28 | 액터를 작업자·검수자·외부 지도 소스로 정리. UC-09 실폭도로–도로구간 정합성 판정(FR-10) 추가 |
| v1.1 | 2026-11-28 | UC-06을 레이어 패널 표시 제어(ON/OFF)로 변경 |
| v1.0 | 2026-11-28 | 최초 작성 |
