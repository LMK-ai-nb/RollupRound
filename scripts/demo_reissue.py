"""Produce a verified regional reissue and usable CSV exports."""
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
NODE = ["node", "bin/rollupround.mjs"]
DEST = ROOT / "artifacts" / "reissue-demo"
OLD = ROOT / "examples" / "regional-emissions.json"
CURRENT = ROOT / "examples" / "reissue" / "current.json"
LINKS = ROOT / "examples" / "reissue" / "links.json"


def cli(*arguments):
    return subprocess.check_output([*NODE, *map(str, arguments)], cwd=ROOT)


def save_json(name, value):
    path = DEST / name
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return path


def main():
    DEST.mkdir(parents=True, exist_ok=True)
    prior = save_json("old-report.json", json.loads(cli(OLD)))
    combined = json.loads(cli("--reissue", OLD, prior, CURRENT, LINKS))
    dossier = save_json("reissue.json", combined)
    verdict = json.loads(cli("--verify-reissue", OLD, prior, CURRENT, LINKS, dossier))
    assert verdict == {"version": 1, "status": "verified", "verified": "rounded"}
    derived = save_json("derived-request.json", combined["request"])
    answer = save_json("new-report.json", combined["outcome"])
    for section in ("cells", "rows", "columns"):
        (DEST / f"{section}.csv").write_bytes(cli("--csv", section, derived, answer))
    print(json.dumps({
        "lineage": combined["lineage"]["counts"],
        "total": combined["outcome"]["result"]["total"],
        "changed": combined["outcome"]["result"]["changed_cells"],
        "verified": verdict["verified"],
    }))


if __name__ == "__main__":
    main()
