# bc_api 이미지 (ADR 0012). 빌드 단계와 실행 단계를 나눠 실행 이미지에는 실행 파일만.
FROM rust:1.97-bookworm AS build
WORKDIR /src
COPY . .
RUN cargo build --release --locked -p bc_api

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10001 bc \
 && install -d -o bc -g bc -m 700 /data/storage
COPY --from=build /src/target/release/bc_api /usr/local/bin/bc_api
# 새 볼륨은 이 폴더의 주인(bc)을 이어받는다 — 없으면 root 것이 되어 사진을 못 쓴다.
VOLUME /data/storage
USER bc
ENV BC_LISTEN=0.0.0.0:8080
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/bc_api"]
