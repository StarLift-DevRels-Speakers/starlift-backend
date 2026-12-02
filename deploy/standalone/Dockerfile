# syntax=docker/dockerfile:1
FROM --platform=$BUILDPLATFORM maven:3.9-eclipse-temurin-21 AS backend-build
WORKDIR /build
COPY pom.xml .
RUN mvn -B -q dependency:go-offline
COPY src src
RUN mvn -B -DskipTests clean package

FROM --platform=$BUILDPLATFORM node:22-bookworm-slim AS frontend-build
WORKDIR /build
COPY --from=frontend /package.json /yarn.lock ./
RUN yarn install --frozen-lockfile --network-timeout 600000
COPY --from=frontend /src ./src
COPY --from=frontend /public ./public
COPY --from=frontend /index.html /tsconfig*.json /vite.config.ts ./
ENV VITE_API_BASE_URL="" VITE_AUDIO_ANALYSIS_ENABLED=false
ARG STARLIFT_BASE_PATH=/starlift/
RUN printf '%s\n' "$STARLIFT_BASE_PATH" | grep -Eq '^/([A-Za-z0-9_-]+/)*$' \
    && yarn build --base "$STARLIFT_BASE_PATH" \
    && printf '%s\n' "$STARLIFT_BASE_PATH" > /build/base-path

FROM eclipse-temurin:21-jre-noble AS jre
FROM pgsty/silo:RELEASE.2026-11-12T00-00-00Z AS object-storage

FROM ubuntu:24.04
RUN export DEBIAN_FRONTEND=noninteractive \
    && apt-get update \
    && apt-get upgrade -y \
    && apt-get install -y --no-install-recommends ca-certificates curl fontconfig fonts-dejavu-core gettext-base nginx openssl redis-server tini \
    && rm -rf /var/lib/apt/lists/*

# Official PGDG repository key, scoped to this source.
COPY deploy/standalone/postgresql.asc /usr/share/keyrings/postgresql.asc
RUN export DEBIAN_FRONTEND=noninteractive \
    && echo 'deb [signed-by=/usr/share/keyrings/postgresql.asc] https://apt.postgresql.org/pub/repos/apt noble-pgdg main' > /etc/apt/sources.list.d/postgresql.list \
    && apt-get -o Acquire::Retries=3 update \
    && apt-get install -y --no-install-recommends postgresql-common \
    && printf 'create_main_cluster = false\n' > /etc/postgresql-common/createcluster.conf \
    && apt-get install -y --no-install-recommends postgresql-15 \
    && rm -f /etc/ssl/private/ssl-cert-snakeoil.key /etc/ssl/certs/ssl-cert-snakeoil.pem \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --uid 10001 --home-dir /work --shell /usr/sbin/nologin starlift \
    && install -d -o starlift -g starlift -m 0700 /work

COPY --from=jre /opt/java/openjdk /opt/java/openjdk
COPY --from=object-storage /usr/bin/mcli /usr/local/bin/mc
COPY --from=object-storage /usr/bin/silo /usr/local/bin/silo
COPY --from=backend-build /build/target/*.jar /opt/starlift/app.jar
COPY --from=frontend-build /build/dist /srv/starlift
COPY --from=frontend-build /build/base-path /etc/starlift/base-path
COPY deploy/standalone/nginx.conf.template /etc/starlift/nginx.conf.template
COPY --chmod=755 deploy/standalone/start.sh /usr/local/bin/start-starlift
COPY --chmod=755 deploy/standalone/ready.sh /usr/local/bin/starlift-ready

ENV JAVA_HOME=/opt/java/openjdk STARLIFT_PORT=80
ENV PATH="/opt/java/openjdk/bin:/usr/lib/postgresql/15/bin:${PATH}"
USER starlift
WORKDIR /work
EXPOSE 80
STOPSIGNAL SIGTERM
HEALTHCHECK --interval=10s --timeout=3s --start-period=90s CMD ["/usr/local/bin/starlift-ready"]
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/start-starlift"]
