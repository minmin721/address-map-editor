package com.minho.roadgis.repository;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.util.List;

/**
 * 실폭도로(면) road_polygons 와 도로구간(선) road_centerlines 조회 담당.
 *
 * Hibernate Spatial(ORM) 대신 JdbcTemplate + PostGIS SQL을 그대로 씁니다.
 *  · 도형은 DB 안에서만 다루고, 밖으로는 GeoJSON 문자열로 내보냅니다.
 *  · 그래서 자바 쪽에 공간 라이브러리 의존성이 전혀 없고, SQL만 읽으면 동작이 보입니다.
 */
@Repository
public class RoadPolygonRepository {

    private final JdbcTemplate jdbcTemplate;

    public RoadPolygonRepository(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    /**
     * 화면 영역(BBOX)과 겹치는 정비대상 실폭도로(면)를 GeoJSON Feature 배열로 조회합니다.
     *
     * 핵심 세 가지
     *  1) ST_Intersects(geom, ST_MakeEnvelope(minLon, minLat, maxLon, maxLat, 4326))
     *     → "화면 사각형과 만나는 면만" 가져옵니다. GiST 인덱스(idx_road_polygons_geom)를 탑니다.
     *  2) is_target = true
     *     → 시·구 전체 도로 중 정비대상으로 표시된 면만 내려줍니다.
     *  3) 왼쪽 조인한 도로구간(선)으로 참고 결과(relationHint)를 함께 계산합니다.
     *     ST_Contains(면, 선) 이면 'OVERLAY'(중첩), 그 밖(선이 없거나 끝이 면 밖으로 벗어남)은 'ADJACENT'(인접).
     *     이 값은 작업자에게 보여 주는 참고일 뿐이고, 작업자가 고른 값(overlap_type)을 덮어쓰지 않습니다.
     *
     * 한 행이 Feature 하나(json 문자열)로 나오도록 DB에서 json_build_object로 조립한 뒤,
     * 자바에서는 쉼표로 이어 FeatureCollection으로 감싸기만 합니다.
     */
    private static final String SELECT_POLYGONS_SQL = """
            SELECT json_build_object(
                       'type',       'Feature',
                       'id',         p.id,
                       'geometry',   ST_AsGeoJSON(p.geom)::json,
                       'properties', json_build_object(
                                         'id',             p.id,
                                         'roadName',       p.road_name,
                                         'districtName',   p.district_name,
                                         'assignedWorker', p.assigned_worker,
                                         'walk',           p.walk,
                                         'isTarget',       p.is_target,
                                         'matchKey',       p.match_key,
                                         'overlapType',    p.overlap_type,
                                         'relationHint',   CASE WHEN c.id IS NULL THEN 'ADJACENT'
                                                                WHEN ST_Contains(p.geom, c.geom) THEN 'OVERLAY'
                                                                ELSE 'ADJACENT' END,
                                         'version',        p.version,
                                         'updatedAt',      p.updated_at
                                     )
                   )::text AS feature
              FROM road_polygons p
              LEFT JOIN road_centerlines c ON c.match_key = p.match_key
             WHERE p.is_target
               AND ST_Intersects(p.geom, ST_MakeEnvelope(?, ?, ?, ?, 4326))
             ORDER BY p.id
            """;

    /** 화면 영역(BBOX)과 겹치는 도로구간(선)을 GeoJSON Feature 배열로 조회합니다. (참고 레이어, 읽기 전용) */
    private static final String SELECT_CENTERLINES_SQL = """
            SELECT json_build_object(
                       'type',       'Feature',
                       'id',         id,
                       'geometry',   ST_AsGeoJSON(geom)::json,
                       'properties', json_build_object(
                                         'id',           id,
                                         'roadName',     road_name,
                                         'districtName', district_name,
                                         'matchKey',     match_key
                                     )
                   )::text AS feature
              FROM road_centerlines
             WHERE ST_Intersects(geom, ST_MakeEnvelope(?, ?, ?, ?, 4326))
             ORDER BY id
            """;

    /**
     * @param minLon 최소 경도 (왼쪽)
     * @param minLat 최소 위도 (아래)
     * @param maxLon 최대 경도 (오른쪽)
     * @param maxLat 최대 위도 (위)
     * @return {"type":"FeatureCollection","features":[ ... ]} 형태의 GeoJSON 문자열
     */
    public String findAsGeoJson(double minLon, double minLat, double maxLon, double maxLat) {
        return toFeatureCollection(SELECT_POLYGONS_SQL, minLon, minLat, maxLon, maxLat);
    }

    /** 도로구간(선) GeoJSON. 인자는 면 조회와 같습니다. */
    public String findCenterlinesAsGeoJson(double minLon, double minLat, double maxLon, double maxLat) {
        return toFeatureCollection(SELECT_CENTERLINES_SQL, minLon, minLat, maxLon, maxLat);
    }

    /** SQL 한 개를 실행해 Feature 문자열 목록을 FeatureCollection 으로 묶습니다. */
    private String toFeatureCollection(String sql, double minLon, double minLat, double maxLon, double maxLat) {
        List<String> features = jdbcTemplate.queryForList(
                sql, String.class, minLon, minLat, maxLon, maxLat);

        return "{\"type\":\"FeatureCollection\",\"features\":[" + String.join(",", features) + "]}";
    }

    /** 정비대상 면 수 (health 화면 확인용) */
    public long countTargetPolygons() {
        Long count = jdbcTemplate.queryForObject(
                "SELECT count(*) FROM road_polygons WHERE is_target", Long.class);
        return count == null ? 0L : count;
    }

    /** 도로구간(선) 수 (health 화면 확인용) */
    public long countCenterlines() {
        Long count = jdbcTemplate.queryForObject("SELECT count(*) FROM road_centerlines", Long.class);
        return count == null ? 0L : count;
    }

    /** PostGIS 버전 문자열 (예: "3.7.0 3f9a2c1") — 연동이 살아 있는지 확인용 */
    public String postgisVersion() {
        return jdbcTemplate.queryForObject("SELECT postgis_version()", String.class);
    }
}
