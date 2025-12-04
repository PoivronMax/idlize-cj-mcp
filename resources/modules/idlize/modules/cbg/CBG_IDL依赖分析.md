# CBG IDL 输入与依赖分析

## CBG 的 ets2idl 命令结构

```bash
node . --ets2idl \
  --output-dir ./out/idl \
  --base-dir ../sdk-patched-arkts/api \      # 依赖解析基础目录
  --input-dir ../sdk-patched-arkts/api       # 输入文件目录（与 base-dir 相同）
```

**关键发现**：CBG 将整个 SDK 目录同时作为 `base-dir` 和 `input-dir`，这样可以：
1. 处理所有的 `.d.ets` 文件
2. 自动解析所有内部依赖

## SDK 目录结构

### 输入：`sdk-patched-arkts/api/`

```
api/
├── @internal/                 # 内部 API
├── @ohos.*.d.ets             # @ohos 包 (~200 个文件)
├── ability/
├── application/
├── arkui/
│   ├── component/            # ← 我们关注的核心：UI 组件
│   │   ├── units.d.ets
│   │   ├── common.d.ets
│   │   ├── button.d.ets
│   │   └── ... (~130 个组件)
│   ├── Graphics.d.ets         # 图形相关类型
│   └── stateManagement/      # 状态管理
│       └── runtime.d.ets
├── bundleManager/
├── global/
│   └── resource.d.ets        # Resource 类型定义
├── graphics3d/
├── multimedia/
└── ...
```

### 输出：`etsgen/out/idl/`

```
idl/
├── @ohos.base.idl            # ← 关键！ErrorCallback 等基础类型
├── @ohos.*.idl               # 其他 @ohos 包
├── ability/
├── arkui/
│   ├── component/
│   │   ├── units.idl
│   │   ├── common.idl
│   │   ├── button.idl
│   │   └── ... (~126 个)
│   ├── Graphics.idl
│   └── stateManagement/
│       └── runtime.idl
├── global/
│   └── resource.idl
└── ...
```

## 依赖关系分析

### `arkui/component/units.d.ets` 的依赖

#### .d.ets 源文件中的 import：
```typescript
import { Resource as _Resource } from '../../global/resource';
import { Color, BorderStyle, FontWeight, FontStyle, DividerMode } from './enums';
import { OutlineStyle, AttributeModifier, CommonMethod } from './common';
import { LengthMetricsUnit as _LengthMetricsUnit, LengthMetrics as _LengthMetrics, ColorMetrics as _ColorMetrics } from '../Graphics';
import { memo, ComponentBuilder } from './../stateManagement/runtime';
import _drawing from '../../../api/@ohos.graphics.drawing'
```

#### 生成的 .idl 文件中的 import：
```idl
import global.resource.Resource as _Resource;
import arkui.component.enums.Color as Color;
import arkui.component.enums.BorderStyle as BorderStyle;
import arkui.component.enums.FontWeight as FontWeight;
import arkui.component.enums.FontStyle as FontStyle;
import arkui.component.enums.DividerMode as DividerMode;
import arkui.component.common.OutlineStyle as OutlineStyle;
import arkui.component.common.AttributeModifier as AttributeModifier;
import arkui.component.common.CommonMethod as CommonMethod;
import arkui.Graphics.LengthMetricsUnit as _LengthMetricsUnit;
import arkui.Graphics.LengthMetrics as _LengthMetrics;
import arkui.Graphics.ColorMetrics as _ColorMetrics;
import arkui.stateManagement.runtime.memo as memo;
import arkui.stateManagement.runtime.ComponentBuilder as ComponentBuilder;
import ohos.graphics.drawing.default as _drawing;
```

**转换规则**：相对路径 → 包名路径
- `'../../global/resource'` → `global.resource.Resource`
- `'./enums'` → `arkui.component.enums.Color`
- `'../Graphics'` → `arkui.Graphics.LengthMetricsUnit`
- `'@ohos.graphics.drawing'` → `ohos.graphics.drawing.default`

### `arkui/component/` 的核心依赖

所有 component 文件都依赖：

1. **同包内**：
   - `arkui.component.common` - 基础类型和方法
   - `arkui.component.enums` - 枚举定义
   - `arkui.component.units` - 单位类型（Length, VP, etc.）

2. **同目录外**：
   - `arkui.Graphics` - 图形相关类型
   - `arkui.stateManagement.runtime` - 状态管理
  
3. **跨包**：
   - `global.resource.Resource` - 资源类型
   - `ohos.graphics.drawing` - 绘图 API
   - `ohos.base.ErrorCallback` - **关键！错误回调**

## ErrorCallback 的定义位置

### 在 SDK 源码中：
```bash
$ find sdk-patched-arkts/api -name "*base*" -type f
# 没有找到！ErrorCallback 可能是内置类型或从其他包推导
```

### 在 IDL 输出中：
```bash
$ cat etsgen/out/idl/@ohos.base.idl
```

```idl
package ohos.base;
[TypeParameters="T"]
callback Callback = void (T data);
[TypeParameters="T"]
callback ErrorCallback = void (T err);          # ← 这里！
[TypeParameters="T"]
callback AsyncCallback = void ((BusinessError or idlize.stdlib.Null) err, (T or undefined) data);
...
```

**结论**：`@ohos.base.idl` 是 CBG 自动生成的基础类型包，包含了 `ErrorCallback`、`Callback`、`AsyncCallback` 等常用回调类型。

## 为什么 our_idlize 找不到 ErrorCallback？

### 问题根源

当我们使用：
```bash
--base-dir /path/to/cbg/idl/
--input-dir /path/to/cbg/idl/arkui/component/
```

**问题**：
1. `input-dir` 只包含 `arkui/component/` 的 126 个文件
2. 这些文件引用了 `ohos.base.ErrorCallback`
3. `@ohos.base.idl` 在 `/path/to/cbg/idl/@ohos.base.idl`（根目录）
4. 但 `our_idlize` 的文件扫描逻辑可能没有正确处理 `base-dir` 中的根级文件

### CBG 成功的原因

CBG 使用：
```bash
--base-dir ../sdk-patched-arkts/api
--input-dir ../sdk-patched-arkts/api           # 相同！
```

这样会扫描整个目录，包括：
- 所有 `@ohos.*.d.ets` 文件
- 所有子目录的文件
- 自动生成 `@ohos.base.idl` 并正确解析依赖

## 解决方案

### 方案 A：使用完整 IDL 目录作为 input-dir

```bash
--base-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/
--input-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/      # 与 base-dir 相同！
```

**优点**：
- 与 CBG 的方式一致
- 自动解析所有依赖
- 包含所有 @ohos 包

**缺点**：
- 会处理整个 SDK（~500 个文件）
- 生成时间长（可能 5-10 分钟）

### 方案 B：手动构建完整的子集

创建 `tests/idl-component-complete/`，包含：

```
idl-component-complete/
├── @ohos.base.idl                    # ← 必须！
├── global/
│   └── resource.idl
├── arkui/
│   ├── Graphics.idl
│   ├── stateManagement/
│   │   └── runtime.idl
│   └── component/
│       ├── common.idl                # 基础
│       ├── enums.idl                 # 基础
│       ├── units.idl                 # 基础
│       ├── button.idl                # UI 组件
│       ├── text.idl
│       ├── image.idl
│       └── ... (其他需要的组件)
└── ohos/
    └── graphics/
        └── drawing.idl
```

**关键文件（必须包含）**：
1. `@ohos.base.idl` - ErrorCallback 等基础回调
2. `global/resource.idl` - Resource 类型
3. `arkui/Graphics.idl` - 图形类型
4. `arkui/stateManagement/runtime.idl` - 状态管理
5. `arkui/component/common.idl` - 所有组件的基类
6. `arkui/component/enums.idl` - 枚举定义
7. `arkui/component/units.idl` - Length 等类型定义

然后：
```bash
--base-dir ./tests/idl-component-complete/
--input-dir ./tests/idl-component-complete/arkui/component/
```

**优点**：
- 范围可控，只处理需要的组件
- 依赖完整，不会缺失定义
- 生成速度适中

**缺点**：
- 需要手动维护依赖关系
- 添加新组件时需要检查依赖

### 方案 C：使用 CBG 的完整 IDL 输出 + 过滤

```bash
--base-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/
--input-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/
--generator-target arkoala                     # 只生成 Peer，不生成 Native
```

配合 `our_idlize` 的过滤选项（如果有的话）或后处理脚本。

## 推荐方案

**立即可用**：方案 A
- 使用完整 IDL 目录
- 接受较长的生成时间（一次性验证）
- 验证我们的修改是否正确

**长期维护**：方案 B
- 构建精心设计的子集
- 包含完整的依赖链
- 便于快速迭代测试

## 下一步行动

1. **验证方案 A**：
   ```bash
   npm run run:cj:idl:full   # 新命令
   ```

2. **构建方案 B 的子集**（如果方案 A 验证成功）：
   ```bash
   # 创建目录结构
   mkdir -p tests/idl-component-complete/{global,arkui/{component,stateManagement},ohos/graphics}
   
   # 复制核心依赖文件
   cp cbg/etsgen/out/idl/@ohos.base.idl tests/idl-component-complete/
   cp cbg/etsgen/out/idl/global/resource.idl tests/idl-component-complete/global/
   cp cbg/etsgen/out/idl/arkui/Graphics.idl tests/idl-component-complete/arkui/
   # ... 继续复制其他依赖
   ```

3. **验证 Length 类型的序列化**：
   ```bash
   grep -A 5 "typedef.*Length" out/cangjie/generated-from-idl/...
   grep "writeFloat64" out/cangjie/generated-from-idl/.../CommonMethodPeer.cj
   ```

