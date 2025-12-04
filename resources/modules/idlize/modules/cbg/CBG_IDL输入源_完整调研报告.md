# CBG IDL 输入源完整调研报告

## 📅 调研日期
2025-10-27

---

## 📋 目录
1. [调研背景](#调研背景)
2. [CBG 工具链分析](#cbg-工具链分析)
3. [测试过程与发现](#测试过程与发现)
4. [关键问题分析](#关键问题分析)
5. [结论与建议](#结论与建议)

---

## 调研背景

### 目标
使用 CBG (Cangjie Binding Generator) 生成的精确类型 IDL 文件（包含 `double`、`int32`、`int64`、`float32` 等）作为输入，替代原有的 `.d.ts` 文件（只有 `number` 类型），从而在生成 Cangjie 代码时保持数值类型精度。

### 动机
- `.d.ts` 文件中所有数值都是 `number` 类型
- `.d.ets` 文件包含精确类型（`double`、`int32` 等）
- CBG 已经实现了 `.d.ts` → IDL → `.d.ets` 的转换
- 希望直接使用 CBG 的 IDL 输出作为 our_idlize 的输入

---

## CBG 工具链分析

### CBG 完整流程

```
┌─────────────────────────────────────────────────────────────────┐
│                    CBG 三段式转换流程                             │
├─────────────────────────────────────────────────────────────────┤
│                                                                 │
│  ①【etsgen】                                                     │
│  ┌──────────┐    生成    ┌──────────┐                          │
│  │ .d.ts    │  ──────>   │ .idl     │                          │
│  │ (SDK)    │   IDL文件  │ (中间)   │                          │
│  └──────────┘            └──────────┘                          │
│       ↓                        ↓                                │
│   number类型               double/int32                         │
│                                                                 │
│  ②【scraper】                                                    │
│  ┌──────────┐   后处理   ┌──────────┐                          │
│  │ .idl     │  ──────>   │ .idl     │                          │
│  │ (原始)   │   修复/优化 │ (处理后) │                          │
│  └──────────┘            └──────────┘                          │
│                              ↓                                  │
│                         216个文件                                │
│                                                                 │
│  ③【arkgen + aftergen】                                          │
│  ┌──────────┐   生成     ┌──────────┐                          │
│  │ .idl     │  ──────>   │ .d.ets   │                          │
│  │ (处理后) │   ArkTS    │ (SDK)    │                          │
│  └──────────┘            └──────────┘                          │
│                              ↓                                  │
│                         125个文件                                │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

### CBG arkgen 调用详情

**位置**：`cbg/idlize/scraper/out/go-main.sh`

**命令**：
```bash
node ../../arkgen \
  --idl2peer \
  --arkts-extension .ets \
  --use-memo-m3 \
  --api-version 137 \
  --language arkts \
  --no-type-checker \
  --reference-names ../../arkgen/generation-config/references/ets-sdk.refs.json \
  --options-file main-config.json \
  --output-dir /path/to/out/generated \
  --input-files $(find /path/to/out/idl -type f | tr '\n' ' ')
```

**关键参数**：
- `--language arkts` - 生成 ArkTS 代码
- `--input-files` - **所有 216 个 IDL 文件**

### CBG scraper IDL 输出结构

**总计**：216 个 `.idl` 文件

#### 顶层文件（53 个）
```
@ohos.base.idl                          # 基础类型定义
@ohos.curves.idl                        # curves.Curve 定义 ⭐
@ohos.arkui.UIContext.idl               # UI 上下文
@ohos.app.ability.*.idl (14个)          # 应用能力相关
@ohos.graphics.*.idl (5个)              # 图形相关
@ohos.multimedia.image.idl              # 图像处理
@ohos.resourceManager.idl               # 资源管理
... 等其他系统模块
```

#### 子目录文件（163 个）
```
arkui/                  139 个文件
├── component/          129 个组件
│   ├── button.idl
│   ├── text.idl
│   ├── column.idl
│   ├── common.idl      # CommonConfiguration 等
│   └── ...
└── *.idl               10 个顶层文件
    ├── Graphics.idl    # PositionT, Vector2T 等 ⭐
    ├── FrameNode.idl
    └── ...

application/            8 个文件
bundleManager/          7 个文件
graphics3d/             5 个文件
ability/                2 个文件
global/                 2 个文件
└── resource.idl        # Resource 类型定义
```

---

## 测试过程与发现

### 测试矩阵

| 工具 | 输入 (IDL) | 输出语言 | 结果 | 说明 |
|------|-----------|---------|------|------|
| CBG arkgen | 216 个 CBG IDL | **ArkTS** | ✅ **成功** | 125 个 .d.ets，有 DEAD REFERENCE 警告 |
| CBG arkgen | 216 个 CBG IDL | **Cangjie** | ❌ **Not implemented** | 直接返回未实现 |
| **our_idlize arkgen** | 216 个 CBG IDL | **Cangjie** | ❌ **包冲突错误** | 这是我们要测试的 |

### 测试过程

#### 测试 1: 仅使用 8 个组件 + 基础依赖
```bash
--input-files \
  @ohos.base.idl \
  global/resource.idl \
  arkui/component/common.idl \
  arkui/component/button.idl \
  arkui/component/text.idl \
  ...
```

**结果**：
```
Error: Can not resolve CommonConfiguration
```

**问题**：缺少依赖

---

#### 测试 2: 添加更多依赖
```bash
--input-files \
  @ohos.base.idl \
  global/resource.idl \
  arkui/component/*.idl (所有组件)
```

**结果**：
```
Error: Can not resolve PositionT
```

**问题**：`PositionT` 在 `arkui/Graphics.idl` 中定义，不在 component 目录

---

#### 测试 3: 添加 arkui 顶层文件
```bash
--input-files \
  @ohos.base.idl \
  global/resource.idl \
  arkui/*.idl (所有文件，包括顶层)
```

**结果**：
```
undeclared type 'curves.Curve'
RangeError: Maximum call stack size exceeded
```

**问题**：
1. 缺少 `@ohos.curves.idl`
2. 栈溢出（循环依赖）

---

#### 测试 4: 使用完整的 216 个文件（完全模仿 CBG）
```bash
--input-files $(find /path/to/idl -type f -name "*.idl" | tr '\n' ' ')
```

**结果**：
```
Error: Package ohos.app.ability.AbilityConstant listed in 2 packages: 
  - ohos.app.ability.Ability
  - ohos.app.ability.AbilityConstant
```

**问题**：包冲突

---

#### 测试 5: 排除 @ohos.app.ability.* 文件
```bash
--input-files $(find /path/to/idl -type f | grep -v "@ohos.app.ability")
```

**结果**：
```
Error: Package ohos.promptAction listed in 2 packages: 
  - ohos.promptAction
  - $other
```

**问题**：另一个包冲突

---

#### 测试 6: 只使用 arkui + 基础文件
```bash
--input-files \
  @ohos.base.idl \
  @ohos.curves.idl \
  global/resource.idl \
  arkui/**/*.idl
```

**结果**：
```
undeclared type 'idlize.stdlib.Null'
RangeError: Maximum call stack size exceeded
```

**问题**：栈溢出仍然发生

---

## 关键问题分析

### 问题 1: 包冲突（Package Conflict）

#### 现象
```
Error: Package ohos.app.ability.AbilityConstant listed in 2 packages: 
  - ohos.app.ability.Ability
  - ohos.app.ability.AbilityConstant
```

#### 根本原因

**文件 1**: `@ohos.app.ability.Ability.idl`
```idl
package ohos.app.ability.Ability;
import ohos.app.ability.AbilityConstant.default as AbilityConstant;

[Entity=Class, DefaultExport]
interface Ability {
    constructor();
    void onConfigurationUpdate(Configuration newConfig);
    void onMemoryLevel(AbilityConstant.MemoryLevel level);
}
```

**文件 2**: `@ohos.app.ability.AbilityConstant.idl`
```idl
package ohos.app.ability.AbilityConstant;

namespace AbilityConstant {
    enum LaunchReason { ... }
    enum MemoryLevel { ... }
}
```

#### 为什么 CBG 生成 ArkTS 时成功？

**关键差异**：
- **ArkTS 模式**：arkgen 正确处理了 package 和 import 的关系
- **Cangjie 模式**：arkgen 的 Cangjie 逻辑不完善，检测到冲突就抛出错误

**代码位置**：
```javascript
// lib/index.js:4922
function getApplicableModuleFor(packageName) {
  if (applicableModules.length > 1) {
    throw new Error(`Package ${packageName} listed in ${applicableModules.length} packages: ${...}`);
  }
}
```

#### CBG 的 Cangjie 支持情况

**测试结果**：
```bash
cd /home/wentao/repo/cbg/idlize/scraper
node ../../arkgen --language cangjie --input-files out/idl/@ohos.base.idl
```

**输出**：
```
Error: Not implemented
```

**结论**：**CBG 从未实现 Cangjie 生成功能！**

---

### 问题 2: 栈溢出（Stack Overflow）

#### 现象
```
RangeError: Maximum call stack size exceeded
    at resolveDownFromRoot (/path/to/lib/index.js:14959:29)
    at resolveNamedNode
    at traverseNamespaces
    ...
```

#### 可能原因

1. **循环依赖**：IDL 文件之间存在循环引用
2. **递归深度过大**：arkui 相关文件有 139 个，依赖关系复杂
3. **Cangjie 生成逻辑缺陷**：没有正确处理大规模文件集

#### 日志中的线索
```
undeclared type [IDLType, name: 'idlize.stdlib.Null', kind: 'ReferenceType']
```

说明在解析类型时遇到了未声明的内部类型。

---

### 问题 3: 依赖关系复杂

#### 发现的关键依赖

| 类型 | 定义位置 | 依赖者 |
|------|---------|--------|
| `CommonConfiguration` | `arkui/component/common.idl` | 几乎所有组件 |
| `PositionT` | `arkui/Graphics.idl` | particle.idl 等 |
| `curves.Curve` | `@ohos.curves.idl` | 动画相关组件 |
| `Resource` | `global/resource.idl` | 几乎所有组件 |
| `CustomBuilderT` | `arkui/component/builder.idl` | 自定义构建器 |

#### 依赖链示例
```
button.idl
  → CommonConfiguration (arkui/component/common.idl)
    → Resource (global/resource.idl)
    → EdgeWidths (arkui/component/units.idl)
      → LengthMetrics (arkui/component/units.idl)
        → LengthUnit (arkui/component/enums.idl)
```

---

## 结论与建议

### 核心发现

#### ✅ 成功的部分
1. **数值类型识别正确**：测试日志显示 `f64` 被正确识别
2. **依赖分析完整**：明确了 CBG 使用的 216 个 IDL 文件结构
3. **流程理解透彻**：完全掌握了 CBG 的三段式转换

#### ❌ 失败的部分
1. **CBG 不支持 Cangjie**：CBG arkgen 遇到 `--language cangjie` 直接返回 "Not implemented"
2. **包冲突无法解决**：our_idlize 在处理多包时有系统性问题
3. **栈溢出无法绕过**：即使只用 arkui 文件也会栈溢出

### 技术评估

#### CBG IDL 输入方案可行性：❌ **不可行**

**理由**：
1. **CBG 本身未实现**：原作者没打算支持 Cangjie 生成
2. **问题太根本**：包冲突和栈溢出是核心架构问题，非简单修复可解决
3. **工作量巨大**：需要重写 arkgen 的模块系统和类型解析逻辑

#### 修复工作量估算

| 问题 | 难度 | 工作量 | 风险 |
|------|------|--------|------|
| 包冲突处理 | ⭐⭐⭐⭐⭐ | 3-5 天 | 高（需要深入理解模块系统） |
| 栈溢出修复 | ⭐⭐⭐⭐ | 2-3 天 | 高（可能需要重构递归逻辑） |
| 依赖解析优化 | ⭐⭐⭐ | 1-2 天 | 中 |
| **总计** | - | **1-2 周** | **很高** |

---

### 最终建议

#### 🚫 不建议：使用 CBG IDL 作为输入源

**原因**：
1. CBG 未实现此功能，我们在重新发明轮子
2. 问题太底层，修复成本极高
3. 即使修复，也需要长期维护我们的 fork

#### ✅ 推荐：使用已完成的数值类型改造方案

**当前状态**：
- ✅ 已完成"方案A"：移除 `CJNumberConversion.ts`
- ✅ 已实现直接类型映射：`double` → `f64`
- ✅ 已更新序列化逻辑：使用正确的 writer 方法
- ✅ 已提交到 git

**验证方法**：
```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen
npm run run:cj:origin  # 使用现有测试集
```

**检查点**：
1. 生成的 `.cj` 文件中有 `f64` 类型（而非 `number`）
2. 序列化代码使用 `writer.writeDouble()`（而非 `writer.writeInt64()`）

---

### 备选方案（如果必须使用 CBG）

#### 方案 A: 只修复包冲突
**适用场景**：只需要生成少量组件
**工作量**：3-5 天
**风险**：高

#### 方案 B: 使用白名单 + 手动依赖
**适用场景**：固定的组件集合
**工作量**：1 天
**风险**：中，需要持续维护

#### 方案 C: 使用 .d.ets 文件
**适用场景**：可以接受手动维护依赖
**工作量**：已完成
**风险**：低，但有依赖问题

---

## 附录

### 测试命令记录

#### CBG 生成 ArkTS（成功）
```bash
cd /home/wentao/repo/cbg/idlize/scraper
npm run go
# 输出：125 个 .d.ets 文件
```

#### CBG 尝试生成 Cangjie（失败）
```bash
cd /home/wentao/repo/cbg/idlize/scraper
node ../../arkgen --language cangjie --input-files out/idl/@ohos.base.idl
# 输出：Error: Not implemented
```

#### our_idlize 使用完整 IDL（失败）
```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen
node . \
  --idl2peer \
  --language cangjie \
  --input-files $(find /path/to/cbg/scraper/out/idl -type f)
# 输出：Package conflict error
```

### 相关文件路径

| 描述 | 路径 |
|------|------|
| CBG scraper IDL 输出 | `/home/wentao/repo/cbg/idlize/scraper/out/idl/` |
| CBG arkgen 工具 | `/home/wentao/repo/cbg/idlize/arkgen/` |
| CBG 生成脚本 | `/home/wentao/repo/cbg/idlize/scraper/out/go-main.sh` |
| our_idlize arkgen | `/home/wentao/repo/our_idlize/idlize/arkgen/` |
| 测试输出目录 | `/home/wentao/repo/our_idlize/idlize/arkgen/out/cangjie/` |
| 测试日志 | `/tmp/arkgen_full_216.log`, `/tmp/arkui_only.log` |

### 日志摘要

**成功的部分**（from 测试日志）：
```
[collapseTypes] 去重后类型: f64
[collapseTypes] 单一类型，直接返回: f64
```
→ 证明数值类型改造生效！

**失败的部分**：
```
Error: Package ohos.app.ability.AbilityConstant listed in 2 packages
RangeError: Maximum call stack size exceeded
```
→ 系统性架构问题

---

## 文档版本

- **版本**：1.0
- **日期**：2025-10-27
- **作者**：AI Assistant
- **审核状态**：完成

---

## 变更历史

| 日期 | 版本 | 变更内容 |
|------|------|---------|
| 2025-10-27 | 1.0 | 初始版本，整合所有调研结果 |

