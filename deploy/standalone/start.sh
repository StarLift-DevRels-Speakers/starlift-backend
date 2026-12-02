#!/bin/bash
set -Eeuo pipefail
umask 077

readonly state=/work/starlift
readonly postgres_data="$state/postgres"
readonly minio_data="$state/minio"
readonly cache_data="$state/redis"
readonly mc_config="$state/mc"
readonly postgres_endpoint=127.0.0.1
readonly minio_endpoint=http://127.0.0.1:9000
read -r base_path < /etc/starlift/base-path
readonly path_prefix="${base_path%/}"
declare -a processes=()
postgres_init=

cleanup() {
    for ((i=${#processes[@]} - 1; i >= 0; i--)); do
        kill -TERM "${processes[i]}" 2>/dev/null || true
    done
    wait || true
    if [[ -n $postgres_init ]]; then
        rm -rf -- "$postgres_init"
    fi
}
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

start() {
    "$@" &
    processes+=("$!")
}

await_ready() {
    local service=$1 pid
    shift
    local deadline=$((SECONDS + 60))
    until "$@" >/dev/null 2>&1; do
        for pid in "${processes[@]}"; do
            if ! kill -0 "$pid" 2>/dev/null; then
                echo "A service stopped while waiting for $service" >&2
                exit 1
            fi
        done
        if ((SECONDS >= deadline)); then
            echo "$service did not become ready" >&2
            exit 1
        fi
        sleep 1
    done
}

local_secret() {
    local file="$state/$1"
    if [[ ! -s $file ]]; then
        openssl rand -hex 32 > "$file.tmp"
        mv "$file.tmp" "$file"
    fi
    cat "$file"
}

mkdir -p "$minio_data" "$cache_data" "$mc_config"
postgres_password=$(local_secret postgres-password)
if [[ ! -s $postgres_data/PG_VERSION ]]; then
    postgres_init=$(mktemp -d "$state/postgres-init.XXXXXX")
    initdb --pgdata="$postgres_init" --username=starlift --encoding=UTF8 --locale=C.UTF-8 \
        --auth-local=peer --auth-host=scram-sha-256 --pwfile="$state/postgres-password"
    mv -T "$postgres_init" "$postgres_data"
    postgres_init=
fi

start postgres -D "$postgres_data" -h "$postgres_endpoint" -p 5432 -k /tmp
await_ready PostgreSQL pg_isready -h "$postgres_endpoint" -p 5432 -U starlift
if [[ $(PGPASSWORD="$postgres_password" psql -h "$postgres_endpoint" -U starlift -d postgres -tAc \
    "SELECT 1 FROM pg_database WHERE datname = 'javaspeakerclub'") != 1 ]]; then
    PGPASSWORD="$postgres_password" createdb -h "$postgres_endpoint" -U starlift javaspeakerclub
fi

start redis-server --bind 127.0.0.1 --port 6379 --dir "$cache_data" --appendonly yes
await_ready Redis redis-cli -h 127.0.0.1 -p 6379 ping

export MINIO_ROOT_USER=starlift
MINIO_ROOT_PASSWORD=$(local_secret minio-password)
export MINIO_ROOT_PASSWORD
start silo server "$minio_data" --address 127.0.0.1:9000 --console-address 127.0.0.1:9001
await_ready MinIO curl --fail --silent --max-time 2 "$minio_endpoint/minio/health/ready"
mc --config-dir "$mc_config" alias set local "$minio_endpoint" "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD"
mc --config-dir "$mc_config" mb --ignore-existing local/lectures-media

export SERVER_ADDRESS=127.0.0.1 SERVER_PORT=8080
export SPRING_DATASOURCE_URL="jdbc:postgresql://$postgres_endpoint:5432/javaspeakerclub"
export SPRING_DATASOURCE_USERNAME=starlift SPRING_DATASOURCE_PASSWORD="$postgres_password"
export REDIS_HOST=127.0.0.1 REDIS_PORT=6379
export S3_ENDPOINT="$minio_endpoint" S3_BUCKET=lectures-media S3_RELATIVE_PUBLIC_URLS=true
export S3_PUBLIC_URL_PREFIX="$path_prefix"
export S3_ACCESS_KEY="$MINIO_ROOT_USER" S3_SECRET_KEY="$MINIO_ROOT_PASSWORD"
JWT_SECRET=${JWT_SECRET:-$(local_secret jwt-secret)}
export JWT_SECRET APP_LIQUIBASE_CONTEXTS=${APP_LIQUIBASE_CONTEXTS-demo}
export APP_AUDIO_ENABLED=false PARSING_SEARCH_API_KEY=${PARSING_SEARCH_API_KEY:-not-set}

export APP_INTEGRATIONS_MOCK=${APP_INTEGRATIONS_MOCK:-true}

if [[ $APP_INTEGRATIONS_MOCK == false && -z ${GIGACHAT_TOKEN:-} ]]; then
    export APP_AUDIENCE_TRIGGERS_ENABLED=${APP_AUDIENCE_TRIGGERS_ENABLED:-false}
    echo "GIGACHAT_TOKEN is unset. Live AI calls require a configured provider." >&2
fi

# The root build has no public prefix to strip.
export STARLIFT_PREFIX_PATTERN="${path_prefix:-(?!)}"
envsubst '${STARLIFT_PORT} ${STARLIFT_PREFIX_PATTERN}' < /etc/starlift/nginx.conf.template > "$state/nginx.conf"
start java -XX:MaxRAMPercentage=45 -jar /opt/starlift/app.jar
start nginx -c "$state/nginx.conf" -g 'daemon off;'

if wait -n "${processes[@]}"; then
    echo "A required service stopped" >&2
else
    echo "A required service stopped with exit code $?" >&2
fi
exit 1
