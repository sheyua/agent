#!/usr/bin/env bash
# Usage: inject-db.sh start|stop|status <inject dir>
# Postgres + pgvector server for the inject knowledge base, kept in <inject dir>/.db (gitignored).
# start initializes the cluster on first use and is a no-op when the server already runs.
# Unix socket only (<inject dir>/.db/run), no TCP.
set -euo pipefail

cmd=${1:?start|stop|status}
kb=$(readlink -f "${2:?inject dir}")
export PATH="${AGENT_ENV:-$HOME/env/estee}/bin:$PATH"
db="$kb/.db"; data="$db/pgdata"; run="$db/run"

case $cmd in
  start)
    mkdir -p "$run"
    [ -f "$data/PG_VERSION" ] || initdb -D "$data" -A trust -E UTF8 >"$db/initdb.log"
    if ! pg_ctl -D "$data" status >/dev/null 2>&1; then
      pg_ctl -D "$data" -l "$db/pg.log" -w -o "-k $run -c listen_addresses=''" start >/dev/null
    fi
    psql -h "$run" -d postgres -tAc "select 1 from pg_database where datname = 'inject'" | grep -q 1 \
      || createdb -h "$run" inject ;;
  stop)   pg_ctl -D "$data" -w stop ;;
  status) pg_ctl -D "$data" status ;;
  *) echo "inject-db.sh: unknown command $cmd" >&2; exit 2 ;;
esac
