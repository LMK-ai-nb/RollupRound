"""Package the module, extract it, and test a separate MoonBit consumer."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]

CONSUMER = '''///|
let source : String =
  #|{"version":1,"step":"1","rows":[{"id":"r"}],"columns":[{"id":"c"}],"cells":[{"row":"r","column":"c","value":"0.6"}]}

///|
test "decimal API consumed from archive" {
  assert_eq(@roll.round_decimal("-0.025", "0.01", Even), "-0.02")
}

///|
test "round, verify, and export from a local package dependency" {
  let answer = @roll.solve_json(source)
  assert_true(@json.parse(answer) is {
    "status": String("rounded"),
    "result": { "total": String("1"), .. },
    ..
  })
  assert_true(@json.parse(@roll.verify_json(source, answer)) is {
    "status": String("verified"),
    ..
  })
  let csv = @roll.export_csv(source, answer, Cells)
  let expected =
    #|"r","c","0.6","1"
  assert_true(csv.contains(expected))
}

///|
test "revision can consume an archive as a library dependency" {
  let old = @roll.solve_json(source)
  let links =
    #|{"version":1}
  let issued = @roll.reissue_json(source, old, source, links)
  assert_true(@json.parse(issued) is { "status": String("reissued"), .. })
  assert_true(@json.parse(@roll.verify_reissue_json(source, old, source, links, issued)) is {
    "verified": String("rounded"),
    ..
  })
}
'''


def run(directory, *command):
    result = subprocess.run(command, cwd=directory, encoding="utf-8", capture_output=True)
    if result.returncode != 0:
        raise RuntimeError(f"{' '.join(command)} exited {result.returncode}\n{result.stdout}{result.stderr}")
    return result.stdout


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--native", action="store_true")
    args = parser.parse_args()
    targets = ["wasm", "wasm-gc", "js"] + (["native"] if args.native else [])
    manifest = (ROOT / "moon.mod").read_text(encoding="utf-8")
    version = re.search(r'^version\s*=\s*"([^"]+)"', manifest, re.M)[1]
    package_name = "LMK-ai-nb/rollupround"
    run(ROOT, "moon", "package")
    archive = ROOT / "_build" / "publish" / f"{package_name.replace('/', '-')}-{version}.zip"
    work = ROOT / "work"
    work.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="consumer-archive-", dir=work) as stage:
        directory = Path(stage)
        library = directory / "library"
        library.mkdir()
        with ZipFile(archive) as package:
            names = package.namelist()
            assert package.testzip() is None
            assert "moon.mod" in names and "LICENSE" in names and "reissue.mbt" in names
            forbidden = {".git", "work", "artifacts", "dist", "_build", ".mooncakes", "deliverables"}
            for name in names:
                file = (library / name).resolve()
                assert file.is_relative_to(library.resolve())
                assert not (forbidden & set(Path(name).parts))
            package.extractall(library)
        consumer = directory / "consumer"
        consumer.mkdir()
        (directory / "moon.work").write_text('members = ["./library", "./consumer"]\n', encoding="utf-8")
        (consumer / "moon.mod").write_text(
            f'name = "validation/rollupround_demo"\nversion = "0.0.1"\nimport {{ "{package_name}@{version}", }}\n',
            encoding="utf-8",
        )
        (consumer / "moon.pkg").write_text(
            f'import {{ "{package_name}" @roll, "moonbitlang/core/json", }} for "test"\n',
            encoding="utf-8",
        )
        (consumer / "consumer_test.mbt").write_text(CONSUMER, encoding="utf-8")
        run(consumer, "moon", "check", "--target", "all", "--deny-warn")
        results = {}
        for target in targets:
            output = run(consumer, "moon", "test", "--package", "validation/rollupround_demo", "--target", target, "--deny-warn")
            assert "Total tests: 3, passed: 3, failed: 0." in output, output
            results[target] = 3
    record = {
        "archive": archive.name, "size_bytes": archive.stat().st_size,
        "sha256": sha256(archive.read_bytes()).hexdigest(), "files": len(names),
        "consumer_source": "extracted moon package archive", "tests_by_target": results,
    }
    artifacts = ROOT / "artifacts"
    artifacts.mkdir(exist_ok=True)
    (artifacts / "package-consumer.json").write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(record))


if __name__ == "__main__":
    main()
