# 静态方法 Union 参数完整修复方案

**日期：** 2025-11-05  
**更新：** 2025-11-05（方案修正）  
**问题：** 静态方法的 Union 参数被错误展开，生成多个带类型尾缀的 FFI 函数  
**影响范围：** TextFieldOps 静态方法（21个函数）

---

## 🎯 问题根源与正确行为

### 当前错误行为

静态方法在**两个层次**都进入了 Union 展开逻辑：
1. ✅ Peer 层：生成多个 `_serialize` 重载（每个 Union 分支一个）— **这是正确的**
2. ❌ Native Module 层：生成多个带类型尾缀的 FFI 声明 — **这是错误的**
3. ❌ Peer 层调用 FFI 时：每个重载调用不同的带尾缀 FFI — **这是错误的**

### 正确行为应该是

**Peer 层：**
- ✅ 生成多个 `_serialize` 重载（利用 Cangjie 函数重载特性）
- ✅ 每个重载按照 **Option + Union 双层序列化格式** 处理各自的分支
- ✅ **但所有重载都调用同一个无类型尾缀的 FFI**

**Native Module 层：**
- ✅ 只生成 1 个无类型尾缀的 FFI 声明
- ✅ 该 FFI 接收序列化后的 buffer（包含 Option 头 + Union selector + data）

**修复策略：**
1. **Peer 层**：让静态方法继续进入 `generateUnionOverloads`，但生成 FFI 调用名时不添加类型尾缀
2. **Native Module 层**：阻止静态方法的 Union 展开，只生成一个 FFI 声明

---

## 💡 核心概念示例

### DTS 定义
```typescript
class TextFieldOps {
    static textFieldOpsSetWidth(node, value?: Length | LayoutPolicy): void
}

type Length = string | number | Resource  // Union 有 3 个分支
type LayoutPolicy = Any  // 单一类型
```

### 修复后生成的 Cangjie 代码

**TextFieldOps.cj（Peer 层）：**
```cangjie
class TextFieldOps {
    // 🔥 重载 1 - 处理 Length 类型
    private static func textFieldOpsSetWidth_serialize(
        node: UInt64,
        value: Option<Length>
    ): UInt64 {
        let thisSerializer = SerializerBase.hold()

        // ---------------------------
        // Option 层序列化 (Some / None)
        // ---------------------------
        if (let Some(value) <- value) {
            thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)   // Option = Some

            // ---------------------------
            // Union 层序列化 (selector + data)
            // ---------------------------
            thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)   // Union 头
            if (value.getSelector() == 0) {
                thisSerializer.writeInt8(Int8(0))                  // selector = 0 (String)
                thisSerializer.writeString(value.getValue0())
            } else if (value.getSelector() == 1) {
                thisSerializer.writeInt8(Int8(1))                  // selector = 1 (Number)
                thisSerializer.writeNumber(value.getValue1())
            } else if (value.getSelector() == 2) {
                thisSerializer.writeInt8(Int8(2))                  // selector = 2 (Resource)
                Resource_serializer.write(thisSerializer, value.getValue2())
            }
        } else {
            thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)  // Option = None
        }

        // ✅ 调用无类型尾缀的 FFI
        let retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(
            node,
            thisSerializer.asBuffer(),
            thisSerializer.length()
        )
        thisSerializer.release()
        return retval
    }
    
    // 🔥 重载 2 - 处理 LayoutPolicy 类型
    private static func textFieldOpsSetWidth_serialize(
        node: UInt64, 
        value: Option<Any>
    ): UInt64 {
        let thisSerializer = SerializerBase.hold()
        
        // 序列化 LayoutPolicy
        thisSerializer.writeCustomObject("Any", valueTmpValue)
        
        // ✅ 调用相同的无类型尾缀的 FFI
        let retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(
            node, thisSerializer.asBuffer(), thisSerializer.length()
        )
        thisSerializer.release()
        return retval
    }
}
```

**CommonPeer.cj（Native Module 层）：**
```cangjie
foreign {
    // ✅ 只有 1 个 FFI 声明，无类型尾缀
    func TextFieldOps_textFieldOpsSetWidth(
        node: KPointer, 
        thisArray: KSerializerBuffer, 
        thisLength: Int32
    ): UInt64
    
    // ❌ 不应该有这些
    // func TextFieldOps_textFieldOpsSetWidth_Length(...)
    // func TextFieldOps_textFieldOpsSetWidth_LayoutPolicy(...)
}
```

### 关键点

1. **Peer 层利用 Cangjie 函数重载**：相同函数名，不同参数类型
2. **每个重载序列化各自的类型**：
   - Option 层：Some → `OBJECT` 头，None → `UNDEFINED`
   - Union 层：`OBJECT` 头 + `selector` + 分支数据
3. **所有重载调用同一个 FFI**：FFI 只需要接收 buffer（已包含类型信息）
4. **Native Module 层只声明 1 个 FFI**：C++ 侧只需要一个函数处理所有分支

---

## 📋 完整修复方案

### 修复一：Peer 层（PeersPrinter.ts）

**文件位置：** `idlize_cj/libohos/src/peer-generation/printers/PeersPrinter.ts`

#### 1. 添加导入

```typescript
import {
    Language,
    MethodModifier,  // ← 添加这个导入
    // ... 其他导入
} from '@idlizer/core'
```

#### 2. 修改 generateUnionOverloads 函数（约第 935-945 行）

**目标：** 让静态方法生成的 FFI 调用名不带类型尾缀

**查找代码（约第 941 行）：**
```typescript
// Call interop function with suffix
const interopName = `_${method.originalParentName}_${method.sig.name}_${suffix}`;
console.log(`[DEBUG] generateUnionOverloads: Calling interop function ${interopName}`)

let call = writer.makeNativeCall(
    NativeModule.Generated,
    interopName,
    params)
```

**修改为：**
```typescript
// 🔥 检测静态方法
const isStaticMethod = method.method.modifiers?.includes(MethodModifier.STATIC) || false

// 🔥 修复：静态方法不添加类型尾缀
// 原因：静态方法的所有 Union 重载应该调用同一个 FFI 函数
//      FFI 函数接收序列化后的 buffer（已包含 selector + data）
const interopName = isStaticMethod 
    ? `_${method.originalParentName}_${method.sig.name}`  // 静态方法：无尾缀
    : `_${method.originalParentName}_${method.sig.name}_${suffix}`;  // 实例方法：带尾缀

console.log(`[DEBUG] generateUnionOverloads: isStatic=${isStaticMethod}, calling ${interopName}`)

let call = writer.makeNativeCall(
    NativeModule.Generated,
    interopName,
    params)
```

**修复效果：**
- ✅ TextFieldOps.cj 中生成**多个** `_serialize` 重载（每个 Union 分支一个）
- ✅ 每个重载内部按照 **Option + Union 双层序列化格式** 处理各自的分支类型
  - Option 层：`OBJECT` 头（Some）或 `UNDEFINED`（None）
  - Union 层：`OBJECT` 头 + `selector` + 分支数据
- ✅ **所有重载都调用同一个无类型尾缀的 FFI**：`_TextFieldOps_textFieldOpsSetWidth`

---

### 修复二：Native Module 层（NativeModulePrinter.ts）

**文件位置：** `idlize_cj/libohos/src/peer-generation/printers/NativeModulePrinter.ts`

#### 修改 writeCJNativeModuleMethod 函数（约第 224-290 行）

**查找代码：**
```typescript
// CJ: expand Option<Union<...>> at parameter position into multiple overload interop methods
if (this.language === Language.CJ) {
    try {
        const sig = method.method.signature as NamedMethodSignature
        try {
            const dbgArgTypes = sig.args.map((t, i) => `${sig.argName(i)}:${idl.DebugUtils.debugPrintType(t)}`).join(', ')
            console.log(`[NativeModulePrinter][CJ] inspect method ${component}.${method.method.name} args=[${dbgArgTypes}]`)
        } catch {}
        
        // Check if this method is already a parameter union expansion result (from PeersPrinter)
        const isAlreadyExpandedParameterUnion = !!(method as any).__isParameterUnion
        if (!isAlreadyExpandedParameterUnion) {
            const unionParamIndex = sig.args.findIndex(arg => {
                const base = idl.isOptionalType(arg) ? (arg as idl.IDLOptionalType).type : arg
                if (idl.isUnionType(base)) return true
                if (idl.isReferenceType(base) && (base as idl.IDLReferenceType).name?.startsWith('Union_')) return true
                return false
            })

            if (unionParamIndex >= 0) {  // ← 这里缺少静态方法检查
                const originalArgs = sig.args
                // ... Union 展开逻辑
```

**修改为：**
```typescript
// CJ: expand Option<Union<...>> at parameter position into multiple overload interop methods
if (this.language === Language.CJ) {
    try {
        const sig = method.method.signature as NamedMethodSignature
        try {
            const dbgArgTypes = sig.args.map((t, i) => `${sig.argName(i)}:${idl.DebugUtils.debugPrintType(t)}`).join(', ')
            console.log(`[NativeModulePrinter][CJ] inspect method ${component}.${method.method.name} args=[${dbgArgTypes}]`)
        } catch {}
        
        // 🔥 检测静态方法
        const isStaticMethod = method.method.modifiers?.includes(MethodModifier.STATIC) || false
        
        // Check if this method is already a parameter union expansion result (from PeersPrinter)
        const isAlreadyExpandedParameterUnion = !!(method as any).__isParameterUnion
        if (!isAlreadyExpandedParameterUnion) {
            const unionParamIndex = sig.args.findIndex(arg => {
                const base = idl.isOptionalType(arg) ? (arg as idl.IDLOptionalType).type : arg
                if (idl.isUnionType(base)) return true
                if (idl.isReferenceType(base) && (base as idl.IDLReferenceType).name?.startsWith('Union_')) return true
                return false
            })

            // 🔥 修复：禁止静态方法进入 Union 展开路径
            if (unionParamIndex >= 0 && !isStaticMethod) {
                console.log(`[NativeModulePrinter] ✅ Union Expansion: ${component}.${method.method.name}`)
                const originalArgs = sig.args
                // ... Union 展开逻辑（保持不变）
```

**具体修改位置：**

找到第 247 行左右的：
```typescript
if (unionParamIndex >= 0) {
```

改为：
```typescript
if (unionParamIndex >= 0 && !isStaticMethod) {
```

同时在第 226 行添加静态方法检测：
```typescript
const isStaticMethod = method.method.modifiers?.includes(MethodModifier.STATIC) || false
```

**修复效果：**
- ✅ CommonPeer.cj 的 foreign 块中只生成 **1个** FFI 声明
- ✅ FFI 函数名无类型尾缀：`TextFieldOps_textFieldOpsSetWidth`
- ✅ 不再有多余的 `_Length`、`_LayoutPolicy` 后缀版本

---

## 🔍 验证方法

### 1. 编译并重新生成

```bash
cd /home/wentao/repo/our_idlize/idlize_cj/libohos
npm run compile

cd /home/wentao/repo/our_idlize/idlize_cj/arkgen
npm run compile

# 清理旧代码
rm -rf out/cangjie/generated

# 重新生成
npm run run:cj:origin:ets
```

### 2. 检查日志

```bash
# 应该看到 Peer 层生成无尾缀 FFI 调用的日志
grep "generateUnionOverloads.*isStatic=true" 日志文件
# 期望看到：[DEBUG] generateUnionOverloads: isStatic=true, calling _TextFieldOps_textFieldOpsSetWidth

# 应该看到 Native Module 层跳过 Union 展开的日志
grep "NativeModulePrinter.*TextFieldOps.*textFieldOpsSetWidth" 日志文件
# 期望看到：静态方法不进入 Union 展开路径
```

### 3. 检查生成的 TextFieldOps.cj

```bash
cd out/cangjie/generated/sig/arkoala-cj/cjv2/src/commonPara

# 应该有2个 _serialize 重载（每个 Union 分支一个）
grep "func textFieldOpsSetWidth_serialize" TextFieldOps.cj | wc -l
# 期望输出：2

# ✅ 所有重载都应该调用无类型尾缀的 FFI
grep "_TextFieldOps_textFieldOpsSetWidth" TextFieldOps.cj
# 期望输出（2个调用，都是无尾缀的）：
#   let retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(...)
#   let retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(...)

# ❌ 不应该有带尾缀的调用
grep "_TextFieldOps_textFieldOpsSetWidth_Length" TextFieldOps.cj
# 期望输出：无匹配（或空）

grep "_TextFieldOps_textFieldOpsSetWidth_LayoutPolicy" TextFieldOps.cj
# 期望输出：无匹配（或空）
```

### 4. 检查生成的 CommonPeer.cj

```bash
# 检查 foreign 块中的 TextFieldOps 函数
awk '/^foreign \{/,/^\}/' CommonPeer.cj | grep "TextFieldOps_textFieldOpsSetWidth"

# 期望输出（只有1个，无类型尾缀）：
# func TextFieldOps_textFieldOpsSetWidth(node: KPointer, thisArray: KSerializerBuffer, thisLength: Int32): UInt64

# 不应该有：
# func TextFieldOps_textFieldOpsSetWidth_Length(...)
# func TextFieldOps_textFieldOpsSetWidth_LayoutPolicy(...)
```

---

## 📊 修复前后对比

### 修复前（错误）

```
DTS: textFieldOpsSetWidth(node, value?: Length | LayoutPolicy)
     Length = string | number | Resource
     LayoutPolicy = Any
              ↓
┌─────────────────────────────────────────────────────────┐
│ Peer 层 (PeersPrinter.ts)                              │
│ ✅ 进入 generateUnionOverloads()                        │
│                                                         │
│ 生成 TextFieldOps.cj (2个重载):                        │
│   - textFieldOpsSetWidth_serialize(Option<Length>)      │
│     {                                                   │
│       if (Some) {                                       │
│         writeInt8(OBJECT)  // Option 头                 │
│         writeInt8(OBJECT)  // Union 头                  │
│         writeInt8(selector) // 0/1/2                    │
│         // 序列化对应分支数据                          │
│         //   ↳ selector = 0 → writeString(...)          │
│         //   ↳ selector = 1 → writeNumber(...)          │
│         //   ↳ selector = 2 → Resource_serializer.write │
│       } else { writeInt8(UNDEFINED) }                   │
│     }                                                   │
│     ❌ FFI 调用: _TextFieldOps_textFieldOpsSetWidth_Length │
│                                                         │
│   - textFieldOpsSetWidth_serialize(Option<Any>)         │
│     {                                                   │
│       if (Some) {                                       │
│         writeInt8(OBJECT)  // Option 头                 │
│         writeInt8(OBJECT)  // Union 头                  │
│         writeInt8(Int8(1)) // selector（LayoutPolicy）   │
│         writeCustomObject("Any", value)                 │
│       } else { writeInt8(UNDEFINED) }                   │
│     }                                                   │
│     ❌ FFI 调用: _TextFieldOps_textFieldOpsSetWidth_LayoutPolicy │
└─────────────────────────────────────────────────────────┘
              ↓
┌─────────────────────────────────────────────────────────┐
│ Native Module 层 (NativeModulePrinter.ts)              │
│ ❌ 进入 Union 展开                                      │
│                                                         │
│ 生成 CommonPeer.cj foreign (2个声明):                  │
│   ❌ func TextFieldOps_textFieldOpsSetWidth_Length      │
│   ❌ func TextFieldOps_textFieldOpsSetWidth_LayoutPolicy │
└─────────────────────────────────────────────────────────┘
```

### 修复后（正确）

```
DTS: textFieldOpsSetWidth(node, value?: Length | LayoutPolicy)
     Length = string | number | Resource
     LayoutPolicy = Any
              ↓
┌─────────────────────────────────────────────────────────┐
│ Peer 层 (PeersPrinter.ts)                              │
│ ✅ 进入 generateUnionOverloads()                        │
│ ✅ 检测到 isStaticMethod = true                         │
│                                                         │
│ 生成 TextFieldOps.cj (2个重载):                        │
│   - textFieldOpsSetWidth_serialize(Option<Length>)      │
│     {                                                   │
│       if (Some) {                                       │
│         writeInt8(OBJECT)  // Option 头                 │
│         writeInt8(OBJECT)  // Union 头                  │
│         writeInt8(selector) // 0/1/2                    │
│         // 序列化对应分支数据                          │
│       } else { writeInt8(UNDEFINED) }                   │
│     }                                                   │
│     ✅ FFI 调用: _TextFieldOps_textFieldOpsSetWidth (无尾缀!) │
│                                                         │
│   - textFieldOpsSetWidth_serialize(Option<Any>)         │
│     {                                                   │
│       if (Some) {                                       │
│         writeInt8(OBJECT)  // Option 头                 │
│         writeCustomObject("Any", value)                 │
│       } else { writeInt8(UNDEFINED) }                   │
│     }                                                   │
│     ✅ FFI 调用: _TextFieldOps_textFieldOpsSetWidth (无尾缀!) │
│     ^--- 两个重载调用同一个 FFI ✅                      │
└─────────────────────────────────────────────────────────┘
              ↓
┌─────────────────────────────────────────────────────────┐
│ Native Module 层 (NativeModulePrinter.ts)              │
│ ✅ 检测到 isStaticMethod = true                         │
│ ✅ SKIPPED Union 展开                                   │
│                                                         │
│ 生成 CommonPeer.cj foreign (只有1个声明):              │
│   ✅ func TextFieldOps_textFieldOpsSetWidth (无尾缀)    │
└─────────────────────────────────────────────────────────┘
```

---

## 📈 修复影响范围

### 受影响的方法（共21个）

**TextFieldOps 静态方法：**
```
✅ textFieldOpsSetWidth          - 2个Union分支 → 1个FFI
✅ textFieldOpsSetHeight         - 2个Union分支 → 1个FFI
✅ textFieldOpsSetPadding        - 3个Union分支 → 1个FFI
✅ textFieldOpsSetMargin         - 3个Union分支 → 1个FFI
✅ textFieldOpsSetBorderWidth    - 3个Union分支 → 1个FFI
✅ textFieldOpsSetBorderColor    - 3个Union分支 → 1个FFI
✅ textFieldOpsSetBorderStyle    - 2个Union分支 → 1个FFI
✅ textFieldOpsSetBorderRadius   - 3个Union分支 → 1个FFI
```

**修复效果：**
- 修复前：21 × 2~3 = **42个带类型尾缀的 FFI 函数** ❌
- 修复后：8个方法 = **8个无类型尾缀的 FFI 函数** ✅

### 不受影响的方法

**TS 重载方法（保持不变）：**
- `RestrictedWorker.postMessage` - 2个重载 ✅ 正确
- `CommonMethod.setOnClick` - 2个重载 ✅ 正确
- `IUIContext.freezeUINode` - 2个重载 ✅ 正确

**实例方法的 Union 参数（保持不变）：**
- `CommonMethod.width(Length | LayoutPolicy)` - 展开为2个FFI ✅ 正确
- 其他实例方法的 Union 参数 ✅ 正确

---

## ⚠️ 注意事项

### 1. MethodModifier 导入

确保两个文件都正确导入了 `MethodModifier`：

```typescript
import { MethodModifier } from '@idlizer/core'
```

### 2. 日志输出

建议保留日志输出，便于后续问题诊断：

```typescript
console.log(`[PeersPrinter] 🔥 Blocked from Union Overloads: ${component}.${method.method.name} (static method)`)
console.log(`[NativeModulePrinter] ✅ Union Expansion: ${component}.${method.method.name}`)
```

### 3. 向后兼容

这个修复**不影响**：
- 实例方法的 Union 参数处理
- TS 重载方法
- 回调函数序列化
- 构造函数重载

所有现有的正确行为都会保持不变。

---

## ✅ 修复清单

### 开发阶段
- [ ] 修改 `PeersPrinter.ts`
  - [ ] 确保 `MethodModifier` 已导入
  - [ ] 在 `generateUnionOverloads` 函数（约第 941 行）添加 `isStaticMethod` 检测
  - [ ] 修改 `interopName` 生成逻辑：静态方法不添加 `suffix`
  - [ ] 添加日志输出以便追踪

- [ ] 修改 `NativeModulePrinter.ts`
  - [ ] 添加 `isStaticMethod` 检测（约第226行）
  - [ ] 修改 Union 展开条件（第247行）：`&& !isStaticMethod`
  - [ ] 添加日志输出

- [ ] 编译验证
  - [ ] `libohos` 编译无错误
  - [ ] `arkgen` 编译无错误

### 测试阶段
- [ ] 重新生成代码
  - [ ] 清理旧代码
  - [ ] 执行生成命令
  - [ ] 检查日志输出

- [ ] 验证 TextFieldOps.cj
  - [ ] 每个方法有**多个** `_serialize` 重载（通常2个）
  - [ ] 每个重载内部有各自的序列化逻辑
  - [ ] **所有重载都调用同一个无类型尾缀的 FFI**

- [ ] 验证 CommonPeer.cj
  - [ ] foreign 块中每个 TextFieldOps 函数只有**1个声明**（无类型尾缀）
  - [ ] 函数数量正确（约8个，不是42个）

- [ ] 验证其他不受影响的代码
  - [ ] TS 重载方法仍然正常
  - [ ] 实例方法 Union 仍然正常（继续使用带尾缀的多个 FFI）

### 部署阶段
- [ ] 代码审查
- [ ] 提交修改
- [ ] 更新文档

---

## 📚 参考文档

- 问题分析：`Foreign函数类型尾缀完整分析报告_origin_ets.md`
- 第一阶段修复验证：`修复验证_禁止静态方法Union展开.md`
- DTS 源文件：`tests/cangjie-subset-ets/component.d.ts`

---

**修复完成标准：**
1. ✅ TextFieldOps.cj 中每个方法有**多个** `_serialize` 重载（每个 Union 分支一个）
2. ✅ TextFieldOps.cj 中所有 `_serialize` 重载都调用**同一个无类型尾缀的 FFI**
3. ✅ CommonPeer.cj 中每个 TextFieldOps 方法只有**1个 foreign 声明**（无类型尾缀）
4. ✅ 日志显示静态方法正确生成无尾缀 FFI 调用
5. ✅ TS 重载和实例方法 Union 处理不受影响（实例方法继续使用带尾缀的多个 FFI）

---

## 🎓 总结

### 核心思想

**静态方法的 Union 参数处理采用"多重载 + 单 FFI"模式：**

1. **Peer 层（Cangjie 侧）**：
   - 利用 Cangjie 的函数重载特性
   - 为 Union 的每个分支生成一个 `_serialize` 重载
   - 每个重载负责序列化各自的类型（Option 层 + Union 层双重头信息）
   - **但所有重载调用同一个 FFI 函数**

2. **Native Module 层（C++ 侧）**：
   - 只生成一个 FFI 声明
   - 该 FFI 接收序列化的 buffer
   - Buffer 中已包含 Option 头 + Union selector + 分支数据
   - C++ 侧根据头信息和 selector 判断类型并处理

3. **为什么实例方法不同？**
   - 实例方法：每个 Union 分支对应不同的 C++ 实现逻辑
   - 静态方法：所有分支的 C++ 实现逻辑相同，只是数据不同

### 修改位置总结

| 文件 | 位置 | 修改内容 | 效果 |
|------|------|----------|------|
| `PeersPrinter.ts` | 第 941 行附近 | 添加 `isStaticMethod` 检测，静态方法不添加 `suffix` | 所有重载调用同一个 FFI |
| `NativeModulePrinter.ts` | 第 226、247 行 | 添加 `isStaticMethod` 检测，阻止 Union 展开 | 只生成一个 FFI 声明 |

### 影响范围

- **修复**：21 个 TextFieldOps 静态方法（42个错误FFI → 8个正确FFI）
- **不影响**：TS 重载、实例方法 Union、回调函数等

**新增注意事项**
- ✅ 生成的所有 `_serialize` 方法声明必须携带 `static` 修饰符，形如：
  ```cangjie
  private static func textFieldOpsSetWidth_serialize(...)
  ```
  若发现漏写（生成 `private func`），需在 `PeersPrinter.ts` 中根据 `isStaticMethod` 强制添加 `static` 关键字。

