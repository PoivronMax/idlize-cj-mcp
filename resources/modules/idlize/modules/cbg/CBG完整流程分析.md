# CBG 完整流程分析

## 概述

CBG (Code Bridge Generator) 的完整流程包含两个主要阶段：

```
阶段1: ArkTS → IDL (etsgen)
阶段2: IDL → ArkTS Peer (runner + arktscgen)
```

---

## 阶段1：ArkTS → IDL (etsgen)

### 命令：`npm run run:sdk`

**位置**：`cbg/idlize/etsgen/package.json`

```bash
"run:sdk": "rimraf ./out && npm run compile && node . --ets2idl \
  --output-dir ./out/idl \
  --base-dir ../sdk-patched-arkts/api \
  --input-dir ../sdk-patched-arkts/api"
```

### 输入输出

| 项目 | 路径 | 说明 |
|------|------|------|
| **输入** | `sdk-patched-arkts/api/` | 已 patch 的 ArkTS SDK |
| **base-dir** | `sdk-patched-arkts/api/` | 依赖解析基础目录（与 input-dir **相同**） |
| **输出** | `etsgen/out/idl/` | 生成的 IDL 文件 |

### 目录结构

#### 输入：`sdk-patched-arkts/api/`

```
api/
├── @ohos.*.d.ets              # ~200 个 @ohos 包
├── arkui/
│   ├── component/             # UI 组件（~130 个）
│   │   ├── units.d.ets        # 类型定义：Length, VP, etc.
│   │   ├── common.d.ets       # 基础类型和方法
│   │   ├── enums.d.ets        # 枚举定义
│   │   ├── button.d.ets
│   │   ├── text.d.ets
│   │   └── ...
│   ├── Graphics.d.ets         # 图形类型
│   └── stateManagement/
│       └── runtime.d.ets      # 状态管理
├── global/
│   └── resource.d.ets         # Resource 类型
└── ...其他包
```

#### 输出：`etsgen/out/idl/`

```
idl/
├── @ohos.base.idl             # ← 关键！自动生成的基础类型
│                              #   - ErrorCallback
│                              #   - Callback
│                              #   - AsyncCallback
├── @ohos.*.idl                # 其他 @ohos 包
├── arkui/
│   ├── component/
│   │   ├── units.idl          # typedef (String or f64 or Resource) Length;
│   │   ├── common.idl
│   │   ├── enums.idl
│   │   ├── button.idl
│   │   └── ... (~126 个)
│   ├── Graphics.idl
│   └── stateManagement/
│       └── runtime.idl
├── global/
│   └── resource.idl
└── ...
```

### 关键特点

1. **base-dir = input-dir**：整个 SDK 目录同时作为输入和依赖解析基础
2. **自动生成 @ohos.base.idl**：包含常用的泛型回调类型
3. **类型转换**：
   - `double` → `f64`
   - `int32` → `i32`
   - `int64` → `i64`
   - `float32` → `f32`

---

## 阶段2：IDL → ArkTS Peer (runner m3 pipeline)

### 命令：`npm run generate:arkts`

**位置**：`cbg/idlize/external/arkoala-arkts/tools/peer-generator/package.json`

```bash
"generate:arkts": "npm run clean:arkts && cd ../../../../ && \
  npm run compile --prefix ./runner && \
  node ./runner m3 sdk-patched-arkts external \
    --language arkts \
    --options-file external/arkoala-arkts/tools/peer-generator/config-arkui.json"
```

### M3 Pipeline 详解

**位置**：`cbg/idlize/runner/`

```bash
node ./runner m3 <sdk-path> <install-path> [options]
```

**参数**：
- `<sdk-path>`: `sdk-patched-arkts` - ArkTS SDK 源目录
- `<install-path>`: `external` - 输出安装目录
- `--language arkts` - 生成 ArkTS 代码
- `--options-file` - 配置文件

### M3 Pipeline 的内部流程

#### 步骤 1：ets2idl（如果需要）
```bash
# 使用 etsgen 将 .d.ets 转换为 IDL
# 输入：sdk-patched-arkts/api/**/*.d.ets
# 输出：[临时目录]/idl/**/*.idl
```

#### 步骤 2：idl2peer
```bash
# 使用 arktscgen 生成 ArkTS Peer 代码
node arktscgen \
  --base-dir [idl 输出目录] \
  --input-dir [idl 输出目录] \
  --output-dir external/ui2abc/libarkts/src/generated/peers \
  --language arkts
```

### IDL → ArkTS 的输入输出

| 项目 | 路径 | 说明 |
|------|------|------|
| **输入（IDL）** | `etsgen/out/idl/` | 完整的 IDL 文件 |
| **base-dir** | `etsgen/out/idl/` | 依赖解析基础目录 |
| **输出（ArkTS）** | `external/ui2abc/libarkts/src/generated/peers/` | 生成的 ArkTS Peer 代码 |

### 生成的 ArkTS Peer 结构

```
external/ui2abc/libarkts/src/generated/peers/
├── arkui/
│   └── component/
│       ├── button/
│       │   ├── ButtonAttribute.ts
│       │   ├── ButtonInterface.ts
│       │   └── ButtonPeer.ts         # 核心 Peer 代码
│       ├── text/
│       │   └── ...
│       └── ...
└── ...
```

---

## 关键依赖关系

### 阶段1的依赖（ets2idl）

#### 示例：`units.d.ets` 的依赖

**源文件 import**：
```typescript
import { Resource as _Resource } from '../../global/resource';
import { Color, BorderStyle, FontWeight, FontStyle, DividerMode } from './enums';
import { OutlineStyle, AttributeModifier, CommonMethod } from './common';
import { LengthMetricsUnit, LengthMetrics, ColorMetrics } from '../Graphics';
import { memo, ComponentBuilder } from './../stateManagement/runtime';
import _drawing from '../../../api/@ohos.graphics.drawing'
```

**生成的 IDL import**：
```idl
import global.resource.Resource as _Resource;
import arkui.component.enums.Color as Color;
import arkui.component.common.OutlineStyle as OutlineStyle;
import arkui.Graphics.LengthMetricsUnit as _LengthMetricsUnit;
import arkui.stateManagement.runtime.memo as memo;
import ohos.graphics.drawing.default as _drawing;
```

**依赖解析**：
- 相对路径 → 包名路径
- `'../../global/resource'` → `global.resource.Resource`
- `'./enums'` → `arkui.component.enums.Color`
- `'../Graphics'` → `arkui.Graphics.LengthMetricsUnit`

### 阶段2的依赖（idl2peer）

#### 示例：`button.idl` 生成 ArkTS Peer

**IDL 文件 import**：
```idl
import global.resource.Resource as Resource;
import arkui.component.units.ResourceStr as ResourceStr;
import arkui.component.units.Length as Length;
import arkui.component.common.CommonMethod as CommonMethod;
import arkui.stateManagement.runtime.ComponentBuilder as ComponentBuilder;
```

**依赖解析过程**：
1. **base-dir 扫描**：在 `etsgen/out/idl/` 中查找所有引用的包
2. **路径映射**：
   - `global.resource.Resource` → `idl/global/resource.idl`
   - `arkui.component.units.Length` → `idl/arkui/component/units.idl`
   - `arkui.component.common.CommonMethod` → `idl/arkui/component/common.idl`

3. **递归依赖**：
   - `common.idl` 引用 `ohos.base.ErrorCallback`
   - 需要 `idl/@ohos.base.idl`

**生成的 ArkTS Peer import**：
```typescript
import { Resource } from '../global/resource';
import { ResourceStr, Length } from './units';
import { CommonMethod } from './common';
import { ComponentBuilder } from '../stateManagement/runtime';
```

---

## CBG 的 base-dir 和 input-dir 策略

### 策略对比

| 阶段 | base-dir | input-dir | 说明 |
|------|----------|-----------|------|
| **ets2idl** | `sdk-patched-arkts/api/` | `sdk-patched-arkts/api/` | 相同！处理整个 SDK |
| **idl2peer** | `etsgen/out/idl/` | `etsgen/out/idl/` | 相同！处理整个 IDL |

### 为什么两者相同？

#### 1. **自动依赖解析**
```
输入文件 A 引用 B
→ 在 base-dir 中查找 B
→ 如果 B 也在 input-dir 中，则处理 B
→ 递归处理 B 的依赖
```

#### 2. **避免缺失依赖**
- 如果 `input-dir` 只包含部分文件
- 但 `base-dir` 指向完整目录
- 工具可以：
  - **查找**依赖（在 base-dir 中）
  - **不处理**依赖（不在 input-dir 中）
- **问题**：引用的类型找不到定义 → 报错

#### 3. **CBG 的解决方案**
```bash
# 策略：全量处理
base-dir = input-dir = 完整SDK目录
```

**效果**：
- 所有依赖都在 input-dir 中
- 自动递归处理所有引用的文件
- 不会出现"找不到定义"的错误

---

## our_idlize 与 CBG 的对比

### 输入对比

| 项目 | CBG | our_idlize |
|------|-----|-----------|
| **第一阶段** | `.d.ets` → IDL | ❌ 不支持（使用 CBG 生成的 IDL） |
| **第二阶段** | IDL → ArkTS Peer | IDL → Cangjie Peer |

### 依赖处理对比

#### CBG 的方式（成功）

```bash
# ets2idl
--base-dir ../sdk-patched-arkts/api
--input-dir ../sdk-patched-arkts/api     # 相同

# idl2peer
--base-dir etsgen/out/idl/
--input-dir etsgen/out/idl/              # 相同
```

**优点**：
- 依赖完整
- 不会缺失定义
- 自动递归处理

**缺点**：
- 处理时间长（整个 SDK）
- 生成大量不需要的代码

#### our_idlize 之前的方式（失败）

```bash
--base-dir /path/to/cbg/idl/
--input-dir /path/to/cbg/idl/arkui/component/    # 不同！
```

**问题**：
- `input-dir` 只包含 `arkui/component/` 的 126 个文件
- 这些文件引用 `ohos.base.ErrorCallback`
- `@ohos.base.idl` 在 `base-dir` 根目录，但不在 `input-dir` 中
- 工具只扫描 `input-dir`，不会主动加载 `base-dir` 中的文件
- **结果**：`Can not resolve ErrorCallback`

---

## 解决方案分析

### 方案 A：完全模仿 CBG（base-dir = input-dir）

```bash
--base-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/
--input-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/    # 相同！
```

**优点**：
- ✅ 与 CBG 完全一致
- ✅ 依赖完整，不会报错
- ✅ 一次性验证所有修改

**缺点**：
- ❌ 处理时间长（~500 个 IDL 文件）
- ❌ 生成大量不需要的代码

**适用场景**：
- 首次验证修改是否正确
- 全量功能测试
- CI/CD 流水线

### 方案 B：精简 input-dir + 完整 base-dir

```bash
--base-dir /path/to/complete-idl-with-dependencies/
--input-dir /path/to/complete-idl-with-dependencies/arkui/component/
```

**前提条件**：
`base-dir` 必须包含**所有可能的依赖**：
```
complete-idl-with-dependencies/
├── @ohos.base.idl              # ← 必须！
├── arkui/
│   ├── component/
│   │   ├── common.idl
│   │   ├── enums.idl
│   │   ├── units.idl
│   │   ├── button.idl          # ← input-dir 从这里开始
│   │   └── ...
│   ├── Graphics.idl
│   └── stateManagement/
│       └── runtime.idl
├── global/
│   └── resource.idl
└── ohos/
    └── graphics/
        └── drawing.idl
```

**优点**：
- ✅ 只生成需要的组件
- ✅ 生成速度快

**缺点**：
- ❌ 需要手动维护依赖列表
- ❌ 添加新组件时需要检查依赖
- ❌ **关键问题**：工具可能只扫描 `input-dir`，不会自动加载 `base-dir` 中的依赖文件

### 方案 C：构建自包含的子集（推荐）

**策略**：创建一个自包含的 IDL 子集，包含：
- 你需要的 10 个组件
- 所有这些组件的依赖

```bash
--base-dir ./tests/idl-minimal-complete/
--input-dir ./tests/idl-minimal-complete/     # 相同！
```

**目录结构**：
```
tests/idl-minimal-complete/
├── @ohos.base.idl              # 基础回调类型
├── arkui/
│   ├── component/
│   │   ├── common.idl          # 基础（必须）
│   │   ├── enums.idl           # 基础（必须）
│   │   ├── units.idl           # 基础（必须）
│   │   ├── button.idl          # 你需要的组件 #1
│   │   ├── text.idl            # 你需要的组件 #2
│   │   ├── image.idl           # #3
│   │   ├── column.idl          # #4
│   │   ├── row.idl             # #5
│   │   ├── stack.idl           # #6
│   │   ├── flex.idl            # #7
│   │   ├── scroll.idl          # #8
│   │   ├── list.idl            # #9
│   │   └── navigation.idl      # #10
│   ├── Graphics.idl            # 图形类型依赖
│   └── stateManagement/
│       └── runtime.idl         # 状态管理依赖
└── global/
    └── resource.idl            # Resource 类型依赖
```

**优点**：
- ✅ 范围可控（~20 个文件）
- ✅ 依赖完整
- ✅ 生成速度快
- ✅ 易于维护和扩展

**实现方法**：
```bash
# 1. 创建目录结构
mkdir -p tests/idl-minimal-complete/{arkui/{component,stateManagement},global}

# 2. 复制基础文件（必须）
cp cbg/etsgen/out/idl/@ohos.base.idl tests/idl-minimal-complete/
cp cbg/etsgen/out/idl/arkui/component/{common,enums,units}.idl tests/idl-minimal-complete/arkui/component/
cp cbg/etsgen/out/idl/arkui/Graphics.idl tests/idl-minimal-complete/arkui/
cp cbg/etsgen/out/idl/arkui/stateManagement/runtime.idl tests/idl-minimal-complete/arkui/stateManagement/
cp cbg/etsgen/out/idl/global/resource.idl tests/idl-minimal-complete/global/

# 3. 复制你需要的 10 个组件
cp cbg/etsgen/out/idl/arkui/component/{button,text,image,column,row,stack,flex,scroll,list,navigation}.idl \
   tests/idl-minimal-complete/arkui/component/
```

---

## 推荐的执行流程

### 第一步：验证修改（使用方案 A）

```bash
# 配置
"run:cj:idl:full": "npm run clean && npm run compile && node . \
  --api-version 99 --idl2peer \
  --base-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/ \
  --input-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/ \
  --output-dir ./out/cangjie/generated-from-idl \
  --language cangjie --generator-target arkoala"

# 运行（预计 5-10 分钟）
npm run run:cj:idl:full

# 验证
grep -r "writeFloat64" out/cangjie/generated-from-idl/
```

### 第二步：构建精简子集（使用方案 C）

```bash
# 使用脚本自动创建
./tools/create-minimal-idl-subset.sh button text image column row stack flex scroll list navigation

# 配置
"run:cj:idl": "npm run clean && npm run compile && node . \
  --api-version 99 --idl2peer \
  --base-dir ./tests/idl-minimal-complete/ \
  --input-dir ./tests/idl-minimal-complete/ \
  --output-dir ./out/cangjie/generated-from-idl \
  --language cangjie --generator-target all"

# 运行（预计 30 秒）
npm run run:cj:idl
```

---

## 总结

### CBG 的核心策略

1. **ets2idl**：`base-dir = input-dir = 完整SDK`
2. **idl2peer**：`base-dir = input-dir = 完整IDL`
3. **原因**：确保所有依赖都能被找到和处理

### our_idlize 的最佳实践

1. **立即验证**：使用完整 IDL（方案 A）
2. **日常开发**：构建自包含的最小子集（方案 C）
3. **关键原则**：`base-dir` 必须包含**所有可能的依赖**

### 下一步行动

1. 运行 `npm run run:cj:idl`（使用完整 IDL）
2. 验证 `double` → `f64` → `writeFloat64`
3. 创建 `idl-minimal-complete` 子集
4. 编写自动化脚本来维护子集

