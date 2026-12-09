"""Sync the inject vector DB (pgvector) with the human-readable knowledge tree.

Usage: inject-sync.py [--rebuild] <inject dir>

Every "- <fact>" line of <inject dir>/<topic>.md is one row, keyed by sha256(topic + "\n" + fact).
Rows whose line no longer exists (edits, git rollback) are deleted; new lines are embedded with
BAAI/bge-small-en-v1.5 (384-dim, CPU) and inserted. --rebuild drops the table and re-encodes all.
Starts the Postgres server through inject-db.sh if it is not already running.
"""
import argparse
import fcntl
import hashlib
import os
import subprocess
import sys
from pathlib import Path

MODEL = "BAAI/bge-small-en-v1.5"
DIM = 384


def read_tree(kb: Path) -> dict[str, tuple[str, str]]:
    rows = {}
    for md in sorted(kb.rglob("*.md")):
        rel = md.relative_to(kb)
        if any(part.startswith(".") for part in rel.parts):
            continue
        topic = rel.with_suffix("").as_posix()
        for line in md.read_text().splitlines():
            if line.startswith("- ") and (text := line[2:].strip()):
                rows[hashlib.sha256(f"{topic}\n{text}".encode()).hexdigest()] = (topic, text)
    return rows


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--rebuild", action="store_true")
    ap.add_argument("kb")
    args = ap.parse_args()
    kb = Path(args.kb).resolve()
    db = kb / ".db"
    db.mkdir(exist_ok=True)

    with open(db / "sync.lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        subprocess.run([Path(__file__).resolve().parent / "inject-db.sh", "start", kb], check=True)

        import psycopg

        with psycopg.connect(host=str(db / "run"), dbname="inject", autocommit=True) as conn:
            conn.execute("create extension if not exists vector")
            if args.rebuild:
                conn.execute("drop table if exists knowledge")
            conn.execute(f"""create table if not exists knowledge (
                id text primary key, topic text not null, body text not null,
                embedding vector({DIM}) not null)""")
            conn.execute("""create index if not exists knowledge_embedding_idx
                on knowledge using hnsw (embedding vector_cosine_ops)""")

            want = read_tree(kb)
            have = {r[0] for r in conn.execute("select id from knowledge")}
            gone = list(have - want.keys())
            new = [k for k in want if k not in have]
            if gone:
                conn.execute("delete from knowledge where id = any(%s)", (gone,))
            if new:
                from fastembed import TextEmbedding

                model = TextEmbedding(MODEL, cache_dir=str(db / "models"))
                vecs = model.embed([f"{want[k][0]}: {want[k][1]}" for k in new])
                with conn.cursor() as cur:
                    cur.executemany(
                        "insert into knowledge (id, topic, body, embedding) values (%s, %s, %s, %s::vector)",
                        [(k, *want[k], "[" + ",".join(map(str, v.tolist())) + "]") for k, v in zip(new, vecs)])
            print(f"inject-sync: {len(want)} facts, +{len(new)} -{len(gone)}", file=sys.stderr)


if __name__ == "__main__":
    main()
