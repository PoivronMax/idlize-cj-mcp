# Cangjie 序列化能力补齐 TODO 分析

**创建时间**: 2025-10-21  
**版本**: v1.1  
**状态**: 规划中

---

## 🎯 三件核心任务

### 任务 1：生成仓颉的流程输入改为 IDL ✅
- **原流程**：.d.ts → 我们的 Parser → Cangjie 代码
- **新流程**：CBG 的 IDL → IDL Parser → Cangjie 代码
- **优势**：类型明确（`f64` vs `number`），与 ArkTS 保持一致

### 任务 2：提供可用的测试子集 📋
- **输入源**：CBG 生成的 IDL（`/home/wentao/repo/cbg/idlize/scraper/out/idl/`）
- **依据**：《接口使用分析报告.md》中的美团实际使用组件
- **输出**：`tests/cangjie-idl-subset/` 目录

### 任务 3：补齐仓颉序列化能力 🔧
- **问题**：`writeFloat32()` 实现不完整，`writeFloat64()` 完全缺失
- **影响**：所有 Float64 参数方法序列化错误
- **解决**：补全这两个方法，对齐 ArkTS 实现

---

## 📋 目录

1. [问题概述](#问题概述)
2. [核心任务详解](#核心任务详解)
3. [技术方案](#技术方案)
4. [TODO 清单](#todo-清单)
5. [实施计划](#实施计划)
6. [验证方案](#验证方案)
7. [风险评估](#风险评估)
8. [附录](#附录)

---

## 问题概述

### 当前状态

我们正在开发 Cangjie 语言的代码生成工具，目标是从 `.d.ts` 或 IDL 文件生成 Cangjie 组件代码。当前面临以下核心问题：

| 问题 | 严重性 | 影响范围 |
|------|--------|---------|
| Cangjie SerializerBase 能力缺失 | 🔴 高 | 所有浮点数序列化 |
| IDL 子集提取未完成 | 🟡 中 | 测试和验证流程 |
| 代码生成器选择 writer 方法不正确 | 🔴 高 | 所有 number 类型参数 |

### 核心矛盾

**问题根源**：
- CBG 的 ArkTS 实现使用 `writeFloat64()` 序列化浮点数
- 我们的 Cangjie SerializerBase **缺少 `writeFloat64()`** 方法
- `writeFloat32()` 方法**实现不完整**（只更新位置，未写入数据）
- 代码生成器统一使用 `writeNumber()`，导致格式不匹配

**影响**：
- C++ 反序列化期望 8 字节的 `Float64`
- 当前生成代码发送 5 字节的 `[Tag][Float32]`
- 导致 Buffer 格式错位，反序列化失败

---

## 核心任务详解

### 任务 1 详解：流程输入改为 IDL ✅

**现状**：
- CBG 已经正确地将 `.d.ts` 转换为 IDL
- TypeScript 的 `number` 类型已被正确翻译到 IDL（`f64`, `f32`, `i32` 等）
- CBG 的 IDL 文件位于：`/home/wentao/repo/cbg/idlize/scraper/out/idl/`

**流程变更**：

**原流程**（废弃）：
```
.d.ts 文件 → 我们的 Parser → IDL Model → Cangjie 代码生成
```

**新流程**（当前）：
```
CBG 生成的 IDL 文件 → IDL Parser → IDL Model → Cangjie 代码生成
```

**可用性**：
- ✅ 可以直接使用 CBG 生成的 IDL 文件作为输入
- ✅ IDL 中的类型定义与 C++ 反序列化期望对齐
- ✅ 避免重复做 .d.ts → IDL 的转换工作
- ✅ 与 CBG 的 ArkTS 生成使用**完全相同的 IDL 输入**

**优势**：
1. **类型明确**：IDL 中已经是 `f64`, `f32`, `i32` 等精确类型，无需推断
2. **经过验证**：CBG 的 IDL 已在 ArkTS 生成中验证通过
3. **节省时间**：无需重新分析和转换类型
4. **保证一致性**：ArkTS 和 Cangjie 使用相同的输入源，减少差异
5. **简化逻辑**：不需要从 `number` 推断应该用什么 writer，IDL 直接告诉我们

**IDL 示例**（CBG 生成）：
```idl
// arkui/component/text.idl
interface TextAttribute {
    // selection 方法的参数类型是明确的 double (f64)
    void selection(double selectionStart, double selectionEnd);
    
    // fontSize 可能是 Length 联合类型
    void fontSize(Length value);
};

// arkui/component/units.idl
typedef (DOMString or double) Length;  // 联合类型明确标注
```

### 任务 2 详解：提取 IDL 子集用于测试 📋

**依据文档**：
- 《接口使用分析报告.md》
- 美团 commonui 项目实际使用的组件清单

**需要提取的组件**（根据报告）：

#### 布局组件（7个）
- Column - 垂直布局容器
- Row - 水平布局容器  
- Stack - 堆叠布局容器
- Flex - 弹性布局容器
- FlexDirection - 弹性布局方向
- FlexAlign - 弹性布局对齐方式
- FlexParams - 弹性布局参数

#### 基础UI组件（6个）
- Text - 文本组件（高频，614次使用）
- Button - 按钮组件
- Image - 图片组件
- CustomView - 自定义视图
- Rectangle - 矩形组件
- Circle - 圆形组件

#### 文本相关（5个）
- Span - 文本片段
- ImageSpan - 图片文本片段
- TextAlign - 文本对齐
- FontWeight - 字体粗细
- ItemAlign - 项目对齐

#### 列表组件（4个）
- List - 列表组件
- IDataSource - 数据源接口
- DataChangeListener - 数据变化监听
- EventTarget - 事件目标

#### 对话框组件（2个）
- CustomDialogController - 自定义对话框控制器
- CustomDialogControllerOptions - 对话框选项

#### 通用类型和工具（N个）
- Resource - 资源类型
- ResourceStr - 资源字符串
- ResourceColor - 资源颜色
- Length - 长度类型
- Position - 位置
- Area - 区域
- px2vp, vp2px - 单位转换

**当前测试子集**：
```
tests/cangjie-subset/ (16个 .d.ts 文件)
├── blank.d.ts
├── button.d.ts
├── checkbox.d.ts
├── column.d.ts
├── common.d.ts
├── custom_dialog_controller.d.ts
├── enums.d.ts
├── list.d.ts
├── navigation.d.ts
├── resource.d.ts
├── test_union.d.ts
├── test.d.ts
├── text_input.d.ts
├── text_picker.d.ts
├── text.d.ts
└── units.d.ts
```

**需要做的**：
1. 从 CBG 的 IDL 输出中提取对应的 IDL 文件
2. 创建 `tests/cangjie-idl-subset/` 目录
3. 确保子集覆盖所有美团使用的组件

### 任务 3 详解：补齐 Cangjie 序列化基础能力 🔧

**对比分析**：

#### SerializerBase 方法对比表

| 方法 | ArkTS | Cangjie | 状态 | 优先级 |
|------|-------|---------|------|--------|
| `writeInt8()` | ✅ | ✅ | 正常 | - |
| `writeInt32()` | ✅ | ✅ | 正常 | - |
| `writeInt64()` | ✅ | ✅ | 正常 | - |
| `writeFloat32()` | ✅ 完整 | ❌ 不完整 | **需修复** | 🔴 P0 |
| `writeFloat64()` | ✅ | ❌ 缺失 | **需新增** | 🔴 P0 |
| `writeBoolean()` | ✅ | ✅ | 正常 | - |
| `writeString()` | ✅ | ✅ | 正常 | - |
| `writePointer()` | ✅ | ✅ | 正常 | - |
| `writeNumber()` | ✅ | ✅ | 正常 | - |
| `writeBuffer()` | ✅ | ✅ | 正常 | - |
| `holdAndWriteCallback()` | ✅ | ✅ | 正常 | - |
| `holdAndWriteObject()` | ✅ | ✅ | 正常 | - |

#### 问题 3.1：writeFloat32() 实现不完整 ❌

**ArkTS 版本**（正确）：
```typescript
final writeFloat32(value: float32) {
    let pos = this._position
    let newPos = pos + 4
    if (newPos > this._last) {
        this.updateCapacity(4)
        pos = this._position
        newPos = pos + 4
    }
    unsafeMemory.writeFloat32(pos, value)  // ✅ 实际写入数据
    this._position = newPos
}
```

**Cangjie 版本**（错误）：
```cj
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    this.position += 4  // ❌ 只更新位置，没写数据！
}
```

**正确的实现模式**（参考 writeInt32）：
```cj
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    let arr = Array<UInt8>(4, repeat: 0)
    value.writeLittleEndian(arr)  // 将 Float32 写入字节数组
    for (idx in 0..4) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), 
                              this._length, Int32(arr[idx]))
    }
    this.position += 4
}
```

#### 问题 3.2：完全缺少 writeFloat64() 方法 ❌

**ArkTS 版本**（有）：
```typescript
final writeFloat64(value: double) {
    let pos = this._position
    let newPos = pos + 8
    if (newPos > this._last) {
        this.updateCapacity(8)
        pos = this._position
        newPos = pos + 8
    }
    unsafeMemory.writeFloat64(pos, value)  // ✅ 写入8字节
    this._position = newPos
}
```

**Cangjie 需要新增**：
```cj
public func writeFloat64(value: Float64): Unit {
    this.checkCapacity(8)
    let arr = Array<UInt8>(8, repeat: 0)
    value.writeLittleEndian(arr)  // 将 Float64 写入字节数组
    for (idx in 0..8) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), 
                              this._length, Int32(arr[idx]))
    }
    this.position += 8
}
```

---

## 技术方案

### 方案 1：补齐 SerializerBase 能力（P0）

#### 实施位置
```
/home/wentao/repo/cbg/idlize/external/interop/src/cangjie/SerializerBase.cj
```

#### 修改内容

##### 1.1 修复 writeFloat32()

**修改前**（行 297-300）：
```cj
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    this.position += 4
}
```

**修改后**：
```cj
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    let arr = Array<UInt8>(4, repeat: 0)
    value.writeLittleEndian(arr)
    for (idx in 0..4) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), 
                              this._length, Int32(arr[idx]))
    }
    this.position += 4
}
```

##### 1.2 新增 writeFloat64()

**在 writeFloat32() 后面插入**（约行 301）：
```cj
public func writeFloat64(value: Float64): Unit {
    this.checkCapacity(8)
    let arr = Array<UInt8>(8, repeat: 0)
    value.writeLittleEndian(arr)
    for (idx in 0..8) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), 
                              this._length, Int32(arr[idx]))
    }
    this.position += 8
}
```

#### 验证方法

1. **单元测试**：
```cj
// 测试 writeFloat32
let serializer = SerializerBase.hold()
serializer.writeFloat32(3.14f)
let buffer = serializer.asBuffer()
// 验证：buffer 应包含 4 字节的 IEEE 754 浮点数

// 测试 writeFloat64
serializer.writeFloat64(3.141592653589793)
// 验证：buffer 应包含 8 字节的 IEEE 754 浮点数
serializer.release()
```

2. **对比测试**：
- 生成相同的值
- 对比 ArkTS 和 Cangjie 的 buffer 输出
- 确保字节序列完全一致

### 方案 2：修复代码生成器的 writer 选择逻辑（P0）

#### 重要调整：输入源变更 🔄

**原流程**（旧）：
```
.d.ts 文件 → TypeScript Parser → IDL Model → 代码生成
```

**新流程**（当前）：
```
CBG 生成的 IDL 文件 → IDL Parser → IDL Model → 代码生成
```

**优势**：
- ✅ CBG 已经正确处理了 `.d.ts` → IDL 的转换
- ✅ IDL 中的类型信息明确（`f64`, `f32`, `i32` 等，不是模糊的 `number`）
- ✅ 跳过 TypeScript 解析，减少类型推断的复杂度
- ✅ 与 CBG 的 ArkTS 生成使用相同的 IDL 输入源

#### 问题定位

**当前生成的代码**（错误）：
```cj
// ArkTextAttributePeer.cj:413-421
public func selectionAttribute(selectionStart: Float64, selectionEnd: Float64): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeNumber(selectionStart)  // ❌ 应该用 writeFloat64
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeNumber(selectionEnd)    // ❌ 应该用 writeFloat64
    ArkUIGeneratedNativeModule._TextAttribute_setSelection(...)
    thisSerializer.release()
}
```

**应该生成的代码**（正确）：
```cj
public func selectionAttribute(selectionStart: Float64, selectionEnd: Float64): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeFloat64(selectionStart)  // ✅ 使用 writeFloat64
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeFloat64(selectionEnd)    // ✅ 使用 writeFloat64
    ArkUIGeneratedNativeModule._TextAttribute_setSelection(...)
    thisSerializer.release()
}
```

#### 实施位置

代码生成器位置：
```
/home/wentao/repo/our_idlize/idlize/arkgen/libohos/src/peer-generation/printers/PeersPrinter.ts
```

或者：
```
/home/wentao/repo/our_idlize/idlize/core/src/LanguageWriters/ArgConvertors.ts
```

#### 修改逻辑（基于 IDL 输入）

**关键点**：由于输入是 CBG 生成的 IDL，类型信息已经明确，不需要复杂的推断逻辑。

```typescript
function selectWriterForCangjie(param: Parameter, idlType: string): string {
    // 1. 如果是联合类型中的分支
    if (isUnionBranch(param)) {
        // 联合类型的分支，根据 IDL 精确类型选择
        return selectWriterByIdlType(idlType)
    }
    
    // 2. 直接参数（非联合类型）
    if (isDirectParameter(param)) {
        return selectWriterByIdlType(idlType)
    }
    
    // 3. 回退（不应该到这里）
    console.warn(`Unexpected type: ${idlType}, falling back to writeNumber`)
    return 'writeNumber'
}

// IDL 类型到 writer 的直接映射
function selectWriterByIdlType(idlType: string): string {
    // 从 IDL 文件中读取的类型
    switch (idlType) {
        case 'i8':
        case 'byte':
            return 'writeInt8'
        
        case 'i32':
        case 'long':
            return 'writeInt32'
        
        case 'i64':
            return 'writeInt64'
        
        case 'f32':
        case 'float':
            return 'writeFloat32'
        
        case 'f64':
        case 'double':
            return 'writeFloat64'  // ✅ 关键：IDL 中的 f64 → writeFloat64
        
        case 'boolean':
            return 'writeBoolean'
        
        case 'DOMString':
        case 'string':
            return 'writeString'
        
        case 'any':
        case 'object':
            return 'holdAndWriteObject'
        
        default:
            // 对于复合类型，使用序列化器
            if (idlType.endsWith('_serializer')) {
                return idlType + '.write'
            }
            // 未知类型，使用 writeNumber（运行时判断）
            return 'writeNumber'
    }
}
```

#### 关键：IDL 类型到 writer 方法的映射表

**基于 CBG IDL 文件的类型系统**：

| IDL 类型 | Cangjie 类型 | Writer 方法 | 字节数 | 示例 |
|----------|-------------|-------------|--------|------|
| `byte` / `i8` | `Int8` | `writeInt8()` | 1 | RuntimeType |
| `long` / `i32` | `Int32` | `writeInt32()` | 4 | 枚举值 |
| `i64` | `Int64` | `writeInt64()` | 8 | 资源ID |
| `float` / `f32` | `Float32` | `writeFloat32()` | 4 | 小精度浮点 |
| `double` / `f64` | `Float64` | `writeFloat64()` | 8 | selection参数 ✅ |
| `boolean` | `Bool` | `writeBoolean()` | 1 | 布尔值 |
| `DOMString` | `String` | `writeString()` | N | 字符串 |
| 联合类型分支 | 根据分支类型 | 对应 writer | - | ResourceColor |

**特殊情况处理**：

| 情况 | IDL 表示 | 处理方式 |
|------|---------|---------|
| 联合类型 (Union) | `(Type1 or Type2)` | 先 `writeInt8(selector)`，再根据分支选择 writer |
| 可选类型 (Optional) | `[Optional] attribute T` | 先 `writeInt8(RuntimeType)`，再写值 |
| 序列 (Sequence) | `sequence<T>` | 先 `writeInt32(length)`，再循环写元素 |
| 回调 (Callback) | `callback` | `holdAndWriteCallback()` |
| 接口类型 | `interface` | `TypeName_serializer.write()` |

### 方案 3：提取 IDL 子集（P1）

#### 实施步骤

##### 步骤 1：创建 IDL 子集目录
```bash
mkdir -p /home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-idl-subset
```

##### 步骤 2：从 CBG 的 IDL 输出中拷贝文件

**源目录**：
```
/home/wentao/repo/cbg/idlize/etsgen/out/idl/
```

**目标目录**：
```
/home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-idl-subset/
```

**需要拷贝的文件**（根据《接口使用分析报告.md》）：
```
@ohos.base.idl                          # 基础类型
arkui/component/button.idl              # Button 组件
arkui/component/text.idl                # Text 组件
arkui/component/image.idl               # Image 组件
arkui/component/column.idl              # Column 布局
arkui/component/row.idl                 # Row 布局
arkui/component/stack.idl               # Stack 布局
arkui/component/flex.idl                # Flex 布局
arkui/component/list.idl                # List 组件
arkui/component/custom_dialog_controller.idl  # 对话框
arkui/component/rectangle.idl           # Rectangle
arkui/component/circle.idl              # Circle
arkui/component/span.idl                # Span
arkui/component/common.idl              # 通用类型
arkui/component/enums.idl               # 枚举
arkui/component/units.idl               # 单位类型
global/resource.idl                     # Resource 类型
```

##### 步骤 3：创建脚本自动化提取

**脚本位置**：
```bash
/home/wentao/repo/our_idlize/idlize/arkgen/tools/extract-idl-subset.sh
```

**脚本内容**：
```bash
#!/bin/bash

# 源目录
SRC_DIR="/home/wentao/repo/cbg/idlize/etsgen/out/idl"

# 目标目录
DEST_DIR="/home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-idl-subset"

# 创建目标目录
mkdir -p "$DEST_DIR/arkui/component"
mkdir -p "$DEST_DIR/global"

# 需要的文件列表
FILES=(
    "@ohos.base.idl"
    "arkui/component/button.idl"
    "arkui/component/text.idl"
    "arkui/component/image.idl"
    "arkui/component/column.idl"
    "arkui/component/row.idl"
    "arkui/component/stack.idl"
    "arkui/component/flex.idl"
    "arkui/component/list.idl"
    "arkui/component/custom_dialog_controller.idl"
    "arkui/component/rectangle.idl"
    "arkui/component/circle.idl"
    "arkui/component/span.idl"
    "arkui/component/common.idl"
    "arkui/component/enums.idl"
    "arkui/component/units.idl"
    "global/resource.idl"
)

# 拷贝文件
for file in "${FILES[@]}"; do
    if [ -f "$SRC_DIR/$file" ]; then
        cp "$SRC_DIR/$file" "$DEST_DIR/$file"
        echo "✅ Copied: $file"
    else
        echo "❌ Not found: $file"
    fi
done

echo ""
echo "IDL subset extraction completed!"
echo "Target: $DEST_DIR"
```

---

## TODO 清单

### 任务 1：补齐仓颉序列化能力（1-2天）

- [ ] **TODO 1**: 修复 SerializerBase.cj 的 `writeFloat32()` 方法（补全数据写入逻辑）
  - 位置：`/home/wentao/repo/cbg/idlize/external/interop/src/cangjie/SerializerBase.cj:297-300`
  - 预计耗时：30分钟
  - 验证：单元测试
  
- [ ] **TODO 2**: 新增 SerializerBase.cj 的 `writeFloat64()` 方法
  - 位置：插入到 `writeFloat32()` 后面（约行 301）
  - 预计耗时：30分钟
  - 验证：单元测试

- [ ] **TODO 3**: 编写单元测试验证 Float32/Float64 序列化正确性
  - 位置：`/home/wentao/repo/cbg/idlize/external/interop/tests/`
  - 预计耗时：1小时
  - 验证标准：
    - ✅ `writeFloat32(3.14f)` 输出 4 字节 IEEE 754
    - ✅ `writeFloat64(3.141592653589793)` 输出 8 字节 IEEE 754
    - ✅ 与 ArkTS 版本输出字节序列完全一致

### 任务 2：提供可用的测试子集（0.5天）

- [ ] **TODO 7**: 从 CBG IDL 输出中提取测试子集到 `tests/cangjie-idl-subset/`（根据《接口使用分析报告.md》）
  - 源目录：`/home/wentao/repo/cbg/idlize/scraper/out/idl/`
  - 目标目录：`tests/cangjie-idl-subset/`
  - 预计耗时：30分钟
  - 核心组件：
    - 布局：Column, Row, Stack, Flex
    - 基础UI：Text, Button, Image
    - 列表：List
    - 对话框：CustomDialogController
    - 通用类型：Resource, Length, Position

### 任务 3：生成流程输入改为 IDL（2-3天）

- [ ] **TODO 4**: 确认 CBG IDL 文件中的类型信息是否明确（f64/f32/i32），并定位代码生成器中的 writer 选择逻辑
  - 检查 CBG 的 IDL：`/home/wentao/repo/cbg/idlize/scraper/out/idl/`
  - 预计耗时：1小时
  - 关键文件：
    - `arkui/component/text.idl` - 检查 selection 方法参数类型
    - `arkui/component/button.idl` - 检查 fontSize 参数类型

- [ ] **TODO 5**: 实现基于 IDL 类型的直接映射逻辑（selectWriterByIdlType: f64→writeFloat64, f32→writeFloat32）
  - 位置：`arkgen/libohos/src/peer-generation/` 或 `core/src/LanguageWriters/`
  - 预计耗时：3小时
  - 映射表：
    - `f64` / `double` → `writeFloat64()`
    - `f32` / `float` → `writeFloat32()`
    - `i32` / `long` → `writeInt32()`
    - `boolean` → `writeBoolean()`
    - `DOMString` → `writeString()`

- [ ] **TODO 6**: 修改 Cangjie ArgConvertor 使生成代码使用正确的 writer 方法
  - 预计耗时：2小时
  - 关键：使用 IDL 类型信息直接映射，而非推断

- [ ] **TODO 8**: 使用 CBG IDL 作为输入，重新生成 Cangjie 代码并编译验证
  - 输入：CBG 的 IDL 子集
  - 预计耗时：2小时
  - 验证：
    - ✅ 生成的代码使用正确的 writer（`writeFloat64` 而非 `writeNumber`）
    - ✅ 编译 0 错误

### 验证阶段（2-3天）

- [ ] **TODO 9**: Buffer 格式对比验证（CJ 序列化 vs C++ 反序列化）
  - 工具：添加日志打印 buffer 内容
  - 预计耗时：3小时
  - 验证：Buffer 格式完全对齐

- [ ] **TODO 10**: 真机运行验证（重点测试 selection、fontSize 等 Float64 参数方法）
  - 替换 cangjieapi 中的生成代码
  - 部署到真机
  - 预计耗时：4小时
  - 验证组件：
    - ✅ Text (selection 方法)
    - ✅ Button (fontSize 等浮点参数)
    - ✅ Checkbox (selectedColor)

---

## 实施计划

### 时间线（总计：4-6 工作日）

```
任务 1: 补齐仓颉序列化能力 (1-2天)
├── Day 1
│   ├── 上午：TODO 1 - 修复 writeFloat32()
│   ├── 上午：TODO 2 - 新增 writeFloat64()
│   └── 下午：TODO 3 - 编写单元测试
│
任务 2: 提供可用的测试子集 (0.5天)
├── Day 2 上午
│   └── TODO 7 - 从 CBG IDL 提取子集
│
任务 3: 生成流程输入改为 IDL (2-3天)
├── Day 2 下午
│   └── TODO 4 - 确认 IDL 类型信息，定位 writer 选择逻辑
│
├── Day 3
│   ├── 上午：TODO 5 - 实现 IDL 类型映射逻辑
│   └── 下午：TODO 6 - 修改 Cangjie ArgConvertor
│
├── Day 4
│   └── TODO 8 - 使用 CBG IDL 重新生成代码并验证
│
验证阶段 (2-3天)
├── Day 5
│   ├── 上午：TODO 9 - Buffer 格式对比验证
│   └── 下午：准备真机环境
│
├── Day 6
│   └── TODO 10 - 真机运行验证
```

### 里程碑

| 里程碑 | 完成标准 | 预计完成时间 |
|--------|---------|-------------|
| M1: 序列化能力补齐 | SerializerBase 测试通过 | Day 1 |
| M2: IDL 子集就绪 | 测试子集可用 | Day 2 |
| M3: 流程切换完成 | 使用 IDL 生成代码成功 | Day 4 |
| M4: 真机验证通过 | 组件正常运行 | Day 6 |

---

## 验证方案

### 验证层次

```
Layer 1: 单元测试
   ├── SerializerBase.writeFloat32()
   ├── SerializerBase.writeFloat64()
   └── 字节序列对比
         ↓
Layer 2: 代码生成测试
   ├── 生成的 Peer 代码检查
   ├── writer 方法选择正确性
   └── 编译无错误
         ↓
Layer 3: Buffer 格式验证
   ├── CJ 序列化输出
   ├── C++ 反序列化输入
   └── 字节对字节对比
         ↓
Layer 4: 真机运行测试
   ├── 组件渲染正常
   ├── 属性设置生效
   └── 无运行时错误
```

### 测试用例

#### 用例 1：writeFloat32() 验证

**输入**：
```cj
let serializer = SerializerBase.hold()
serializer.writeFloat32(3.14f)
let buffer = serializer.asBuffer()
```

**期望输出**（Hex）：
```
C3 F5 48 40  // IEEE 754 little-endian: 3.14
```

**验证方法**：
```cj
assert(buffer[0] == 0xC3)
assert(buffer[1] == 0xF5)
assert(buffer[2] == 0x48)
assert(buffer[3] == 0x40)
```

#### 用例 2：writeFloat64() 验证

**输入**：
```cj
serializer.writeFloat64(3.141592653589793)
```

**期望输出**（Hex）：
```
18 2D 44 54 FB 21 09 40  // IEEE 754 little-endian: π
```

#### 用例 3：selection 方法验证

**生成的代码**：
```cj
public func selectionAttribute(selectionStart: Float64, selectionEnd: Float64): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeFloat64(selectionStart)  // ✅
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeFloat64(selectionEnd)    // ✅
    ArkUIGeneratedNativeModule._TextAttribute_setSelection(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}
```

**调用**：
```cj
textPeer.selectionAttribute(0.0, 10.0)
```

**期望 Buffer**：
```
[03]                                    // RuntimeType.OBJECT
[00 00 00 00 00 00 00 00]              // 0.0 (Float64)
[03]                                    // RuntimeType.OBJECT
[00 00 00 00 00 00 24 40]              // 10.0 (Float64)
```

**C++ 反序列化**：
```cpp
int8_t rt1 = buffer.readInt8();        // 3 (OBJECT)
double start = buffer.readFloat64();   // 0.0
int8_t rt2 = buffer.readInt8();        // 3 (OBJECT)
double end = buffer.readFloat64();     // 10.0
```

#### 用例 4：对比 ArkTS vs Cangjie

**相同的输入**：
```typescript
// ArkTS
serializer.writeFloat64(123.456)

// Cangjie
serializer.writeFloat64(123.456)
```

**验证**：
- 两者输出的字节序列必须完全相同
- 使用 hex dump 工具对比

### 自动化测试脚本

**位置**：`/home/wentao/repo/our_idlize/idlize/arkgen/tools/verify-serialization.sh`

```bash
#!/bin/bash

echo "=== Serialization Verification Test ==="

# Test 1: Float32
echo ""
echo "Test 1: writeFloat32(3.14)"
cjpm run test:writeFloat32
if [ $? -eq 0 ]; then
    echo "✅ PASS"
else
    echo "❌ FAIL"
    exit 1
fi

# Test 2: Float64
echo ""
echo "Test 2: writeFloat64(3.141592653589793)"
cjpm run test:writeFloat64
if [ $? -eq 0 ]; then
    echo "✅ PASS"
else
    echo "❌ FAIL"
    exit 1
fi

# Test 3: Code generation
echo ""
echo "Test 3: Generated code uses correct writer"
node tools/check-generated-code.js
if [ $? -eq 0 ]; then
    echo "✅ PASS"
else
    echo "❌ FAIL"
    exit 1
fi

echo ""
echo "=== All Tests Passed! ==="
```

---

## 风险评估

### 风险 1：Cangjie 语言能力限制 🔴

**风险描述**：
Cangjie 的 `Float32` 和 `Float64` 类型可能不支持 `writeLittleEndian()` 方法

**影响**：无法实现 `writeFloat32/64()`

**缓解方案**：
1. 查阅 Cangjie 标准库文档
2. 如果不支持，使用位操作手动转换：
   ```cj
   func floatToBytes(value: Float32): Array<UInt8> {
       // 使用 Cangjie 的 unsafe 操作或标准库方法
       // 或者调用 FFI 到 C++ 函数
   }
   ```
3. 最坏情况：通过 FFI 调用 C++ 实现

**概率**：中（30%）  
**优先级**：🔴 P0 - 需要立即验证

### 风险 2：代码生成器逻辑复杂 🟡

**风险描述**：
代码生成器的 writer 选择逻辑可能分散在多个文件中，修改点难以定位

**影响**：修改耗时超预期

**缓解方案**：
1. 先全局搜索 `writeNumber` 找到所有生成点
2. 逐个文件分析调用链
3. 如果逻辑过于复杂，考虑后处理脚本替换
4. 参考 CBG 的 ArkTS 生成逻辑

**概率**：高（60%）  
**优先级**：🟡 P1

### 风险 3：IDL 类型信息丢失 🟡

**风险描述**：
在 .d.ts → IDL → 代码生成的过程中，精确的类型信息（int vs float）可能丢失

**影响**：无法区分应该用 `writeInt32()` 还是 `writeFloat64()`

**缓解方案**：
1. 检查 CBG 生成的 IDL 文件，确认类型是 `f64` 还是 `number`
2. 如果 IDL 中是 `f64`，直接映射到 `writeFloat64()`
3. 如果 IDL 中是 `number`，需要增加元数据标注（如 `@precision float64`）
4. 默认策略：参数中的 `number` → `writeFloat64()`

**概率**：中（40%）  
**优先级**：🟡 P1

### 风险 4：C++ 反序列化兼容性 🟢

**风险描述**：
修改后的序列化格式可能与 C++ 反序列化不兼容

**影响**：运行时崩溃或数据错误

**缓解方案**：
1. 严格参考 CBG 的 ArkTS 实现
2. 使用相同的字节序（little-endian）
3. 详细的 buffer 格式对比测试
4. 真机验证前先在模拟器测试

**概率**：低（20%）  
**优先级**：🟢 P2

### 风险矩阵

| 风险 | 概率 | 影响 | 优先级 | 应对策略 |
|------|------|------|--------|---------|
| Cangjie 能力限制 | 中 | 高 | 🔴 P0 | 立即验证，准备 FFI 方案 |
| 生成器逻辑复杂 | 高 | 中 | 🟡 P1 | 充分调研，多种方案 |
| 类型信息丢失 | 中 | 中 | 🟡 P1 | 检查 IDL，增加元数据 |
| C++ 兼容性 | 低 | 高 | 🟢 P2 | 详细测试，参考 ArkTS |

---

## 附录

### A. 参考文档

| 文档 | 位置 | 用途 |
|------|------|------|
| 接口使用分析报告 | `/home/wentao/repo/our_idlize/接口使用分析报告.md` | IDL 子集提取依据 |
| 仓颉代码生成完整流程 | `doc_my/序列化适配/仓颉代码生成完整流程.md` | 生成流程参考 |
| CJ与ArkTS范式对比 | `doc_my/序列化适配/CJ与ArkTS代码生成范式对比分析.md` | 序列化对比 |
| ArkTS 序列化完整指南 | `cbg_docs/ARKTS_SERIALIZATION_COMPLETE_GUIDE.md` | ArkTS 序列化标准 |
| CBG 代码生成流程 | `cbg_docs/代码生成流程详细分析.md` | CBG 工具链参考 |

### B. 关键代码位置

| 组件 | 路径 | 说明 |
|------|------|------|
| CBG ArkTS SerializerBase | `/home/wentao/repo/cbg/idlize/external/interop/src/arkts/SerializerBase.ts` | 正确的实现参考 |
| CBG CJ SerializerBase | `/home/wentao/repo/cbg/idlize/external/interop/src/cangjie/SerializerBase.cj` | 需要修复的文件 |
| 我们的生成代码 | `/home/wentao/repo/our_idlize/idlize/arkgen/out/cangjie/generated/` | 验证生成结果 |
| 代码生成器核心 | `/home/wentao/repo/our_idlize/idlize/arkgen/libohos/src/peer-generation/printers/PeersPrinter.ts` | 需要修改的生成器 |
| CBG 生成的 IDL | `/home/wentao/repo/cbg/idlize/etsgen/out/idl/` | 正确的 IDL 输入源 |

### C. 联系人

| 角色 | 姓名 | 职责 |
|------|------|------|
| 项目负责人 | 文涛 | 整体规划和决策 |
| Cangjie 专家 | TBD | 语言特性支持 |
| C++ 专家 | TBD | 反序列化验证 |
| 测试工程师 | TBD | 真机验证 |

### D. 术语表

| 术语 | 全称 | 解释 |
|------|------|------|
| IDL | Interface Definition Language | 接口定义语言 |
| SerializerBase | - | 序列化基类 |
| DeserializerBase | - | 反序列化基类 |
| Peer | - | 组件的原生代理类 |
| Component | - | 用户 API 层的组件类 |
| FFI | Foreign Function Interface | 外部函数接口 |
| IEEE 754 | - | 浮点数标准 |
| Little-endian | - | 小端字节序 |
| Buffer | - | 二进制缓冲区 |
| RuntimeType | - | 运行时类型标记 |

### E. 快速参考

#### 浮点数十六进制表示

| 值 | Float32 (4 bytes) | Float64 (8 bytes) |
|---|-------------------|-------------------|
| 0.0 | `00 00 00 00` | `00 00 00 00 00 00 00 00` |
| 1.0 | `00 00 80 3F` | `00 00 00 00 00 00 F0 3F` |
| 3.14 | `C3 F5 48 40` | `1F 85 EB 51 B8 1E 09 40` |
| π | `DB 0F 49 40` | `18 2D 44 54 FB 21 09 40` |

#### Writer 方法速查

```cj
// 整数
writeInt8(value: Int8)      // 1 byte
writeInt32(value: Int32)    // 4 bytes
writeInt64(value: Int64)    // 8 bytes

// 浮点数
writeFloat32(value: Float32) // 4 bytes
writeFloat64(value: Float64) // 8 bytes  ← 需要新增

// 其他
writeBoolean(value: Bool)    // 1 byte
writeString(value: String)   // length-prefixed
writePointer(value: UInt64)  // 8 bytes

// 通用（运行时判断）
writeNumber(value: number)   // 5 bytes ([tag][value])
```

---

## 🎯 重要更新：输入源变更

### 变更说明

在文档创建后，经过讨论确定：

**输入源从 `.d.ts` 改为 CBG 生成的 IDL 文件** ✅

### 影响评估

| 方面 | 原方案 | 新方案 | 影响 |
|------|--------|--------|------|
| **输入** | .d.ts 文件 | CBG IDL 文件 | 🟢 简化 |
| **类型信息** | TypeScript `number` | IDL `f64`/`f32`/`i32` | 🟢 更明确 |
| **推断复杂度** | 需要推断 int vs float | 直接读取 IDL 类型 | 🟢 大幅降低 |
| **一致性** | 与 ArkTS 可能不同 | 与 ArkTS 完全相同 | 🟢 保证一致 |
| **实施难度** | 中等 | 较低 | 🟢 更容易 |
| **维护成本** | 需要维护 parser | 复用 CBG 工作 | 🟢 降低 |

### 关键优势

1. **类型精确**：`double selectionStart` → 直接知道用 `writeFloat64()`
2. **无需推断**：不用猜测 `number` 应该是整数还是浮点
3. **保证正确**：CBG 的 IDL 已验证，我们复用即可
4. **简化实施**：TODO-2 的工作量从 3 天降到 2 天

### 调整后的关键任务

**TODO-2.1** 现在变成：
- ~~从 .d.ts 推断类型~~ ❌
- 确认 IDL 文件中的类型 ✅ （更简单）

**TODO-2.3** 现在变成：
- ~~实现复杂的类型推断逻辑~~ ❌
- 实现简单的 IDL 类型映射 ✅ （一个 switch-case）

---

**文档版本**: v1.1  
**最后更新**: 2025-10-21（输入源变更）  
**下次审查**: 完成 M1 后更新


