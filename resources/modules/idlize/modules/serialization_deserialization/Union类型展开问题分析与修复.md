# Union 类型展开问题分析与修复

## 问题描述

**错误现象**：
- `scrollBarWidth(value: double | string)` 被生成为两个重复的 FFI 函数
- 编译错误：`redefinition of declaration 'ScrollableCommonMethod_setScrollBarWidth'`

**根本原因**：
Cangjie 的 FFI 函数不支持重载，但代码生成器在多个阶段展开了 Union 类型参数，导致生成了多个同名的 FFI 函数。

---

## 问题根源定位

### 阶段 1：PeersCollector.ts (第 227-298 行)
**位置**：`idlize/libohos/src/peer-generation/PeersCollector.ts`

```typescript
if (library.language === Language.CJ) {
    // 执行语义 Union 分解，笛卡尔展开
    signature.args.forEach((t, i) => {
        const alts = expandCJArgTypes(t, signature.argName(i))  // ← 展开 Union
        if (alts.length > 1) {
            unionAlts.push(alts)
        }
    })
    // 生成组合
    backtrack(0)  // ← 生成多个 PeerMethod 对象
}
```

**影响**：
- `scrollBarWidth(value: double | string)` → 生成 2 个 PeerMethod
  - `scrollBarWidth(value: Float64)`
  - `scrollBarWidth(value: String)`

### 阶段 2：OverloadsPrinter.ts (第 288-290 行)
**位置**：`idlize/libohos/src/peer-generation/printers/OverloadsPrinter.ts`

```typescript
printGroupedComponentOverloads(peer: string, peerMethods: (PeerMethod)[]) {
    // CJ 专属：将包含 Union 参数的方法展开为多路重载
    const expandedForCJ = this.language === Language.CJ ? 
        this.expandUnionOverloadsForCJ(peerMethods) :  // ← 再次展开
        peerMethods
}
```

**影响**：已经被展开的方法可能被再次处理

### 阶段 3：NativeModulePrinter.ts (第 228-272 行)
**位置**：`idlize/libohos/src/peer-generation/printers/NativeModulePrinter.ts`

```typescript
const unionParamIndex = sig.args.findIndex(arg => {
    const base = idl.isOptionalType(arg) ? (arg as idl.IDLOptionalType).type : arg
    if (idl.isUnionType(base)) return true  // ← 检测 Union
    return false
})

if (unionParamIndex >= 0) {
    // 为每个 Union 分支生成一个重载
    for (let i = 0; i < maxOverloads; i++) {
        const interopMethod = makeInteropMethod(...)
        this.printMethod(interopMethod)  // ← 生成多个 FFI 函数
    }
}
```

**影响**：
- 为每个 PeerMethod 生成对应的 FFI 函数
- 由于已有 2 个 PeerMethod，生成 2 个 FFI 函数
- **FFI 函数不支持重载** → 编译错误！

---

## 正确的设计（根据序列化规则 4.3）

### C++ 端的期望
```cpp
// bridge_generated.cc:5900
void impl_ScrollableCommonMethod_setScrollBarWidth(
    Ark_NativePointer thisPtr, 
    KSerializerBuffer thisArray,  // ← 所有参数通过 buffer 传递
    int32_t thisLength
) {
    // 读取 RuntimeType 头
    const auto runtimeType = thisDeserializer.readInt8();
    
    if (runtimeType != INTEROP_RUNTIME_UNDEFINED) {
        // 读取 Union selector
        const Ark_Int8 selector = thisDeserializer.readInt8();
        
        if (selector == 0) {
            // 分支 0: double
            value.value0 = thisDeserializer.readNumber();
        } else if (selector == 1) {
            // 分支 1: string
            value.value1 = thisDeserializer.readString();
        }
    }
}

// 只有一个 FFI 函数！
KOALA_INTEROP_DIRECT_V3(ScrollableCommonMethod_setScrollBarWidth, 
                        Ark_NativePointer, KSerializerBuffer, int32_t)
```

### CJ 端应该生成的代码
```cangjie
// 1. 只有一个 Peer 方法
public func scrollBarWidthAttribute(value: Union<Float64, String>): Unit {
    let thisSerializer = SerializerBase.hold()
    
    // 规则 4.1: RuntimeType 头
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    
    // 规则 4.3: Union selector
    let selector = value.getSelector()
    thisSerializer.writeInt8(Int8(selector))
    
    // 分支序列化
    if (selector == 0) {
        thisSerializer.writeFloat64(value.getValue0())  // double
    } else if (selector == 1) {
        thisSerializer.writeString(value.getValue1())   // string
    }
    
    // 规则 4.6: 统一 V3 调用
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(
        this.peer.ptr,
        thisSerializer.asBuffer(),
        thisSerializer.length()
    )
    thisSerializer.release()
}

// 2. 只有一个 FFI 函数
@FFI
public static func _ScrollableCommonMethod_setScrollBarWidth(
    node: UInt64,
    buffer: UInt8Array,
    length: Int32
): Unit
```

---

## 已实施的修复

### 修复 1：NativeModulePrinter.ts (✅ 已完成)
**文件**：`idlize/libohos/src/peer-generation/printers/NativeModulePrinter.ts:227`

```diff
  const isAlreadyExpandedParameterUnion = !!(method as any).__isParameterUnion
- if (!isAlreadyExpandedParameterUnion) {
+ if (!isAlreadyExpandedParameterUnion && this.language !== Language.CJ) {
      // Only expand when not already expanded AND not in CJ language
```

**效果**：
- CJ 语言下不在 NativeModule 阶段展开 Union
- ArkTS 等其他语言保持原有逻辑

### 修复 2：OverloadsPrinter.ts (✅ 已完成)
**文件**：`idlize/libohos/src/peer-generation/printers/OverloadsPrinter.ts:291`

```diff
- const expandedForCJ = this.language === Language.CJ ? this.expandUnionOverloadsForCJ(peerMethods) : peerMethods
+ const expandedForCJ = peerMethods // 不再展开
```

**效果**：
- 禁用 OverloadsPrinter 阶段的 Union 展开

### 修复 3：PeersCollector.ts (⚠️ 导致运行时错误)
**文件**：`idlize/libohos/src/peer-generation/PeersCollector.ts:23-80`

**问题**：
- 修改后导致错误：`method.argAndOutConvertors is not a function`
- 保留 Union 类型的 method 对象缺少必要的方法

**需要更深入的修复**：
- 不能简单地禁用展开，需要确保生成的代码能正确处理 Union 类型
- 可能需要在 Peer 生成阶段添加 Union selector 序列化逻辑

---

## 当前状态

### ✅ 部分成功
- NativeModulePrinter 和 OverloadsPrinter 的修改成功
- 禁止了部分 Union 展开

### ❌ 仍然失败
- PeersCollector 的修改导致运行时错误
- Union 类型参数仍然被展开为多个 PeerMethod

### 🔍 根本问题
问题的根源在于 **PeersCollector.ts 第 227-298 行**，这里会为 CJ 语言展开 Union 参数为多个方法。

---

## 建议的完整修复方案

### 方案 A：完全禁用 PeersCollector 的 Union 展开（需要测试）

1. 修改 `PeersCollector.ts:227` 的条件判断
2. 确保 Peer 方法保留 Union 类型参数
3. 修改 PeersPrinter 以正确生成 Union selector 序列化代码
4. 测试验证所有 Union 类型方法

### 方案 B：在 Peer 生成阶段处理 Union（推荐）

1. 保留 PeersCollector 的展开逻辑（生成多个 PeerMethod）
2. 在 PeersPrinter 阶段合并同名的 Union 方法
3. 生成统一的序列化代码，包含 selector 逻辑
4. NativeModule 只生成一个 FFI 函数

---

## 相关序列化规则

- **规则 4.1**：顶层 RuntimeType 头
- **规则 4.3**：顶层 Union selector
- **规则 4.6**：多参数方法统一 buffer

所有 Union 参数必须：
1. 写入 RuntimeType 头
2. 写入 Union selector
3. 使用统一的 V3 签名 `(ptr, buffer, length)`

---

**文档创建时间**：2025-10-28
**问题状态**：部分修复，需要进一步完善
