# 序列化 Writer 选择逻辑分析与实现方案

## 文档信息
- **创建日期**：2025-01-27
- **目标**：实现基于 `sourceType` 的序列化 writer 选择逻辑
- **范围**：仅考虑 Cangjie 代码生成，不涉及 C++ 部分

---

## 📋 当前状态

### ✅ 已完成（方案A）
1. 添加了 `sourceType` 字段到 `TypeConversionResult`
2. 实现了精确类型直接映射（`double` → `Float64<sourceType:'double'>`）
3. 删除了 `CJNumberConversion.ts` 的推断逻辑
4. 修复了反向映射的类型精度丢失问题

### ⏳ 待实现
**序列化 writer 选择逻辑**：根据 `sourceType` 字段选择正确的序列化方法。

---

## 🔍 问题分析

### 当前 Cangjie 代码生成流程

```
1. .d.ets 输入 → IDL 类型
   double → idl.IDLF64Type

2. IDL 类型 → Cangjie 类型（CJTypeMapper）
   idl.IDLF64Type → 'Float64' + sourceType:'double'

3. Cangjie 代码生成（CJInterfacesVisitor）
   'Float64' → public var myProp: Float64
   
4. 序列化代码生成 ⚠️ 当前问题所在
   需要根据 sourceType 选择：
   - sourceType:'double' → writeFloat64()
   - sourceType:'number' → writeNumber()
```

---

## 🎯 核心挑战

### 问题：Cangjie 代码生成在哪里？

根据搜索结果，Cangjie 代码生成涉及：

1. **`CJInterfacesVisitor`** (`libohos/src/peer-generation/printers/InterfacePrinter.ts`)
   - 负责生成 Cangjie 接口定义
   - 生成类型声明、方法签名

2. **我们的工具不生成序列化代码！**
   - 观察 CBG 的输出：序列化代码在 `.ets` 文件中生成
   - 我们的工具生成的是 Cangjie **接口定义**，不是序列化实现

3. **序列化代码由运行时库提供**
   - Cangjie 的 `SerializerBase` 提供序列化方法
   - 应用代码调用 `SerializerBase.writeFloat64()` 等方法

---

## 💡 关键发现

### CBG 的架构

```
ArkTS/ETS 侧（CBG 生成）:
  - 生成序列化代码（.ets 文件）
  - 调用 SerializerBase.writeFloat64()
  - 将数据序列化到 buffer
  
  ↓ FFI 调用
  
C++ 桥接层:
  - 接收序列化后的 buffer
  - 调用原生 ArkUI API
```

### 我们工具的架构

```
Cangjie 侧（我们生成）:
  - 生成接口定义（.cj 文件）
  - 类型签名：public func setFontSize(value: Float64): Unit
  - 🚫 不生成序列化代码！
  
序列化代码:
  - 🤔 在哪里？由谁生成？
  - 可能在运行时库中
  - 或者需要手写/模板生成
```

---

## 🔍 需要调查的问题

### 1. Cangjie 的序列化代码在哪里生成？

**可能的位置**：

#### 选项A：在我们的工具中生成
```typescript
// 在 CJInterfacesVisitor 中生成类似这样的代码：
public func setFontSizeAttribute(value: Float64 | String | Resource | None): Unit {
    let thisSerializer = SerializerBase.hold()
    if (value is Float64) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        thisSerializer.writeInt8(0)
        thisSerializer.writeFloat64(value as Float64)  // ⚠️ 需要根据 sourceType 选择
    }
    // ...
}
```

**证据**：
- ✅ 我们的工具有 `--generator-target all` 参数
- ✅ `ArkoalaInterfacePrinter.ts` 中有复杂的接口处理逻辑
- ❓ 但搜索没找到生成 `writeFloat64` 的代码

#### 选项B：在模板文件中
```
可能有 Cangjie 代码生成模板：
- predefined/ 目录
- generation-config/ 目录
- 外部模板
```

#### 选项C：在外部库中（@idlizer/libohos）
```
序列化代码生成可能在：
- libohos/src/peer-generation/printers/
- 通过 visitor 模式生成
```

---

## 📂 需要搜索的位置

### 1. 查看已生成的 Cangjie 代码

```bash
# 查看生成的 .cj 文件内容
cat out/cangjie/generated/sig/arkoala-cj/cjv2/src/components/*.cj

# 搜索是否包含序列化代码
grep -r "writeFloat64\|writeInt32\|writeNumber" out/cangjie/generated/
```

### 2. 查看模板文件

```bash
# 查找 Cangjie 模板
find . -name "*cangjie*" -o -name "*cj*template*"

# 查看 predefined 目录
ls -la predefined/
```

### 3. 查看 libohos 中的 CJInterfacesVisitor

```bash
# 查看完整实现
cat libohos/src/peer-generation/printers/InterfacePrinter.ts | grep -A 100 "class CJInterfacesVisitor"
```

---

## 🎯 下一步行动计划

### 步骤1：确认 Cangjie 序列化代码生成位置

1. 查看生成的 `.cj` 文件
2. 确认是否包含序列化逻辑
3. 找到生成序列化代码的模块

### 步骤2：定位需要修改的代码

根据步骤1的结果：

**情况A：如果我们生成序列化代码**
- 修改生成逻辑，添加 writer 选择
- 根据 `sourceType` 生成不同的 `writeXXX` 调用

**情况B：如果使用模板生成**
- 修改模板文件
- 传递 `sourceType` 信息到模板

**情况C：如果由外部库生成**
- 扩展外部库接口
- 传递 `sourceType` 信息

### 步骤3：实现 Writer 选择逻辑

无论哪种情况，核心逻辑都是：

```typescript
function selectWriter(cjType: string, sourceType?: string): string {
    if (cjType === 'Float64') {
        if (sourceType === 'number') {
            return 'writeNumber';     // number → writeNumber（兼容）
        } else if (sourceType === 'double') {
            return 'writeFloat64';    // double → writeFloat64（精确）
        }
        return 'writeFloat64';  // 默认
    }
    
    if (cjType === 'Float32') return 'writeFloat32';
    if (cjType === 'Int32') return 'writeInt32';
    if (cjType === 'Int64') return 'writeInt64';
    if (cjType === 'Bool') return 'writeBoolean';
    if (cjType === 'String') return 'writeString';
    
    return 'writePointer';  // 对象类型
}
```

---

## 🔄 与 CBG 对比

### CBG 的做法（ArkTS）

```typescript
// CBG 生成的 text.ets
setFontSizeAttribute(value: double | string | Resource | undefined): void {
    const thisSerializer : SerializerBase = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue  = value!
        if (valueTmpValue instanceof double) {
            thisSerializer.writeInt8((0).toChar())
            const valueTmpValueForIdx0  = valueTmpValue as double
            thisSerializer.writeFloat64(valueTmpValueForIdx0)  // ✅ 精确类型用 writeFloat64
        }
        // ...
    }
}
```

**关键点**：
- ✅ CBG 在生成时就知道类型是 `double`
- ✅ 直接生成 `writeFloat64` 调用
- ✅ 不需要运行时判断 `sourceType`

### 我们的目标（Cangjie）

```cangjie
// 我们应该生成的 Cangjie 代码
public func setFontSizeAttribute(value: Float64 | String | Resource | None): Unit {
    let thisSerializer = SerializerBase.hold()
    if (value != None) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        if (value is Float64) {
            thisSerializer.writeInt8(0)
            thisSerializer.writeFloat64(value as Float64)  // ✅ 应该用 writeFloat64（来自 double）
        }
        // ...
    }
}

// 对比：如果是 number 类型
public func someNumberMethod(value: Float64): Unit {
    let thisSerializer = SerializerBase.hold()
    thisSerializer.writeNumber(value)  // ✅ 应该用 writeNumber（来自 number）
}
```

---

## ⚠️ 重要假设

### 假设1：我们的工具生成序列化代码

如果这个假设成立，我们需要：
1. 找到生成 Cangjie 方法体的代码
2. 传递 `sourceType` 信息
3. 在生成时选择正确的 writer

### 假设2：我们的工具只生成类型定义

如果这个假设成立：
- ❌ 我们无法控制序列化代码
- ❌ `sourceType` 信息无法传递到序列化层
- ✅ 但类型定义本身是正确的（`Float64`）

**验证方法**：
```bash
# 查看生成的 .cj 文件是否包含方法体
cat out/cangjie/generated/sig/arkoala-cj/cjv2/src/components/*.cj | grep -A 20 "setFontSize"
```

---

## 📝 总结

### 当前不确定的关键问题

1. **我们的工具是否生成 Cangjie 的序列化代码？**
   - 如果是 → 需要修改序列化代码生成逻辑
   - 如果否 → 可能只是类型定义，无法控制序列化

2. **序列化代码的生成位置在哪里？**
   - 在 `CJInterfacesVisitor` 中？
   - 在模板文件中？
   - 在外部库中？

3. **如何传递 `sourceType` 信息？**
   - 通过 `TypeConversionResult` 接口（✅ 已完成）
   - 在序列化代码生成时使用这个信息（⏳ 待实现）

### 建议的调查步骤

1. **先看生成的代码**：检查 `out/cangjie/generated/` 中的 `.cj` 文件
2. **确认是否有序列化逻辑**：搜索 `writeFloat64`、`SerializerBase` 等
3. **找到生成代码的位置**：通过逆向追踪找到生成器
4. **实施修改**：根据实际情况选择修改策略

---

## 🎯 下一步

**立即行动**：
```bash
# 1. 查看生成的 Cangjie 代码
cat out/cangjie/generated/sig/arkoala-cj/cjv2/src/components/ArkCommonMethod.cj | head -100

# 2. 搜索序列化相关代码
grep -r "SerializerBase\|writeFloat64\|writeNumber" out/cangjie/generated/ | head -20

# 3. 确认代码结构
ls -la out/cangjie/generated/sig/arkoala-cj/
```

根据以上命令的结果，我们就能知道下一步该如何修改了。

---

**文档版本**: v1.0  
**创建日期**: 2025-01-27  
**状态**: 调查中

