# 不使用 CBG 全量 base 的最小子集方案（闭包子集）

## 目标与背景
- 仅针对“指定少量组件”（如 8–10 个）进行生成与验证。
- 不使用 CBG 的完整 IDL 目录作为 base，保证构建与生成快速、可控。
- 核心原则：input-dir 必须是“闭包子集”（包含目标组件及其所有直接/间接依赖）。

## 推荐目录结构（单根工作区，强烈推荐）
```
our_idlize/idlize/arkgen/tests/idl-subset/
├── @ohos.base.idl                          # 核心回调类型
├── @ohos.multimedia.image.idl              # image 组件需要
├── @ohos.graphics.drawing.idl              # image 组件需要
├── @ohos.matrix4.idl                       # image 组件需要
├── @ohos.arkui.drawableDescriptor.idl      # image 组件需要
├── global/resource.idl                     # Resource 类型
├── arkui/Graphics.idl                      # LengthMetrics 等
├── arkui/stateManagement/runtime.idl       # ComponentBuilder 等
├── arkui/component/
│   ├── common.idl                          # 所有组件基础
│   ├── enums.idl                           # 所有组件基础
│   ├── units.idl                           # 所有组件基础（Length/VP/Dimension）
│   ├── button.idl
│   ├── text.idl
│   ├── image.idl
│   ├── column.idl
│   ├── row.idl
│   ├── stack.idl
│   ├── scroll.idl
│   ├── grid.idl
│   ├── gridItem.idl
│   ├── （额外依赖）builder.idl             # text/image 等需要
│   ├── （额外依赖）list.idl                # scroll 需要
│   ├── （额外依赖）imageCommon.idl         # image 需要
│   ├── （额外依赖）textCommon.idl          # text 需要
│   ├── （额外依赖）styledString.idl        # text 需要
│   └── （额外依赖）richEditor.idl          # text 需要
└── ohos/graphics/                          # 脚本会自动创建此目录（向后兼容）
    └── drawing.idl -> ../../@ohos.graphics.drawing.idl
```

**目录说明**：
- **单根工作区（base-dir == input-dir）**：
  - `base-dir`：提供"包名 → 文件路径"的全局映射字典（用于 FQN 解析和依赖查找）
  - `input-dir`：指定要生成代码的文件范围
  - 两者相同 = 字典和输入范围一致，确保所有引用都能解析
  - ⚠️ **不能省略 base-dir**：即使是闭包子集，工具仍需 base-dir 来解析 FQN（Full Qualified Name）
- **@ohos.* 文件**：平铺在根目录，这是 CBG 的实际输出格式。
- **预估文件总数**：基础 7 个 + 组件 8 个 + 额外依赖 6 个 + ohos 包 4 个 = **约 25 个文件**。

## 最小必选文件集合（任意组件都需要）
- `@ohos.base.idl`
- `global/resource.idl`
- `arkui/Graphics.idl`
- `arkui/stateManagement/runtime.idl`
- `arkui/component/common.idl`
- `arkui/component/enums.idl`
- `arkui/component/units.idl`

## 各组件常见额外依赖（摘录）
| 组件 | 额外依赖（除基础 7 个文件外） | 说明 |
|------|------------------------------|------|
| **text** | `builder.idl`, `textCommon.idl`, `styledString.idl`, `richEditor.idl` | 最复杂的组件之一 |
| **image** | `builder.idl`, `imageCommon.idl`, <br> `@ohos.multimedia.image.idl`, <br> `@ohos.graphics.drawing.idl`, <br> `@ohos.matrix4.idl`, <br> `@ohos.arkui.drawableDescriptor.idl` | 最复杂的组件，需要多个 ohos 包 |
| **scroll** | `list.idl` | 需要 ScrollSnapAlign/ScrollState 定义 |
| **grid** | `scroll.idl` | 需要 Scroller/OnScrollFrameBeginCallback |
| **gridItem** | 无 | 仅需基础文件 |
| **column/stack/button** | 无 | 仅需基础文件 + enums/units |

## 数值类型与序列化验证要点
- `units.idl`
  - `typedef (String or f64 or Resource) Length;` → 预期生成 `writeFloat64`（f64 分支）
  - `typedef (String or f64) VP;` → 预期生成 `writeFloat64`
  - `typedef (String or number or _Resource) Dimension;` → number 分支维持 `writeNumber`
- 验证策略：仅对 f64 分支检查 `writeFloat64`；对 number 分支看到 `writeNumber` 属于正常。

## 构建方法（脚本）
已提供脚本：`idlize/arkgen/tools/build-idl-subset.sh`

**功能特性**：
- 自动复制 7 个基础必选文件
- 自动识别组件的直接依赖（通过解析 import 语句）
- 自动处理可选依赖（builder/textCommon/imageCommon 等）
- 自动处理 @ohos.* 包依赖（drawing/image/matrix4/drawableDescriptor）
- 支持多种组件名格式（button、gridItem、textInput 等）
- 生成详细的统计报告和 README

**使用示例**（8 组件）：
```bash
cd our_idlize/idlize/arkgen
./tools/build-idl-subset.sh column button stack scroll grid gridItem image text
```

**预期输出示例**：
```
========================================
构建 IDL 最小子集
========================================

指定的组件: column button stack scroll grid gridItem image text

步骤 1: 复制基础依赖文件...
  ✓ @ohos.base.idl
  ✓ arkui/Graphics.idl
  ✓ arkui/stateManagement/runtime.idl
  ✓ arkui/component/common.idl
  ✓ arkui/component/enums.idl
  ✓ arkui/component/units.idl
  ✓ global/resource.idl

步骤 2: 复制指定的组件...
  ✓ column.idl
  ✓ button.idl
  ✓ stack.idl
  ✓ scroll.idl
  ✓ grid.idl
  ✓ gridItem.idl
  ✓ image.idl
  ✓ text.idl

步骤 3: 分析并复制额外依赖...
  发现额外依赖：
    ✓ list.idl
    ✓ builder.idl
    ✓ imageCommon.idl
    ✓ textCommon.idl
    ✓ styledString.idl
    ✓ richEditor.idl

步骤 4: 检查可选依赖...
  ✓ ohos/graphics/drawing.idl (被引用)

========================================
构建完成！
========================================

📊 统计信息：
  - 总文件数: 25
  - 组件文件: 14
  - 基础依赖: 11

✅ 成功复制的组件 (8):
  - column.idl
  - button.idl
  - stack.idl
  - scroll.idl
  - grid.idl
  - gridItem.idl
  - image.idl
  - text.idl

📁 输出目录: ./tests/idl-subset

🔍 验证 Length 类型定义：
typedef (String or f64 or Resource) Length;

📝 下一步：
  1. 检查生成的文件: ls -lh ./tests/idl-subset/arkui/component/
  2. 运行代码生成: npm run run:cj:idl:subset

✅ 已创建 README: ./tests/idl-subset/README.md
```

**输出目录**：`tests/idl-subset/`（单根工作区，闭包子集）

## 生成命令（单根工作区）

### 命令配置（package.json 已提供）
```json
"run:cj:idl:subset": "npm run clean && npm run compile && node . \
  --api-version 99 --idl2peer \
  --base-dir ./tests/idl-subset/ \
  --input-dir ./tests/idl-subset/ \
  --output-dir ./out/cangjie/generated-from-idl-subset \
  --language cangjie --generator-target all"
```

### 参数说明
| 参数 | 值 | 作用 |
|------|---|------|
| `--base-dir` | `./tests/idl-subset/` | **必需**，提供 FQN 解析的全局字典 |
| `--input-dir` | `./tests/idl-subset/` | **必需**，指定要生成代码的文件范围 |
| `--output-dir` | `./out/cangjie/generated-from-idl-subset` | 生成代码的输出目录 |

**为什么两者相同但都必需？**
- `base-dir`：工具在这里查找类型定义，解析 `arkui.component.button.ButtonConfiguration` 这样的 FQN
- `input-dir`：工具只为这个目录下的文件生成代码
- 单根工作区 = 闭包子集，所有依赖都在同一目录，因此两者指向同一位置

### 执行命令
```bash
npm run run:cj:idl:subset
```

## 预检与自检

### 1. 生成前的静态检查
**检查所有 import 语句**：
```bash
grep -r "^import" tests/idl-subset/ | sed 's/ as.*//' | awk '{print $2}' | sort -u
```
预期：所有 import 的包名都能在 `tests/idl-subset/` 中找到对应的 `.idl` 文件。

**验证子集完整性**：
```bash
# 列出所有引用的包名
imports=$(grep -r "^import" tests/idl-subset/ | sed 's/ as.*//' | awk '{print $2}' | sort -u)

# 检查每个包名是否有对应文件
for pkg in $imports; do
  file=$(echo $pkg | sed 's/\./\//g').idl
  if [ ! -f "tests/idl-subset/$file" ]; then
    echo "❌ 缺失: $file (引用自: $pkg)"
  fi
done
```

### 2. 生成后的错误排查
**如报 "Can not resolve XXX" 错误**：
```bash
# 在 CBG 完整 IDL 中定位定义
rg "interface .*XXX|dictionary .*XXX" /home/wentao/repo/cbg/idlize/etsgen/out/idl -n

# 找到文件后，复制到 tests/idl-subset/ 对应位置
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/路径/XXX.idl tests/idl-subset/对应路径/
```

**如报 "Can not expand FQN for YYYConfiguration"**：
```bash
# 通常是缺少 common.idl 或某组件的内部依赖
rg "YYYConfiguration" /home/wentao/repo/cbg/idlize/etsgen/out/idl -l
```

### 3. 序列化验证（核心验证点）

**验证 f64 分支生成 writeFloat64**：
```bash
grep -r "writeFloat64" out/cangjie/generated-from-idl-subset/
```

**预期输出示例**：
```
out/cangjie/generated-from-idl-subset/peer/CommonMethodPeer.cj:123:    thisSerializer.writeFloat64(valueForIdx1)
out/cangjie/generated-from-idl-subset/peer/ButtonAttributePeer.cj:456:    thisSerializer.writeFloat64(fontSize)
out/cangjie/generated-from-idl-subset/peer/TextAttributePeer.cj:789:    thisSerializer.writeFloat64(lineHeight)
```

**如果只看到 writeNumber**，说明类型映射有问题：
```bash
# 检查是否错误使用了 writeNumber
grep -r "writeNumber" out/cangjie/generated-from-idl-subset/ | grep -v "Dimension"
# 注意：Dimension 类型使用 writeNumber 是正常的（因为它是 number 而非 f64）
```

### 4. 验证成功的判断标准
✅ **成功的标志**：
- 编译无错误
- 所有 `Length`, `VP` 的 f64 分支使用 `writeFloat64`
- 所有 `Dimension`, `number` 类型使用 `writeNumber`
- 没有 "Can not resolve" 或 "Can not expand FQN" 错误

❌ **失败的标志**：
- `Length` 的 f64 分支使用 `writeNumber`（类型精度丢失）
- 报错缺少依赖文件
- 生成的代码中有 `undefined` 或占位符

## 脚本处理 @ohos.* 包的逻辑说明

当前脚本（`build-idl-subset.sh`）对 @ohos 包的处理：

### 自动处理的文件
脚本在**步骤 4**会检查以下可选依赖：
- `ohos/graphics/drawing.idl`（向后兼容的嵌套路径）
- `arkui/component/builder.idl`
- `arkui/component/textCommon.idl`
- `arkui/component/imageCommon.idl`

### ⚠️ 当前限制
脚本**未完全自动化处理**以下平铺在根目录的 @ohos.* 文件：
- `@ohos.multimedia.image.idl`
- `@ohos.graphics.drawing.idl`
- `@ohos.matrix4.idl`
- `@ohos.arkui.drawableDescriptor.idl`

**原因**：脚本中的 `OPTIONAL_DEPS` 数组使用的是旧版嵌套路径 `ohos/graphics/drawing.idl`，而 CBG 实际输出是平铺格式 `@ohos.graphics.drawing.idl`。

### 推荐改进（TODO）
更新脚本的 `OPTIONAL_DEPS` 为：
```bash
OPTIONAL_DEPS=(
    "@ohos.multimedia.image.idl"
    "@ohos.graphics.drawing.idl"
    "@ohos.matrix4.idl"
    "@ohos.arkui.drawableDescriptor.idl"
    "arkui/component/builder.idl"
    "arkui/component/textCommon.idl"
    "arkui/component/imageCommon.idl"
)
```

### 当前手动补救
如果运行脚本后缺少 @ohos.* 包，手动复制：
```bash
cd tests/idl-subset
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/@ohos.multimedia.image.idl ./
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/@ohos.graphics.drawing.idl ./
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/@ohos.matrix4.idl ./
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/@ohos.arkui.drawableDescriptor.idl ./
```

## 不使用完整 base 的注意事项
- **闭包完整性**：避免"分离 base-dir 与 input-dir"，our_idlize 当前不会保证自动从 base-dir 拉取缺失依赖，最稳妥方式是"单根工作区（闭包子集）"。
- **文件名格式**：
  - 组件文件：`gridItem.idl`/`textInput.idl` 等含驼峰，手工挑选时注意精确文件名；脚本已做兜底匹配。
  - @ohos 包：必须使用 `@ohos.*.idl` 格式（不是 `ohos/*/xxx.idl`）。
- **版本一致性**：避免同名 IDL 不同版本混用，保持子集来自同一来源（同一次 CBG 构建输出）。
- **@ohos 包处理**：脚本目前对 @ohos.* 文件的自动处理有限制，建议生成后手动检查并补齐（见上节）。

## 可选：分层子集（进阶）
若强需求拆分：
- `tests/idl-base/`：放置“最小必选文件 + 常见公共依赖（builder/list/imageCommon/textCommon/styledString/richEditor/scroll）`
- `tests/idl-target/`：仅包含要生成的组件
- 将两者合并拷入 `tests/idl-subset/` 后（或链接成同一根目录），仍以“单根工作区”形式运行（base-dir == input-dir）。

## 常见错误与快速定位

| 错误信息 | 原因 | 解决方法 |
|---------|------|---------|
| `Error: Can not resolve ErrorCallback` | 缺少 `@ohos.base.idl` | `cp CBG/out/idl/@ohos.base.idl tests/idl-subset/` |
| `Can not resolve ComponentBuilder` | 缺少 `runtime.idl` | `cp CBG/out/idl/arkui/stateManagement/runtime.idl tests/idl-subset/arkui/stateManagement/` |
| `Can not expand FQN for ButtonConfiguration` | 缺少 `common.idl` | 已包含在基础文件，检查是否复制成功 |
| `Can not resolve ScrollSnapAlign` | scroll 组件缺少 `list.idl` | 脚本会自动处理，手动时需复制 `list.idl` |
| `Can not resolve PixelMap` | image 组件缺少 ohos 包 | 脚本会自动处理，手动时需复制 `@ohos.multimedia.image.idl` |
| `Can not resolve StyledStringValue` | text 组件缺少 `styledString.idl` | 脚本会自动处理，手动时需复制 `styledString.idl` |

## 与 CBG 全量方案对比

| 对比项 | CBG 全量 base 方案 | 闭包子集方案（本文档） |
|-------|-------------------|---------------------|
| **文件总数** | ~500 个 IDL | ~25 个 IDL（8 组件） |
| **生成时间** | 5-10 分钟 | 30-60 秒 |
| **依赖解析** | 自动（base-dir 包含全部） | 半自动（脚本辅助构建闭包） |
| **适用场景** | 首次全量验证、CI/CD | 日常开发迭代、快速验证 |
| **维护成本** | 低（跟随 CBG 更新） | 中（需定期重新构建子集） |
| **灵活性** | 低（all-or-nothing） | 高（按需选择组件） |
| **学习价值** | 低 | 高（理解依赖关系） |

**推荐使用策略**：
- **首次验证**：使用 CBG 全量 base，确保无遗漏
- **日常开发**：使用闭包子集，快速迭代
- **CI 流水线**：根据测试覆盖需求选择，建议首次用全量，后续用子集

## 如何添加新组件

**场景**：已有 8 组件子集，需要添加 `checkbox` 组件。

**方法 1（推荐）**：重新运行脚本，包含所有组件
```bash
./tools/build-idl-subset.sh column button stack scroll grid gridItem image text checkbox
```

**方法 2**：手动增量添加
```bash
# 1. 复制新组件
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/arkui/component/checkbox.idl tests/idl-subset/arkui/component/

# 2. 检查新组件的依赖
grep "^import arkui.component\." tests/idl-subset/arkui/component/checkbox.idl

# 3. 复制缺失的依赖（如有）
# ...

# 4. 重新生成
npm run run:cj:idl:subset
```

## 子集维护建议

### 1. 定期同步 CBG 更新
```bash
# 当 CBG 的 IDL 更新时，重新构建子集
cd /home/wentao/repo/cbg/idlize/etsgen
npm run run:sdk  # 更新 CBG 的 IDL 输出

cd /home/wentao/repo/our_idlize/idlize/arkgen
./tools/build-idl-subset.sh column button stack scroll grid gridItem image text  # 重新构建
```

### 2. 版本控制
```bash
# 建议将生成的子集提交到 Git
git add tests/idl-subset/
git commit -m "chore: 更新 IDL 子集（同步 CBG 2024-10-27）"
```

### 3. 子集验证清单
- [ ] 构建脚本无错误
- [ ] 总文件数符合预期（~25 个）
- [ ] `npm run run:cj:idl:subset` 无编译错误
- [ ] `grep -r "writeFloat64" out/` 有输出
- [ ] 无 "Can not resolve" 错误

## 小结
- **核心原则**：不依赖 CBG 全量 base 也可稳定运行，关键在于构建"闭包子集"（单根工作区，base-dir == input-dir）。
- **推荐流程**：脚本构建 → 静态验证 → 运行生成 → 序列化验证。
- **验证重点**：对 f64 分支观测 `writeFloat64`，即可确认数值精度路径生效。
- **维护策略**：定期重新运行脚本以保持与 CBG 同步。
