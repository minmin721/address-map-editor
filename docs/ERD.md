# ER 다이어그램 (ERD)

```mermaid
erDiagram
    workers ||--o{ districts : "담당"
    districts ||--o{ road_polygons : "포함"
    workers ||--o{ road_polygons : "수정"
    road_polygons }o--o| road_centerlines : "match_key 짝"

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
    road_polygons {
        bigserial id PK
        varchar road_name "도로명"
        varchar district_name "행정구역(시·군·구)"
        varchar assigned_worker "담당 작업자"
        smallint walk "0 미완료 / 1 완료"
        boolean is_target "정비대상 여부"
        varchar match_key "도로구간(선)과의 속성 일치 키"
        varchar overlap_type "OVERLAY / ADJACENT (작업자 선택)"
        geometry geom "Polygon, SRID 4326"
        bigint version "낙관적 락"
        timestamp updated_at
    }
    road_centerlines {
        bigserial id PK
        varchar road_name "도로명"
        varchar district_name "행정구역(시·군·구)"
        varchar match_key "실폭도로(면)와의 속성 일치 키"
        geometry geom "LineString, SRID 4326"
    }
```

| 테이블 | 역할 |
| --- | --- |
| `workers` | 작업자·검수자. `role`로 작업자(`WORKER`)와 검수자(`REVIEWER`)를 구분한다. |
| `districts` | 작업구역(시·군·구). 담당 작업자 한 명이 여러 구역을 맡는다. |
| `road_polygons` | 정비 대상 **실폭도로(면)**. 한 행이 `Polygon` 하나이며, `walk`(0 미완료 / 1 완료) 상태와 낙관적 락용 `version`을 가진다. `is_target`으로 이번 과업의 정비대상인지 구분하고, `match_key`로 도로구간(선)과 짝을 짓고, `overlap_type`에 작업자가 고른 관계(중첩/인접)를 남긴다. |
| `road_centerlines` | **도로구간(선)**, `LineString`. 정비 대상이 아니라 실폭도로(면)와의 관계를 대조하는 기준 레이어다. `match_key`로 면과 짝을 이룬다. |

> **`match_key` 짝** — 작업 최초에 면 1개와 선 1개를 1:1로 짝짓는다. 면을 분할하면 두 조각이 같은 키를 이어받아 하나의 선에 면 여러 개가 붙을 수 있고, 그 짝은 이후 작업자가 다시 맞춘다(OI-01).

> **Step 1 구현 범위** — Step 1의 `sql/01_schema.sql`은 `road_polygons`와 `road_centerlines` 두 테이블을 만든다. `districts`·`workers`는 각각 `district_name`·`assigned_worker` 컬럼으로 단순화해 `road_polygons` 안에 두고, 테이블 분리는 권한·배정을 다루는 Step 3(FR-09)에서 한다.
