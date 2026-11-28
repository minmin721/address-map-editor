# ER 다이어그램 (ERD)

```mermaid
erDiagram
    workers ||--o{ districts : "담당"
    districts ||--o{ road_segments : "포함"
    workers ||--o{ road_segments : "수정"
    road_segments }o--o{ road_centerlines : "정합성 판정"

    workers {
        bigserial id PK
        varchar name "작업자명"
        varchar role "WORKER / REVIEWER"
    }
    districts {
        bigserial id PK
        varchar name "시군구명"
        bigint worker_id FK
    }
    road_segments {
        bigserial id PK
        varchar road_name "도로명"
        bigint district_id FK
        bigint worker_id FK "담당 작업자"
        varchar status "TODO / IN_PROGRESS / DONE"
        geometry geom "MultiPolygon, SRID 4326"
        bigint version "낙관적 락"
        timestamp updated_at
    }
    road_centerlines {
        bigserial id PK
        varchar road_name "도로명"
        geometry geom "LineString, SRID 4326"
        bigint district_id FK
    }
```

| 테이블 | 역할 |
| --- | --- |
| `workers` | 작업자·검수자. `role`로 작업자(`WORKER`)와 검수자(`REVIEWER`)를 구분한다. |
| `districts` | 작업구역(시·군·구). 담당 작업자 한 명이 여러 구역을 맡는다. |
| `road_segments` | 정비 대상 실폭도로(면). `MultiPolygon` 형상, 작업 상태(`TODO`→`IN_PROGRESS`→`DONE`), 낙관적 락용 `version`을 가진다. |
| `road_centerlines` | 도로구간(선, `LineString`). 정비 대상이 아니라 실폭도로와의 정합성 판정 기준으로 참조한다. |
