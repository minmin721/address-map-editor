# ER 다이어그램 (ERD)

```mermaid
erDiagram
    workers ||--o{ districts : "담당"
    districts ||--o{ road_polygons : "포함"
    workers ||--o{ road_polygons : "수정"
    road_centerlines ||--o{ road_polygons : "sig_cd·rds_man_no·roa_cls_se 짝"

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
        varchar sig_cd "시군구코드"
        bigint rw_sn "실폭도로일련번호"
        bigint rds_man_no "도로구간일련번호"
        varchar roa_cls_se "도로위계기능구분 00~05"
        varchar rn "도로명"
        varchar ope_man_id "작업자아이디"
        varchar opert_de "작업일시"
        varchar district_name "행정구역(시·군·구)"
        varchar assigned_worker "담당 작업자"
        smallint walk "0 미완료 / 1 완료"
        boolean is_target "정비대상 여부"
        varchar overlap_type "OVERLAY / ADJACENT (작업자 선택)"
        geometry geom "Polygon, SRID 4326"
        bigint version "낙관적 락"
        timestamp updated_at
    }
    road_centerlines {
        bigserial id PK
        varchar sig_cd "시군구코드"
        bigint rds_man_no "도로구간일련번호"
        varchar rn "도로명"
        varchar rn_cd "도로명코드"
        varchar eng_rn "영문도로명"
        varchar wdr_rd_cd "광역도로구분코드"
        varchar roa_cls_se "도로위계기능구분 00~05"
        varchar rds_dpn_se "도로구간종속구분 0~2"
        varchar rbp_cn "기점"
        varchar rep_cn "종점"
        numeric road_bt "도로폭"
        numeric road_lt "도로길이"
        varchar ope_man_id "작업자아이디"
        varchar opert_de "작업일시"
        geometry geom "LineString, SRID 4326"
    }
```

| 테이블 | 역할 |
| --- | --- |
| `workers` | 작업자·검수자. `role`로 작업자(`WORKER`)와 검수자(`REVIEWER`)를 구분한다. |
| `districts` | 작업구역(시·군·구). 담당 작업자 한 명이 여러 구역을 맡는다. |
| `road_polygons` | 정비 대상 **실폭도로(면)**. 행안부 전자지도 `TL_SPRD_RW` 표준 컬럼(`sig_cd`, `rw_sn`, `rds_man_no`, `roa_cls_se`, `rn`, `ope_man_id`, `opert_de`)에 플랫폼 업무용 컬럼(`district_name`, `assigned_worker`, `walk`, `is_target`, `overlap_type`, `version`)을 더한 구조다. 한 행이 `Polygon` 하나이며, `walk`(0 미완료 / 1 완료) 상태와 낙관적 락용 `version`을 가진다. `is_target`으로 이번 과업의 정비대상인지 구분하고, `overlap_type`에 작업자가 고른 관계(중첩/인접)를 남긴다. |
| `road_centerlines` | **도로구간(선)**, `LineString`. 행안부 전자지도 `TL_SPRD_MANAGE` 표준 컬럼 전체를 둔다(`sig_cd`, `rds_man_no`, `rn`, `rn_cd`, `eng_rn`, `ntfc_de`, `wdr_rd_cd`, `roa_cls_se`, `rds_dpn_se`, `rbp_cn`, `rep_cn`, `road_bt`, `road_lt`, `bsi_int`, `alwnc_*`, `mvm*`, `ope_man_id`, `opert_de`, `par_*`, `input_mthd`, `crsrd_cnt`, `issu_yn`). 정비 대상이 아니라 실폭도로(면)와의 관계를 대조하는 기준 레이어다. |

> **`sig_cd`·`rds_man_no`·`roa_cls_se` 짝** — 시군구코드·도로구간일련번호·도로위계기능구분 세 값이 도로구간(선)의 것이고, 작업 처음에 실폭도로(면)가 **물려받는다**.
> `rds_man_no`는 도로구간 한 건의 식별자이므로, 중앙분리대를 둔 북측·남측 차도처럼 구간이 나뉘면 각각 다른 번호를 갖고 면도 그 번호를 하나씩 물려받는다. 같은 도로명의 구간 여럿은 같은 `rn_cd`·`rn`으로 묶인다. 짝을 아직 만들지 않은 면은 `rds_man_no`·`roa_cls_se`가 `NULL`이다.

> **Step 1 구현 범위** — Step 1의 `sql/01_schema.sql`은 `road_polygons`와 `road_centerlines` 두 테이블을 만든다. `districts`·`workers`는 각각 `district_name`·`assigned_worker` 컬럼으로 단순화해 `road_polygons` 안에 두고, 테이블 분리는 권한·배정을 다루는 Step 3(FR-09)에서 한다.
