-- ============================================================================
--  road-geometry-platform / Step 1 : 스키마(DDL) + 샘플 데이터
-- ----------------------------------------------------------------------------
--  도로 형상 정비 업무를 웹에서 하기 위한 최소 뼈대입니다.
--  · 도로 객체는 "선(LineString)"이 아니라 "면(MultiPolygon)"입니다.
--    → ArcMap에서 폴리곤으로 도로 경계를 그려 정비하던 방식과 같습니다.
--    → 면이어야 면적·경계 오차 검수, 다른 레이어와의 겹침 검사가 가능합니다.
--  · 좌표계는 WGS84 경위도(SRID 4326)입니다. GeoServer/OpenLayers와 바로 맞습니다.
--
--  실행 방법
--    1) pgAdmin → Databases → gis_db 우클릭 → Query Tool
--    2) 이 파일 내용을 붙여넣고 F5(전체 실행)
--    3) 마지막 SELECT 두 개로 결과를 눈으로 확인
--  ※ 몇 번을 실행해도 같은 결과가 되도록 테이블을 먼저 DROP 합니다.
--     (샘플 데이터만 지우고 싶다면 아래 "샘플 데이터" 구역부터 다시 실행)
-- ============================================================================

-- 0) PostGIS 확장 -------------------------------------------------------------
--    gis_db에 아직 postgis 확장이 없으면 만들어 줍니다. (이미 있으면 아무 일도 안 함)
--    "extension postgis is not available" 오류가 나면 PostGIS 설치가 안 된 것이므로
--    Application Stack Builder로 PostGIS 3.x를 추가 설치해야 합니다.
CREATE EXTENSION IF NOT EXISTS postgis;


-- 1) 기존 테이블 정리 ---------------------------------------------------------
--    자식 테이블(이력)부터 지워야 외래키에 걸리지 않습니다.
DROP TABLE IF EXISTS road_edit_history;
DROP TABLE IF EXISTS road_segments;


-- 2) road_segments : 정비 대상 도로 구간(면) ---------------------------------
CREATE TABLE road_segments (
    id              BIGSERIAL      PRIMARY KEY,                     -- 구간 고유번호
    road_name       VARCHAR(200)   NOT NULL,                        -- 도로명 (예: 통일로)
    district_name   VARCHAR(100)   NOT NULL,                        -- 행정구역 (시·구 단위, 예: 서울특별시 서대문구)
    assigned_worker VARCHAR(100),                                   -- 담당 작업자 (미배정이면 NULL)
    status          VARCHAR(20)    NOT NULL DEFAULT 'TODO',         -- 작업 상태
    review_comment  TEXT,                                           -- 검수 의견 (반려 사유 등)
    geom            GEOMETRY(MultiPolygon, 4326) NOT NULL,          -- 도로 경계면 (경위도)
    version         BIGINT         NOT NULL DEFAULT 0,              -- 수정 횟수 (동시 수정 충돌 방지용)
    created_at      TIMESTAMP      NOT NULL DEFAULT now(),          -- 등록 시각
    updated_at      TIMESTAMP      NOT NULL DEFAULT now(),          -- 마지막 수정 시각

    -- 상태는 아래 5가지 값만 허용합니다. (오타로 엉뚱한 상태가 들어가는 것을 DB가 막아 줌)
    CONSTRAINT ck_road_segments_status CHECK (
        status IN ('TODO', 'IN_PROGRESS', 'REVIEW_REQUESTED', 'APPROVED', 'REJECTED')
    )
);

COMMENT ON TABLE  road_segments IS '정비 대상 도로 구간. 도로 한 구간을 면(MultiPolygon)으로 저장한다.';
COMMENT ON COLUMN road_segments.status IS 'TODO(미정비) / IN_PROGRESS(작업중) / REVIEW_REQUESTED(검수요청) / APPROVED(승인) / REJECTED(반려)';
COMMENT ON COLUMN road_segments.version IS '낙관적 락(optimistic lock)용. 수정할 때 WHERE version = ? 로 비교해 덮어쓰기 사고를 막는다.';

-- 지도 조회가 빨라지도록 공간 인덱스(GiST)를 만듭니다.
-- ST_Intersects(geom, 화면영역) 같은 질의가 인덱스를 타게 됩니다.
CREATE INDEX idx_road_segments_geom ON road_segments USING GIST (geom);

-- 상태별 필터(작업 목록 화면)용 일반 인덱스
CREATE INDEX idx_road_segments_status ON road_segments (status);
-- 담당자별 작업 목록용
CREATE INDEX idx_road_segments_worker ON road_segments (assigned_worker);


-- 3) road_edit_history : 형상 수정 이력(Before / After) ----------------------
--    "누가, 언제, 무엇을, 어떻게 바꿨는지"를 남깁니다.
--    정비 업무에서 실수를 되돌리고 검수 근거를 남기는 핵심 테이블입니다.
CREATE TABLE road_edit_history (
    id              BIGSERIAL      PRIMARY KEY,
    road_segment_id BIGINT         NOT NULL
                    REFERENCES road_segments(id) ON DELETE CASCADE, -- 구간이 지워지면 이력도 함께 삭제
    editor_name     VARCHAR(100)   NOT NULL,                        -- 수정한 작업자 이름
    before_geom     GEOMETRY(MultiPolygon, 4326),                   -- 수정 전 형상 (최초 등록이면 NULL)
    after_geom      GEOMETRY(MultiPolygon, 4326),                   -- 수정 후 형상
    action_type     VARCHAR(20)    NOT NULL,                        -- 어떤 종류의 변경인지
    note            TEXT,                                           -- 메모 (예: "배경지도 대조 후 서쪽 경계 보정")
    created_at      TIMESTAMP      NOT NULL DEFAULT now(),

    CONSTRAINT ck_road_edit_history_action CHECK (
        action_type IN ('SHAPE_EDIT', 'STATUS_CHANGE', 'REVIEW')
    )
);

COMMENT ON TABLE  road_edit_history IS '도로 형상/상태 변경 이력. Before/After 형상을 그대로 보관한다.';
COMMENT ON COLUMN road_edit_history.action_type IS 'SHAPE_EDIT(형상 수정) / STATUS_CHANGE(상태 변경) / REVIEW(검수 의견)';

CREATE INDEX idx_road_edit_history_segment ON road_edit_history (road_segment_id);
CREATE INDEX idx_road_edit_history_created ON road_edit_history (created_at);


-- ============================================================================
--  4) 샘플 데이터 : 서울 서대문구 독립문·천연동·충정로 부근
--     (대략 126.957~126.963E, 37.568~37.575N 범위 안의 좌표)
--     실제 지적도 형상이 아니라, 지도에서 눈으로 확인하기 위한 "샘플 면"입니다.
-- ============================================================================

-- (1) TODO : 독립문로 일부 — 아직 아무도 작업하지 않은 구간
INSERT INTO road_segments (road_name, district_name, assigned_worker, status, geom)
VALUES (
    '독립문로',
    '서울특별시 서대문구',
    NULL,
    'TODO',
    ST_GeomFromText(
        'MULTIPOLYGON(((
            126.958000 37.573400,
            126.960000 37.573520,
            126.960000 37.573760,
            126.958000 37.573640,
            126.958000 37.573400
        )))', 4326)
);

-- (2) IN_PROGRESS : 통일로 일부 — 담당자가 형상을 고치는 중
INSERT INTO road_segments (road_name, district_name, assigned_worker, status, geom)
VALUES (
    '통일로',
    '서울특별시 서대문구',
    '김현우',
    'IN_PROGRESS',
    ST_GeomFromText(
        'MULTIPOLYGON(((
            126.959780 37.570600,
            126.960060 37.570640,
            126.960020 37.572860,
            126.959740 37.572820,
            126.959780 37.570600
        )))', 4326)
);

-- (3) REVIEW_REQUESTED : 충정로 일부
--     중앙분리대 때문에 차도가 두 면으로 나뉜 구간 → MultiPolygon의 두 번째 파트
--     (MULTIPOLYGON((( ... )), (( ... )))  ← 괄호 한 겹이 폴리곤 하나)
INSERT INTO road_segments (road_name, district_name, assigned_worker, status, review_comment, geom)
VALUES (
    '충정로',
    '서울특별시 서대문구',
    '이서연',
    'REVIEW_REQUESTED',
    '왕복 차도 경계를 각각 보정했습니다. 검수 부탁드립니다.',
    ST_GeomFromText(
        'MULTIPOLYGON(
            ((
                126.960400 37.568820,
                126.962300 37.568960,
                126.962300 37.569160,
                126.960400 37.569020,
                126.960400 37.568820
            )),
            ((
                126.960400 37.568500,
                126.962300 37.568640,
                126.962300 37.568840,
                126.960400 37.568700,
                126.960400 37.568500
            ))
        )', 4326)
);

-- (4) APPROVED : 천연동길 일부 — 검수 통과한 구간
INSERT INTO road_segments (road_name, district_name, assigned_worker, status, review_comment, geom)
VALUES (
    '천연동길',
    '서울특별시 서대문구',
    '박정민',
    'APPROVED',
    '배경지도와 대조 완료. 승인합니다.',
    ST_GeomFromText(
        'MULTIPOLYGON(((
            126.961000 37.571680,
            126.961980 37.571720,
            126.961980 37.571820,
            126.961000 37.571780,
            126.961000 37.571680
        )))', 4326)
);


-- 5) 샘플 수정 이력 ------------------------------------------------------------
--    (도로명으로 구간을 찾아 넣습니다. id를 직접 적지 않아도 됩니다.)

-- 천연동길 : "수정 전(조금 좁았던 면)" → "지금 형상" 으로 형상을 고친 기록
INSERT INTO road_edit_history (road_segment_id, editor_name, before_geom, after_geom, action_type, note)
SELECT id,
       '박정민',
       ST_GeomFromText(
           'MULTIPOLYGON(((
               126.961000 37.571700,
               126.961980 37.571740,
               126.961980 37.571800,
               126.961000 37.571760,
               126.961000 37.571700
           )))', 4326),
       geom,
       'SHAPE_EDIT',
       '배경지도 대조 후 도로 남쪽 경계를 약 4m 넓힘'
FROM road_segments
WHERE road_name = '천연동길';

-- 충정로 : 검수 요청으로 상태를 바꾼 기록 (형상 변경 없음 → before_geom = after_geom)
INSERT INTO road_edit_history (road_segment_id, editor_name, before_geom, after_geom, action_type, note)
SELECT id,
       '이서연',
       geom,
       geom,
       'STATUS_CHANGE',
       'IN_PROGRESS → REVIEW_REQUESTED (검수 요청)'
FROM road_segments
WHERE road_name = '충정로';


-- ============================================================================
--  6) 확인용 조회 (실행 결과 창에서 눈으로 보세요)
-- ============================================================================

-- (a) 구간 목록 + 좌표 범위 + 면적
SELECT id,
       road_name,
       district_name,
       assigned_worker,
       status,
       version,
       ST_GeometryType(geom)                       AS geom_type,
       ST_SRID(geom)                               AS srid,
       ROUND(ST_Area(geom::geography)::numeric, 1) AS area_m2,
       ST_AsText(ST_Envelope(geom))                AS bbox
FROM road_segments
ORDER BY id;

-- (b) 화면 영역(BBOX) 안의 구간만 GeoJSON으로 뽑는 예시
--     → Spring Boot의 GET /api/roads 가 내부에서 하는 일과 같은 질의입니다.
SELECT json_build_object(
           'type', 'Feature',
           'id', id,
           'geometry', ST_AsGeoJSON(geom)::json,
           'properties', json_build_object(
               'roadName', road_name,
               'status', status
           )
       )::text AS feature_geojson
FROM road_segments
WHERE ST_Intersects(
          geom,
          ST_MakeEnvelope(126.957, 37.568, 126.963, 37.575, 4326)  -- 서대문구 기본 BBOX
      )
ORDER BY id;
