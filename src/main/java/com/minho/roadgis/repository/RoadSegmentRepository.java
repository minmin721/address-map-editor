package com.minho.roadgis.repository;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.util.List;

/**
 * road_segments 테이블 조회 담당.
 *
 * Hibernate Spatial(ORM) 대신 JdbcTemplate + PostGIS SQL을 그대로 씁니다.
 *  · 도형은 DB 안에서만 다루고, 밖으로는 GeoJSON 문자열로 내보냅니다.
 *  · 그래서 자바 쪽에 공간 라이브러리 의존성이 전혀 없고, SQL만 읽으면 동작이 보입니다.
 */
@Repository
public class RoadSegmentRepository {

    private final JdbcTemplate jdbcTemplate;

    public RoadSegmentRepository(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    /**
     * 화면 영역(BBOX)과 겹치는 도로 구간을 GeoJSON Feature 배열로 조회합니다.
     *
     * 핵심 두 가지
     *  1) ST_Intersects(geom, ST_MakeEnvelope(minLon, minLat, maxLon, maxLat, 4326))
     *     → "화면 사각형과 만나는 구간만" 가져옵니다. GiST 인덱스(idx_road_segments_geom)를 탑니다.
     *  2) ST_AsGeoJSON(geom)
     *     → PostGIS가 면(MultiPolygon)을 GeoJSON geometry로 바꿔 줍니다. OpenLayers가 바로 그립니다.
     *
     * 한 행이 Feature 하나(json 문자열)로 나오도록 DB에서 json_build_object로 조립한 뒤,
     * 자바에서는 쉼표로 이어 FeatureCollection으로 감싸기만 합니다.
     */
    private static final String SELECT_FEATURES_SQL = """
            SELECT json_build_object(
                       'type',       'Feature',
                       'id',         id,
                       'geometry',   ST_AsGeoJSON(geom)::json,
                       'properties', json_build_object(
                                         'id',             id,
                                         'roadName',       road_name,
                                         'districtName',   district_name,
                                         'assignedWorker', assigned_worker,
                                         'status',         status,
                                         'reviewComment',  review_comment,
                                         'version',        version,
                                         'updatedAt',      updated_at
                                     )
                   )::text AS feature
              FROM road_segments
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
        List<String> features = jdbcTemplate.queryForList(
                SELECT_FEATURES_SQL, String.class, minLon, minLat, maxLon, maxLat);

        return "{\"type\":\"FeatureCollection\",\"features\":[" + String.join(",", features) + "]}";
    }

    /** 전체 구간 수 (health 화면 확인용) */
    public long countAll() {
        Long count = jdbcTemplate.queryForObject("SELECT count(*) FROM road_segments", Long.class);
        return count == null ? 0L : count;
    }

    /** PostGIS 버전 문자열 (예: "3.7.0 3f9a2c1") — 연동이 살아 있는지 확인용 */
    public String postgisVersion() {
        return jdbcTemplate.queryForObject("SELECT postgis_version()", String.class);
    }
}
