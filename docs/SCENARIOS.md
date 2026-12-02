# 可复现使用场景

所有输入是独立设计的合成数据。发布步长刻画展示精度，设定的小计和锁定值来自例子中的业务条件。

| 使用者和问题 | 输入和操作 | 应观察的结果 |
| --- | --- | --- |
| 环境数据编辑需要同时展示地区、来源和抵扣的汇总 | 用 `regional-emissions.json` 按 0.1 单位求解。北区小计固定 1.7，已核定格子保留 1.3 | 总计 4.7，北区 1.7，能源小计 5.3，抵扣 −0.6。每级行列都从同一组格子加总，绝对误差和 0.36 |
| 培训资源计划员把容量估计转换成整席报告 | 用 `training-places.json` 按 1 席求解。基础阶段锁定 3 席，两个已确认格子分别固定为 1、0 | 总计 4 席，基础 3 席、进阶 1 席，必修、选修各 2 席 |
| 统计发布人员排查冲突的已确认数字 | 用 `locked-conflict.json` 运行求解。两个行政区都要求白天列填 1，而白天原始小计 1 已经精确对齐 | 退出 1，状态 `infeasible`，短缺 1 个舍入步长单位 |
| 月报维护者在原始估计修订后尽量保留已经发布的整数表 | 用 `monthly-revision.json` 先选择 `stability`，再把同一请求的 `priority` 改为 `accuracy` | 两种表的总计及行列小计一致。稳定策略改 0 格、绝对误差和 2.4。精度策略改 4 格、绝对误差和 1.6 |
| 分期报表管理员在合并站点后接续旧版 | 用旧版地区报表、`reissue/current.json` 和 `reissue/links.json` 运行 `python scripts/demo_reissue.py` | 六个接续格保留原值，其中三格合并了多个旧格。两格退役、一格新增，新总计 3.4。重编证明可复核，三张 CSV 可直接交给下游 |
| 服务数据维护者把原总量接续到两个站点和两种服务 | 打开本地跨版本重编工作台并运行默认样例。输入为 `reissue/split-old.json`、`reissue/split-current.json` 及 `reissue/split-links.json` | 旧总计 105 按权重分为 53、17、26、9，四格均保留接续值。下载、回读记录可复核。改动一项来源分配后，复核拒绝该记录 |

执行 `node scripts/build.mjs` 后，`node --test tests/cli.test.mjs tests/reissue.test.mjs tests/split.test.mjs` 可复跑这些例子。重编演示另把旧报告、映射后的新请求、结果和 CSV 存入 `artifacts/reissue-demo/`。
