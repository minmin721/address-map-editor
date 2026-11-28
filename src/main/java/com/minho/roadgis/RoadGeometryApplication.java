package com.minho.roadgis;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

/**
 * 오픈소스 웹 GIS 도로 형상 정비 플랫폼 — Step 1 실행 진입점.
 *
 * 실행하면 http://localhost:8080 으로 OpenLayers 지도 화면이 열립니다.
 * (src/main/resources/static/index.html 을 Spring Boot가 그대로 서빙합니다.)
 */
@SpringBootApplication
public class RoadGeometryApplication {

    public static void main(String[] args) {
        SpringApplication.run(RoadGeometryApplication.class, args);
    }
}
