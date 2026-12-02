# 选题调查与来源

调查于 2026 年 12 月 1–2 日进行，覆盖 Mooncakes 文档及本机注册表索引、GitHub、MoonBit 社区入口和外部实现。注册表关键词未命中近邻后，改用 GitHub `"controlled rounding" language:MoonBit` 复查，找到了近期的 tabround。有限检索只支撑以下具名比较。

| 候选 | 相近实现及共同能力 | 取舍 |
| --- | --- | --- |
| 已发布报表的层级重编 | tabround 的平面表舍入，cuadramelo 的矩阵平衡与舍入，Cox 与 George 的带小计受控舍入，以及 τ-ARGUS 的统计发布处理 | 选择跨版本重编切口，从已复核的旧报告继承精确值，支持两轴改名、合并、退役、逐格来源和新报表共同优化 |
| 媒体重新剪辑后的标记、字幕时间反算 | OpenTimelineIO 支持时间坐标变换，Mooncakes 上的 moon_reconform 已面向重新剪辑时的标记迁移 | 放弃，文档中的入口和目标场景接近 |
| 时刻表下的备选转乘 | OpenTripPlanner 有多方式旅程与转乘条件，LMK-ai-nb 的 TripFrontier 已覆盖离线时刻表、换乘语义及延迟场景 | 放弃，已存在直接对应的项目 |

[OpenTimelineIO](https://github.com/AcademySoftwareFoundation/OpenTimelineIO) · [moon_reconform](https://mooncakes.io/docs/123123213weqw/moon_reconform@0.4.0) · [OpenTripPlanner](https://github.com/opentripplanner/OpenTripPlanner) · [TripFrontier](https://github.com/LMK-ai-nb/TripFrontier)

## 最接近的实现与本项目复现

| 实现 | 已核对的能力 | 对本项目工作流的边界 |
| --- | --- | --- |
| tabround，MIT，提交 `4a3a334` | MoonBit 定点、二维矩阵、独立行列边际、锁定、绝对误差目标、最小割和 CSV，均存在实质交集。其公开模型以二维数组和平面行列目标为入口 | 该提交的公开 model 和 CLI 未提供已发布报表跨版本迁移入口，也没有树节点与变动格数目标。重编任务还需要组内小计、旧格归并、退役分类及新版本来源核验 |
| cuadramelo，GPL ≥3 | R 工具，平衡及舍入矩阵，带行列总计模式。调查依据为作者的用法文档 | 本项目主要演示保留旧发布格的版本接续，以及在两轴叶子换名、合并后重新求解 |
| moonbit-community/decimal，Apache-2.0 | MoonBit 任意精度小数，可用于数字运算 | 本项目交付的是受约束表格和重编流程，九位小数是当前代价与边界设计 |
| Cox 与 George 的论文，及 τ-ARGUS 文档 | 带小计的受控舍入、转运建模、统计发布应用早已有研究和实现 | RollupRound 实际比较项为发布修订流程、保留值与证据，转运和最小费用流属于已有方法 |

[tabround 模型](https://github.com/byhenryz/tabround/blob/4a3a334b4605cb3df362b863d01826edf3beb5f9/src/model/model.mbt) · [tabround 用法与许可](https://github.com/byhenryz/tabround/tree/4a3a334b4605cb3df362b863d01826edf3beb5f9) · [cuadramelo 舍入文档](https://mserrano-ine.github.io/cuadramelo/articles/round-matrix.html) · [cuadramelo 项目及许可](https://mserrano-ine.github.io/cuadramelo/) · [MoonBit decimal](https://github.com/moonbit-community/decimal) · [Cox 与 George](https://doi.org/10.1007/BF02216926) · [τ-ARGUS 手册](https://research.cbs.nl/casc/Software/TauManualV4.1.pdf)

本项目的对比样例运行 `node scripts/build.mjs` 后执行 `python scripts/demo_reissue.py`。已复核的旧报表包含 11 格。按映射重编后，3 个新格从多条旧记录合并，2 个旧格退役，1 个新格加入。6 个有基线的新格均保留原发布值，双轴小计仍成立，新总计 3.4。执行 `--verify-reissue` 会核验旧表、映射、现表及最优性证明。0.2.0 增加双轴按权重拆分，从一个旧格迁移出的值按旧步长精确守恒，并在来源中记录每一份分配。tabround 的比较基于其公开接口和文档，本次对拍另外使用了直接建立整数变量的 SciPy 模型。

## 来源和许可

RollupRound 独立编写，核心、合成例子和界面以 MIT 提供。研究使用论文和项目公开文档，无其他项目代码或数据移植。运行时使用 MoonBit 标准库，Node.js 标准模块负责宿主 I/O。SciPy、Python 和 Playwright 可用于验证。项目范围是层级加总与版本接续。

[MoonBit 语言文档](https://docs.moonbitlang.com/en/latest/) · [SciPy 混合整数优化](https://docs.scipy.org/doc/scipy/reference/generated/scipy.optimize.milp.html)
