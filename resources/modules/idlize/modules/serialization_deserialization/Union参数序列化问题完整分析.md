# Union 参数序列化问题 - 完整分析与修复方案

## 📋 目录

1. [问题背景](#问题背景)
2. [问题现象](#问题现象)
3. [根因分析](#根因分析)
4. [之前的错误尝试](#之前的错误尝试)
5. [正确的修复方案](#正确的修复方案)
6. [实施步骤](#实施步骤)
7. [验证清单](#验证清单)

---

## 问题背景

### 当前状态

**仓库状态**: 已回退到干净的基线（commit `629f43e9c temp for ets`）

**测试环境**: 
- 测试集: `/home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-subset-ets/` ✅ 已创建
- 参考实现: `/home/wentao/repo/cjv2/src/peers/` (CBG 生成的正确代码)

### 核心问题描述

在生成 Cangjie Peer 代码时，Union 类型参数的不同分支序列化行为不一致：

**问题代码示例** (错误):
```cangjie
// scrollBarWidth 方法 - Float64 分支
public func scrollBarWidthAttribute(value: Float64): Unit {
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(
        this.peer.ptr, 
        value  // ❌ 直接传递，未序列化
    )
}

// scrollBarWidth 方法 - String 分支  
public func scrollBarWidthAttribute(value: String): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeInt8(Int8(1))
    thisSerializer.writeString(value)
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()  // ✅ 序列化传递
    )
    thisSerializer.release()
}
```

**预期代码** (正确):
```cangjie
// scrollBarWidth 方法 - Float64 分支
public func scrollBarWidthAttribute(value: Float64): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeInt8(Int8(0))  // ✅ selector = 0
    thisSerializer.writeFloat64(value)  // ✅ 序列化 Float64
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}

// scrollBarWidth 方法 - String 分支
public func scrollBarWidthAttribute(value: String): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeInt8(Int8(1))  // ✅ selector = 1
    thisSerializer.writeString(value)
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}
```

---

## 问题现象

### 观察到的行为

1. **Float64 分支不序列化**:
   - `TypeConvertor` 判定 `Float64` 为 `PrimitiveType` → `useArray=false`
   - 生成的代码直接传递值：`(ptr, value)`
   
2. **String 分支正确序列化**:
   - `TypeConvertor` 判定 `String` 为复杂类型 → `useArray=true`
   - 生成的代码使用 buffer：`(ptr, buffer, length)`

3. **FFI 签名不匹配**:
   - Native 层期望统一的 `(ptr, buffer, length)` 签名
   - Float64 分支传递 `(ptr, value)` 导致参数数量不匹配

### 影响范围

| 组件/方法 | 问题类型 | 严重程度 |
|-----------|---------|---------|
| `ScrollableCommonMethod.scrollBarWidth(Float64\|String)` | Float64 分支未序列化 | 🔴 高 |
| `TextFieldOps.textFieldOpsSetWidth(pointer, Length\|LayoutPolicy)` | pointer 参数缺失 | 🔴 高 |
| 所有包含 Union 参数的方法 | 潜在的类型不一致 | 🟡 中 |

---

## 根因分析

### 1. TypeConvertor 的默认判定逻辑

**位置**: `core/src/peer-generation/PeerLibrary.ts`

```typescript
export function typeConvertor(
    idlType: idl.IDLType,
    // ...
): ArgTypeConvertor {
    // ...
    
    // 默认判定规则
    if (idl.isPrimitiveType(idlType)) {
        return {
            useArray: false,  // ❌ 原始类型默认不序列化
            // ...
        }
    }
    
    if (idl.isReferenceType(idlType) || idl.isArrayType(idlType)) {
        return {
            useArray: true,   // ✅ 复杂类型默认序列化
            // ...
        }
    }
}
```

### 2. Union 展开丢失上下文

**展开过程**:
```
IDL: scrollBarWidth(value: Float64 | String)
  ↓ Union 展开
Method 1: scrollBarWidth(value: Float64)  // ❌ Float64 不再知道自己是 Union 的分支
Method 2: scrollBarWidth(value: String)   // ✅ String 默认会序列化
```

**关键点**: 
- Union 展开后，`Float64` 参数失去了"我是 Union 分支"的标记
- `TypeConvertor` 仅根据类型本身判断，无法识别 Union 上下文

### 3. 两条不同的代码生成路径

#### 路径 A: Parameter Union（scrollBarWidth 走的路径）

**位置**: `libohos/src/peer-generation/printers/PeersPrinter.ts` L281-401

```typescript
// "parameter union" 路径
const parametersWithUnions = // 检测到 Union 参数
if (parametersWithUnions.length > 0) {
    // 为每个 Union 分支生成方法
    for (const unionType of unionTypes) {
        // ❌ 生成的 argConvertors 仍按默认规则判定
        const argConvertors = parameters.map(p => typeConvertor(p.type))
        // Float64 → useArray=false
        // String → useArray=true
    }
}
```

#### 路径 B: generateUnionOverloads（其他 Union 方法）

**位置**: `libohos/src/peer-generation/printers/PeersPrinter.ts` L706-982

```typescript
function generateUnionOverloads(/* ... */) {
    for (const branchType of unionBranches) {
        // ❌ 同样的问题：argConvertors 按默认规则
        const argConvertors = parameters.map(p => typeConvertor(p.type))
    }
}
```

---

## 之前的错误尝试

### ❌ 尝试 1: 在 Method/PeerMethod 上标记

**思路**: 在 `peerMethod` 对象上添加 `__needsBufferSerialization` 标记

**问题**:
- 标记在方法级别，但 `typeConvertor` 工作在参数级别
- 无法传递上下文到 `typeConvertor`
- 需要在多处检查标记，容易遗漏

**代码**:
```typescript
// PeersCollector.ts
peerMethod.__needsBufferSerialization = true

// PeersPrinter.ts L255-270
if (needsBufferSerialization && printer.language === Language.CJ) {
    argConvertors.forEach(convertor => {
        if (!isPointerType && !convertor.isOut) {
            convertor.useArray = true  // ❌ 强制所有参数序列化
        }
    })
}
```

**导致的问题**:
- `TextFieldOps.textFieldOpsSetWidth(node, value)` 中 `node` 参数也被强制序列化
- 参数拼装逻辑变得复杂，需要区分哪些参数应该直传

### ❌ 尝试 2: 检查参数类型是否为 UnionType

**思路**: 只对 `idl.isUnionType(convertor.idlType)` 的参数强制序列化

**问题**:
- **Union 展开后，分支参数的类型不再是 `UnionType`**
- `Float64` 是 `PrimitiveType`，不是 `UnionType`
- 检查永远返回 `false`

**代码**:
```typescript
// PeersPrinter.ts L836-842
argConvertors.forEach(convertor => {
    const isPointerType = convertor.idlType === idl.IDLPointerType
    if (!isPointerType && !convertor.isOut && idl.isUnionType(convertor.idlType)) {
        // ❌ Float64 不是 UnionType，这里永远不会执行
        convertor.useArray = true
    }
})
```

### ❌ 尝试 3: 在 NativeModule 层强制序列化

**思路**: 在 FFI 生成时强制所有参数使用 buffer

**问题**:
- 影响了所有参数，包括不应该序列化的 `pointer` 参数
- 破坏了 FFI 签名的一致性

**代码**:
```typescript
// NativeModulePrinter.ts L942-951
if (forceBufferSerialization) {
    argConvertors.forEach(convertor => {
        convertor.useArray = true  // ❌ pointer 也被序列化了
    })
}
```

---

## 正确的修复方案

### 核心思路

**在 IDL 类型对象本身上标记 Union 分支上下文**，让 `typeConvertor` 能够识别。

### 方案概述

```
Union 展开阶段
  ↓
在分支参数的 IDLType 对象上添加自定义标记
  type.__isUnionBranchParameter = true
  ↓
TypeConvertor 检查标记
  if (type.__isUnionBranchParameter) → useArray = true
  ↓
生成正确的序列化代码
```

### 关键优势

1. ✅ **标记在类型对象上**: 跟随参数传递到 `typeConvertor`
2. ✅ **不影响其他参数**: 只有 Union 分支参数被标记
3. ✅ **逻辑集中**: 只需修改 Union 展开逻辑和 `typeConvertor`
4. ✅ **易于维护**: 标记传播自动，无需在多处检查

---

## 实施步骤

### 步骤 1: 修改 Union 展开逻辑，标记分支类型

**文件**: `libohos/src/peer-generation/printers/PeersPrinter.ts`

#### A. 创建标记函数

```typescript
/**
 * 标记 IDL 类型对象为 Union 分支参数
 */
function markUnionBranchType(type: idl.IDLType | undefined): void {
    if (!type || typeof type !== 'object') {
        return
    }
    
    // 添加自定义标记
    ;(type as any).__isUnionBranchParameter = true
    
    // 递归标记 Optional 包装的类型
    if (idl.isOptionalType(type)) {
        markUnionBranchType(type.type)
    }
}
```

#### B. 在 "parameter union" 路径中应用标记

**位置**: `PeersPrinter.ts` L281-401

```typescript
// 生成 parameter union 的方法重载
for (const [paramIdx, unionTypes] of parametersWithUnions) {
    for (const unionType of unionTypes) {
        // 创建新的参数列表
        const newParams = [...parameters]
        newParams[paramIdx] = {
            ...parameters[paramIdx],
            type: unionType
        }
        
        // ✅ 标记这个 Union 分支类型
        markUnionBranchType(unionType)
        
        // 生成方法...
    }
}
```

#### C. 在 generateUnionOverloads 中应用标记

**位置**: `PeersPrinter.ts` L706-982

```typescript
function generateUnionOverloads(/* ... */) {
    unionBranches.forEach((branchType, branchIndex) => {
        // 创建新的参数列表
        const newArgs = method.sig.args.map(arg => arg.type)
        newArgs[unionParamIndex] = branchType
        
        // ✅ 标记这个 Union 分支类型
        markUnionBranchType(branchType)
        
        // 生成重载方法...
    })
}
```

### 步骤 2: 修改 TypeConvertor 识别标记

**文件**: `core/src/peer-generation/PeerLibrary.ts`

```typescript
export function typeConvertor(
    idlType: idl.IDLType,
    language: Language,
    // ...
): ArgTypeConvertor {
    // ✅ 检查 Union 分支标记
    const isUnionBranch = !!(idlType as any).__isUnionBranchParameter
    
    if (isUnionBranch && language === Language.CJ) {
        // Union 分支参数在 CJ 中强制使用 buffer 序列化
        return {
            useArray: true,
            idlType,
            // ... 其他字段
        }
    }
    
    // 原有的默认判定逻辑
    if (idl.isPrimitiveType(idlType)) {
        return {
            useArray: false,
            // ...
        }
    }
    // ...
}
```

### 步骤 3: 确保 FFI 签名统一

**文件**: `libohos/src/peer-generation/printers/NativeModulePrinter.ts`

确保为 Union 方法生成统一的 FFI 签名 `(ptr, buffer, length)`，而不是为每个分支生成不同的签名。

```typescript
// 检测 Union 方法并统一 FFI 签名
if (isUnionMethod) {
    // 所有 Union 分支共享一个 FFI 函数
    // 函数名不带类型后缀：_ScrollableCommonMethod_setScrollBarWidth
    // 签名：(ptr: KPointer, buffer: KSerializerBuffer, length: Int32)
}
```

### 步骤 4: 生成正确的 selector 逻辑

确保每个 Union 分支写入正确的 selector：

```cangjie
// 分支 0: Float64
thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
thisSerializer.writeInt8(Int8(0))  // selector

// 分支 1: String  
thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
thisSerializer.writeInt8(Int8(1))  // selector

// 分支 2: Resource
thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
thisSerializer.writeInt8(Int8(2))  // selector
```

---

## 验证清单

### ✅ 代码生成验证

**测试文件**: `cangjie-subset-ets/common.d.ts`

```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen
npm run run:cj:origin:ets
```

#### 1. 检查 scrollBarWidth 的 Float64 分支

**文件**: `out/cangjie/generated/sig/arkoala-cj/cjv2/src/peers/ArkScrollableCommonMethodPeer.cj`

**预期**:
```cangjie
public func scrollBarWidthAttribute(value: Float64): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeInt8(Int8(0))
    thisSerializer.writeFloat64(value)  // ✅ 使用 writeFloat64
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}
```

#### 2. 检查 FFI 签名

**文件**: `out/cangjie/generated/sig/arkoala-cj/cjv2/src/nativeModule/ArkUIGeneratedNativeModule.cj`

**预期**:
```cangjie
@Foreign("_ScrollableCommonMethod_setScrollBarWidth")
internal static func _ScrollableCommonMethod_setScrollBarWidth(
    ptr: KPointer, 
    thisArray: KSerializerBuffer, 
    thisLength: Int32
): Unit
```

#### 3. 检查 TextFieldOps 静态方法

**文件**: `out/cangjie/generated/sig/arkoala-cj/cjv2/src/commonPara/TextFieldOps.cj`

**预期**:
```cangjie
private static func textFieldOpsSetWidth_serialize(
    node: UInt64, 
    value: Option<Length>
): UInt64 {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    // ... 序列化 value ...
    let retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(
        node,  // ✅ node 参数直接传递
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
    return retval
}
```

### ✅ 对比验证

```bash
# 与正确实现对比
diff -u \
    /home/wentao/repo/cjv2/src/peers/ArkScrollableCommonMethodPeer.cj \
    /home/wentao/repo/our_idlize/idlize/arkgen/out/cangjie/generated/sig/arkoala-cj/cjv2/src/peers/ArkScrollableCommonMethodPeer.cj
```

**预期**: 除了细微的代码风格差异，序列化逻辑应该完全一致。

### ✅ 编译验证

```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen/out/cangjie/generated
cjc build

# 预期：无编译错误
```

---

## 修改文件清单

### 需要修改的源码文件

1. **libohos/src/peer-generation/printers/PeersPrinter.ts**
   - 添加 `markUnionBranchType` 函数
   - 在 L281-401 "parameter union" 路径中调用标记
   - 在 L706-982 `generateUnionOverloads` 中调用标记

2. **core/src/peer-generation/PeerLibrary.ts**
   - 修改 `typeConvertor` 函数
   - 添加 `__isUnionBranchParameter` 标记检查
   - 对 CJ 语言的 Union 分支强制 `useArray=true`

3. **libohos/src/peer-generation/printers/NativeModulePrinter.ts** (可选)
   - 确保 Union 方法的 FFI 函数名不带类型后缀
   - 验证 FFI 签名的一致性

### 不需要修改的文件

- ❌ `PeersCollector.ts` - 不在 method 级别标记
- ❌ `OverloadsPrinter.ts` - ArkTS 重载展开，与此问题无关
- ❌ 任何 Serializer 相关文件 - 序列化逻辑本身是正确的

---

## 关键要点总结

### ✅ 正确的做法

1. **标记在类型对象上**: `type.__isUnionBranchParameter = true`
2. **TypeConvertor 识别标记**: 在类型转换时检查并强制序列化
3. **只影响 Union 分支**: 其他参数（如 pointer）不受影响
4. **逻辑集中**: 修改点少，易于维护

### ❌ 错误的做法

1. ~~在 method/peerMethod 上标记~~ - 无法传递到 typeConvertor
2. ~~检查 `idl.isUnionType()`~~ - 展开后不再是 UnionType
3. ~~在 NativeModule 层强制序列化~~ - 影响所有参数
4. ~~强制所有非指针参数序列化~~ - 破坏正常方法

### 🎯 验证重点

- ✅ Float64 分支使用 `writeFloat64` 而非直接传递
- ✅ 所有 Union 分支写入正确的 selector (0, 1, 2...)
- ✅ FFI 签名统一为 `(ptr, buffer, length)`
- ✅ 静态方法的 pointer 参数正确传递
- ✅ 编译无错误

---

*文档生成日期: 2025-10-29*  
*基线版本: 629f43e9c (temp for ets)*  
*测试集: cangjie-subset-ets (已创建)*

