"""Runs a private PostgreSQL server for development and tests, without a system-wide install.

    python -m medislot.devdb            starts it on port 5433 and keeps it running
"""
import argparse
import os
import subprocess
import time
from pathlib import Path

from .config import BACKEND_DIR


def binaries() -> Path:
    import pixeltable_pgserver
    return Path(pixeltable_pgserver.__file__).parent / "pginstall" / "bin"


def start(data: Path, port: int, database: str = "medislot", durable: bool = True) -> str:
    bin_dir, env = binaries(), {**os.environ, "PGPASSWORD": "postgres"}
    if not (data / "PG_VERSION").exists():
        data.parent.mkdir(parents=True, exist_ok=True)
        password = data.parent / f"{data.name}.pw"
        password.write_text("postgres")
        try:
            subprocess.run([bin_dir / "initdb", "-D", data, "-U", "postgres", "--encoding=UTF8", "--locale=C",
                            "--auth=scram-sha-256", f"--pwfile={password}"], check=True, stdout=subprocess.DEVNULL)
        finally:
            password.unlink()
    running = subprocess.run([bin_dir / "pg_ctl", "-D", data, "status"], stdout=subprocess.DEVNULL).returncode == 0
    if not running:
        subprocess.run([bin_dir / "pg_ctl", "-D", data, "-l", data / "server.log", "-w", "-o",
                        f"-p {port} -h 127.0.0.1 -c shared_buffers=32MB" + ("" if durable else " -c fsync=off -c synchronous_commit=off"),
                        "start"], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    psql = [bin_dir / "psql", "-h", "127.0.0.1", "-p", str(port), "-U", "postgres", "-tAc"]
    exists = subprocess.run([*psql, f"select 1 from pg_database where datname='{database}'"], env=env, check=True,
                            capture_output=True, text=True).stdout.strip()
    if not exists:
        subprocess.run([*psql, f'create database "{database}"'], env=env, check=True, stdout=subprocess.DEVNULL)
    return f"postgresql+psycopg://postgres:postgres@127.0.0.1:{port}/{database}"


def stop(data: Path) -> None:
    subprocess.run([binaries() / "pg_ctl", "-D", data, "-m", "fast", "stop"], stdout=subprocess.DEVNULL)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=5433)
    args = parser.parse_args()
    folder = BACKEND_DIR / ".pgdata"
    print("PostgreSQL is ready at", start(folder, args.port), flush=True)
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        stop(folder)
