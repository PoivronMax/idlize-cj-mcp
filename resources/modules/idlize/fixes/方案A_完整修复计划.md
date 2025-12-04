# 方案 A：完全移除数值类型推断逻辑 - 详细修复计划

## 文档信息
- **方案名称**：方案 A（激进方案）
- **创建日期**：2025-01-27
- **目标**：完全移除 `CJNumberConversion.ts` 及其推断逻辑，改为基于 `.d.ets` 精确类型的直接映射
- **适用范围**：仅支持 `.d.ets` 输入模式

---

## 📋 改造目标

### 核心目标
完全移除 `CJNumberConversion.ts` 的推断逻辑，改为基于 `.d.ets` 精确类型的直接映射，同时保持联合类型分支的正确性。

### 设计理念
- **.d.ets 输入已包含精确类型**：`double`、`int32`、`int64`、`float32` 已由 CBG 精确标注
- **无需重复推断**：避免在工具侧再次基于属性名进行类型猜测
- **简化维护**：减少 ~300 行推断规则代码，降低维护成本
- **提升性能**：去除运行时的字符串匹配开销

### 预期收益
- **代码量减少**：删除 293 行推断逻辑代码
- **逻辑简化**：类型映射从"属性名推断"变为"直接映射"
- **性能提升**：无字符串匹配和正则运算开销
- **可维护性增强**：类型映射规则清晰明确，无复杂的语义判断

---

## 🔧 详细修改步骤

### **步骤 1：修改 `TypeConversionResult` 接口**

#### 📍 文件位置
`src/declaration/CJTypeMapper.ts` 第 26-35 行

#### 🎯 修改原因
需要在类型转换结果中增加 `sourceType` 字段，用于标记类型的来源（`double` vs `number`），以便后续序列化时选择正确的 writer 方法：
- `Float64<from:double>` → 使用 `writeFloat64`
- `Float64<from:number>` → 使用 `writeNumber`（保持兼容性）

#### 📝 修改内容

**当前代码**：
```typescript
export interface TypeConversionResult {
    cjType?: idl.IDLType | string;
    defaultValue?: string;
    overloads?: Array<{ cjType: idl.IDLType | string; defaultValue?: string; useOption?: boolean }>;
    error?: string;
    isFromUnionOverload?: boolean;
}
```

**修改为**：
```typescript
export interface TypeConversionResult {
    cjType?: idl.IDLType | string;
    defaultValue?: string;
    // 🔥 新增：标记类型来源，用于序列化时选择正确的 writer
    sourceType?: 'double' | 'float32' | 'int32' | 'int64' | 'number' | 'boolean' | 'string';
    overloads?: Array<{ 
        cjType: idl.IDLType | string; 
        defaultValue?: string; 
        useOption?: boolean;
        // 🔥 新增：overloads 中也需要 sourceType
        sourceType?: 'double' | 'float32' | 'int32' | 'int64' | 'number' | 'boolean' | 'string';
    }>;
    error?: string;
    isFromUnionOverload?: boolean;
}
```

#### ✅ 预期效果
- 所有类型转换结果都可以携带 `sourceType` 信息
- 为后续序列化 writer 选择提供依据

---

### **步骤 2：在 `convertParameterType` 中添加精确类型映射**

#### 📍 文件位置
`src/declaration/CJTypeMapper.ts` 第 316 行之后

#### 🎯 修改原因
这是核心改造：将原本基于属性名的"推断"逻辑，替换为基于 IDL 类型的"直接映射"逻辑。

**设计思路**：
1. **精确类型优先**：先检查是否为 `IDLI32Type`、`IDLI64Type`、`IDLF32Type`、`IDLF64Type` 等精确类型
2. **直接映射**：精确类型直接映射到对应的 Cangjie 类型，无需推断
3. **兜底策略**：仅当遇到通用的 `IDLNumberType` 时，才统一按 `Float64<from:number>` 处理
4. **标记来源**：所有数值类型都添加 `sourceType` 字段

**为什么这样设计？**
- `.d.ets` 中的 `double` 已经明确是双精度浮点，无需再猜测
- `.d.ets` 中的 `int32` 已经明确是 32 位整数，无需基于属性名判断
- 只有极少数 `number` 类型（如 Canvas API）才需要兜底处理

#### 📝 修改内容

**在以下位置插入代码**：
```typescript
const baseType = this.extractBaseType(paramType);

// 调试信息：记录类型检测
const typeDisplayName = this.getTypeDisplayName(baseType);
this.debugLog(`Converting ${paramName}: ${typeDisplayName}, isOptional: ${isOptional}`);

// ⬇️⬇️⬇️ 在这里插入新代码 ⬇️⬇️⬇️

let result: TypeConversionResult;
```

**插入的代码**：
```typescript
// 🔥🔥🔥 新增：精确数值类型直接映射（替代推断逻辑）
// 精确类型优先路径：直接映射，不走推断

if (baseType === idl.IDLI32Type) {
    // 32位整数：int32 → Int32
    return { 
        cjType: 'Int32', 
        defaultValue: DEFAULT_VALUES.INT32,  // '0'
        sourceType: 'int32'
    };
}

if (baseType === idl.IDLI64Type) {
    // 64位整数：int64 → Int64
    return { 
        cjType: 'Int64', 
        defaultValue: DEFAULT_VALUES.INT64,  // '0'
        sourceType: 'int64'
    };
}

if (baseType === idl.IDLF32Type) {
    // 单精度浮点：float32 → Float32
    return { 
        cjType: 'Float32', 
        defaultValue: '0.0',
        sourceType: 'float32'
    };
}

if (baseType === idl.IDLF64Type) {
    // 双精度浮点：double → Float64
    return { 
        cjType: 'Float64', 
        defaultValue: DEFAULT_VALUES.FLOAT64,  // '1.0'
        sourceType: 'double'  // ⚠️ 注意：标记为 'double' 不是 'f64'
    };
}

if (baseType === idl.IDLNumberType) {
    // 兜底策略：通用 number 类型（极少数场景，如 Canvas/Gesture）
    // 这些 API 没有被 CBG 精确化，说明上游也不确定具体类型
    // 统一按 Float64 处理，但标记为 'number' 以便后续序列化用 writeNumber
    this.debugLog(`⚠️ Found generic 'number' type for: ${paramName} (fallback to Float64)`);
    return { 
        cjType: 'Float64', 
        defaultValue: DEFAULT_VALUES.FLOAT64,
        sourceType: 'number'  // ⚠️ 关键区别：标记为 'number'
    };
}
```

#### ✅ 预期效果
- `.d.ets` 中的 `double fontSize` → `Float64<sourceType:'double'>`
- `.d.ets` 中的 `int32 maxLines` → `Int32<sourceType:'int32'>`
- `.d.ets` 中的 `int64 deviceId` → `Int64<sourceType:'int64'>`
- 极少数 `number` → `Float64<sourceType:'number'>`

---

### **步骤 3：删除原有的 number 类型处理分支**

#### 📍 文件位置
`src/declaration/CJTypeMapper.ts` 约第 735 行

#### 🎯 修改原因
原有代码中有一个 `isNumberType` 判断分支，会调用 `convertNumberType` 方法进行推断。由于步骤 2 已经处理了所有数值类型（包括 `IDLNumberType`），这个分支已经**永远不会被执行**，应该删除以避免代码冗余。

#### 📝 修改内容

**找到并删除以下代码**：
```typescript
// ❌ 删除这3行（已在步骤2处理）
if (this.isNumberType(baseType)) {
    return this.convertNumberType(baseType, paramName);
}
```

#### ✅ 预期效果
- 代码逻辑更清晰
- 避免混淆（明确所有数值类型都在步骤2处理）

---

### **步骤 4：修改联合类型收敛规则中的推断调用**

#### 📍 文件位置
`src/declaration/CJTypeMapper.ts` 的 `applyUnionConvergenceRules` 方法

#### 🎯 修改原因
联合类型处理逻辑中有多处调用 `convertNumberProperty` 进行推断，需要替换为固定的映射规则。

**为什么不能保留推断？**
1. 联合类型中的 `number` 通常来自兼容性需求（如 `space?: string | number`）
2. 这些 `number` 没有被 CBG 精确化，说明上游也不确定具体类型
3. 统一按 `Float64<from:number>` 处理最安全，后续用 `writeNumber` 序列化

---

#### 🔹 **4.1 修改 `string | number` 重载逻辑**

**位置**：约第 493-514 行

**原代码**：
```typescript
// 优先级 7: string | number → 重载
if (flags.hasString && flags.hasNumber) {
    console.log(`[CJTypeMapper] Rule: String+Number overloads`);
    try {
        const numMapping: NumberConversionResult = convertNumberProperty({ propertyName: paramName, isOptional });
        return { 
            overloads: [
                { cjType: numMapping.cjType, defaultValue: numMapping.defaultValue },
                { cjType: 'String', defaultValue: DEFAULT_VALUES.RESOURCE_STR }
            ],
            isFromUnionOverload: true
        };
    } catch {
        return { 
            overloads: [
                { cjType: 'Float64', defaultValue: DEFAULT_VALUES.FLOAT64 },
                { cjType: 'String', defaultValue: DEFAULT_VALUES.RESOURCE_STR }
            ],
            isFromUnionOverload: true
        };
    }
}
```

**修改为**：
```typescript
// 优先级 7: string | number → 重载（固定为 Float64）
if (flags.hasString && flags.hasNumber) {
    console.log(`[CJTypeMapper] Rule: String+Number overloads (fixed Float64)`);
    return { 
        overloads: [
            { 
                cjType: 'Float64', 
                defaultValue: DEFAULT_VALUES.FLOAT64,
                sourceType: 'number'  // ⚠️ 联合类型中的 number 标记为 'number'
            },
            { 
                cjType: 'String', 
                defaultValue: DEFAULT_VALUES.RESOURCE_STR 
            }
        ],
        isFromUnionOverload: true
    };
}
```

**修改原因**：
- 原逻辑尝试基于属性名推断 `number` 的具体类型（Int32/Float64/Int64）
- 但联合类型 `string | number` 通常用于兼容性，类型不明确
- 统一用 `Float64<from:number>` 最安全，覆盖范围最广

---

#### 🔹 **4.2 修改最终兜底的 number 处理**

**位置**：约第 537-545 行

**原代码**：
```typescript
// 2) 数字场景 —— 使用 number 语义推断
if (flags.hasNumber) {
    try {
        const numMapping: NumberConversionResult = convertNumberProperty({ propertyName: paramName, isOptional: true });
        return { cjType: numMapping.cjType, defaultValue: numMapping.defaultValue };
    } catch {
        return { cjType: 'Float64', defaultValue: DEFAULT_VALUES.FLOAT64 };
    }
}
```

**修改为**：
```typescript
// 2) 数字场景 —— 统一兜底为 Float64
if (flags.hasNumber) {
    this.debugLog(`Union fallback: number branch -> Float64<from:number>`);
    return { 
        cjType: 'Float64', 
        defaultValue: DEFAULT_VALUES.FLOAT64,
        sourceType: 'number'  // ⚠️ 标记为 'number'
    };
}
```

**修改原因**：
- 这是联合类型处理的最终兜底分支
- 无法判断具体类型时，统一用 `Float64` 最安全
- 标记为 `'number'` 以便后续用 `writeNumber` 保持兼容性

---

#### 🔹 **4.3 修改 `Number | Array<Number>` 分支**

**位置**：约第 480-485 行

**原代码**：
```typescript
// 优先级 5: Number | Array<Number> → Array<Int32/Int64>
if (flags.hasNumber && flags.hasArray && !flags.hasString) {
    const elem = flags.isIndexOrCount ? 'Int32' : 'Int64';
    console.log(`[CJTypeMapper] Rule: Number array convergence -> Array<${elem}>`);
    return { cjType: idl.createReferenceType('Array', [idl.createReferenceType(elem)]), defaultValue: '[]' };
}
```

**修改为**：
```typescript
// 优先级 5: Number | Array<Number> → Array<Float64>
if (flags.hasNumber && flags.hasArray && !flags.hasString) {
    console.log(`[CJTypeMapper] Rule: Number array convergence -> Array<Float64>`);
    return { 
        cjType: idl.createReferenceType('Array', [idl.createReferenceType('Float64')]), 
        defaultValue: '[]',
        sourceType: 'number'  // ⚠️ 数组元素为 number
    };
}
```

**修改原因**：
- 原逻辑根据 `isIndexOrCount` 标志判断元素类型（Int32 或 Int64）
- 但 `isIndexOrCount` 依赖属性名推断，已被删除
- 统一用 `Float64` 最安全，覆盖整数和浮点场景

---

### **步骤 5：删除 `convertNumberType` 方法**

#### 📍 文件位置
`src/declaration/CJTypeMapper.ts` 第 838-856 行

#### 🎯 修改原因
该方法是 `convertNumberProperty` 的唯一调用入口，删除 `CJNumberConversion.ts` 后，此方法失去作用，应一并删除。

#### 📝 修改内容

**删除整个方法**：
```typescript
// ❌ 删除整个方法（约19行）
private convertNumberType(baseType: idl.IDLType, paramName: string): TypeConversionResult {
    try {
        const result: NumberConversionResult = convertNumberProperty({
            propertyName: paramName,
            isOptional: true
        });

        return {
            cjType: result.cjType,
            defaultValue: result.defaultValue
        };
    } catch (error) {
        return {
            cjType: 'Int64',
            defaultValue: DEFAULT_VALUES.INT64,
            error: `Number conversion failed: ${error}`
        };
    }
}
```

#### ✅ 预期效果
- 代码更简洁
- 删除无用的中间层调用

---

### **步骤 6：删除 import 语句**

#### 📍 文件位置
`src/declaration/CJTypeMapper.ts` 第 3 行

#### 🎯 修改原因
`CJNumberConversion` 模块即将被删除，相关的 import 语句必须清理，否则会导致编译错误。

#### 📝 修改内容

**删除**：
```typescript
// ❌ 删除整行
import { convertNumberProperty, NumberConversionInput, NumberConversionResult } from './CJNumberConversion';
```

#### ✅ 预期效果
- 清除对已删除模块的依赖
- 通过编译检查

---

### **步骤 7：清理 `ComponentsPrinter.ts` 的 import**

#### 📍 文件位置
`src/printers/ComponentsPrinter.ts` 第 57 行

#### 🎯 修改原因
需要检查该文件是否实际使用了 `convertNumberProperty`：
- 如果只是 import 但未使用 → 直接删除 import
- 如果有实际使用 → 需要重写相关逻辑（但根据代码扫描，该文件未实际使用）

#### 📝 验证方法

**先检查是否有实际使用**：
```bash
grep -n "convertNumberProperty" src/printers/ComponentsPrinter.ts
```

**预期结果**：
```
57:import { convertNumberProperty } from '../declaration/CJNumberConversion'
```

**结论**：只有 import 行，无实际使用，可以删除。

#### 📝 修改内容

**删除**：
```typescript
// ❌ 删除（该文件中未实际使用）
import { convertNumberProperty } from '../declaration/CJNumberConversion'
```

#### ✅ 预期效果
- 清除无用的 import
- 代码更清爽

---

### **步骤 8：删除 `CJNumberConversion.ts` 文件**

#### 📍 文件位置
`src/declaration/CJNumberConversion.ts`

#### 🎯 修改原因
这是整个方案的核心目标：删除基于属性名推断数值类型的全部逻辑。

**该文件的功能**：
- 共 293 行代码
- 包含复杂的属性名匹配规则（正则、字符串包含判断等）
- 基于属性名推断 `number` 应该映射为 `Length`、`Float64`、`Int32` 还是 `Int64`
- 提供默认值和单位选择逻辑

**为什么要删除？**
1. `.d.ets` 输入已包含精确类型，推断逻辑完全冗余
2. 推断规则可能与 `.d.ets` 实际类型冲突
3. 维护成本高（需要不断补充新的属性名规则）
4. 性能开销（运行时字符串匹配和正则运算）

#### 📝 修改内容

**执行删除**：
```bash
rm src/declaration/CJNumberConversion.ts
```

#### ✅ 预期效果
- 删除 293 行推断逻辑代码
- 代码库更简洁
- 类型映射逻辑更清晰

---

### **步骤 9：修改 `ArkoalaInterfacePrinter.ts` 的反向映射**

#### 📍 文件位置
`src/printers/ArkoalaInterfacePrinter.ts` 第 157 行

#### 🎯 修改原因
`toIdlTypeFromCjString` 函数负责将 Cangjie 类型字符串反向映射为 IDL 类型。原代码中 `'Float64'` 被映射为通用的 `IDLNumberType`，这会导致精确类型信息丢失。

**问题分析**：
```
Cangjie 侧：Float64 (来自 double)
    ↓ 错误的反向映射
IDL 侧：IDLNumberType (通用 number)
    ↓ 精确类型丢失！
```

**正确的映射**：
```
Cangjie 侧：Float64 (来自 double)
    ↓ 正确的反向映射
IDL 侧：IDLF64Type (精确 f64)
    ↓ 保持精确类型！
```

#### 📝 修改内容

**原代码**：
```typescript
function toIdlTypeFromCjString(cj: string): idl.IDLType {
    switch (cj) {
        case 'Float64': return idl.IDLNumberType  // ⚠️ 问题：退化为通用 number
        case 'Float32': return idl.IDLF32Type
        case 'Int32':   return idl.IDLI32Type
        case 'Int64':   return idl.IDLI64Type
        // ...
    }
}
```

**修改为**：
```typescript
function toIdlTypeFromCjString(cj: string): idl.IDLType {
    switch (cj) {
        case 'Float64': return idl.IDLF64Type     // 🔥 修改：保留精确类型 f64
        case 'Float32': return idl.IDLF32Type
        case 'Int32':   return idl.IDLI32Type
        case 'Int64':   return idl.IDLI64Type
        case 'UInt8':   return idl.IDLU8Type
        case 'UInt16':  return idl.IDLU16Type
        case 'UInt32':  return idl.IDLU32Type
        case 'Bool':    return idl.IDLBooleanType
        case 'String':  return idl.IDLStringType
        case 'Unit':    return idl.IDLVoidType
        case 'Array<UInt8>': return idl.IDLBufferType
        default:        return idl.createReferenceType(cj)
    }
}
```

#### ✅ 预期效果
- Cangjie 的 `Float64` 类型在反向映射时保持为精确的 `IDLF64Type`
- 与输入的 `double` 类型一致，避免类型精度丢失

---

## ✅ 验证清单

### 1. 编译验证
```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen
npm run compile
```
**预期结果**：
- ✅ 无编译错误
- ✅ 无 TypeScript 类型错误
- ✅ 所有依赖正确解析

### 2. 功能验证
```bash
npm run run:cj:origin:ets
```
**预期结果**：
- ✅ 成功生成 Cangjie 代码
- ✅ 控制台应很少出现 "Found generic 'number' type" 日志（仅极少数场景）
- ✅ 无运行时错误

### 3. 生成结果检查
```bash
# 检查精确类型映射
grep -r "Int32" out/cangjie/generated_ets/ | head -10
grep -r "Int64" out/cangjie/generated_ets/ | head -10
grep -r "Float64" out/cangjie/generated_ets/ | head -10

# 检查 button.cj 中的 maxLines（应为 Int32）
grep -A 5 "maxLines" out/cangjie/generated_ets/sig/*/arkui/generated/component/button.cj

# 检查 text.cj 中的 fontSize（应为 Float64）
grep -A 5 "fontSize" out/cangjie/generated_ets/sig/*/arkui/generated/component/text.cj
```

**预期结果**：
- ✅ `maxLines` 类型为 `Int32`
- ✅ `fontSize` 类型为 `Float64`
- ✅ 类型映射符合 `.d.ets` 声明

### 4. 日志验证
```bash
npm run run:cj:origin:ets 2>&1 | grep "Found generic 'number'"
```
**预期结果**：
- ✅ 很少出现（< 10 次）
- ✅ 仅出现在 `textPicker.selected`、`windowScene.fraction` 等少数场景

### 5. 回归测试（可选）
```bash
# 测试旧的 DTS 模式（预期：行为会改变）
npm run run:cj:origin

# 对比新旧生成结果
diff -r out/cangjie/generated/ out/cangjie/generated_ets/
```
**预期结果**：
- ⚠️ DTS 模式可能失败或行为改变（这是预期的，因为已删除推断逻辑）
- ✅ ETS 模式生成的代码类型更精确

---

## 📊 改造影响总结

| 改动点 | 文件 | 行数变化 | 行为变化 |
|--------|------|---------|---------|
| 删除推断模块 | `CJNumberConversion.ts` | -293 | 不再基于属性名推断类型 |
| 添加接口字段 | `CJTypeMapper.ts` | +5 | 增加 `sourceType` 字段 |
| 精确类型映射 | `CJTypeMapper.ts` | +50 | 新增直接映射逻辑 |
| 删除推断调用 | `CJTypeMapper.ts` | -3 | 删除 `isNumberType` 分支 |
| 删除推断方法 | `CJTypeMapper.ts` | -19 | 删除 `convertNumberType` 方法 |
| 修改联合类型 | `CJTypeMapper.ts` | ~30 | 联合类型固定为 `Float64` |
| 删除 import | `CJTypeMapper.ts` | -1 | 移除对 `CJNumberConversion` 的引用 |
| 删除 import | `ComponentsPrinter.ts` | -1 | 移除无用 import |
| 修改反向映射 | `ArkoalaInterfacePrinter.ts` | ~1 | `Float64` 保持精确类型 |
| **总计** | | **-261 行** | **代码更简洁** |

---

## 🎯 类型映射规则对比

### 改造前（基于推断）
```
.d.ts 输入: number
    ↓
属性名推断：
  - maxLines → Int32 (包含 "maxLines")
  - fontSize → Float64 (包含 "fontSize")
  - timestamp → Int64 (包含 "timestamp")
  - opacity → Float64 (包含 "opacity")
    ↓
Cangjie 输出: Int32/Float64/Int64
```

### 改造后（基于精确类型）
```
.d.ets 输入: double / int32 / int64
    ↓
直接映射：
  - double → Float64<sourceType:'double'>
  - int32 → Int32<sourceType:'int32'>
  - int64 → Int64<sourceType:'int64'>
  - number → Float64<sourceType:'number'> (兜底)
    ↓
Cangjie 输出: Int32/Float64/Int64 + sourceType
```

---

## 💡 关键设计决策说明

### 1. 为什么联合类型中的 `number` 标记为 `'number'` 而不推断？

**问题场景**：
```typescript
// .d.ets 中的联合类型
space?: string | number;
```

**设计决策**：
- 这些 `number` 没有被 CBG 精确化为 `double`/`int32` 等
- 说明上游（CBG）也不确定具体应该是什么类型
- 统一按 `Float64<from:number>` 处理，后续用 `writeNumber` 序列化
- `writeNumber` 内部会根据值的实际情况选择 `writeInt32` 或 `writeFloat32`

**好处**：
- 保持最大兼容性
- 避免错误的类型假设
- 与 CBG 的处理策略一致

---

### 2. 为什么 `Number | Array<Number>` 改为 `Array<Float64>` 而不是 `Array<Int32>`？

**问题场景**：
```typescript
// .d.ets 中的数组联合
selected?: number | number[];
```

**原逻辑**：
- 根据 `isIndexOrCount` 标志判断元素类型
- `isIndexOrCount` 依赖属性名推断（包含 "index"、"count" 等关键词）

**设计决策**：
- 删除推断后，`isIndexOrCount` 无法计算
- 统一用 `Float64` 最安全（覆盖整数和浮点）
- 数组内元素很少有精确类型标注，用 `Float64` 覆盖面最广

**好处**：
- 简化逻辑
- 避免类型猜测错误
- 保持一致性

---

### 3. 为什么要添加 `sourceType` 字段？

**核心问题**：
- `double` 和 `number` 都映射为 `Float64`
- 但序列化时需要区分：
  - `double` → `writeFloat64` (精确序列化)
  - `number` → `writeNumber` (兼容序列化，内部智能选择)

**解决方案**：
- 通过 `sourceType` 字段标记来源
- `Float64<sourceType:'double'>` → `writeFloat64`
- `Float64<sourceType:'number'>` → `writeNumber`

**好处**：
- 保持类型精确性
- 支持不同的序列化策略
- 为后续序列化改造打下基础

---

## 🔄 后续工作（不在本次范围）

完成本次修改后，下一步需要：

### 1. 实现序列化 writer 选择逻辑（阶段 5）
**目标**：根据 `sourceType` 选择正确的序列化方法

**实现要点**：
```typescript
function selectWriter(cjType: string, sourceType?: string): string {
    if (cjType === 'Float64') {
        return sourceType === 'number' ? 'writeNumber' : 'writeFloat64';
    }
    if (cjType === 'Float32') return 'writeFloat32';
    if (cjType === 'Int32') return 'writeInt32';
    if (cjType === 'Int64') return 'writeInt64';
    // ...
}
```

### 2. 更新测试用例
- 基于 `cangjie-subset-ets` 创建新的测试集
- 验证精确类型映射的正确性
- 验证序列化方法的选择

### 3. 性能测试
- 对比移除推断逻辑前后的生成速度
- 预期性能提升 5-10%（无字符串匹配开销）

### 4. 文档更新
- 更新 `数值类型处理改造方案.md`
- 标记 `CJNumberConversion.ts` 相关章节为"已废弃"

---

## ⚠️ 风险与注意事项

### 风险 1：不兼容旧的 `.d.ts` 输入
**影响**：
- 采用方案 A 后，工具将**只支持 `.d.ets` 输入**
- 如果输入是旧的 `.d.ts` 文件（所有数值都是 `number`），将全部兜底为 `Float64`

**缓解措施**：
- 明确文档说明：本方案仅支持 `.d.ets` 输入
- 如需兼容 `.d.ts`，需要额外添加模式开关（不推荐）

### 风险 2：`number` 类型的兜底策略
**影响**：
- 少量 `number` 类型会统一映射为 `Float64<from:number>`
- 可能不符合某些 API 的实际语义（如某些应为 Int32 的场景）

**缓解措施**：
- 通过日志监控 `number` 类型的出现频率
- 如发现问题，向 CBG 反馈，要求精确化相应类型

### 风险 3：序列化方法选择未实现
**影响**：
- 本次改造只完成了类型映射部分
- 序列化 writer 选择逻辑（`sourceType` → writer）需要在后续步骤实现
- 在实现前，可能所有 `Float64` 都使用同一个 writer

**缓解措施**：
- 优先完成序列化改造（阶段 5）
- 在完成前，先用默认的 `writeFloat64` 或 `writeNumber`

### 风险 4：测试用例可能失败
**影响**：
- 删除推断逻辑后，某些基于 `.d.ts` 的测试用例可能失败
- 生成结果会发生变化（类型更精确，但与旧版本不同）

**缓解措施**：
- 重点测试基于 `.d.ets` 的新测试集（`cangjie-subset-ets`）
- 旧测试集失败是预期行为，不必修复

---

## 📅 执行时间线

| 步骤 | 预计时间 | 复杂度 |
|------|---------|--------|
| 步骤 1: 修改接口 | 10 分钟 | 低 |
| 步骤 2: 精确类型映射 | 30 分钟 | 中 |
| 步骤 3: 删除分支 | 5 分钟 | 低 |
| 步骤 4: 修改联合类型 | 30 分钟 | 中 |
| 步骤 5: 删除方法 | 5 分钟 | 低 |
| 步骤 6-8: 清理代码 | 10 分钟 | 低 |
| 步骤 9: 反向映射 | 10 分钟 | 低 |
| 验证测试 | 30 分钟 | 中 |
| **总计** | **2-3 小时** | |

---

## 📝 执行记录

### 执行日期
- [ ] 开始日期：________
- [ ] 完成日期：________

### 执行人
- [ ] 执行人：________
- [ ] 审核人：________

### 执行结果
- [ ] 步骤 1: ✅/❌
- [ ] 步骤 2: ✅/❌
- [ ] 步骤 3: ✅/❌
- [ ] 步骤 4: ✅/❌
- [ ] 步骤 5: ✅/❌
- [ ] 步骤 6: ✅/❌
- [ ] 步骤 7: ✅/❌
- [ ] 步骤 8: ✅/❌
- [ ] 步骤 9: ✅/❌
- [ ] 编译验证: ✅/❌
- [ ] 功能验证: ✅/❌
- [ ] 生成结果检查: ✅/❌

### 遇到的问题
```
记录执行过程中遇到的问题及解决方案
```

### 备注
```
其他需要说明的事项
```

---

## 📚 参考文档

1. **数值类型处理改造方案.md** - 整体改造方案
2. **CBG_精确数值类型序列化分析.md** - CBG 的类型处理策略
3. **CBG_数值序列化实际规则分析.md** - 序列化规则分析
4. **SDK准备阶段详细分析.md** - CBG 的 SDK 处理流程

---

**文档版本**: v1.0  
**创建日期**: 2025-01-27  
**最后更新**: 2025-01-27  
**状态**: 待执行

