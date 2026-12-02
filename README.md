# RollupRound

MoonBit 受控舍入库。适用于降精度发布明细的报表：各层行小计、列小计和总计由同一组舍入值加总。输入可以包含负数、稀疏单元格、锁定值和指定小计。

## 运行

需要 MoonBit 工具链及 Node.js 22 或更新版本。在源码根目录执行：

```text
moon check --target all --deny-warn
moon test --target wasm-gc --deny-warn
node scripts/build.mjs
node bin/rollupround.mjs examples/regional-emissions.json
node bin/rollupround.mjs examples/training-places.json
node bin/rollupround.mjs examples/locked-conflict.json
node --test tests/cli.test.mjs
```

CLI 接受文件名或 `-`（标准输入）。输出 JSON 的十进制数量是字符串。用 `node bin/rollupround.mjs --verify REQUEST.json ANSWER.json` 可复核导出的结果。退出码 `0` 表示得到表格或完成复核，`1` 表示求解无解，`2` 表示输入或宿主错误。

## 本地工作台

先构建，再运行 `node scripts/serve.mjs`，在浏览器打开 [本地工作台](http://127.0.0.1:4186/)。可直接选样例，也可读入自己的 JSON。界面展示层级明细或无解割，支持导出并重新载入复核。请求失败或取消时保留上一份已完成报告。

## 输入模型

请求协议使用 `version: 1`。提供正十进制 `step`、行树 `rows`、列树 `columns` 和 `cells`。树由节点 `id` 和可选的 `parent` 表示。每棵树一个根，单元格坐标必须是叶子。非根节点可以设置 `target`，单元格可设置 `locked`。省略的格子值为精确零。根的发布总计可通过 `total` 固定，默认对原始总和执行最近舍入。中点规则支持 `even`（默认）及 `away`。可选 `total_policy: "nearest_feasible"` 在最近总计无解时试另一个相邻总计，输出会保留原尝试。显式指定 `total` 时只求解该总计。

核心以精确的十亿分位整数读取十进制，使用带上下界的最小费用流分配每个格子的舍入增量。解的绝对误差按格子求和。修订报表可用 `previous` 提供上版格子，`priority: "accuracy"` 优先降低误差，`priority: "stability"` 优先减少变动格数。两个目标按顺序精确优化。示例、结果及使用场景见 [SCENARIOS](docs/SCENARIOS.md)。模型的数学来源和同类工具见 [RESEARCH](docs/RESEARCH.md)，证明和复核见 [ALGORITHM](docs/ALGORITHM.md)。

MIT 许可。
