"""Run and record the repository's acceptance commands."""
import argparse
from pathlib import Path
import json
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.stdout.reconfigure(encoding="utf-8", errors="replace")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--native", action="store_true")
    parser.add_argument("--browser", action="store_true")
    parser.add_argument("--scipy", action="store_true")
    options = parser.parse_args()
    artifacts = ROOT / "artifacts"
    artifacts.mkdir(exist_ok=True)
    record = {"steps": [], "passed": False}

    def run(*command):
        started = time.perf_counter()
        result = subprocess.run(command, cwd=ROOT, encoding="utf-8", errors="replace",
                                capture_output=True, timeout=180)
        elapsed = round(time.perf_counter() - started, 3)
        record["steps"].append({"command": list(command), "exit": result.returncode,
                                "seconds": elapsed, "stdout": result.stdout, "stderr": result.stderr})
        print(f"{' '.join(command)} -> {result.returncode}", flush=True)
        if command[:2] in (("moon", "version"), ("moon", "test")):
            print(result.stdout.rstrip(), flush=True)
        if result.returncode:
            print(result.stdout + result.stderr, flush=True)
            raise SystemExit(result.returncode)

    try:
        run("moon", "version", "--all")
        run("moon", "check", "--target", "all", "--deny-warn")
        run("moon", "fmt", "--check")
        run("moon", "info")
        targets = ["wasm", "wasm-gc", "js"] + (["native"] if options.native else [])
        for target in targets:
            run("moon", "test", "--target", target, "--deny-warn")
            run("moon", "build", "--target", target, "--deny-warn")
        run("node", "scripts/build.mjs")
        run("node", "--test", "--test-reporter=tap", "tests/cli.test.mjs", "tests/proof.test.mjs",
            "tests/exchange.test.mjs", "tests/reissue.test.mjs", "tests/split.test.mjs")
        run(sys.executable, "tests/reference.py", *(["--scipy"] if options.scipy else []))
        run(sys.executable, "scripts/check_package.py", *(["--native"] if options.native else []))
        if options.browser:
            run(sys.executable, "tests/browser.py")
        record["passed"] = True
    finally:
        (artifacts / "validation.json").write_text(json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
