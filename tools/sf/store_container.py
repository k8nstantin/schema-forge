"""A PostgreSQL 18 server in a Docker container, made for one tool run and dropped after it (its volume with it), and
psql into it as any role; the schema loaded into it from the source (tools/sf/source_loader.py install_all)."""
import os
import subprocess
import time

IMAGE = os.environ.get("SF_STORE_IMAGE", "pgvector/pgvector:pg18")  # PostgreSQL 18 with pgvector (decision knowledge-vectors)


def docker(*args, stdin=None):
    return subprocess.run(["docker", *args], input=stdin, capture_output=True, text=True)


class Failed(Exception):
    pass


class Store:
    """published: the store also listens on a free port of 127.0.0.1 (self.port), where every account signs in with
    its password (scram-sha-256), as on a real server; psql inside the container stays trusted, for the tools."""

    def __init__(self, name="sf-tool", published=False):
        self.name = f"{name}-{os.getpid()}"
        self.published, self.port = published, None

    def __enter__(self):
        if docker("info").returncode:
            raise SystemExit("docker is not running")
        if self.published:
            import secrets
            args = ["-p", "127.0.0.1::5432", "-e", "POSTGRES_HOST_AUTH_METHOD=scram-sha-256", "-e", f"POSTGRES_PASSWORD={secrets.token_urlsafe(24)}"]
        else:
            args = ["-e", "POSTGRES_HOST_AUTH_METHOD=trust"]
        r = docker("run", "-d", "--name", self.name, *args, IMAGE)
        if r.returncode:
            raise SystemExit(f"docker run {IMAGE}: {r.stderr.strip()}")
        if self.published:
            self.port = docker("port", self.name, "5432/tcp").stdout.strip().splitlines()[0].rsplit(":", 1)[1]
        for _ in range(240):
            logs = docker("logs", self.name)
            if "PostgreSQL init process complete" in logs.stdout + logs.stderr and self.sql("SELECT 1", db="postgres", check=False)[0] == 0:
                break
            time.sleep(0.25)
        else:
            self.__exit__(None, None, None)
            raise SystemExit("the store did not answer within a minute")
        # an empty server: the roles, the database and the schema come from the source (tools/sf/source_loader.py)
        return self

    def __exit__(self, *exc):
        docker("rm", "-f", "-v", self.name)

    def sql(self, script, db="schema_forge", user="postgres", check=True):
        """Runs a psql script; returns (exit, stdout, stderr). With check, a failure raises Failed naming the last
        labelled part (\\echo @@ <label>) it reached."""
        r = docker("exec", "-i", self.name, "psql", "-U", user, "-d", db, "-v", "ON_ERROR_STOP=1", "-q", "-At", "-X", stdin=script)
        if check and r.returncode:
            labels = [l[3:] for l in r.stdout.splitlines() if l.startswith("@@ ")]
            raise Failed(f"{labels[-1] if labels else db}: {r.stderr.strip()}")
        return r.returncode, r.stdout, r.stderr

    def value(self, query, user="postgres"):
        return self.sql(query, user=user)[1].strip()

    def data(self):
        """Every row of schema_forge, as pg_dump writes it: what a search for a value that must not be stored reads."""
        r = docker("exec", self.name, "pg_dump", "-U", "postgres", "--data-only", "schema_forge")
        if r.returncode:
            raise Failed(f"pg_dump --data-only: {r.stderr.strip()}")
        return r.stdout

    def dump(self):
        r = docker("exec", self.name, "pg_dump", "-U", "postgres", "--schema-only", "schema_forge")
        if r.returncode:
            raise Failed(f"pg_dump: {r.stderr.strip()}")
        return "\n".join(l for l in r.stdout.splitlines() if not l.startswith(("-- Dumped", "\\restrict", "\\unrestrict"))) + "\n"
