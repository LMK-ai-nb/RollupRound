"""Exercise the packaged local workbench in Chromium."""
import csv
from decimal import Decimal
from io import StringIO
import json
import os
from pathlib import Path
import socket
import subprocess
import time
from urllib.error import URLError
from urllib.request import urlopen

from playwright.sync_api import expect, sync_playwright

ROOT = Path(__file__).resolve().parents[1]
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
base = f"http://127.0.0.1:{port}"
artifacts = ROOT / "artifacts"
artifacts.mkdir(exist_ok=True)
env = {**os.environ, "ROLLUPROUND_PORT": str(port)}
with (artifacts / "browser-server.log").open("w", encoding="utf-8") as log:
    server = subprocess.Popen(["node", "scripts/serve.mjs"], cwd=ROOT, env=env, stdout=log, stderr=log)
    try:
        for _ in range(40):
            try:
                with urlopen(base, timeout=1):
                    break
            except URLError:
                if server.poll() is not None:
                    raise RuntimeError("Local server exited before listening.") from None
                time.sleep(0.1)
        else:
            raise RuntimeError("Local server did not accept connections.")
        with sync_playwright() as playwright:
            browser = playwright.chromium.launch()
            page = browser.new_page(viewport={"width": 1280, "height": 900}, accept_downloads=True)
            errors = []
            page.on("pageerror", lambda error: errors.append(str(error)))
            page.goto(base)
            status = page.locator("#status")
            editor = page.locator("#request")
            expect(status).to_have_text("请求已载入")
            original = editor.input_value()
            page.locator("#run").click()
            expect(status).to_have_text("发布表已就绪，证明已复核")
            expect(page.locator("#grand-total")).to_have_text("4.7")
            page.screenshot(path=str(artifacts / "workbench.png"), full_page=True)

            with page.expect_download() as downloaded:
                page.locator("#export").click()
            report = downloaded.value.path().read_bytes()
            assert json.loads(report)["result"]["total"] == "4.7"
            with page.expect_download() as table:
                page.locator("#csv").click()
            csv_data = list(csv.DictReader(StringIO(table.value.path().read_text(encoding="utf-8"))))
            assert len(csv_data) == 11
            assert next(c["rounded"] for c in csv_data if c["row"] == "north_a" and c["column"] == "credit") == "-0.1"
            expect(status).to_have_text("明细 CSV 已导出")
            upload = {"name": "report.json", "mimeType": "application/json", "buffer": report}
            page.locator("#answer-file").set_input_files(upload)
            expect(status).to_have_text("发布表已就绪，证明已复核")

            editor.fill('{"version":1,"version":1}')
            page.locator("#run").click()
            expect(status).to_contain_text("duplicated")
            expect(page.locator("#grand-total")).to_have_text("4.7")
            expect(page.locator("#result-note")).to_be_visible()
            expect(page.locator("#export")).to_be_enabled()
            editor.fill(original)

            page.evaluate("""() => {
              window.originalWorkerSend = Worker.prototype.postMessage;
              Worker.prototype.postMessage = () => {};
            }""")
            page.locator("#run").click()
            expect(status).to_have_text("正在求解并复核")
            page.locator("#cancel").click()
            expect(status).to_have_text("已停止本次运行")
            page.evaluate("() => { Worker.prototype.postMessage = window.originalWorkerSend; }")
            expect(page.locator("#grand-total")).to_have_text("4.7")

            page.locator("#example").select_option("locked-conflict")
            expect(status).to_have_text("请求已载入")
            page.locator("#run").click()
            expect(status).to_have_text("无可行表，缺口证明已复核")
            expect(page.locator("#result")).to_contain_text("columns/day")
            page.set_viewport_size({"width": 390, "height": 844})
            assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
            page.set_viewport_size({"width": 1280, "height": 900})
            page.get_by_role("link", name="跨版本重编").click()
            expect(status).to_have_text("示例与旧报告已载入")
            page.locator("#revision-run").click()
            expect(status).to_have_text("重编结果已复核")
            expect(page.locator("#revision-total")).to_have_text("105")
            expect(page.locator("#revision-split")).to_have_text("1")
            expect(page.locator("#revision-changed")).to_have_text("0 / 4")
            page.screenshot(path=str(artifacts / "reissue-workbench.png"), full_page=True)

            with page.expect_download() as downloaded:
                page.locator("#revision-export").click()
            bundle = downloaded.value.path().read_bytes()
            record = json.loads(bundle)
            assert [c["previous"] for c in record["lineage"]["carried"]] == ["53", "17", "26", "9"]

            with page.expect_download() as table:
                page.locator("#revision-csv").click()
            cells = list(csv.DictReader(StringIO(table.value.path().read_text(encoding="utf-8"))))
            assert len(cells) == 4 and sum(Decimal(cell["rounded"]) for cell in cells) == 105
            expect(status).to_have_text("明细 CSV 已导出")

            page.reload()
            expect(status).to_have_text("示例与旧报告已载入")
            dossier = page.locator("#revision-report-file")
            dossier.set_input_files({"name": "reissue.json", "mimeType": "application/json", "buffer": bundle})
            expect(status).to_have_text("重编结果已复核")
            expect(page.locator("#revision-total")).to_have_text("105")
            record["lineage"]["carried"][0]["from"][0]["allocated"] = "54"
            dossier.set_input_files({
                "name": "altered.json", "mimeType": "application/json",
                "buffer": json.dumps(record).encode(),
            })
            expect(status).to_contain_text("/reissue/lineage")
            expect(page.locator("#revision-total")).to_have_text("105")
            expect(page.locator("#revision-export")).to_be_enabled()

            page.evaluate("""() => {
              window.savedRevisionSend = Worker.prototype.postMessage;
              Worker.prototype.postMessage = () => {};
            }""")
            page.locator("#revision-run").click()
            expect(status).to_have_text("正在重编并复核")
            page.locator("#revision-cancel").click()
            expect(status).to_have_text("已停止本次操作")
            page.evaluate("() => { Worker.prototype.postMessage = window.savedRevisionSend; }")
            expect(page.locator("#revision-total")).to_have_text("105")

            page.locator("#revision-example").select_option("merge")
            page.locator("#revision-load-example").click()
            expect(status).to_have_text("示例与旧报告已载入")
            expect(page.locator("#result-note")).to_be_visible()
            page.locator("#revision-run").click()
            expect(status).to_have_text("重编结果已复核")
            expect(page.locator("#revision-total")).to_have_text("3.4")
            expect(page.locator("#revision-carried")).to_have_text("6")
            page.set_viewport_size({"width": 390, "height": 844})
            assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
            assert not errors, errors
            browser.close()
    finally:
        server.terminate()
        server.wait(timeout=10)
print("Chromium: both workbenches solved and verified; CSV, merge/split, failures, cancellation, and mobile layout passed.")
