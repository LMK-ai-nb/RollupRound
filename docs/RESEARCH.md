# 选题调查与来源

调查始于 2026 年 12 月 1 日。检索范围包括 Mooncakes 文档、GitHub、MoonBit 中文站与公开的外部实现。有限检索只支撑文中比较。

| 候选 | 相近项目和交集 | 决策 |
| --- | --- | --- |
| 双层级报表的受控舍入 | cuadramelo 提供矩阵平衡与舍入。Cox 与 George 已描述有小计的受控舍入转运模型。τ-ARGUS 使用受控舍入处理统计发布 | 采用。面向稀疏报表，强调精确十进制、已确认值、版本修订和可复核输出。MoonBit 核心可直接嵌入浏览器 |
| 媒体重新剪辑后的标记、字幕时间反算 | OpenTimelineIO 支持裁剪时间与坐标变换。Mooncakes 已有 moon_reconform，覆盖视频重新剪辑的时间线标记迁移 | 放弃。这些现成入口和目标场景高度接近 |
| 时刻表下的备选转乘 | OpenTripPlanner 实现多方式旅程与转乘条件。本机已有同一账号的 TripFrontier，公开说明覆盖离线时刻表、换乘语义及延迟场景 | 放弃。与已有项目有直接功能重叠 |

参考来源：[cuadramelo 项目](https://mserrano-ine.github.io/cuadramelo/) · [Cox 与 George 论文](https://doi.org/10.1007/BF02216926) · [τ-ARGUS 手册](https://research.cbs.nl/casc/Software/TauManualV4.1.pdf) · [OpenTimelineIO](https://github.com/AcademySoftwareFoundation/OpenTimelineIO) · [moon_reconform](https://mooncakes.io/docs/123123213weqw/moon_reconform@0.4.0) · [OpenTripPlanner](https://github.com/opentripplanner/OpenTripPlanner) · [TripFrontier](https://github.com/LMK-ai-nb/TripFrontier)。

## 来源和许可

RollupRound 的 MoonBit 代码、合成例子和界面以 MIT 提供。运输流、转运建模及最小费用流是既有技术。参考论文、项目文档和标准库 API，独立编写本工程的流网络、请求模型和产品入口。运行核心只使用 MoonBit 标准库，CLI 仅用 Node.js 标准模块处理 I/O。项目的用途是相容汇总与修订分配，范围不包括统计保密或隐私担保。

[MoonBit 语言文档](https://docs.moonbitlang.com/en/latest/) · [OR-Tools 最小费用流](https://developers.google.com/optimization/flow/mincostflow)
