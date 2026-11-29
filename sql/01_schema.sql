-- ============================================================================
--  road-geometry-platform / Step 1 : 스키마(DDL) + 샘플 데이터
-- ----------------------------------------------------------------------------
--  행안부 도로명주소 전자지도 표준 컬럼 구조를 따릅니다.
--  (PostgreSQL 소문자 컬럼명, shp2pgsql 적재 호환)
--
--  · 실폭도로(면)   road_polygons    ← TL_SPRD_RW
--    도로가 실제로 차지하는 폭을 가진 영역이며, 한 행이 면(Polygon) 하나입니다.
--    면이어야 면적·경계 오차를 계산하고 항공사진과 대조해 검수할 수 있습니다.
--  · 도로구간(선)   road_centerlines ← TL_SPRD_MANAGE
--    도로의 중심을 잇는 선(LineString)이며, 정비 대상이 아니라 실폭도로(면)와
--    짝이 맞는지 눈으로 대조하는 기준입니다.
--  · 두 테이블의 짝은 (sig_cd, rds_man_no, roa_cls_se) 입니다. 작업 처음에
--    도로구간(선)이 가진 세 값을 실폭도로(면)가 물려받고, 그 뒤로는 이 값으로
--    대응을 찾습니다. 같은 도로의 구간 여럿은 같은 rn_cd·rn(도로명)으로 묶입니다.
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


-- 2) road_polygons : 실폭도로(면, TL_SPRD_RW) — 정비 대상 ---------------------
CREATE TABLE road_polygons (
    id              BIGSERIAL      PRIMARY KEY,                     -- 플랫폼 행 고유번호
    sig_cd          VARCHAR(5)     NOT NULL,                        -- 시군구코드 (예: 11410 서대문구)
    rw_sn           BIGINT,                                         -- 실폭도로일련번호
    rds_man_no      BIGINT,                                         -- 도로구간일련번호 (속성 일치 전 NULL)
    roa_cls_se      VARCHAR(2),                                     -- 도로위계기능구분 00~05 (속성 일치 전 NULL)
    rn              VARCHAR(80),                                    -- 도로명 (예: 통일로)
    ope_man_id      VARCHAR(20),                                    -- 작업자아이디
    opert_de        VARCHAR(14),                                    -- 작업일시 YYYYMMDDHH24MISS
    district_name   VARCHAR(100)   NOT NULL,                        -- 행정구역 (시·구 단위, 예: 서울특별시 서대문구)
    assigned_worker VARCHAR(100),                                   -- 담당 작업자 (미배정이면 NULL)
    walk            SMALLINT       NOT NULL DEFAULT 0,              -- 작업 상태: 0=미완료, 1=완료
    is_target       BOOLEAN        NOT NULL DEFAULT TRUE,           -- 정비대상 여부 (false면 조회에서 제외)
    overlap_type    VARCHAR(20),                                    -- 작업자가 고른 도로구간과의 관계
    geom            GEOMETRY(Polygon, 4326) NOT NULL,               -- 도로 경계면 (경위도, 단일 면)
    version         BIGINT         NOT NULL DEFAULT 0,              -- 수정 횟수 (동시 수정 충돌 방지용)
    created_at      TIMESTAMP      NOT NULL DEFAULT now(),          -- 등록 시각
    updated_at      TIMESTAMP      NOT NULL DEFAULT now(),          -- 마지막 수정 시각

    -- 작업 상태는 0(미완료) / 1(완료) 두 값만 허용합니다.
    CONSTRAINT ck_road_polygons_walk CHECK (
        walk IN (0, 1)
    ),
    -- 도로위계기능구분은 표준 코드 00~05만 허용합니다. (속성 일치 전에는 NULL)
    CONSTRAINT ck_road_polygons_roa_cls_se CHECK (
        roa_cls_se IS NULL OR roa_cls_se IN ('00', '01', '02', '03', '04', '05')
    ),
    -- 작업자가 고르는 관계는 중첩(OVERLAY) / 인접(ADJACENT) 두 값만 허용합니다. (미선택은 NULL)
    CONSTRAINT ck_road_polygons_overlap_type CHECK (
        overlap_type IS NULL OR overlap_type IN ('OVERLAY', 'ADJACENT')
    )
);

COMMENT ON TABLE  road_polygons IS '실폭도로(면, TL_SPRD_RW). 정비 대상 도로 한 구간을 면(Polygon) 하나로 저장한다.';
COMMENT ON COLUMN road_polygons.sig_cd IS '시군구코드 5자리. 예: 11410(서울특별시 서대문구).';
COMMENT ON COLUMN road_polygons.rw_sn IS '실폭도로일련번호. 시군구코드와 함께 실폭도로 한 건을 가리키는 표준 식별자.';
COMMENT ON COLUMN road_polygons.rds_man_no IS '도로구간일련번호. 도로구간(선)의 값을 물려받기 전에는 NULL.';
COMMENT ON COLUMN road_polygons.roa_cls_se IS '도로위계기능구분. 00=고속도로, 01=주간선도로, 02=보조간선도로, 03=집산도로, 04=소로, 05=골목길. 속성 일치 전에는 NULL.';
COMMENT ON COLUMN road_polygons.rn IS '도로명. 예: 통일로.';
COMMENT ON COLUMN road_polygons.ope_man_id IS '작업자아이디. 마지막으로 이 행을 작성·수정한 작업자.';
COMMENT ON COLUMN road_polygons.opert_de IS '작업일시. YYYYMMDDHH24MISS 14자리.';
COMMENT ON COLUMN road_polygons.walk IS '작업 상태. 0=미완료, 1=완료.';
COMMENT ON COLUMN road_polygons.is_target IS '정비대상 여부. false인 면은 작업 대상이 아니므로 조회 API에서 제외한다.';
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
-- 도로구간(선)과의 짝(속성 일치) 조회용
CREATE INDEX idx_road_polygons_road ON road_polygons (sig_cd, rds_man_no, roa_cls_se);


-- 3) road_centerlines : 도로구간(선, TL_SPRD_MANAGE) — 참고 레이어 -----------
--    표준 컬럼을 모두 두고, 업무에 쓰지 않는 부가 컬럼은 NULL로 둡니다.
CREATE TABLE road_centerlines (
    id              BIGSERIAL      PRIMARY KEY,                     -- 플랫폼 행 고유번호
    sig_cd          VARCHAR(5)     NOT NULL,                        -- 시군구코드
    rds_man_no      BIGINT         NOT NULL,                        -- 도로구간일련번호
    rn              VARCHAR(80)    NOT NULL,                        -- 도로명
    rn_cd           VARCHAR(7),                                     -- 도로명코드
    eng_rn          VARCHAR(80),                                    -- 영문도로명
    ntfc_de         VARCHAR(8),                                     -- 고시일자 YYYYMMDD
    wdr_rd_cd       VARCHAR(10),                                    -- 광역도로구분코드: 1 행안부 / 2 시도 / 3 시군구
    roa_cls_se      VARCHAR(2)     NOT NULL,                        -- 도로위계기능구분 00~05
    rds_dpn_se      VARCHAR(1),                                     -- 도로구간종속구분: 0 주도로 / 1 1차종속 / 2 2차종속
    rbp_cn          VARCHAR(80),                                    -- 기점
    rep_cn          VARCHAR(80),                                    -- 종점
    road_bt         NUMERIC(10,2),                                  -- 도로폭 (m)
    road_lt         NUMERIC(12,2),                                  -- 도로길이 (m)
    bsi_int         VARCHAR(5),                                     -- 기초간격
    alwnc_resn      VARCHAR(254),                                   -- 부여사유
    alwnc_de        VARCHAR(8),                                     -- 부여일자 YYYYMMDD
    mvm_res_cd      VARCHAR(10),                                    -- 이동사유코드
    mvmn_resn       VARCHAR(254),                                   -- 이동사유
    mvmn_de         VARCHAR(8),                                     -- 이동일자 YYYYMMDD
    ope_man_id      VARCHAR(20),                                    -- 작업자아이디
    opert_de        VARCHAR(14),                                    -- 작업일시 YYYYMMDDHH24MISS
    par_sig_cd      VARCHAR(5),                                     -- 분기시군구코드
    par_rds_no      BIGINT,                                         -- 분기도로구간일련번호
    input_mthd      VARCHAR(1),                                     -- 입력방법
    crsrd_cnt       INTEGER,                                        -- 교차로수
    issu_yn         VARCHAR(1),                                     -- 발급여부 Y/N
    geom            GEOMETRY(LineString, 4326) NOT NULL,            -- 도로 중심선 (경위도)
    created_at      TIMESTAMP      NOT NULL DEFAULT now(),          -- 등록 시각

    -- 도로위계기능구분은 표준 코드 00~05만 허용합니다.
    CONSTRAINT ck_road_centerlines_roa_cls_se CHECK (
        roa_cls_se IN ('00', '01', '02', '03', '04', '05')
    ),
    -- 도로구간종속구분은 0(주도로) / 1(1차종속) / 2(2차종속)만 허용합니다.
    CONSTRAINT ck_road_centerlines_rds_dpn_se CHECK (
        rds_dpn_se IS NULL OR rds_dpn_se IN ('0', '1', '2')
    ),
    -- 광역도로구분코드는 1(행안부) / 2(시도) / 3(시군구)만 허용합니다.
    CONSTRAINT ck_road_centerlines_wdr_rd_cd CHECK (
        wdr_rd_cd IS NULL OR wdr_rd_cd IN ('1', '2', '3')
    )
);

COMMENT ON TABLE  road_centerlines IS '도로구간(선, TL_SPRD_MANAGE). 도로의 중심을 잇는 선이며, 정비 대상이 아니라 실폭도로(면)와의 관계를 대조하는 기준이다.';
COMMENT ON COLUMN road_centerlines.sig_cd IS '시군구코드 5자리.';
COMMENT ON COLUMN road_centerlines.rds_man_no IS '도로구간일련번호. 시군구코드와 함께 도로구간 한 건을 가리키는 표준 식별자이며, 실폭도로(면)가 이 값을 물려받는다.';
COMMENT ON COLUMN road_centerlines.rn IS '도로명.';
COMMENT ON COLUMN road_centerlines.rn_cd IS '도로명코드 7자리. 같은 도로명의 구간은 같은 값을 가진다.';
COMMENT ON COLUMN road_centerlines.eng_rn IS '영문도로명.';
COMMENT ON COLUMN road_centerlines.ntfc_de IS '고시일자. YYYYMMDD 8자리.';
COMMENT ON COLUMN road_centerlines.wdr_rd_cd IS '광역도로구분코드. 1=행안부, 2=시도, 3=시군구.';
COMMENT ON COLUMN road_centerlines.roa_cls_se IS '도로위계기능구분. 00=고속도로, 01=주간선도로, 02=보조간선도로, 03=집산도로, 04=소로, 05=골목길. 작업 처음에 실폭도로(면)가 이 값을 물려받는다.';
COMMENT ON COLUMN road_centerlines.rds_dpn_se IS '도로구간종속구분. 0=주도로, 1=1차종속, 2=2차종속.';
COMMENT ON COLUMN road_centerlines.rbp_cn IS '기점. 구간이 시작하는 지점 설명.';
COMMENT ON COLUMN road_centerlines.rep_cn IS '종점. 구간이 끝나는 지점 설명.';
COMMENT ON COLUMN road_centerlines.road_bt IS '도로폭(m).';
COMMENT ON COLUMN road_centerlines.road_lt IS '도로길이(m).';
COMMENT ON COLUMN road_centerlines.ope_man_id IS '작업자아이디. 마지막으로 이 행을 작성·수정한 작업자.';
COMMENT ON COLUMN road_centerlines.opert_de IS '작업일시. YYYYMMDDHH24MISS 14자리.';

CREATE INDEX idx_road_centerlines_geom ON road_centerlines USING GIST (geom);
CREATE INDEX idx_road_centerlines_road ON road_centerlines (sig_cd, rds_man_no);


-- ============================================================================
--  4) 샘플 데이터 : 서울 서대문구 독립문·천연동·충정로 부근
--     (대략 126.957~126.963E, 37.568~37.575N 범위 안의 좌표)
--     실제 지적도·도로 데이터가 아니라, 지도에서 눈으로 확인하기 위한 학습용
--     샘플 면·선입니다. 일련번호(rw_sn·rds_man_no)·도로명코드(rn_cd)도 가상 값입니다.
--     시군구코드 11410 = 서울특별시 서대문구.
-- ============================================================================

-- (1) 미완료 : 독립문로 일부 — 아직 작업하지 않은 정비대상
INSERT INTO road_polygons (sig_cd, rw_sn, rds_man_no, roa_cls_se, rn, ope_man_id, opert_de,
                           district_name, assigned_worker, walk, is_target, overlap_type, geom)
VALUES (
    '11410', 1001, 2001, '04', '독립문로', NULL, NULL,
    '서울특별시 서대문구', NULL, 0, TRUE, NULL,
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
INSERT INTO road_polygons (sig_cd, rw_sn, rds_man_no, roa_cls_se, rn, ope_man_id, opert_de,
                           district_name, assigned_worker, walk, is_target, overlap_type, geom)
VALUES (
    '11410', 1002, 2002, '01', '통일로', NULL, NULL,
    '서울특별시 서대문구', '김현우', 0, TRUE, 'ADJACENT',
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
INSERT INTO road_polygons (sig_cd, rw_sn, rds_man_no, roa_cls_se, rn, ope_man_id, opert_de,
                           district_name, assigned_worker, walk, is_target, overlap_type, geom)
VALUES (
    '11410', 1003, 2003, '02', '충정로', 'seoyeon', '20261128180000',
    '서울특별시 서대문구', '이서연', 1, TRUE, 'OVERLAY',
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
INSERT INTO road_polygons (sig_cd, rw_sn, rds_man_no, roa_cls_se, rn, ope_man_id, opert_de,
                           district_name, assigned_worker, walk, is_target, overlap_type, geom)
VALUES (
    '11410', 1004, 2004, '02', '충정로', 'seoyeon', '20261128181000',
    '서울특별시 서대문구', '이서연', 1, TRUE, 'OVERLAY',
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
INSERT INTO road_polygons (sig_cd, rw_sn, rds_man_no, roa_cls_se, rn, ope_man_id, opert_de,
                           district_name, assigned_worker, walk, is_target, overlap_type, geom)
VALUES (
    '11410', 1005, 2005, '05', '천연동길', 'jungmin', '20261128182000',
    '서울특별시 서대문구', '박정민', 1, TRUE, 'OVERLAY',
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
INSERT INTO road_polygons (sig_cd, rw_sn, rds_man_no, roa_cls_se, rn, ope_man_id, opert_de,
                           district_name, assigned_worker, walk, is_target, overlap_type, geom)
VALUES (
    '11410', 1006, NULL, NULL, '독립문로', 'jungmin', '20261128183000',
    '서울특별시 서대문구', '박정민', 1, FALSE, NULL,
    ST_GeomFromText(
        'POLYGON((
            126.957200 37.574700,
            126.957900 37.574760,
            126.957900 37.574900,
            126.957200 37.574840,
            126.957200 37.574700
        ))', 4326)
);


-- 도로구간(선) 샘플 — 도로구간일련번호·도로위계기능구분을 가지며, 위 면들이 같은
-- 시군구코드·도로구간일련번호·도로위계기능구분을 물려받아 짝이 됩니다.
--  · 대부분은 면 안에 들어 있어 "중첩" 참고 결과가 나옵니다.
--  · 통일로 선은 면보다 길게 잡아 끝부분이 면 밖으로 벗어나므로 "인접" 참고 결과가 나옵니다.
--  · 충정로는 중앙분리대로 나뉜 북측·남측 차도가 각각 별도의 도로구간입니다.
INSERT INTO road_centerlines (sig_cd, rds_man_no, rn, rn_cd, eng_rn, ntfc_de, wdr_rd_cd,
                              roa_cls_se, rds_dpn_se, rbp_cn, rep_cn, road_bt, road_lt,
                              bsi_int, ope_man_id, opert_de, input_mthd, crsrd_cnt, issu_yn, geom)
VALUES
    ('11410', 2001, '독립문로', '3010001', 'Dongnimmun-ro', '20240101', '3',
     '04', '0', '독립문', '천연동', 12.00, 159.00,
     '5', 'minho', '20261129190000', '1', 1, 'Y',
     ST_GeomFromText('LINESTRING(126.958100 37.573526, 126.959900 37.573636)', 4326)),
    ('11410', 2002, '통일로', '3010002', 'Tongil-ro', '20240101', '2',
     '01', '0', '독립문', '무악재', 40.00, 378.00,
     '5', 'minho', '20261129190000', '1', 2, 'Y',
     ST_GeomFromText('LINESTRING(126.959900 37.570000, 126.959900 37.573400)', 4326)),
    ('11410', 2003, '충정로', '3010003', 'Chungjeong-ro', '20240101', '2',
     '02', '0', '충정로사거리', '서대문역', 18.00, 150.00,
     '5', 'minho', '20261129190000', '1', 1, 'Y',
     ST_GeomFromText('LINESTRING(126.960500 37.568925, 126.962200 37.569065)', 4326)),
    ('11410', 2004, '충정로', '3010003', 'Chungjeong-ro', '20240101', '2',
     '02', '0', '서대문역', '충정로사거리', 18.00, 150.00,
     '5', 'minho', '20261129190000', '1', 1, 'Y',
     ST_GeomFromText('LINESTRING(126.960500 37.568605, 126.962200 37.568745)', 4326)),
    ('11410', 2005, '천연동길', '3010004', 'Cheonyeon-dong-gil', '20240101', '3',
     '05', '0', '천연동', '독립문로', 6.00, 78.00,
     '5', 'minho', '20261129190000', '1', 0, 'Y',
     ST_GeomFromText('LINESTRING(126.961050 37.571730, 126.961930 37.571770)', 4326));


-- ============================================================================
--  5) 확인용 조회 (실행 결과 창에서 눈으로 보세요)
-- ============================================================================

-- (a) 실폭도로(면) 목록 + 표준 속성 + 상태 + 정비대상 여부 + 면적
SELECT id,
       sig_cd,
       rw_sn,
       rds_man_no,
       roa_cls_se,
       rn,
       district_name,
       assigned_worker,
       walk,
       is_target,
       overlap_type,
       ope_man_id,
       opert_de,
       version,
       ST_GeometryType(geom)                       AS geom_type,
       ST_SRID(geom)                               AS srid,
       ROUND(ST_Area(geom::geography)::numeric, 1) AS area_m2,
       ST_AsText(ST_Envelope(geom))                AS bbox
FROM road_polygons
ORDER BY id;

-- (b) 도로구간(선) 목록 + 표준 속성 + 길이
SELECT id,
       sig_cd,
       rds_man_no,
       rn,
       rn_cd,
       eng_rn,
       roa_cls_se,
       rds_dpn_se,
       rbp_cn,
       rep_cn,
       road_bt,
       road_lt,
       crsrd_cnt,
       ST_GeometryType(geom) AS geom_type,
       ST_SRID(geom)         AS srid,
       ROUND(ST_Length(geom::geography)::numeric, 1) AS length_m
FROM road_centerlines
ORDER BY id;

-- (c) 실폭도로(면)별로 같은 (sig_cd, rds_man_no, roa_cls_se)의 도로구간(선)과 짝지은 결과
--     ST_Contains = true 인 선이 하나라도 있으면 "중첩" 참고, 없으면 "인접" 참고 (작업자 선택과 별개)
SELECT p.id            AS polygon_id,
       p.rn            AS polygon_road,
       p.sig_cd,
       p.rds_man_no,
       p.roa_cls_se,
       p.overlap_type  AS picked_by_worker,
       count(c.id)     AS centerline_count,
       count(*) FILTER (WHERE ST_Contains(p.geom, c.geom)) AS contained_count,
       CASE WHEN count(*) FILTER (WHERE ST_Contains(p.geom, c.geom)) > 0 THEN 'OVERLAY'
            ELSE 'ADJACENT' END AS hint,
       ROUND(min(ST_Distance(p.geom::geography, c.geom::geography))::numeric, 1) AS nearest_distance_m
FROM road_polygons p
LEFT JOIN road_centerlines c
       ON c.sig_cd     = p.sig_cd
      AND c.rds_man_no = p.rds_man_no
      AND c.roa_cls_se = p.roa_cls_se
GROUP BY p.id, p.rn, p.sig_cd, p.rds_man_no, p.roa_cls_se, p.overlap_type
ORDER BY p.id;

-- (d) 화면 영역(BBOX) 안의 정비대상 면만 GeoJSON으로 뽑는 예시
--     → Spring Boot의 GET /api/roads 가 내부에서 하는 일과 같은 질의입니다.
SELECT json_build_object(
           'type', 'Feature',
           'id', p.id,
           'geometry', ST_AsGeoJSON(p.geom)::json,
           'properties', json_build_object(
               'sig_cd', p.sig_cd,
               'rw_sn', p.rw_sn,
               'rds_man_no', p.rds_man_no,
               'roa_cls_se', p.roa_cls_se,
               'rn', p.rn,
               'walk', p.walk,
               'relation_hint',
               CASE WHEN EXISTS (
                        SELECT 1
                          FROM road_centerlines c
                         WHERE c.sig_cd     = p.sig_cd
                           AND c.rds_man_no = p.rds_man_no
                           AND c.roa_cls_se = p.roa_cls_se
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
