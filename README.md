# RollupRound

RollupRound 是 MoonBit 报表修订与层级舍入库。数据维护者可以把旧版发布表作为修订基线，在分类改名、拆分、合并或退役后重新发布。输出的格子共同满足双轴层级小计、总计和锁定值，并记录每个接续值的来源。

## 快速运行

在源码根目录执行。需要 MoonBit 工具链、Node.js 22 或更新版本，重编演示另需 Python 3.10 或更新版本。

```text
node scripts/build.mjs
python scripts/demo_reissue.py
node bin/rollupround.mjs examples/regional-emissions.json
node scripts/serve.mjs
```

重编演示在 `artifacts/reissue-demo/` 输出旧报告、新请求、新报告、逐格接续记录以及三张 CSV。合并两个旧站点、退役一个旧站点并新增一个试点时，实测保留 6 个接续值，新总计 3.4。

启动本地服务后打开 [本地工作台](http://127.0.0.1:4186/)。可从浏览器运行样例，导出 JSON 或明细 CSV，并重新载入报告复核。无效输入或取消时保留上一份已完成报告。打开[跨版本重编工作台](http://127.0.0.1:4186/reissue.html)，默认样例把旧表的 105 个单位接续到两个站点和两种服务。点击「重编并复核」后可查看每格具体分配，并导出重编记录或 CSV。

## 调用与验证

```text
node bin/rollupround.mjs --verify REQUEST.json ANSWER.json
node bin/rollupround.mjs --csv cells REQUEST.json ANSWER.json
node bin/rollupround.mjs --reissue OLD-REQUEST OLD-REPORT NEW-REQUEST LINKS
node bin/rollupround.mjs --verify-reissue OLD-REQUEST OLD-REPORT NEW-REQUEST LINKS RECORD
python scripts/verify.py
```

CLI 退出 `0` 表示得到发布表、导出 CSV 或完成复核，`1` 表示没有可行发布表，`2` 表示输入或宿主错误。支持一个文件输入位置使用 `-` 读取标准输入。核心算法、精确十进制、接续计算、报告复核和 CSV 生成均由 MoonBit 实现。

- [格式与边界](docs/FORMAT.md)
- [完整场景](docs/SCENARIOS.md)
- [数学模型和证据](docs/ALGORITHM.md)
- [与 tabround 等同类项目的比较](docs/RESEARCH.md)
- [前项目复盘](docs/RETROSPECTIVE.md)
- [本地验证与五轮维护](docs/VALIDATION.md)
- [十二月赛规则核对](docs/CONTEST.md)

MIT 许可。
