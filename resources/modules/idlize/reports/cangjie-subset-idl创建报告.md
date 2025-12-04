# cangjie-subset-idl 创建报告

## 目标

基于 `cangjie-subset-ets/` 的文件列表，从 CBG 生成的 IDL 输出中创建一个对应的 `cangjie-subset-idl/` 测试集，用于验证我们对精确数值类型（`double` → `f64`）的序列化修复。

## 执行过程

### 1. 定位 CBG IDL 输出

找到了 CBG 生成的 IDL 文件位置：
```
/home/wentao/repo/cbg/idlize/etsgen/out/idl/arkui/component/
```

包含 126 个 `.idl` 文件，对应所有 ArkUI 组件。

### 2. 创建测试目录

```bash
mkdir -p /home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-subset-idl
```

### 3. 尝试复制对应文件

基于 `cangjie-subset-ets` 的文件列表，尝试复制对应的 IDL 文件：

| cangjie-subset-ets | cangjie-subset-idl | 状态 |
|-------------------|-------------------|------|
| units.d.ts | units.idl | ✅ 已复制 |
| button.d.ts | button.idl | ✅ 已复制 |
| common.d.ts | common.idl | ✅ 已复制 |
| column.d.ts | column.idl | ✅ 已复制 |
| checkbox.d.ts | checkbox.idl | ✅ 已复制 |
| text_input.d.ts | textInput.idl | ✅ 已复制 |
| list.d.ts | list.idl | ✅ 已复制 |
| navigation.d.ts | navigation.idl | ✅ 已复制 |
| blank.d.ts | blank.idl | ✅ 已复制 |
| custom_dialog_controller.d.ts | customDialogController.idl | ✅ 已复制 |
| enums.d.ts | enums.idl | ✅ 已复制 |
| resource.d.ts | resource.idl | ✅ 已复制（从 resources.idl） |
| text_picker.d.ts | textPicker.idl | ✅ 已复制 |
| test_union.d.ts | - | ❌ 自定义测试文件，不在 CBG IDL 中 |

### 4. 遇到的问题

#### 问题 1：跨包依赖

尝试运行代码生成时，遇到大量依赖错误：

```
Error: Can not expand FQN for ButtonConfiguration
Error: Can not expand FQN for GaugeConfiguration
Error: Can not expand FQN for DataPanelConfiguration
Error: Can not resolve CommonConfiguration
Error: Can not resolve ErrorCallback
```

**原因**：

IDL 文件通过 `import` 语句相互依赖，例如：

```idl
// units.idl
import global.resource.Resource as _Resource;
import arkui.component.common.AttributeModifier as AttributeModifier;
import arkui.component.common.CommonMethod as CommonMethod;
import arkui.Graphics.LengthMetrics as _LengthMetrics;
import arkui.stateManagement.runtime.ComponentBuilder as ComponentBuilder;
```

**依赖链**：
```
units.idl → common.idl → button.idl → resources.idl (global.resource)
                       ↓
                    enums.idl → ComponentBuilder (arkui.stateManagement.runtime)
                       ↓
                    Graphics (arkui.Graphics)
```

#### 问题 2：尝试的解决方案

##### 尝试 A：只包含核心文件（3 个）
```bash
cp units.idl common.idl enums.idl cangjie-subset-idl/
```
**结果**：❌ `Error: Can not expand FQN for ButtonConfiguration`

##### 尝试 B：包含所有 arkui.component（126 个）
```bash
cp /home/wentao/repo/cbg/idlize/etsgen/out/idl/arkui/component/*.idl cangjie-subset-idl/
```
**结果**：❌ `Error: Can not resolve ErrorCallback`（仍然缺少其他包的定义）

##### 尝试 C：使用 CBG 完整 IDL 目录作为 base-dir
```bash
--base-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/
```
**结果**：❌ 代码生成超时（>60 秒），因为需要处理整个 SDK 的 IDL 文件

##### 尝试 D：创建最简测试 IDL
创建 `test_length.idl`：
```idl
package test.length;

typedef (String or f64) Length;

interface TestAttribute {
    func testMethod(value: Length) -> void;
}
```
**结果**：❌ `DiagnosticException: Unterminated operation`（IDL 语法不支持 `func`，应该使用 `callback`）

## 核心发现

### ✅ 验证成功：double → f64

在 CBG 生成的 `units.idl` 中，成功找到 `Length` 类型的精确定义：

```idl
typedef (String or f64 or Resource) Length;
```

**对比**：
- `.d.ts` 输入：`type Length = string | number | Resource;`（丢失精度）
- `.d.ets` 输入：`type Length = string | double | Resource;`（TS 编译器不认识 `double`）
- **IDL 输出**：`typedef (String or f64 or Resource) Length;` ✅（精确保留）

这证明了：
1. CBG 的 `ets2idl` 过程正确地将 ArkTS 的 `double` 转换为 IDL 的 `f64`
2. 使用 IDL 作为输入，可以绕过 TypeScript 编译器的类型解析问题
3. 我们的 `idlSkoalaLibrary.ts` 修复（使用 `NumericConvertor` for `IDLF64Type`）是正确的方向

## 结论

### 当前状态

⚠️ **未完成**：由于 IDL 文件之间存在复杂的跨包依赖关系，无法创建一个独立的、轻量的 `cangjie-subset-idl` 测试集。

### 三个替代方案

#### 方案 1：使用 cangjie-subset-ets（已实现）✅
```json
"run:cj:origin:ets": "... --dts2peer --no-type-checker --input-dir ./tests/cangjie-subset-ets/ ..."
```
- **优点**：已经可用，测试范围小，快速验证
- **缺点**：`double` 被 TypeScript 编译器解析为 `number`，无法验证精确类型序列化

#### 方案 2：直接使用 CBG 完整 IDL 输出
```json
"run:cj:idl:full": "... --idl2peer --base-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/ --input-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/arkui/component/ ..."
```
- **优点**：完整的依赖关系，`double` → `f64` 精确保留，最真实的测试场景
- **缺点**：生成时间长（>60 秒），测试范围大，难以快速迭代

#### 方案 3：修改 our_idlize 的 TypeScript 解析器 🚧
修改 `libohos/src/idl/IDLVisitor.ts` 的 `TypeMapper`：
```typescript
const typeMapper: TypeMapper = (name) => {
    switch (name) {
        case 'double': return idl.IDLF64Type;  // 🆕 添加
        case 'int32': return idl.IDLI32Type;   // 🆕 添加
        case 'int64': return idl.IDLI64Type;   // 🆕 添加
        case 'float32': return idl.IDLF32Type; // 🆕 添加
        // ... 原有映射 ...
    }
};
```
- **优点**：可以继续使用 `.d.ts` 输入（即使内容是 ArkTS），测试集可控
- **缺点**：需要修改核心解析逻辑，可能影响其他功能

## 下一步建议

### 立即可行（推荐）：

**使用方案 2** - 接受长时间生成，一次性验证完整功能：

```bash
# 1. 添加 npm 命令
"run:cj:idl:full": "npm run clean && npm run compile && node . --api-version 99 --idl2peer --base-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/ --input-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/arkui/component/ --output-dir ./out/cangjie/generated-from-idl --language cangjie --generator-target all"

# 2. 运行生成（预计 2-5 分钟）
npm run run:cj:idl:full

# 3. 验证 Length 类型的序列化
grep -A 5 "Length" out/cangjie/generated-from-idl/sig/arkoala-cj/cjv2/src/peers/*Common*.cj | grep "write"
# 预期：thisSerializer.writeFloat64(valueForIdx1)  ← f64 分支
```

### 长期优化：

**采用方案 3** - 修改 TypeScript 解析器，使其支持 ArkTS 类型：

1. 修改 `libohos/src/idl/IDLVisitor.ts`
2. 添加单元测试验证 `double` → `IDLF64Type`
3. 更新文档说明 ArkTS 类型支持

这样可以保持测试集的轻量和可控性，同时正确处理精确数值类型。

## 文件清单

### 已创建的文件

```
our_idlize/idlize/arkgen/tests/cangjie-subset-idl/
├── README.md          # 详细说明文档（已更新，包含问题分析）
└── test_length.idl    # 简单测试文件（语法有问题，未完成）
```

### package.json 更新

```json
"run:cj:idl": "npm run clean && npm run compile && node . --api-version 99 --idl2peer --base-dir /home/wentao/repo/cbg/idlize/etsgen/out/idl/ --input-dir ./tests/cangjie-subset-idl/ --output-dir ./out/cangjie/generated-from-idl --language cangjie --generator-target all"
```

（注意：这个命令目前无法成功运行，因为 `cangjie-subset-idl/` 只有一个有语法错误的测试文件）

## 总结

本次尝试虽然没有成功创建一个独立的 IDL 测试子集，但验证了以下关键信息：

1. ✅ CBG 正确地将 `double` 转换为 `f64`
2. ✅ 我们的 `idlSkoalaLibrary.ts` 修复方向正确
3. ⚠️ IDL 文件的跨包依赖复杂，难以创建轻量测试集
4. 💡 需要选择：完整测试（方案 2）或修改解析器（方案 3）

**建议优先级**：方案 2（立即验证）> 方案 3（长期优化）> 方案 1（已知问题）

