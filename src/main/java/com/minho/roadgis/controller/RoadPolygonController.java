package com.minho.roadgis.controller;

import com.minho.roadgis.repository.RoadPolygonRepository;
import org.springframework.dao.DataAccessException;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.OffsetDateTime;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 도로 형상 정비 플랫폼 Step 1 API.
 *
 *  GET /api/roads?minLon=..&minLat=..&maxLon=..&maxLat=..
 *      → 화면 영역(BBOX)과 겹치는 정비대상 실폭도로(면)를 GeoJSON FeatureCollection 으로 반환
 *      → 파라미터를 하나도 안 주면 서대문구 기본 영역을 사용
 *  GET /api/centerlines?minLon=..&minLat=..&maxLon=..&maxLat=..
 *      → 같은 영역의 도로구간(선)을 GeoJSON FeatureCollection 으로 반환 (참고 레이어)
 *  GET /api/health
 *      → 서버/DB/PostGIS 연결 상태 확인
 */
@RestController
@RequestMapping("/api")
public class RoadPolygonController {

    /** 파라미터 없이 호출했을 때 쓰는 기본 영역: 서울 서대문구 독립문·천연동·충정로 부근 */
    private static final double DEFAULT_MIN_LON = 126.957;
    private static final double DEFAULT_MIN_LAT = 37.568;
    private static final double DEFAULT_MAX_LON = 126.963;
    private static final double DEFAULT_MAX_LAT = 37.575;

    private final RoadPolygonRepository repository;

    public RoadPolygonController(RoadPolygonRepository repository) {
        this.repository = repository;
    }

    /**
     * 실폭도로(면) BBOX 조회.
     *
     * 예) /api/roads?minLon=126.957&minLat=37.568&maxLon=126.963&maxLat=37.575
     *     /api/roads                      ← 기본(서대문구) 영역
     */
    @GetMapping(value = "/roads", produces = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<String> roads(
            @RequestParam(name = "minLon", required = false) Double minLon,
            @RequestParam(name = "minLat", required = false) Double minLat,
            @RequestParam(name = "maxLon", required = false) Double maxLon,
            @RequestParam(name = "maxLat", required = false) Double maxLat) {

        double[] bounds = normalizeBounds(minLon, minLat, maxLon, maxLat);
        if (bounds == null) {
            return badBounds();
        }

        try {
            return ResponseEntity.ok()
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(repository.findAsGeoJson(bounds[0], bounds[1], bounds[2], bounds[3]));
        } catch (DataAccessException e) {
            // DB가 꺼져 있거나 테이블이 없을 때 → 화면이 죽지 않도록 JSON으로 알려 줍니다.
            return dbFailure();
        }
    }

    /**
     * 도로구간(선) BBOX 조회. 레이어 패널에서 켜는 참고 레이어이며 편집 대상이 아닙니다.
     */
    @GetMapping(value = "/centerlines", produces = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<String> centerlines(
            @RequestParam(name = "minLon", required = false) Double minLon,
            @RequestParam(name = "minLat", required = false) Double minLat,
            @RequestParam(name = "maxLon", required = false) Double maxLon,
            @RequestParam(name = "maxLat", required = false) Double maxLat) {

        double[] bounds = normalizeBounds(minLon, minLat, maxLon, maxLat);
        if (bounds == null) {
            return badBounds();
        }

        try {
            return ResponseEntity.ok()
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(repository.findCenterlinesAsGeoJson(bounds[0], bounds[1], bounds[2], bounds[3]));
        } catch (DataAccessException e) {
            return dbFailure();
        }
    }

    /** 서버·DB·PostGIS 상태 */
    @GetMapping(value = "/health", produces = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<Map<String, Object>> health() {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("time", OffsetDateTime.now().toString());

        try {
            body.put("status", "UP");
            body.put("database", "gis_db");
            body.put("postgisVersion", repository.postgisVersion());
            body.put("roadPolygonCount", repository.countTargetPolygons());
            body.put("centerlineCount", repository.countCenterlines());
            return ResponseEntity.ok(body);
        } catch (DataAccessException e) {
            body.put("status", "DOWN");
            body.put("message", "DB에 연결하지 못했습니다. PostgreSQL 실행과 application.yml 접속 정보를 확인하세요.");
            body.put("cause", e.getMostSpecificCause().getMessage());
            return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE).body(body);
        }
    }

    /**
     * BBOX 파라미터 네 개를 검증해 [서, 남, 동, 북] 순서로 돌려줍니다.
     * 하나라도 빠지면 기본 영역을 쓰고, 뒤집혀 와도 바로잡습니다. 범위를 벗어나면 null.
     */
    private double[] normalizeBounds(Double minLon, Double minLat, Double maxLon, Double maxLat) {
        boolean useDefault = (minLon == null || minLat == null || maxLon == null || maxLat == null);

        double west = useDefault ? DEFAULT_MIN_LON : Math.min(minLon, maxLon);
        double east = useDefault ? DEFAULT_MAX_LON : Math.max(minLon, maxLon);
        double south = useDefault ? DEFAULT_MIN_LAT : Math.min(minLat, maxLat);
        double north = useDefault ? DEFAULT_MAX_LAT : Math.max(minLat, maxLat);

        if (west < -180 || east > 180 || south < -90 || north > 90) {
            return null;
        }
        return new double[]{west, south, east, north};
    }

    private ResponseEntity<String> badBounds() {
        return ResponseEntity.badRequest()
                .contentType(MediaType.APPLICATION_JSON)
                .body("{\"error\":\"BBOX 범위가 올바르지 않습니다. 경도는 -180~180, 위도는 -90~90 사이여야 합니다.\"}");
    }

    private ResponseEntity<String> dbFailure() {
        return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                .contentType(MediaType.APPLICATION_JSON)
                .body("{\"error\":\"DB 조회에 실패했습니다. PostgreSQL(gis_db)과 sql/01_schema.sql 실행 여부를 확인하세요.\"}");
    }
}
