# Cangjie 序列化传参设计说明

## 一、FFI 层传参模式

### 1.1 基本原则
Cangjie (CJ) 的 FFI 层与 Native 模块交互时，有两种传参模式：

#### **模式 A：直接传参 (Direct Pass)**
- **适用场景**：简单原始类型（如 `Int32`, `UInt64`, `Float64`）
- **FFI 签名**：`(param1, param2, ...)`
- **示例**：
  ```cangjie
  // Peer 层调用
  ArkUIGeneratedNativeModule._SomeMethod(value1, value2)
  
  // FFI 签名
  func _SomeMethod(value1: Int32, value2: Float64): Unit
  ```

#### **模式 B：Buffer 序列化 (Buffer Serialization)**
- **适用场景**：复杂类型（对象、数组、Union、Optional<复杂类型>）
- **FFI 签名**：`(buffer, length)` 或 `(ptr, buffer, length)`
- **示例**：
  ```cangjie
  // Peer 层调用
  let serializer = SerializerBase.hold()
  serializer.writeInt8(RuntimeType.OBJECT.ordinal)
  serializer.writeString(value)
  ArkUIGeneratedNativeModule._SomeMethod(serializer.asBuffer(), serializer.length())
  serializer.release()
  
  // FFI 签名
  func _SomeMethod(buffer: KSerializerBuffer, length: Int32): Unit
  ```

### 1.2 混合模式
当方法同时有"直接传递"和"需要序列化"的参数时：
- **FFI 签名**：`(directParam1, directParam2, ..., buffer, length)`
- **规则**：直接传递的参数在前，buffer 和 length 在最后
- **示例**：
  ```cangjie
  // IDL 定义
  static pointer textFieldOpsSetWidth(pointer node, optional (Length or LayoutPolicy) value);
  
  // Peer 层调用
  let serializer = SerializerBase.hold()
  serializer.writeInt8(RuntimeType.OBJECT.ordinal)
  // ... 序列化 value
  ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(
      node,                      // 直接传递
      serializer.asBuffer(),     // buffer
      serializer.length()        // length
  )
  
  // FFI 签名
  func _TextFieldOps_textFieldOpsSetWidth(
      node: KPointer,              // 直接传递
      buffer: KSerializerBuffer,   // 序列化内容
      length: Int32                // buffer 长度
  ): UInt64
  ```

---

## 二、Union 类型的特殊处理

### 2.1 Union 类型序列化格式
Union 类型必须使用 **Buffer 序列化模式**，序列化格式为：

```
[OBJECT 头] + [Selector] + [分支数据]
```

- **OBJECT 头**：`RuntimeType.OBJECT.ordinal` (Int8)
- **Selector**：分支索引 (Int8)，从 0 开始
- **分支数据**：该分支类型的具体数据

### 2.2 Union 展开成多个方法
当 IDL 中定义 Union 参数时，会展开成多个重载方法：

#### **场景 1：Parameter Union (参数级 Union)**
```typescript
// IDL 定义
interface ScrollableCommonMethod {
    void setScrollBarWidth(Float64 or String value);
}

// 生成两个 Peer 方法
public func scrollBarWidthAttribute(value: Float64): Unit {
    // 分支 0：序列化 Float64
    let serializer = SerializerBase.hold()
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)  // OBJECT 头
    serializer.writeInt8(Int8(0))                     // Selector = 0
    serializer.writeFloat64(value)                    // Float64 数据
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(
        this.peer.ptr, 
        serializer.asBuffer(), 
        serializer.length()
    )
    serializer.release()
}

public func scrollBarWidthAttribute(value: String): Unit {
    // 分支 1：序列化 String
    let serializer = SerializerBase.hold()
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)  // OBJECT 头
    serializer.writeInt8(Int8(1))                     // Selector = 1
    serializer.writeString(value)                     // String 数据
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(
        this.peer.ptr, 
        serializer.asBuffer(), 
        serializer.length()
    )
    serializer.release()
}

// 统一的 FFI 签名
func _ScrollableCommonMethod_setScrollBarWidth(
    ptr: KPointer, 
    buffer: KSerializerBuffer, 
    length: Int32
): Unit
```

#### **场景 2：静态方法 + Union 参数**
```typescript
// IDL 定义
interface TextFieldOps {
    static pointer textFieldOpsSetWidth(
        pointer node, 
        optional (Length or LayoutPolicy) value
    );
}

// 展开成多个 _serialize 方法（每个 Union 分支一个）
private static func textFieldOpsSetWidth_serialize(
    node: UInt64,           // 非 Union 参数，直接传递
    value: Option<Length>   // Union 的分支 0
): UInt64 {
    let serializer = SerializerBase.hold()
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)  // OBJECT 头
    serializer.writeInt8(Int8(0))                     // Selector = 0
    // 序列化 value (Length 类型)
    if (let Some(value) <- value) {
        // ... 序列化 Length
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    let retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(
        node,                   // ❌ 当前问题：这里缺少 node 参数！
        serializer.asBuffer(), 
        serializer.length()
    )
    serializer.release()
    return retval
}

private static func textFieldOpsSetWidth_serialize(
    node: UInt64,             // 非 Union 参数
    value: Option<Any>        // Union 的分支 1
): UInt64 {
    // 类似上面，但 Selector = 1
}

// 统一的 FFI 签名
func _TextFieldOps_textFieldOpsSetWidth(
    node: KPointer,            // ✅ 需要传递
    buffer: KSerializerBuffer, 
    length: Int32
): UInt64
```

---

## 三、当前代码问题分析

### 3.1 问题根源
**TypeConvertor 的默认行为**：
- 根据 IDL 类型判断 `useArray` (是否需要序列化)
- `Float64` → `useArray = false` (直接传递)
- `String` → `useArray = true` (需要序列化)
- `Union<Float64 | String>` → `useArray = true` (需要序列化)

**Union 展开后的分支方法**：
- 展开后的方法签名是 `func(value: Float64)` 或 `func(value: String)`
- `Float64` 不再是 Union 类型，变成了普通原始类型
- TypeConvertor 将其判定为 `useArray = false`
- **但 FFI 层期望的是统一的 buffer 签名！**

### 3.2 之前的错误修复尝试

#### ❌ **尝试 1：强制所有参数序列化**
```typescript
// PeersPrinter.ts L836-842
argConvertors.forEach(convertor => {
    if (!isPointerType && !convertor.isOut) {
        convertor.useArray = true  // 强制所有参数序列化
    }
})
```
- **问题**：把 `node: UInt64` 也强制序列化了
- **结果**：`node` 被序列化到 buffer，FFI 调用缺少第一个参数

#### ❌ **尝试 2：只强制 Union 类型参数序列化**
```typescript
// PeersPrinter.ts L836-842
argConvertors.forEach(convertor => {
    const isUnionType = idl.isUnionType(convertor.idlType)
    if (isUnionType && !isPointerType && !convertor.isOut) {
        convertor.useArray = true
    }
})
```
- **问题**：`Float64` 分支的 `idlType` 是 `PrimitiveType`，不是 `UnionType`
- **结果**：`Float64` 分支不被强制序列化，回到原始问题

---

## 四、正确的修复策略

### 4.1 判断依据
需要识别**当前方法是否是 Union 展开后的分支方法**，而不是判断参数类型。

### 4.2 标记机制
代码中已有两个标记：

1. **`__isParameterUnion`** (在 `method` 对象上)
   - 标记：这个方法包含 parameter-level Union
   - 用于：`scrollBarWidth` 这类方法

2. **`isUnionOverload`** (在 `peerMethod` 对象上)
   - 标记：这是 Union overload 展开后的方法
   - 用于：`generateUnionOverloads` 生成的方法

### 4.3 修复策略

#### **策略 A：基于标记强制序列化**
```typescript
// 检测到是 Union 相关方法时，强制所有非指针参数序列化
if ((method as any).__isParameterUnion || (peerMethod as any).isUnionOverload) {
    argConvertors.forEach(convertor => {
        const isPointerType = convertor.idlType === idl.IDLPointerType
        if (!isPointerType && !convertor.isOut) {
            convertor.useArray = true  // 强制序列化
        }
    })
}
```
- **问题**：会把 `node` 参数也序列化，导致 FFI 调用参数不匹配

#### **策略 B：区分直接传递和序列化参数**
```typescript
// 识别哪些参数应该直接传递（不序列化）
// 规则：原始类型（Int/UInt/Float）且不在 Union 上下文中
if (isUnionRelatedMethod) {
    argConvertors.forEach(convertor => {
        const isPrimitive = 是原始类型(convertor.idlType)
        const isPointer = convertor.idlType === idl.IDLPointerType
        
        // 对于 Union 分支方法：
        // - 指针：直接传递
        // - 原始类型但不是 Union 分支参数：直接传递
        // - Union 分支参数：强制序列化
        // - 其他：按默认规则
    })
}
```
- **问题**：如何区分 `node: UInt64` (应直接传递) 和 `value: Float64` (应序列化)？

#### **策略 C：参数位置判断**
```typescript
// 假设：Union 参数总是最后一个参数（或唯一需要序列化的参数）
// 对于静态方法：前面的参数直接传递，最后的 Union 参数序列化
```
- **问题**：这个假设可能不成立

---

## 五、需要确认的设计问题

### 5.1 关键问题
1. **`textFieldOpsSetWidth(node, value)` 中：**
   - `node` 应该直接传递
   - `value` 应该序列化
   - 如何在代码生成时区分它们？

2. **判断依据是什么？**
   - 参数名称？（不可靠）
   - 参数类型？（Union 展开后类型变了）
   - 参数位置？（第一个参数总是直接传递？）
   - IDL 原始定义？（是否能追溯到原始 Union 信息？）

3. **是否有统一规则？**
   - 静态方法的第一个参数（通常是 `node` 或 `ptr`）总是直接传递？
   - Union 参数（无论展开成什么类型）总是序列化？

### 5.2 建议的解决方向
需要在 Union 展开时**保留原始 Union 信息**：

```typescript
// 在展开 Union 时，标记哪个参数是 Union 分支
peerMethod.__unionParameterIndex = 1  // value 参数是 Union
peerMethod.__directPassParameters = [0]  // node 参数直接传递
```

或者在生成时检查 FFI 签名，反向推导参数传递方式。

---

## 六、ArkTS 参考实现验证

### 6.1 ArkTS 中的 textFieldOpsSetWidth
```typescript
// ArkTS 生成代码
static textFieldOpsSetWidth_serialize(
    node: KPointer,              // ✅ 直接传递
    value?: Length | LayoutPolicy // ✅ 序列化到 buffer
): KPointer {
    const thisSerializer = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        // ... 序列化 value（Union 类型）
    }
    const retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(
        node,                      // ✅ node 作为第一个参数直接传递
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
    return retval
}
```

### 6.2 关键设计原则（已验证）
1. ✅ **实例方法的 `this.peer.ptr`**：总是直接传递，不序列化
2. ✅ **静态方法的第一个参数**（通常是 `node: pointer`）：直接传递，不序列化
3. ✅ **Union 参数**：无论展开成什么类型，都必须序列化
4. ✅ **其他参数**：按 TypeConvertor 默认规则处理

---

## 七、正确的修复方案

### 7.1 核心问题总结
**当前代码的两个错误**：
1. ❌ `scrollBarWidth(Float64)`：`Float64` 分支未序列化（应该序列化）
2. ❌ `textFieldOpsSetWidth(node, value)`：所有参数都序列化了（`node` 应直接传递）

### 7.2 修复策略

#### **策略：基于参数来源判断**
```typescript
// 在 generateUnionOverloads 或 parameter union 处理中
argConvertors.forEach((convertor, index) => {
    const isPointerType = convertor.idlType === idl.IDLPointerType
    
    // 规则 1：指针类型总是直接传递
    if (isPointerType) {
        convertor.useArray = false
        return
    }
    
    // 规则 2：检查该参数是否来自原始 Union 定义
    const isFromUnion = /* 检查原始方法签名中该参数位置是否是 Union */
    
    if (isFromUnion) {
        // Union 参数（或其展开的分支）必须序列化
        convertor.useArray = true
    } else {
        // 非 Union 参数保持默认行为（通常直接传递）
        // convertor.useArray 保持 TypeConvertor 的默认值
    }
})
```

#### **关键点：如何识别 "来自 Union"？**
在 Union 展开时，需要保留原始信息：

**选项 A：标记参数索引**
```typescript
// 在展开 Union 时
peerMethod.__unionParameterIndices = [1]  // 第 1 个参数（value）来自 Union
```

**选项 B：检查原始方法**
```typescript
// 在 writePeerMethod 中
const originalMethod = method  // 原始方法定义
const originalParam = originalMethod.sig.params[index]
const isUnionParam = idl.isUnionType(originalParam.idlType)
```

### 7.3 实施步骤

#### **步骤 1：修改 parameter union 路径**
```typescript
// PeersPrinter.ts 中的 parameter union 处理
if ((method as any).__isParameterUnion && printer.language === Language.CJ) {
    argConvertors.forEach((convertor, index) => {
        // 检查原始方法签名中该参数是否是 Union
        const originalParam = method.sig.params[index]
        const isUnionParam = originalParam && idl.isUnionType(originalParam.idlType)
        const isPointerType = convertor.idlType === idl.IDLPointerType
        
        if (isUnionParam && !isPointerType && !convertor.isOut) {
            convertor.useArray = true  // 强制 Union 参数序列化
        }
    })
}
```

#### **步骤 2：修改 generateUnionOverloads 路径**
```typescript
// generateUnionOverloads 中
if (printer.language === Language.CJ) {
    argConvertors.forEach((convertor, index) => {
        // 检查原始方法签名中该参数是否是 Union
        const originalParam = method.sig.params[index]
        const isUnionParam = originalParam && idl.isUnionType(originalParam.idlType)
        const isPointerType = convertor.idlType === idl.IDLPointerType
        
        if (isUnionParam && !isPointerType && !convertor.isOut) {
            convertor.useArray = true  // 强制 Union 参数序列化
        }
        // 非 Union 参数保持默认（如 node 直接传递）
    })
}
```

### 7.4 预期结果

#### ✅ `scrollBarWidth(Float64)`
```cangjie
public func scrollBarWidthAttribute(value: Float64): Unit {
    let serializer = SerializerBase.hold()
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeInt8(Int8(0))  // selector
    serializer.writeFloat64(value) // ✅ Float64 被序列化
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(
        this.peer.ptr,            // ✅ ptr 直接传递
        serializer.asBuffer(), 
        serializer.length()
    )
    serializer.release()
}
```

#### ✅ `textFieldOpsSetWidth(node, value)`
```cangjie
private static func textFieldOpsSetWidth_serialize(
    node: UInt64,           // 第 0 个参数，非 Union
    value: Option<Length>   // 第 1 个参数，来自 Union
): UInt64 {
    let serializer = SerializerBase.hold()
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeInt8(Int8(0))  // selector
    // ... 序列化 value
    let retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth_Length(
        node,                      // ✅ node 直接传递（非 Union 参数）
        serializer.asBuffer(),     // ✅ value 序列化到 buffer
        serializer.length()
    )
    serializer.release()
    return retval
}
```

---

## 八、总结

### 设计原则（最终确认）
1. ✅ **实例方法的 `this.peer.ptr`**：总是作为第一个参数直接传递
2. ✅ **静态方法的非 Union 参数**（如 `node: pointer`）：直接传递
3. ✅ **Union 参数**：无论展开成什么类型（`Float64`/`String`），都必须序列化
4. ✅ **参数传递顺序**：`(直接参数..., buffer, length)`

### 核心修复逻辑
**在 Union 展开时，检查原始方法签名中该参数位置是否是 Union 类型**：
- 是 Union → 强制 `useArray = true`（序列化）
- 非 Union → 保持 TypeConvertor 默认行为（通常直接传递）

这样就能正确处理：
- `scrollBarWidth(Float64 or String)` → 两个分支都序列化
- `textFieldOpsSetWidth(pointer node, Union value)` → node 直接传递，value 序列化

