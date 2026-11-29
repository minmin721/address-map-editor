-- ============================================================================
--  road-geometry-platform / Step 1 : 스키마(DDL) + 샘플 데이터
-- ----------------------------------------------------------------------------
--  도로 형상 정비 업무를 웹에서 하기 위한 최소 뼈대입니다.
--  · 정비 대상은 "실폭도로(면)"이고, 테이블은 road_polygons 입니다.
--    → 도로가 실제로 차지하는 폭을 가진 영역이며, 한 행이 면(Polygon) 하나입니다.
--    → 면이어야 면적·경계 오차를 계산하고, 항공사진과 대조해 검수할 수 있습니다.
--  · 참고 레이어인 "도로구간(선)"은 road_centerlines 입니다. (LineString)
--    정비 대상이 아니라, 실폭도로(면)와 짝이 맞는지 눈으로 대조하는 기준입니다.
--  · 두 테이블은 도로 속성(road_type, road_no)으로 짝을 짓습니다. 도로구간(선)이
--    도로 종류와 도로 고유 번호를 가지고 있고, 작업 처음에 실폭도로(면)가 그 두
--    값을 물려받습니다. 그 뒤로는 이 두 값으로 대응을 찾습니다.
--  · 좌표계는 WGS84 경위도(SRID 4326)입니다. GeoServer/OpenLayers와 바로 맞습니다.
--
--  실행 방법
--    1) pgAdmin → Databases → gis_db 우클릭 → Query Tool
--    2) 이 파일 내용을 붙여넣고 F5(전체 실행)
--    3) 마지막 SELECT 들로 결과를 눈으로 확인
--  ※ 몇 번을 실행해도 같은 결과가 되도록 테이블을 먼저 DROP 합니다.
--     (샘플 데이터만 지우고 싶다면 아래 "샘플 데이터" 구역부터 다시 실행)
-- ============================================================================

-- 0) PostGIS 확장 -------------------------------------------------------------
--    gis_db에 아직 postgis 확장이 없으면 만들어 줍니다. (이미 있으면 아무 일도 안 함)
--    "extension postgis is not available" 오류가 나면 PostGIS 설치가 안 된 것이므로
--    Application Stack Builder로 PostGIS 3.x를 추가 설치해야 합니다.
CREATE EXTENSION IF NOT EXISTS postgis;


-- 1) 기존 테이블 정리 ---------------------------------------------------------
DROP TABLE IF EXISTS road_polygons    CASCADE;
DROP TABLE IF EXISTS road_centerlines CASCADE;


-- 2) road_polygons : 실폭도로(면) — 정비 대상 --------------------------------
CREATE TABLE road_polygons (
    id              BIGSERIAL      PRIMARY KEY,                     -- 면 고유번호
    road_name       VARCHAR(200)   NOT NULL,                        -- 도로명 (예: 통일로)
    district_name   VARCHAR(100)   NOT NULL,                        -- 행정구역 (시·구 단위, 예: 서울특별시 서대문구)
    assigned_worker VARCHAR(100),                                   -- 담당 작업자 (미배정이면 NULL)
    walk            SMALLINT       NOT NULL DEFAULT 0,              -- 작업 상태: 0=미완료, 1=완료
    is_target       BOOLEAN        NOT NULL DEFAULT TRUE,           -- 정비대상 여부 (false면 조회에서 제외)
    road_type       SMALLINT,                                       -- 도로 종류: 1 대로 / 2 중로 / 3 소로 / 4 골목길
    road_no         VARCHAR(50),                                    -- 도로 고유 번호 (속성 일치 전에는 NULL)
    overlap_type    VARCHAR(20),                                    -- 작업자가 고른 도로구간과의 관계
    geom            GEOMETRY(Polygon, 4326) NOT NULL,               -- 도로 경계면 (경위도, 단일 면)
    version         BIGINT         NOT NULL DEFAULT 0,              -- 수정 횟수 (동시 수정 충돌 방지용)
    created_at      TIMESTAMP      NOT NULL DEFAULT now(),          -- 등록 시각
    updated_at      TIMESTAMP      NOT NULL DEFAULT now(),          -- 마지막 수정 시각

    -- 작업 상태는 0(미완료) / 1(완료) 두 값만 허용합니다.
    CONSTRAINT ck_road_polygons_walk CHECK (
        walk IN (0, 1)
    ),
    -- 도로 종류는 1~4 등급만 허용합니다. (속성 일치 전에는 NULL)
    CONSTRAINT ck_road_polygons_road_type CHECK (
        road_type IS NULL OR road_type BETWEEN 1 AND 4
    ),
    -- 작업자가 고르는 관계는 중첩(OVERLAY) / 인접(ADJACENT) 두 값만 허용합니다. (미선택은 NULL)
    CONSTRAINT ck_road_polygons_overlap_type CHECK (
        overlap_type IS NULL OR overlap_type IN ('OVERLAY', 'ADJACENT')
    )
);

COMMENT ON TABLE  road_polygons IS '실폭도로(면). 정비 대상 도로 한 구간을 면(Polygon) 하나로 저장한다.';
COMMENT ON COLUMN road_polygons.walk IS '작업 상태. 0=미완료, 1=완료.';
COMMENT ON COLUMN road_polygons.is_target IS '정비대상 여부. false인 면은 작업 대상이 아니므로 조회 API에서 제외한다.';
COMMENT ON COLUMN road_polygons.road_type IS '도로 종류. 1=대로, 2=중로, 3=소로, 4=골목길. 숫자가 클수록 좁은 길이다. 도로구간(선)의 값을 물려받기 전에는 NULL.';
COMMENT ON COLUMN road_polygons.road_no IS '도로 고유 번호. 같은 도로의 구간·면은 같은 값을 가진다. 도로구간(선)의 값을 물려받기 전에는 NULL.';
COMMENT ON COLUMN road_polygons.overlap_type IS '도로구간(선)과의 관계를 작업자가 고른 값. OVERLAY(중첩) / ADJACENT(인접). 시스템은 참고 결과만 보여 주고 덮어쓰지 않는다.';
COMMENT ON COLUMN road_polygons.version IS '낙관적 락(optimistic lock)용. 수정할 때 WHERE version = ? 로 비교해 덮어쓰기 사고를 막는다.';

-- 지도 조회가 빨라지도록 공간 인덱스(GiST)를 만듭니다.
-- ST_Intersects(geom, 화면영역) 같은 질의가 인덱스를 타게 됩니다.
CREATE INDEX idx_road_polygons_geom ON road_polygons USING GIST (geom);

-- 정비대상만 골라 조회하는 조건용
CREATE INDEX idx_road_polygons_target ON road_polygons (is_target);
-- 상태별 필터(작업 목록 화면)용 일반 인덱스
CREATE INDEX idx_road_polygons_walk ON road_polygons (walk);
-- 담당자별 작업 목록용
CREATE INDEX idx_road_polygons_worker ON road_polygons (assigned_worker);
-- 도로 속성(종류·고유 번호)으로 도로구간(선)과의 짝 조회용
CREATE INDEX idx_road_polygons_road ON road_polygons (road_type, road_no);


-- 3) road_centerlines : 도로구간(선) — 참고 레이어 ----------------------------
CREATE TABLE road_centerlines (
    id              BIGSERIAL      PRIMARY KEY,                     -- 선 고유번호
    road_name       VARCHAR(200)   NOT NULL,                        -- 도로명
    district_name   VARCHAR(100)   NOT NULL,                        -- 행정구역 (시·구 단위)
    road_type       SMALLINT       NOT NULL,                        -- 도로 종류: 1 대로 / 2 중로 / 3 소로 / 4 골목길
    road_no         VARCHAR(50)    NOT NULL,                        -- 도로 고유 번호
    geom            GEOMETRY(LineString, 4326) NOT NULL,            -- 도로 중심선 (경위도)
    created_at      TIMESTAMP      NOT NULL DEFAULT now(),          -- 등록 시각

    -- 도로 종류는 1~4 등급만 허용합니다.
    CONSTRAINT ck_road_centerlines_road_type CHECK (
        road_type BETWEEN 1 AND 4
    )
);

COMMENT ON TABLE  road_centerlines IS '도로구간(선). 도로의 중심을 잇는 선이며, 정비 대상이 아니라 실폭도로(면)와의 관계를 대조하는 기준이다.';
COMMENT ON COLUMN road_centerlines.road_type IS '도로 종류. 1=대로, 2=중로, 3=소로, 4=골목길. 작업 처음에 실폭도로(면)가 이 값을 물려받는다.';
COMMENT ON COLUMN road_centerlines.road_no IS '도로 고유 번호. 작업 처음에 실폭도로(면)가 이 값을 물려받아 두 테이블의 짝이 된다.';

CREATE INDEX idx_road_centerlines_geom ON road_centerlines USING GIST (geom);
CREATE INDEX idx_road_centerlines_road ON road_centerlines (road_type, road_no);


-- ============================================================================
--  4) 샘플 데이터 : 서울 서대문구 독립문·천연동·충정로 부근
--     (대략 126.957~126.963E, 37.568~37.575N 범위 안의 좌표)
--     실제 지적도 형상이 아니라, 지도에서 눈으로 확인하기 위한 "샘플 면·선"입니다.
--     road_no 는 학습용 가상 도로 고유 번호(12자리: 시도 2 + 시군구 3 + 일련 7)입니다.
-- ============================================================================

-- (1) 미완료 : 독립문로 일부 — 아직 작업하지 않은 정비대상
INSERT INTO road_polygons (road_name, district_name, assigned_worker, walk, is_target, road_type, road_no, overlap_type, geom)
VALUES (
    '독립문로',
    '서울특별시 서대문구',
    NULL,
    0,
    TRUE,
    3,
    '111700000002',
    NULL,
    ST_GeomFromText(
        'POLYGON((
            126.958000 37.573400,
            126.960000 37.573520,
            126.960000 37.573760,
            126.958000 37.573640,
            126.958000 37.573400
        ))', 4326)
);

-- (2) 미완료 : 통일로 일부 — 담당 작업자가 배정된 구간
INSERT INTO road_polygons (road_name, district_name, assigned_worker, walk, is_target, road_type, road_no, overlap_type, geom)
VALUES (
    '통일로',
    '서울특별시 서대문구',
    '김현우',
    0,
    TRUE,
    1,
    '111700000001',
    'ADJACENT',
    ST_GeomFromText(
        'POLYGON((
            126.959780 37.570600,
            126.960060 37.570640,
            126.960020 37.572860,
            126.959740 37.572820,
            126.959780 37.570600
        ))', 4326)
);

-- (3) 완료 : 충정로 북측 차도 — 중앙분리대를 사이에 두고 남측과 나뉜 면 하나
INSERT INTO road_polygons (road_name, district_name, assigned_worker, walk, is_target, road_type, road_no, overlap_type, geom)
VALUES (
    '충정로',
    '서울특별시 서대문구',
    '이서연',
    1,
    TRUE,
    2,
    '111700000003',
    'OVERLAY',
    ST_GeomFromText(
        'POLYGON((
            126.960400 37.568820,
            126.962300 37.568960,
            126.962300 37.569160,
            126.960400 37.569020,
            126.960400 37.568820
        ))', 4326)
);

-- (4) 완료 : 충정로 남측 차도 — 북측과 별개의 면 객체(행)로 저장
INSERT INTO road_polygons (road_name, district_name, assigned_worker, walk, is_target, road_type, road_no, overlap_type, geom)
VALUES (
    '충정로',
    '서울특별시 서대문구',
    '이서연',
    1,
    TRUE,
    2,
    '111700000003',
    'OVERLAY',
    ST_GeomFromText(
        'POLYGON((
            126.960400 37.568500,
            126.962300 37.568640,
            126.962300 37.568840,
            126.960400 37.568700,
            126.960400 37.568500
        ))', 4326)
);

-- (5) 완료 : 천연동길 일부
INSERT INTO road_polygons (road_name, district_name, assigned_worker, walk, is_target, road_type, road_no, overlap_type, geom)
VALUES (
    '천연동길',
    '서울특별시 서대문구',
    '박정민',
    1,
    TRUE,
    4,
    '111700000004',
    'OVERLAY',
    ST_GeomFromText(
        'POLYGON((
            126.961000 37.571680,
            126.961980 37.571720,
            126.961980 37.571820,
            126.961000 37.571780,
            126.961000 37.571680
        ))', 4326)
);

-- (6) 정비대상 외 : 독립문로의 다른 부분 — 이번 과업 대상이 아니므로 조회에서 제외
INSERT INTO road_polygons (road_name, district_name, assigned_worker, walk, is_target, road_type, road_no, overlap_type, geom)
VALUES (
    '독립문로',
    '서울특별시 서대문구',
    '박정민',
    1,
    FALSE,
    NULL,
    NULL,
    NULL,
    ST_GeomFromText(
        'POLYGON((
            126.957200 37.574700,
            126.957900 37.574760,
            126.957900 37.574900,
            126.957200 37.574840,
            126.957200 37.574700
        ))', 4326)
);


-- 도로구간(선) 샘플 — 도로 종류·도로 고유 번호를 가지며, 위 면들이 같은 값을 물려받아 짝이 됩니다.
--  · 대부분은 면 안에 들어 있어 "중첩" 참고 결과가 나옵니다.
--  · 통일로 선은 면보다 길게 잡아 끝부분이 면 밖으로 벗어나므로 "인접" 참고 결과가 나옵니다.
--  · 충정로는 중앙분리대로 나뉜 북측·남측 차도의 중심선 두 개가 같은 도로 고유 번호를 가집니다.

INSERT INTO road_centerlines (road_name, district_name, road_type, road_no, geom)
VALUES
    ('독립문로', '서울특별시 서대문구', 3, '111700000002',
     ST_GeomFromText('LINESTRING(126.958100 37.573526, 126.959900 37.573636)', 4326)),
    ('통일로', '서울특별시 서대문구', 1, '111700000001',
     ST_GeomFromText('LINESTRING(126.959900 37.570000, 126.959900 37.573400)', 4326)),
    ('충정로', '서울특별시 서대문구', 2, '111700000003',
     ST_GeomFromText('LINESTRING(126.960500 37.568925, 126.962200 37.569065)', 4326)),
    ('충정로', '서울특별시 서대문구', 2, '111700000003',
     ST_GeomFromText('LINESTRING(126.960500 37.568605, 126.962200 37.568745)', 4326)),
    ('천연동길', '서울특별시 서대문구', 4, '111700000004',
     ST_GeomFromText('LINESTRING(126.961050 37.571730, 126.961930 37.571770)', 4326));


-- ============================================================================
--  5) 확인용 조회 (실행 결과 창에서 눈으로 보세요)
-- ============================================================================

-- (a) 실폭도로(면) 목록 + 상태 + 정비대상 여부 + 좌표 범위 + 면적
SELECT id,
       road_name,
       district_name,
       assigned_worker,
       walk,
       is_target,
       road_type,
       road_no,
       overlap_type,
       version,
       ST_GeometryType(geom)                       AS geom_type,
       ST_SRID(geom)                               AS srid,
       ROUND(ST_Area(geom::geography)::numeric, 1) AS area_m2,
       ST_AsText(ST_Envelope(geom))                AS bbox
FROM road_polygons
ORDER BY id;

-- (b) 도로구간(선) 목록
SELECT id,
       road_name,
       district_name,
       road_type,
       road_no,
       ST_GeometryType(geom) AS geom_type,
       ST_SRID(geom)         AS srid,
       ROUND(ST_Length(geom::geography)::numeric, 1) AS length_m
FROM road_centerlines
ORDER BY id;

-- (c) 실폭도로(면)별로 같은 도로 속성(road_type, road_no)의 도로구간(선)과 짝지은 결과
--     ST_Contains = true 인 선이 하나라도 있으면 "중첩" 참고, 없으면 "인접" 참고 (작업자 선택과 별개)
--     한 도로에 선이 여러 개(북측·남측 차도) 있을 수 있으므로 면 한 건이 여러 선과 함께 집계됩니다.
SELECT p.id            AS polygon_id,
       p.road_name     AS polygon_road,
       p.road_type,
       p.road_no,
       p.overlap_type  AS picked_by_worker,
       count(c.id)     AS centerline_count,
       count(*) FILTER (WHERE ST_Contains(p.geom, c.geom)) AS contained_count,
       CASE WHEN count(*) FILTER (WHERE ST_Contains(p.geom, c.geom)) > 0 THEN 'OVERLAY'
            ELSE 'ADJACENT' END AS hint,
       ROUND(min(ST_Distance(p.geom::geography, c.geom::geography))::numeric, 1) AS nearest_distance_m
FROM road_polygons p
LEFT JOIN road_centerlines c
       ON c.road_type = p.road_type
      AND c.road_no  = p.road_no
GROUP BY p.id, p.road_name, p.road_type, p.road_no, p.overlap_type
ORDER BY p.id;

-- (d) 화면 영역(BBOX) 안의 정비대상 면만 GeoJSON으로 뽑는 예시
--     → Spring Boot의 GET /api/roads 가 내부에서 하는 일과 같은 질의입니다.
SELECT json_build_object(
           'type', 'Feature',
           'id', p.id,
           'geometry', ST_AsGeoJSON(p.geom)::json,
           'properties', json_build_object(
               'roadName', p.road_name,
               'walk', p.walk,
               'roadType', p.road_type,
               'roadNo', p.road_no,
               'relationHint',
               CASE WHEN EXISTS (
                        SELECT 1
                          FROM road_centerlines c
                         WHERE c.road_type = p.road_type
                           AND c.road_no  = p.road_no
                           AND ST_Contains(p.geom, c.geom)
                    ) THEN 'OVERLAY'
                    ELSE 'ADJACENT' END
           )
       )::text AS feature_geojson
FROM road_polygons p
WHERE p.is_target
  AND ST_Intersects(
          p.geom,
          ST_MakeEnvelope(126.957, 37.568, 126.963, 37.575, 4326)  -- 서대문구 기본 BBOX
      )
ORDER BY p.id;
