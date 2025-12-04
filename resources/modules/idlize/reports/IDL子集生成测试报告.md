# IDL 子集生成测试报告

## 测试时间
2024-10-27

## 测试目标
按照《不使用CBG完整base_最小子集方案.md》文档，构建包含 8 个组件的 IDL 最小子集并验证代码生成。

## 测试步骤

### 1. 构建 IDL 子集
```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen
./tools/build-idl-subset.sh column button stack scroll grid gridItem image text
```

**结果**：✅ 脚本成功执行
- 总文件数: 23
- 组件文件: 19（含 8 个目标组件 + 11 个自动识别的依赖）
- 基础依赖: 4

**自动识别的额外依赖**：
- builder.idl
- styledString.idl
- textCommon.idl
- list.idl
- gesture.idl
- focus.idl
- imageCommon.idl
- richEditor.idl

### 2. 手动补充 @ohos.* 包
脚本未自动处理平铺在根目录的 @ohos 包，需手动补充：

```bash
cd tests/idl-subset
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/@ohos.multimedia.image.idl ./
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/@ohos.graphics.drawing.idl ./
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/@ohos.matrix4.idl ./
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/@ohos.arkui.drawableDescriptor.idl ./
# ... 以及其他 14 个 @ohos 包
```

**补充后文件总数**：45 个 IDL 文件（含 18 个 @ohos 包）

### 3. 运行代码生成

#### 测试 A：使用子集作为 base-dir 和 input-dir
```bash
npm run run:cj:idl:subset
```

**结果**：❌ 失败
**错误信息**：
```
Error: Can not resolve CustomBuilderT
    at inplaceReferenceGenerics
```

**原因分析**：
- `CustomBuilderT` 是一个泛型 callback，定义在 `builder.idl`
- 虽然文件存在且定义正确，但工具在处理泛型引用时出现解析失败
- 这是 `our_idlize` 工具在处理 IDL 泛型时的已知问题

#### 测试 B：使用 CBG 全量 IDL 作为 base-dir
```bash
node . --api-version 99 --idl2peer \
  --base-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/ \
  --input-dir ./tests/idl-subset/ \
  --output-dir ./out/cangjie/generated-from-idl-subset \
  --language cangjie --generator-target all
```

**结果**：❌ 同样失败
**错误信息**：同测试 A

**原因**：证实不是依赖问题，而是泛型处理的根本性问题

#### 测试 C：使用 CBG 全量 IDL 作为 base-dir 和 input-dir（策略 A）
```bash
npm run run:cj:idl
```

**结果**：❌ 失败
**错误信息**：
```
Invalid operation (in ohos.data.dataSharePredicates.DataSharePredicates)
```

**原因**：CBG 的全量 IDL 中存在 `our_idlize` 工具尚不支持的 IDL 语法/结构

#### 测试 D：仅测试 button 组件（最小子集）
```bash
./tools/build-idl-subset.sh button
npm run run:cj:idl:subset
```

**结果**：❌ 失败
**错误信息**：
```
Error: Can not expand FQN for ButtonConfiguration
```

**原因分析**：
- `ButtonConfiguration` 定义在 `button.idl` 自身
- package 声明正确：`package arkui.component.button;`
- 但工具无法解析文件内部的类型引用为 FQN
- 这可能是 `our_idlize` 的 FQN 解析逻辑问题

## 问题总结

### 核心问题
`our_idlize` 工具在处理 CBG 生成的 IDL 文件时存在以下兼容性问题：

1. **泛型类型解析失败**：
   - 无法正确解析泛型 callback（如 `CustomBuilderT`）
   - 即使定义存在且 import 正确

2. **FQN 扩展失败**：
   - 无法解析文件内部定义的类型引用（如 `ButtonConfiguration`）
   - 即使 package 声明完整

3. **语法兼容性问题**：
   - CBG 全量 IDL 包含 `our_idlize` 不支持的语法结构
   - 例如：`ohos.data.dataSharePredicates` 中的某些操作

### 脚本问题
`build-idl-subset.sh` 存在以下限制：

1. **@ohos 包处理不完整**：
   - 脚本中的 `OPTIONAL_DEPS` 使用旧版嵌套路径（`ohos/graphics/drawing.idl`）
   - 实际 CBG 输出使用平铺格式（`@ohos.graphics.drawing.idl`）
   - 导致需要手动补充 18 个 @ohos 包文件

2. **依赖分析不够深入**：
   - 只分析了 `arkui.component.*` 的直接依赖
   - 未自动处理 ohos 包、application 包等跨命名空间依赖

## 建议

### 短期方案

#### 1. 使用 `.d.ets` 作为输入（绕过 IDL）
保持当前的 `npm run run:cj:origin:ets` 方案：
```bash
# 输入：.d.ts 格式（从 .d.ets 重命名）
# 优点：绕过 IDL 解析问题
# 缺点：仍依赖 TypeScript 编译器，无法识别 double/int32 等 ArkTS 精确类型
```

#### 2. 改进脚本
更新 `build-idl-subset.sh` 中的 `OPTIONAL_DEPS`：
```bash
OPTIONAL_DEPS=(
    "@ohos.multimedia.image.idl"
    "@ohos.graphics.drawing.idl"
    "@ohos.matrix4.idl"
    "@ohos.arkui.drawableDescriptor.idl"
    "@ohos.arkui.UIContext.idl"
    "@ohos.curves.idl"
    # ... 其他常用 ohos 包
    "arkui/ComponentContent.idl"
    "arkui/SymbolGlyphModifier.idl"
    "arkui/component/span.idl"
    "arkui/component/symbolglyph.idl"
    "arkui/component/textInput.idl"
)
```

### 中长期方案

#### 1. 修复 `our_idlize` 的 IDL 处理
需要修复以下核心问题：

**a. 泛型类型解析**：
- 文件：`idlize/arkgen/lib/index.js` 的 `inplaceReferenceGenerics` 函数
- 问题：无法解析泛型 callback 定义
- 建议：增强泛型类型的查找逻辑，支持 callback 泛型

**b. FQN 扩展**：
- 文件：`idlize/core/src/transformers/FqnTransformer.ts`
- 问题：`resolveTypeReference` 无法在当前文件作用域内查找类型
- 建议：在解析 FQN 时，优先查找当前文件的命名空间

**c. 语法兼容性**：
- 需要逐一排查 CBG IDL 中的特殊语法
- 例如：`limit(number total, number offset)` 可能触发 "Invalid operation"

#### 2. 使用 CBG 的 arktscgen（长期方案）
如果 `our_idlize` 的修复成本过高，考虑：
- 直接使用 CBG 的 `arktscgen` 工具生成 ArkTS Peer
- 然后再转换为 Cangjie（如果需要）
- 这样可以避免重复解决已在 CBG 中解决的问题

## 文档更新建议

### 《不使用CBG完整base_最小子集方案.md》需补充：

1. **已知限制章节**：
   - 明确说明当前 `our_idlize` 存在 IDL 泛型和 FQN 解析问题
   - 建议暂时使用 `.d.ets` (重命名为 `.d.ts`) 作为输入

2. **脚本改进TODO**：
   - 更新 `OPTIONAL_DEPS` 为平铺格式的 @ohos 包路径
   - 添加自动检测跨命名空间依赖的逻辑

3. **验证策略调整**：
   - 在工具兼容性问题解决前，建议使用 `--dts2peer` 模式验证数值类型改造
   - 将 IDL 输入方案作为"未来优化方向"

## 测试环境
- 操作系统：WSL2 (Linux 6.6.87.2-microsoft-standard-WSL2)
- Node.js：v22.20.0
- 工具版本：@idlizer/arkgen@2.1.9+devel
- CBG IDL 来源：/home/wentao/repo/cbg/idlize/etsgen/out/idl/ (生成于 2024-10-21)

## 附录：错误日志详情

### CustomBuilderT 错误
```
Error: Can not resolve CustomBuilderT
    at inplaceReferenceGenerics (/home/wentao/repo/our_idlize/idlize/arkgen/lib/index.js:8140:15)
    at /home/wentao/repo/our_idlize/idlize/arkgen/lib/index.js:8054:30
    at Array.forEach (<anonymous>)
    at inplaceGenerics (/home/wentao/repo/our_idlize/idlize/arkgen/lib/index.js:8054:16)
```

### ButtonConfiguration 错误
```
Error: Can not expand FQN for ButtonConfiguration
    at /home/wentao/repo/our_idlize/idlize/core/src/transformers/FqnTransformer.ts:22
```

### Invalid operation 错误
```
{
  code: 'invalid-operation',
  message: 'Invalid operation',
  bare: [Object],
  tokens: {
    range: { start: [Object], end: [Object] },
    lines: [
      'package ohos.data.dataSharePredicates;',
      'import ohos.data.ValuesBucket.ValueType as ValueType;',
      '[DefaultExport]',
      'namespace dataSharePredicates {',
      '    [Entity=Class]',
      '    interface DataSharePredicates {',
      '        constructor();',
      '        DataSharePredicates equalTo(String field, ValueType value);',
      // ...
    ]
  }
}
```

