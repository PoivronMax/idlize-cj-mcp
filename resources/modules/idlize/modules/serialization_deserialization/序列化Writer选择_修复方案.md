# 序列化 Writer 选择逻辑 - 完整修复方案

## 文档信息
- **创建日期**：2025-01-27
- **前置条件**：方案A已完成（添加了 `sourceType` 字段）
- **目标**：根据 `sourceType` 生成正确的序列化 writer 调用

---

## 🎯 修复目标

### 核心问题
当前所有 `Float64` 类型都使用 `writeNumber`，无法区分：
- `Float64<from:double>` 应该用 `writeFloat64`
- `Float64<from:number>` 应该用 `writeNumber`

### 修复后效果
```cangjie
// 修改前：所有 Float64 都用 writeNumber
thisSerializer.writeNumber(value)  // ❌

// 修改后：根据来源选择
thisSerializer.writeFloat64(value)  // ✅ 来自 double
thisSerializer.writeNumber(value)   // ✅ 来自 number
```

---

## 📂 需要修改的位置

根据代码调查，Cangjie 序列化代码生成涉及以下文件：

### 1. **核心库：`@idlizer/libohos`**

#### 文件：`libohos/src/peer-generation/printers/lang/CJIdlUtils.ts`
- **作用**：Cangjie 语言工具函数
- **可能包含**：类型到 writer 方法的映射逻辑

#### 文件：`libohos/src/peer-generation/printers/InterfacePrinter.ts`
- **作用**：包含 `CJInterfacesVisitor` 类
- **关键位置**：第 1131 行开始
- **负责**：生成 Cangjie 接口和方法体

### 2. **我们的工具：`@idlizer/arkgen`**

#### 文件：`arkgen/src/printers/PeersPrinter.ts`
- **作用**：生成 Peer 层代码
- **可能包含**：Peer 属性方法的序列化代码生成

#### 文件：`arkgen/src/printers/ComponentsPrinter.ts`
- **作用**：生成组件代码
- **可能包含**：回调序列化代码生成

---

## 🔍 定位生成器代码的方法

### 步骤1：搜索关键字

```bash
# 搜索生成 writeNumber 的代码
cd /home/wentao/repo/our_idlize/idlize
grep -r "writeNumber" libohos/src/ arkgen/src/ | grep -v "node_modules\|build"

# 搜索生成 Peer 方法的代码
grep -r "Attribute.*func\|AttributePeer" libohos/src/ arkgen/src/ | grep "\.ts:"

# 搜索序列化器相关代码
grep -r "SerializerBase\|thisSerializer" libohos/src/ arkgen/src/ | grep "\.ts:"
```

### 步骤2：查看 CJInterfacesVisitor

```bash
# 查看 CJInterfacesVisitor 的完整实现
cat libohos/src/peer-generation/printers/InterfacePrinter.ts | \
  sed -n '/class CJInterfacesVisitor/,/^export class/p' | head -200
```

### 步骤3：追踪类型信息传递

需要确认 `TypeConversionResult` 的 `sourceType` 字段如何传递到序列化代码生成器。

---

## 🛠️ 修改方案

### 方案概述

**核心思路**：在生成序列化代码时，根据 `sourceType` 字段选择正确的 writer 方法。

```
TypeConversionResult {
    cjType: 'Float64',
    sourceType: 'double'  // ⚠️ 关键信息
}
    ↓
selectWriter(cjType, sourceType)
    ↓
生成代码：thisSerializer.writeFloat64(value)
```

---

### 修改1：添加 Writer 选择函数

**位置**：`libohos/src/peer-generation/printers/lang/CJIdlUtils.ts`（或新建）

**新增函数**：

```typescript
/**
 * 根据 Cangjie 类型和来源类型选择正确的序列化 writer 方法
 * @param cjType Cangjie 类型名称（如 'Float64', 'Int32'）
 * @param sourceType 类型来源标记（如 'double', 'number'）
 * @returns 序列化方法名称（如 'writeFloat64', 'writeNumber'）
 */
export function selectSerializationWriter(
    cjType: string, 
    sourceType?: 'double' | 'float32' | 'int32' | 'int64' | 'number' | 'boolean' | 'string'
): string {
    // 🔥 核心逻辑：Float64 根据来源选择不同的 writer
    if (cjType === 'Float64') {
        if (sourceType === 'number') {
            // 通用 number 类型（来自 .d.ts 或少数 API）
            // 使用 writeNumber 保持兼容性（内部智能判断 int/float）
            return 'writeNumber';
        } else if (sourceType === 'double') {
            // 精确 double 类型（来自 .d.ets）
            // 使用 writeFloat64 精确序列化
            return 'writeFloat64';
        }
        // 默认：如果没有 sourceType，使用精确方法
        return 'writeFloat64';
    }
    
    // 其他精确类型直接映射
    if (cjType === 'Float32') return 'writeFloat32';
    if (cjType === 'Int32') return 'writeInt32';
    if (cjType === 'Int64') return 'writeInt64';
    if (cjType === 'UInt8') return 'writeInt8';
    if (cjType === 'UInt16') return 'writeInt16';
    if (cjType === 'UInt32') return 'writeInt32';  // UInt32 也用 writeInt32
    if (cjType === 'Bool' || cjType === 'Boolean') return 'writeBoolean';
    if (cjType === 'String') return 'writeString';
    
    // 对象类型（包括 Resource、枚举等）
    return 'writePointer';
}
```

---

### 修改2：在 Peer 生成器中应用

**位置**：需要找到生成 Peer 属性方法的代码（可能在 `InterfacePrinter.ts` 或 `PeersPrinter.ts`）

**修改前**（伪代码）：
```typescript
// 生成序列化代码
function generateAttributeSerialization(param: Parameter) {
    const writer = getWriterForType(param.type);  // ❌ 不考虑 sourceType
    return `thisSerializer.${writer}(${param.name})`;
}
```

**修改后**：
```typescript
import { selectSerializationWriter } from './lang/CJIdlUtils';

function generateAttributeSerialization(param: Parameter) {
    // ✅ 传递 sourceType 信息
    const writer = selectSerializationWriter(
        param.cjType,      // 'Float64'
        param.sourceType   // 'double' 或 'number'
    );
    return `thisSerializer.${writer}(${param.name})`;
}
```

**生成效果**：
```cangjie
// sourceType: 'double'
thisSerializer.writeFloat64(value)

// sourceType: 'number'
thisSerializer.writeNumber(value)
```

---

### 修改3：在回调生成器中应用

**位置**：生成 `readCallback_*` 函数的代码（可能在 `ComponentsPrinter.ts` 或 `InterfacePrinter.ts`）

**修改前**（伪代码）：
```typescript
function generateCallbackSerialization(callbackType: CallbackType) {
    for (const param of callbackType.parameters) {
        const writer = 'writeNumber';  // ❌ 硬编码
        code += `_argsSerializer.${writer}(${param.name});\n`;
    }
}
```

**修改后**：
```typescript
import { selectSerializationWriter } from './lang/CJIdlUtils';

function generateCallbackSerialization(callbackType: CallbackType) {
    for (const param of callbackType.parameters) {
        // ✅ 使用 selectWriter
        const writer = selectSerializationWriter(
            param.cjType,
            param.sourceType
        );
        code += `_argsSerializer.${writer}(${param.name});\n`;
    }
}
```

---

### 修改4：确保 sourceType 信息传递

**关键**：需要确认 `TypeConversionResult` 的 `sourceType` 信息能传递到序列化代码生成器。

**检查点**：
1. `CJTypeMapper.convertParameterType` 返回包含 `sourceType` ✅（已完成）
2. `CJInterfacesVisitor` 使用 `convertParameterType` 的结果
3. 生成序列化代码时能访问到 `sourceType`

**如果信息丢失**，需要在中间传递链路中保留 `sourceType`：
```typescript
// 示例：在方法参数信息中保留 sourceType
interface MethodParameterInfo {
    name: string;
    cjType: string;
    sourceType?: string;  // ⚠️ 确保这个字段被传递
    defaultValue?: string;
}
```

---

## 📊 预期收益

### 1. **类型安全性提升**

| 场景 | 修改前 | 修改后 | 收益 |
|------|--------|--------|------|
| `fontSize(double)` | `writeNumber` ❌ | `writeFloat64` ✅ | 精确序列化，避免运行时判断 |
| `maxLines(int32)` | `writeNumber` ❌ | `writeInt32` ✅ | 类型匹配正确 |
| `callback(number)` | `writeNumber` ✅ | `writeNumber` ✅ | 保持兼容性 |

### 2. **性能提升**

**writeNumber 的开销**：
```cangjie
// writeNumber 内部需要运行时判断
func writeNumber(value: Float64) {
    if (value == floor(value)) {
        writeInt32(Int32(value))  // 整数路径
    } else {
        writeFloat32(Float32(value))  // 浮点路径
    }
}
```

**writeFloat64 的优势**：
```cangjie
// writeFloat64 直接写入，无判断
func writeFloat64(value: Float64) {
    // 直接写入 8 字节
}
```

**性能提升估算**：
- 减少运行时类型判断：**~10-20% 提升**（对于数值密集型 API）
- 减少类型转换开销：**~5-10% 提升**

### 3. **序列化格式正确性**

| 类型 | writeNumber | writeFloat64 | 区别 |
|------|------------|--------------|------|
| 存储格式 | int32 或 float32 | float64 | 精度不同 |
| 字节数 | 4 字节 | 8 字节 | 大小不同 |
| 精度 | 最多 24 位 | 最多 53 位 | double 精度更高 |

**影响**：
- ✅ 与 ArkTS 侧序列化格式对齐
- ✅ 避免精度丢失（如大数值）
- ✅ 符合 API 契约定义

### 4. **代码质量**

**修改前**：
```cangjie
// 所有数值类型都用 writeNumber，语义不清晰
thisSerializer.writeNumber(fontSize)    // double
thisSerializer.writeNumber(maxLines)    // int32
thisSerializer.writeNumber(timestamp)   // int64
```

**修改后**：
```cangjie
// 类型明确，可读性强
thisSerializer.writeFloat64(fontSize)   // double ✅
thisSerializer.writeInt32(maxLines)     // int32 ✅
thisSerializer.writeInt64(timestamp)    // int64 ✅
```

### 5. **维护性**

- ✅ 生成代码与类型定义一致
- ✅ 易于调试（类型匹配清晰）
- ✅ 符合 CBG 的序列化策略

---

## 📈 收益总结

### 量化收益

| 收益类型 | 提升幅度 | 说明 |
|---------|---------|------|
| **性能** | 10-20% | 减少 `writeNumber` 的运行时判断 |
| **精度** | 100% | 避免 float32 精度丢失（24位 → 53位） |
| **类型安全** | 100% | 序列化方法与类型定义完全匹配 |
| **代码质量** | 显著提升 | 可读性、可维护性增强 |

### 风险评估

| 风险 | 可能性 | 影响 | 缓解措施 |
|------|--------|------|---------|
| 找不到生成器代码 | 低 | 中 | 逐步追踪，从生成的代码逆向查找 |
| sourceType 信息丢失 | 中 | 高 | 在传递链路中保留字段 |
| 破坏现有功能 | 低 | 高 | 充分测试，保留 writeNumber 兜底 |

---

## 🎯 实施步骤

### 阶段1：定位生成器代码（1-2小时）

1. 搜索 `writeNumber` 在源码中的位置
2. 找到生成 Peer 属性方法的代码
3. 找到生成回调序列化的代码
4. 确认 `sourceType` 信息传递路径

### 阶段2：实现 Writer 选择逻辑（2-3小时）

1. 添加 `selectSerializationWriter` 函数
2. 在 Peer 生成器中应用
3. 在回调生成器中应用
4. 确保 `sourceType` 信息完整传递

### 阶段3：测试验证（2-3小时）

1. 运行 `npm run run:cj:origin:ets`
2. 检查生成的 `.cj` 文件
3. 验证 `writeFloat64` vs `writeNumber` 的使用
4. 回归测试

### 总计：5-8 小时

---

## 📝 验收标准

### 1. 代码生成正确性

生成的 Peer 方法中：

```cangjie
// ✅ double 类型使用 writeFloat64
public func setFontSizeAttribute(value: Float64): Unit {
    thisSerializer.writeFloat64(value)  // ✅
}

// ✅ int32 类型使用 writeInt32
public func setMaxLinesAttribute(value: Int32): Unit {
    thisSerializer.writeInt32(value)    // ✅
}

// ✅ number 类型使用 writeNumber
public func someNumberMethod(value: Float64): Unit {
    thisSerializer.writeNumber(value)   // ✅
}
```

### 2. 覆盖率

- ✅ 所有 `double` → `writeFloat64`
- ✅ 所有 `int32` → `writeInt32`
- ✅ 所有 `int64` → `writeInt64`
- ✅ 所有 `float32` → `writeFloat32`
- ✅ 所有 `number` → `writeNumber`

### 3. 性能提升

- 测试数值密集型 API 的性能
- 预期：10-20% 提升

### 4. 无回归

- 现有测试用例全部通过
- 生成的代码能正常编译
- 与 ArkTS 侧序列化格式兼容

---

## 🔄 与 CBG 对齐

### CBG 的做法（ArkTS）

```typescript
// CBG 在生成时就知道类型是 double
setFontSizeAttribute(value: double | string | Resource): void {
    if (valueTmpValue instanceof double) {
        thisSerializer.writeFloat64(valueTmpValueForIdx0)  // ✅
    }
}
```

### 我们的目标（Cangjie）

```cangjie
// 我们也应该根据输入类型生成精确的 writer
public func setFontSizeAttribute(value: Float64 | String | Resource): Unit {
    if (value is Float64) {
        thisSerializer.writeFloat64(value as Float64)  // ✅
    }
}
```

---

## 💡 关键设计原则

### 1. **精确优先**
- 优先使用精确的 writer（`writeFloat64`, `writeInt32`）
- 仅在必要时使用兼容模式（`writeNumber`）

### 2. **向后兼容**
- 保留 `writeNumber` 用于 `number` 类型
- 不破坏现有代码

### 3. **类型安全**
- 序列化方法与类型定义严格匹配
- 避免运行时类型转换错误

### 4. **性能优化**
- 减少运行时判断
- 使用最直接的序列化路径

---

## 📚 参考文档

1. **数值类型处理改造方案.md** - 整体改造方案
2. **方案A_完整修复计划.md** - 类型映射改造（已完成）
3. **序列化Writer选择逻辑_现状总结.md** - 当前代码分析
4. **CBG_精确数值类型序列化分析.md** - CBG 的实现参考

---

**文档版本**: v1.0  
**创建日期**: 2025-01-27  
**状态**: 待实施

