# ArkTS 序列化机制完全指南

**版本**: 1.0  
**创建时间**: 2025-10-21  
**适用范围**: ArkUI、Koala 项目序列化与反序列化对接  
**文档目的**: 为 CJ/C++ 反序列化实现提供完整的技术参考

---

## 📑 目录

1. [概述与架构](#1-概述与架构)
2. [SerializerBase 完整 API](#2-serializerbase-完整-api)
3. [DeserializerBase 完整 API](#3-deserializerbase-完整-api)
4. [数据类型序列化详解](#4-数据类型序列化详解)
5. [序列化器类的组织](#5-序列化器类的组织)
6. [Peer 类序列化模式](#6-peer-类序列化模式)
7. [序列化数据格式规范](#7-序列化数据格式规范)
8. [与 C++ 反序列化对接](#8-与-c-反序列化对接)
9. [性能分析与优化](#9-性能分析与优化)
10. [设计原则与最佳实践](#10-设计原则与最佳实践)
11. [常见问题与解决方案](#11-常见问题与解决方案)
12. [完整代码示例](#12-完整代码示例)

---

## 1. 概述与架构

### 1.1 序列化系统架构

```
┌─────────────────────────────────────────────────────────────┐
│                      ArkTS 层（前端）                         │
├─────────────────────────────────────────────────────────────┤
│  Component -> Peer.setAttribute() -> SerializerBase         │
│                                           ↓                  │
│                                    序列化为二进制             │
│                                           ↓                  │
│                                     asBuffer()               │
└──────────────────────────┬──────────────────────────────────┘
                           ↓
                  Native Module Call
                           ↓
┌─────────────────────────────────────────────────────────────┐
│                    原生层（C++/CJ）                           │
├─────────────────────────────────────────────────────────────┤
│  Deserializer -> 读取 Buffer -> 构造对象 -> 设置属性        │
└─────────────────────────────────────────────────────────────┘
```

### 1.2 核心组件

| 组件 | 职责 | 位置 |
|------|------|------|
| **SerializerBase** | ArkTS 端序列化基类 | `@koalaui/interop` |
| **DeserializerBase** | ArkTS 端反序列化基类 | `@koalaui/interop` |
| **Peer 类** | 组件的原生代理，负责调用序列化 | `generated/component/*.ets` |
| **Serializer 类** | 各数据类型的序列化器 | `generated/component/*.ets` |
| **ArkUIGeneratedNativeModule** | 原生方法调用接口 | `#components` |
| **C++ Deserializer** | C++ 端反序列化实现 | 原生代码（需实现） |

### 1.3 数据流向

```
TypeScript 值
    ↓
SerializerBase.writeXxx()
    ↓
内存 Buffer (NativeBuffer)
    ↓
ArkUIGeneratedNativeModule._NativeMethod(ptr, buffer, length)
    ↓
C++/CJ Deserializer.readXxx()
    ↓
C++/CJ 值
```

---

## 2. SerializerBase 完整 API

### 2.1 生命周期管理

```typescript
// 获取序列化器实例（从池中获取）
static hold(): SerializerBase

// 获取序列化后的缓冲区
asBuffer(): NativeBuffer

// 获取序列化数据的长度（字节数）
length(): int32

// 释放序列化器，返回到池中
release(): void
```

**使用模式**：
```typescript
const serializer = SerializerBase.hold()
try {
    // 序列化操作
    serializer.writeInt32(42)
    // 使用数据
    nativeCall(serializer.asBuffer(), serializer.length())
} finally {
    serializer.release()  // 必须释放
}
```

### 2.2 基础类型写入

#### 2.2.1 整数类型

```typescript
// 写入 8 位整数（1 字节）
writeInt8(value: int8): void

// 写入 32 位整数（4 字节）
writeInt32(value: int32): void

// 写入 64 位整数（8 字节）
writeInt64(value: int64): void
```

**实现细节**（以 writeInt32 为例）：
```typescript
final writeInt32(value: int32) {
    let pos = this._position
    let newPos = pos + 4
    if (newPos > this._last) {
        this.updateCapacity(4)
        pos = this._position
        newPos = pos + 4
    }
    unsafeMemory.writeInt32(pos, value)  // 直接写入内存
    this._position = newPos
}
```

#### 2.2.2 浮点类型

```typescript
// 写入 32 位浮点数（4 字节）
writeFloat32(value: float32): void

// 写入 64 位浮点数（8 字节）
writeFloat64(value: float64): void
```

#### 2.2.3 其他基础类型

```typescript
// 写入布尔值（1 字节）
writeBoolean(value: boolean): void

// 写入字符串（长度前缀 + UTF-8 编码）
writeString(value: string): void

// 写入指针（8 字节）
writePointer(value: KPointer): void
```

### 2.3 复合类型写入

#### 2.3.1 通用 number 类型

```typescript
// 写入 number 类型（运行时判断 int32/float32）
writeNumber(value: number | undefined): void
```

**实现逻辑**：
```typescript
final writeNumber(value: number | undefined) {
    if (value == undefined) {
        this.writeTag(Tags.UNDEFINED)
        return
    }
    // 运行时判断是整数还是浮点数
    if (Number.isInteger(value)) {
        this.writeTag(Tags.INT32)       // 1 字节 Tag
        this.writeInt32(value.toInt())  // 4 字节值
    } else {
        this.writeInt8(Tags.FLOAT32)    // 1 字节 Tag
        this.writeFloat32(value.toFloat())  // 4 字节值
    }
}
```

**序列化格式**：
```
整数: [Tag:INT32] [4字节int32]
浮点: [Tag:FLOAT32] [4字节float32]
```

#### 2.3.2 对象和回调

```typescript
// 持有并写入对象引用
holdAndWriteObject(obj: any): void

// 持有并写入回调函数
holdAndWriteCallback(callback: Function): void
```

### 2.4 标记写入

```typescript
// 写入类型标记
writeTag(tag: Tags): void

// 常用标记
enum Tags {
    UNDEFINED = 101,
    INT32 = 102,
    FLOAT32 = 103,
    STRING = 104,
    LENGTH = 105,
    RESOURCE = 106,
    OBJECT = 107,
}
```

### 2.5 运行时类型标记

```typescript
// RuntimeType 用于标记可选类型和联合类型
class RuntimeType {
    static readonly UNEXPECTED = -1
    static readonly NUMBER = 1
    static readonly STRING = 2
    static readonly OBJECT = 3      // 最常用
    static readonly BOOLEAN = 4
    static readonly UNDEFINED = 5   // 标记 undefined
    static readonly BIGINT = 6
    static readonly FUNCTION = 7
    static readonly SYMBOL = 8
    static readonly MATERIALIZED = 9
}
```

---

## 3. DeserializerBase 完整 API

### 3.1 基础类型读取

```typescript
// 读取 8 位整数
readInt8(): int8

// 读取 32 位整数
readInt32(): int32

// 读取 64 位整数
readInt64(): int64

// 读取 32 位浮点数
readFloat32(): float32

// 读取 64 位浮点数
readFloat64(): float64

// 读取布尔值
readBoolean(): boolean

// 读取字符串
readString(): string

// 读取指针
readPointer(): KPointer
```

### 3.2 复合类型读取

```typescript
// 读取 number（需要先读取 Tag）
readNumber(): number

// 读取对象引用
readObject(): any

// 读取回调资源
readCallbackResource(): CallbackResource
```

### 3.3 回调反序列化模式

回调的反序列化需要读取三个部分：

```typescript
// 1. 读取回调资源
const resource: CallbackResource = deserializer.readCallbackResource()

// 2. 读取调用指针
const callPtr: KPointer = deserializer.readPointer()

// 3. 读取同步调用指针
const callSyncPtr: KPointer = deserializer.readPointer()

// 4. 构造代理函数
const callback = (arg1, arg2) => {
    const argSerializer = SerializerBase.hold()
    argSerializer.writeInt32(resource.resourceId)
    argSerializer.writePointer(callPtr)
    argSerializer.writePointer(callSyncPtr)
    argSerializer.writeXxx(arg1)  // 序列化参数
    argSerializer.writeXxx(arg2)
    InteropNativeModule._CallCallbackSync(
        callbackKind, 
        callbackId, 
        argSerializer.asBuffer(), 
        argSerializer.length()
    )
    argSerializer.release()
}
```

---

## 4. 数据类型序列化详解

### 4.1 可选类型 (Optional Types)

#### 模式

```typescript
// 序列化
if (value !== undefined) {
    serializer.writeInt8(RuntimeType.OBJECT)
    // 写入实际值
} else {
    serializer.writeInt8(RuntimeType.UNDEFINED)
}

// 反序列化
const runtimeType = deserializer.readInt8().toInt()
let result: T | undefined = undefined
if (runtimeType != RuntimeType.UNDEFINED) {
    result = // 读取实际值
}
```

#### 示例

```typescript
// alignContent?: Alignment

// 序列化 (stack.ets:57-68)
setAlignContentAttribute(value: Alignment | undefined): void {
    const thisSerializer = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue = (value as Alignment)
        thisSerializer.writeInt32(valueTmpValue.valueOf())
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    ArkUIGeneratedNativeModule._StackAttribute_setAlignContent(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}

// 反序列化 (stack.ets:163-167)
const alignContentTmpBuf_runtimeType = valueDeserializer.readInt8().toInt()
let alignContentTmpBuf: Alignment | undefined = undefined
if ((alignContentTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
    alignContentTmpBuf = Alignment.fromValue(valueDeserializer.readInt32())
}
```

#### 序列化格式

```
有值: [OBJECT:1字节] [值数据:N字节]
无值: [UNDEFINED:1字节]
```

### 4.2 联合类型 (Union Types)

#### 模式

联合类型使用**类型索引**来区分具体类型：

```typescript
// 序列化
if (value instanceof Type1) {
    serializer.writeInt8((0).toChar())  // 类型索引 0
    // 序列化 Type1
} else if (value instanceof Type2) {
    serializer.writeInt8((1).toChar())  // 类型索引 1
    // 序列化 Type2
} else if (value instanceof Type3) {
    serializer.writeInt8((2).toChar())  // 类型索引 2
    // 序列化 Type3
}

// 反序列化
const unionSelector = deserializer.readInt8()
let result: Type1 | Type2 | Type3
if (unionSelector == (0).toChar()) {
    result = // 读取 Type1
} else if (unionSelector == (1).toChar()) {
    result = // 读取 Type2
} else if (unionSelector == (2).toChar()) {
    result = // 读取 Type3
} else {
    throw new Error("Invalid union selector")
}
```

#### 示例：ResourceColor

```typescript
// type ResourceColor = Color | number | string | Resource

// 序列化 (checkbox.ets:81-107)
setSelectedColorAttribute(value: ResourceColor | undefined): void {
    const thisSerializer = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue = value!
        
        if (valueTmpValue instanceof Color) {
            thisSerializer.writeInt8((0).toChar())  // 索引 0
            const valueTmpValueForIdx0 = valueTmpValue as Color
            thisSerializer.writeInt32(valueTmpValueForIdx0.getOrdinal())
            
        } else if (valueTmpValue instanceof number) {
            thisSerializer.writeInt8((1).toChar())  // 索引 1
            const valueTmpValueForIdx1 = valueTmpValue as number
            thisSerializer.writeNumber(valueTmpValueForIdx1)
            
        } else if (valueTmpValue instanceof string) {
            thisSerializer.writeInt8((2).toChar())  // 索引 2
            const valueTmpValueForIdx2 = valueTmpValue as string
            thisSerializer.writeString(valueTmpValueForIdx2)
            
        } else if (valueTmpValue instanceof Resource) {
            thisSerializer.writeInt8((3).toChar())  // 索引 3
            const valueTmpValueForIdx3 = valueTmpValue as Resource
            Resource_serializer.write(thisSerializer, valueTmpValueForIdx3)
        }
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    ArkUIGeneratedNativeModule._CheckboxAttribute_setSelectedColor(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}

// 反序列化 (units.ets:731-748)
const topTmpBuf_runtimeType = valueDeserializer.readInt8().toInt()
let topTmpBuf: ResourceColor | undefined = undefined
if ((topTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
    const topTmpBuf_UnionSelector = valueDeserializer.readInt8()
    let topTmpBuf_: Color | number | string | Resource | undefined
    
    if (topTmpBuf_UnionSelector == (0).toChar()) {
        topTmpBuf_ = Color.values()[valueDeserializer.readInt32()]
        
    } else if (topTmpBuf_UnionSelector == (1).toChar()) {
        topTmpBuf_ = (valueDeserializer.readNumber() as number)
        
    } else if (topTmpBuf_UnionSelector == (2).toChar()) {
        topTmpBuf_ = (valueDeserializer.readString() as string)
        
    } else if (topTmpBuf_UnionSelector == (3).toChar()) {
        topTmpBuf_ = Resource_serializer.read(valueDeserializer)
        
    } else {
        throw new Error("One of the branches has to be chosen")
    }
    topTmpBuf = (topTmpBuf_ as Color | number | string | Resource)
}
```

#### 序列化格式

```
有值:
  [RuntimeType.OBJECT:1字节] 
  [UnionSelector:1字节]  ← 类型索引 (0,1,2,...)
  [值数据:N字节]

无值:
  [RuntimeType.UNDEFINED:1字节]
```

**关键要点**：
- 联合类型的索引顺序必须严格匹配
- 索引从 0 开始递增
- 使用 `writeInt8((index).toChar())` 写入索引

### 4.3 枚举类型 (Enum Types)

#### 模式

```typescript
// 序列化
serializer.writeInt32(enumValue.valueOf())

// 反序列化
const enumValue = EnumType.fromValue(deserializer.readInt32())
```

#### 示例

```typescript
// shape?: CheckBoxShape

// 序列化 (checkbox.ets:109-120)
setShapeAttribute(value: CheckBoxShape | undefined): void {
    const thisSerializer = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue = (value as CheckBoxShape)
        thisSerializer.writeInt32(valueTmpValue.valueOf())
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    ArkUIGeneratedNativeModule._CheckboxAttribute_setShape(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}

// 反序列化 (stack.ets:163-167)
const alignContentTmpBuf_runtimeType = valueDeserializer.readInt8().toInt()
let alignContentTmpBuf: Alignment | undefined = undefined
if ((alignContentTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
    alignContentTmpBuf = Alignment.fromValue(valueDeserializer.readInt32())
}
```

#### 序列化格式

```
[RuntimeType:1字节] [枚举值:4字节int32]
```

**注意**：
- 枚举值使用 `valueOf()` 获取整数值
- 反序列化使用 `EnumType.fromValue()` 或 `EnumType.values()[index]`

### 4.4 数组类型 (Array Types)

#### 模式

```typescript
// 序列化
serializer.writeInt32((array.length).toInt())  // 先写入长度
for (let i = 0; i < array.length; i++) {
    // 序列化每个元素
    serializeElement(serializer, array[i])
}

// 反序列化
const length = deserializer.readInt32()
let result: T[] = []
for (let i = 0; i < length; i++) {
    result.push(deserializeElement(deserializer))
}
```

#### 示例

```typescript
// ColorFilter 构造函数 (units.ets:48-58)
static construct(value: Array<number>): KPointer {
    const thisSerializer = SerializerBase.hold()
    
    // 写入数组长度
    thisSerializer.writeInt32((value.length).toInt())
    
    // 写入每个元素
    for (let valueCounterI = 0; valueCounterI < value.length; valueCounterI++) {
        const valueTmpElement: number = value[valueCounterI]
        thisSerializer.writeNumber(valueTmpElement)
    }
    
    const retval = ArkUIGeneratedNativeModule._ColorFilter_construct(
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
    return retval
}

// 反序列化（伪代码）
const length = deserializer.readInt32()
let array: number[] = []
for (let i = 0; i < length; i++) {
    array.push(deserializer.readNumber())
}
```

#### 序列化格式

```
[数组长度:4字节int32] [元素0:N字节] [元素1:M字节] ...
```

### 4.5 对象类型 (Object/Interface Types)

#### 模式

对象按**固定字段顺序**逐个序列化：

```typescript
// 序列化器类
export class MyObject_serializer {
    public static write(buffer: SerializerBase, value: MyObject): void {
        // 字段1
        if (value.field1 !== undefined) {
            buffer.writeInt8(RuntimeType.OBJECT)
            // 序列化 field1
        } else {
            buffer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        // 字段2
        if (value.field2 !== undefined) {
            buffer.writeInt8(RuntimeType.OBJECT)
            // 序列化 field2
        } else {
            buffer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        // ... 更多字段
    }
    
    public static read(buffer: DeserializerBase): MyObject {
        // 按相同顺序读取字段1
        const field1_runtimeType = buffer.readInt8().toInt()
        let field1 = undefined
        if (field1_runtimeType != RuntimeType.UNDEFINED) {
            field1 = // 读取 field1
        }
        
        // 按相同顺序读取字段2
        const field2_runtimeType = buffer.readInt8().toInt()
        let field2 = undefined
        if (field2_runtimeType != RuntimeType.UNDEFINED) {
            field2 = // 读取 field2
        }
        
        // 构造对象
        return { field1, field2 } as MyObject
    }
}
```

#### 示例：StackOptions

```typescript
// interface StackOptions { alignContent?: Alignment }

// 序列化 (stack.ets:149-160)
export class StackOptions_serializer {
    public static write(buffer: SerializerBase, value: StackOptions): void {
        let valueSerializer = buffer
        const valueHolderForAlignContent = value.alignContent
        
        if (valueHolderForAlignContent !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForAlignContentTmpValue = (valueHolderForAlignContent as Alignment)
            valueSerializer.writeInt32(valueHolderForAlignContentTmpValue.valueOf())
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
    }
    
    public static read(buffer: DeserializerBase): StackOptions {
        let valueDeserializer = buffer
        const alignContentTmpBuf_runtimeType = valueDeserializer.readInt8().toInt()
        let alignContentTmpBuf: Alignment | undefined = undefined
        
        if ((alignContentTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            alignContentTmpBuf = Alignment.fromValue(valueDeserializer.readInt32())
        }
        
        const alignContentTmpResult: Alignment | undefined = alignContentTmpBuf
        let value: StackOptions = ({ alignContent: alignContentTmpResult } as StackOptions)
        return value
    }
}
```

#### 示例：复杂对象（CheckboxOptions）

```typescript
// interface CheckboxOptions {
//     name?: string;
//     group?: string;
//     indicatorBuilder?: CustomBuilder;
// }

// 序列化 (checkbox.ets:386-413)
export class CheckboxOptions_serializer {
    public static write(buffer: SerializerBase, value: CheckboxOptions): void {
        let valueSerializer = buffer
        
        // 字段1: name
        const valueHolderForName = value.name
        if (valueHolderForName !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForNameTmpValue = valueHolderForName!
            valueSerializer.writeString(valueHolderForNameTmpValue)
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        // 字段2: group
        const valueHolderForGroup = value.group
        if (valueHolderForGroup !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForGroupTmpValue = valueHolderForGroup!
            valueSerializer.writeString(valueHolderForGroupTmpValue)
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        // 字段3: indicatorBuilder (回调)
        const valueHolderForIndicatorBuilder = value.indicatorBuilder
        if (valueHolderForIndicatorBuilder !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForIndicatorBuilderTmpValue = valueHolderForIndicatorBuilder!
            valueSerializer.holdAndWriteCallback(
                CallbackTransformer.transformFromCustomBuilder(valueHolderForIndicatorBuilderTmpValue)
            )
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
    }
    
    public static read(buffer: DeserializerBase): CheckboxOptions {
        // 读取字段必须按照写入顺序
        // ... (见完整代码)
    }
}
```

#### 序列化格式

```
[字段1的RuntimeType:1字节] [字段1的值:N字节]
[字段2的RuntimeType:1字节] [字段2的值:M字节]
[字段3的RuntimeType:1字节] [字段3的值:K字节]
...
```

**关键原则**：
- ✅ 字段顺序必须严格一致
- ✅ 不序列化字段名，只序列化值
- ✅ 可选字段使用 RuntimeType 标记

### 4.6 回调函数 (Callback Types)

#### 序列化

```typescript
// 序列化
serializer.holdAndWriteCallback(callback)
```

#### 反序列化

回调的反序列化需要创建代理函数：

```typescript
// 读取回调元数据
const callbackResource: CallbackResource = deserializer.readCallbackResource()
const callPointer: KPointer = deserializer.readPointer()
const callSyncPointer: KPointer = deserializer.readPointer()

// 创建代理函数
const proxyCallback = (arg1, arg2, ...) => {
    const argsSerializer = SerializerBase.hold()
    argsSerializer.writeInt32(callbackResource.resourceId)
    argsSerializer.writePointer(callPointer)
    argsSerializer.writePointer(callSyncPointer)
    
    // 序列化参数
    argsSerializer.writeXxx(arg1)
    argsSerializer.writeXxx(arg2)
    
    // 调用原始回调
    InteropNativeModule._CallCallbackSync(
        callbackKind,
        callbackId,
        argsSerializer.asBuffer(),
        argsSerializer.length()
    )
    
    argsSerializer.release()
}
```

#### 示例

```typescript
// onChange?: (value: boolean) => void

// 序列化 (checkbox.ets:161-172)
setOnChangeAttribute(value: OnCheckboxChangeCallback | undefined): void {
    const thisSerializer = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue = value!
        thisSerializer.holdAndWriteCallback(valueTmpValue)
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    ArkUIGeneratedNativeModule._CheckboxAttribute_setOnChange(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}

// 反序列化 (checkbox.ets:369-381)
const triggerChangeTmpBufBufResource: CallbackResource = valueDeserializer.readCallbackResource()
const triggerChangeTmpBufBufCall: KPointer = valueDeserializer.readPointer()
const triggerChangeTmpBufBufCallSync: KPointer = valueDeserializer.readPointer()

const triggerChangeTmpResult: ((value0: boolean) => void) = (value0: boolean): void => {
    const triggerChangeTmpBufBufArgsSerializer = SerializerBase.hold()
    triggerChangeTmpBufBufArgsSerializer.writeInt32(triggerChangeTmpBufBufResource.resourceId)
    triggerChangeTmpBufBufArgsSerializer.writePointer(triggerChangeTmpBufBufCall)
    triggerChangeTmpBufBufArgsSerializer.writePointer(triggerChangeTmpBufBufCallSync)
    triggerChangeTmpBufBufArgsSerializer.writeBoolean(value0)
    
    InteropNativeModule._CallCallbackSync(
        10, 
        313269291, 
        triggerChangeTmpBufBufArgsSerializer.asBuffer(), 
        triggerChangeTmpBufBufArgsSerializer.length()
    )
    
    triggerChangeTmpBufBufArgsSerializer.release()
    return
}
```

#### 序列化格式

```
序列化端:
  [RuntimeType:1字节] [持有的回调引用]

反序列化端读取:
  [CallbackResource] [CallPointer:8字节] [CallSyncPointer:8字节]
```

### 4.7 MaterializedBase 对象（带原生指针）

#### 模式

```typescript
// 序列化
serializer.writePointer(toPeerPtr(object))

// 反序列化
const ptr = deserializer.readPointer()
const object = ObjectInternal.fromPtr(ptr)
```

#### 示例

```typescript
// ColorFilter 序列化 (units.ets:255-264)
export class ColorFilter_serializer {
    public static write(buffer: SerializerBase, value: ColorFilter): void {
        let valueSerializer = buffer
        valueSerializer.writePointer(toPeerPtr(value))
    }
    
    public static read(buffer: DeserializerBase): ColorFilter {
        let valueDeserializer = buffer
        let ptr: KPointer = valueDeserializer.readPointer()
        return ColorFilterInternal.fromPtr(ptr)
    }
}
```

#### 序列化格式

```
[指针:8字节KPointer]
```

**说明**：
- 这种类型持有原生资源
- 只传递指针，不复制对象
- 需要生命周期管理（Finalizable）

---

## 5. 序列化器类的组织

### 5.1 命名约定

```typescript
// 格式：<TypeName>_serializer
CheckboxOptions_serializer
StackOptions_serializer
RowOptions_serializer
EdgeColors_serializer
Font_serializer
```

### 5.2 标准结构

```typescript
export class <TypeName>_serializer {
    // 序列化方法
    public static write(buffer: SerializerBase, value: <TypeName>): void {
        // 实现序列化逻辑
    }
    
    // 反序列化方法
    public static read(buffer: DeserializerBase): <TypeName> {
        // 实现反序列化逻辑
        return value
    }
}
```

### 5.3 分类

#### 5.3.1 基础类型序列化器

处理简单的 interface/object：

```typescript
// AccessibilityOptions_serializer
// Bias_serializer
// ChainWeightOptions_serializer
// Offset_serializer
```

#### 5.3.2 组件配置序列化器

组件特定的配置对象：

```typescript
// CheckboxOptions_serializer
// StackOptions_serializer
// RowOptions_serializer
// TextOptions_serializer
```

#### 5.3.3 通用类型序列化器

可在多处复用的类型：

```typescript
// EdgeColors_serializer
// EdgeWidths_serializer
// BorderRadiuses_serializer
// Font_serializer
// MarkStyle_serializer
```

#### 5.3.4 MaterializedBase 序列化器

包含原生指针的对象：

```typescript
// ColorFilter_serializer
// Resource_serializer
// TextController_serializer
```

---

## 6. Peer 类序列化模式

### 6.1 Peer 类结构

```typescript
export class Ark<Component>Peer extends ArkCommonMethodPeer {
    attributeSet?: <Component>Modifier;
    
    public constructor(peerPtr: KPointer, id: int32, name: string = "", flags: int32 = 0) {
        super(peerPtr, id, name, flags)
    }
    
    public static create(component?: ComponentBase, flags: int32 = 0): Ark<Component>Peer {
        const peerId = PeerNode.nextId()
        const _peerPtr = ArkUIGeneratedNativeModule._<Component>_construct(peerId, flags)
        const _peer = new Ark<Component>Peer(_peerPtr, peerId, '<Component>', flags)
        component?.setPeer(_peer)
        return _peer
    }
    
    // 属性设置方法
    set<Property>Attribute(value: <Type>): void { ... }
}
```

### 6.2 属性设置方法的标准模式

```typescript
set<PropertyName>Attribute(value: <Type>): void {
    // 1. 获取序列化器
    const thisSerializer: SerializerBase = SerializerBase.hold()
    
    // 2. 序列化参数（根据类型使用不同策略）
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        // 序列化逻辑...
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    
    // 3. 调用原生方法
    ArkUIGeneratedNativeModule._<Component>Attribute_set<Property>(
        this.peer.ptr,              // 原生对象指针
        thisSerializer.asBuffer(),   // 序列化数据缓冲区
        thisSerializer.length()      // 数据长度
    )
    
    // 4. 释放序列化器
    thisSerializer.release()
}
```

### 6.3 完整示例

```typescript
// ArkCheckboxPeer 的 setSelectAttribute 方法
export class ArkCheckboxPeer extends ArkCommonMethodPeer {
    setSelectAttribute(value: boolean | Bindable<boolean> | undefined): void {
        const thisSerializer: SerializerBase = SerializerBase.hold()
        
        if (value !== undefined) {
            thisSerializer.writeInt8(RuntimeType.OBJECT)
            const valueTmpValue = value!
            
            // 处理联合类型
            if (valueTmpValue instanceof boolean) {
                thisSerializer.writeInt8((0).toChar())
                const valueTmpValueForIdx0 = valueTmpValue as boolean
                thisSerializer.writeBoolean(valueTmpValueForIdx0)
                
            } else if (valueTmpValue instanceof Bindable<boolean>) {
                thisSerializer.writeInt8((1).toChar())
                const valueTmpValueForIdx1 = valueTmpValue as Bindable<boolean>
                Bindable_Boolean_serializer.write(thisSerializer, valueTmpValueForIdx1)
            }
        } else {
            thisSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        ArkUIGeneratedNativeModule._CheckboxAttribute_setSelect(
            this.peer.ptr, 
            thisSerializer.asBuffer(), 
            thisSerializer.length()
        )
        
        thisSerializer.release()
    }
}
```

---

## 7. 序列化数据格式规范

### 7.1 基础类型格式

| 类型 | 格式 | 大小 |
|------|------|------|
| `int8` | `[1字节整数]` | 1 字节 |
| `int32` | `[4字节整数]` | 4 字节 |
| `int64` | `[8字节整数]` | 8 字节 |
| `float32` | `[4字节浮点]` | 4 字节 |
| `float64` | `[8字节浮点]` | 8 字节 |
| `boolean` | `[1字节:0/1]` | 1 字节 |
| `string` | `[长度:4字节][UTF-8数据]` | 4 + N 字节 |
| `KPointer` | `[8字节指针]` | 8 字节 |

### 7.2 可选类型格式

```
有值:
  [RuntimeType.OBJECT: 1字节]
  [值数据: N字节]

无值:
  [RuntimeType.UNDEFINED: 1字节]
```

### 7.3 联合类型格式

```
有值:
  [RuntimeType.OBJECT: 1字节]
  [UnionSelector: 1字节]  ← 类型索引 (0, 1, 2, ...)
  [值数据: N字节]

无值:
  [RuntimeType.UNDEFINED: 1字节]
```

### 7.4 number 类型格式

```
整数:
  [Tag.INT32: 1字节]
  [int32值: 4字节]

浮点数:
  [Tag.FLOAT32: 1字节]
  [float32值: 4字节]
```

### 7.5 枚举类型格式

```
[RuntimeType: 1字节]
[枚举值: 4字节int32]
```

### 7.6 数组类型格式

```
[数组长度: 4字节int32]
[元素0: N0字节]
[元素1: N1字节]
[元素2: N2字节]
...
```

### 7.7 对象类型格式

```
[字段1的RuntimeType: 1字节] [字段1值: N1字节]
[字段2的RuntimeType: 1字节] [字段2值: N2字节]
[字段3的RuntimeType: 1字节] [字段3值: N3字节]
...
```

### 7.8 回调类型格式

```
[CallbackResource]
[CallPointer: 8字节]
[CallSyncPointer: 8字节]
```

### 7.9 完整示例：ResourceColor

```
类型: ResourceColor = Color | number | string | Resource

示例值: Color.Red
序列化格式:
  [RuntimeType.OBJECT: 1字节]
  [UnionSelector(0): 1字节]
  [Color.Red.ordinal: 4字节int32]
  总计: 6 字节

示例值: 0xFF0000
序列化格式:
  [RuntimeType.OBJECT: 1字节]
  [UnionSelector(1): 1字节]
  [Tag.INT32: 1字节]
  [0xFF0000: 4字节int32]
  总计: 7 字节

示例值: "#FF0000"
序列化格式:
  [RuntimeType.OBJECT: 1字节]
  [UnionSelector(2): 1字节]
  [长度7: 4字节]
  ["#FF0000": 7字节UTF-8]
  总计: 13 字节

示例值: $r('app.color.red')
序列化格式:
  [RuntimeType.OBJECT: 1字节]
  [UnionSelector(3): 1字节]
  [Resource序列化数据: N字节]
  总计: 2 + N 字节
```

---

## 8. 与 C++ 反序列化对接

### 8.1 函数签名

#### ArkTS 端调用

```typescript
ArkUIGeneratedNativeModule._<Component>Attribute_set<Property>(
    peerPtr: KPointer,        // C++ 对象指针
    buffer: NativeBuffer,     // 序列化数据缓冲区
    length: int32             // 数据长度（字节）
)
```

#### C++ 端接收

```cpp
void ComponentAttribute_setProperty(
    void* peerPtr,            // C++ 对象指针
    uint8_t* buffer,          // 数据缓冲区
    int32_t length            // 数据长度
) {
    // 1. 创建反序列化器
    Deserializer deserializer(buffer, length);
    
    // 2. 反序列化数据
    // ... 按照序列化顺序读取
    
    // 3. 设置属性
    auto* component = static_cast<Component*>(peerPtr);
    component->setProperty(value);
}
```

### 8.2 C++ Deserializer 实现要求

```cpp
class Deserializer {
public:
    Deserializer(uint8_t* buffer, int32_t length);
    
    // 基础类型读取
    int8_t ReadInt8();
    int32_t ReadInt32();
    int64_t ReadInt64();
    float ReadFloat32();
    double ReadFloat64();
    bool ReadBoolean();
    std::string ReadString();
    void* ReadPointer();
    
    // 复合类型读取
    double ReadNumber();  // 需要先读取 Tag
    
    // 辅助方法
    uint8_t ReadTag();
    int32_t ReadRuntimeType();
    
private:
    uint8_t* buffer_;
    int32_t position_;
    int32_t length_;
};
```

### 8.3 类型映射表

| ArkTS Type | Serialization | C++ Type | Deserialization |
|-----------|---------------|----------|-----------------|
| `boolean` | `writeBoolean` | `bool` | `ReadBoolean()` |
| `int8` | `writeInt8` | `int8_t` | `ReadInt8()` |
| `int32` | `writeInt32` | `int32_t` | `ReadInt32()` |
| `int64` | `writeInt64` | `int64_t` | `ReadInt64()` |
| `float32` | `writeFloat32` | `float` | `ReadFloat32()` |
| `float64` / `double` | `writeFloat64` | `double` | `ReadFloat64()` |
| `number` | `writeNumber` | `double` | `ReadNumber()` |
| `string` | `writeString` | `std::string` | `ReadString()` |
| `KPointer` | `writePointer` | `void*` | `ReadPointer()` |
| `enum` | `writeInt32(valueOf())` | `enum class` | `static_cast<Enum>(ReadInt32())` |

### 8.4 反序列化示例

#### 示例1：简单枚举类型

```cpp
// ArkTS: setAlignContentAttribute(value: Alignment | undefined)

void StackAttribute_setAlignContent(void* peerPtr, uint8_t* buffer, int32_t length) {
    Deserializer deserializer(buffer, length);
    
    // 读取 RuntimeType
    int32_t runtimeType = deserializer.ReadInt8();
    
    if (runtimeType == RuntimeType::OBJECT) {
        // 读取枚举值
        int32_t alignValue = deserializer.ReadInt32();
        Alignment align = static_cast<Alignment>(alignValue);
        
        // 设置属性
        auto* stack = static_cast<StackComponent*>(peerPtr);
        stack->SetAlignContent(align);
    }
    // runtimeType == UNDEFINED 时不设置
}
```

#### 示例2：联合类型

```cpp
// ArkTS: setSelectedColorAttribute(value: ResourceColor | undefined)
// ResourceColor = Color | number | string | Resource

void CheckboxAttribute_setSelectedColor(void* peerPtr, uint8_t* buffer, int32_t length) {
    Deserializer deserializer(buffer, length);
    
    // 读取 RuntimeType
    int32_t runtimeType = deserializer.ReadInt8();
    
    if (runtimeType == RuntimeType::OBJECT) {
        // 读取联合类型索引
        int8_t unionSelector = deserializer.ReadInt8();
        
        ResourceColor color;
        switch (unionSelector) {
            case 0: {  // Color enum
                int32_t colorValue = deserializer.ReadInt32();
                color = ResourceColor::FromColor(static_cast<Color>(colorValue));
                break;
            }
            case 1: {  // number
                double numberValue = deserializer.ReadNumber();
                color = ResourceColor::FromNumber(numberValue);
                break;
            }
            case 2: {  // string
                std::string strValue = deserializer.ReadString();
                color = ResourceColor::FromString(strValue);
                break;
            }
            case 3: {  // Resource
                void* resourcePtr = deserializer.ReadPointer();
                color = ResourceColor::FromResource(resourcePtr);
                break;
            }
        }
        
        auto* checkbox = static_cast<CheckboxComponent*>(peerPtr);
        checkbox->SetSelectedColor(color);
    }
}
```

#### 示例3：对象类型

```cpp
// ArkTS: setStackOptionsAttribute(options?: StackOptions)
// interface StackOptions { alignContent?: Alignment }

void StackInterface_setStackOptions(void* peerPtr, uint8_t* buffer, int32_t length) {
    Deserializer deserializer(buffer, length);
    
    // 读取 options 的 RuntimeType
    int32_t runtimeType = deserializer.ReadInt8();
    
    if (runtimeType == RuntimeType::OBJECT) {
        StackOptions options;
        
        // 读取 alignContent 字段
        int32_t alignContentRuntimeType = deserializer.ReadInt8();
        if (alignContentRuntimeType == RuntimeType::OBJECT) {
            int32_t alignValue = deserializer.ReadInt32();
            options.alignContent = static_cast<Alignment>(alignValue);
        } else {
            options.alignContent = std::nullopt;
        }
        
        auto* stack = static_cast<StackComponent*>(peerPtr);
        stack->SetOptions(options);
    }
}
```

#### 示例4：数组类型

```cpp
// ArkTS: ColorFilter.construct(value: Array<number>)

void* ColorFilter_construct(uint8_t* buffer, int32_t length) {
    Deserializer deserializer(buffer, length);
    
    // 读取数组长度
    int32_t arrayLength = deserializer.ReadInt32();
    
    // 读取数组元素
    std::vector<double> values;
    for (int32_t i = 0; i < arrayLength; i++) {
        double value = deserializer.ReadNumber();
        values.push_back(value);
    }
    
    // 创建 ColorFilter
    return new ColorFilter(values);
}
```

### 8.5 ReadNumber 实现

```cpp
double Deserializer::ReadNumber() {
    // 读取 Tag
    uint8_t tag = ReadInt8();
    
    switch (tag) {
        case Tags::INT32: {
            int32_t intValue = ReadInt32();
            return static_cast<double>(intValue);
        }
        case Tags::FLOAT32: {
            float floatValue = ReadFloat32();
            return static_cast<double>(floatValue);
        }
        default:
            throw std::runtime_error("Invalid number tag");
    }
}
```

---

## 9. 性能分析与优化

### 9.1 序列化开销对比

| 类型 | 编译时开销 | 运行时开销 | 序列化大小 | 反序列化开销 |
|------|-----------|-----------|-----------|-------------|
| **`double`** | 类型检查 | ✅ 无 | 8 字节 | 固定读取 |
| **`int32`** | 类型检查 | ✅ 无 | 4 字节 | 固定读取 |
| **`number`** | 类型检查 | ❌ `Number.isInteger()` | 5 字节（含 Tag） | 需要读取 Tag |

### 9.2 具体案例分析

#### 案例1：fontSize (细化为 double)

```typescript
// 声明: fontSize(value: number | string | Resource)
// 生成: fontSize(value: double | string | Resource)

// 序列化
if (value instanceof double) {
    serializer.writeFloat64(value)  // 8 字节，无 Tag
}

// 优势：
// ✅ 无运行时判断
// ✅ 高精度（float64）
// ✅ 直接写入
```

**序列化格式**：
```
[RuntimeType.OBJECT: 1字节]
[UnionSelector(0): 1字节]
[double值: 8字节]
总计: 10 字节
```

#### 案例2：maxLines (细化为 int32)

```typescript
// 声明: maxLines(value: number)
// 生成: maxLines(value: int32)

// 序列化
serializer.writeInt32(value)  // 4 字节，无 Tag

// 优势：
// ✅ 无运行时判断
// ✅ 空间效率高（4 字节）
// ✅ 直接写入
```

**序列化格式**：
```
[RuntimeType.OBJECT: 1字节]
[int32值: 4字节]
总计: 5 字节
```

#### 案例3：ResourceColor 中的 number (未细化)

```typescript
// 声明: type ResourceColor = Color | number | string | Resource
// 生成: 保持 number

// 序列化
if (value instanceof number) {
    serializer.writeNumber(value)  // 需要运行时判断 + Tag
}

// 劣势：
// ❌ 需要运行时判断 (Number.isInteger)
// ❌ 需要额外 Tag (1 字节)
// ❌ 可能精度损失（float32）
```

**序列化格式**：
```
整数:
[RuntimeType.OBJECT: 1字节]
[UnionSelector(1): 1字节]
[Tag.INT32: 1字节]
[int32值: 4字节]
总计: 7 字节

浮点:
[RuntimeType.OBJECT: 1字节]
[UnionSelector(1): 1字节]
[Tag.FLOAT32: 1字节]
[float32值: 4字节]
总计: 7 字节
```

### 9.3 性能对比图

```
序列化流程对比

细化类型（double/int32）:
┌──────────────┐
│ TypeScript 值 │
└──────┬───────┘
       ↓ (编译时类型检查)
┌──────────────┐
│ writeFloat64/│
│ writeInt32   │
└──────┬───────┘
       ↓ (直接写入)
┌──────────────┐
│  序列化完成   │
│ 无运行时开销  │
└──────────────┘

未细化类型（number）:
┌──────────────┐
│ TypeScript 值 │
└──────┬───────┘
       ↓ (编译时类型检查)
┌──────────────┐
│ writeNumber  │
└──────┬───────┘
       ↓ (运行时判断)
┌──────────────┐
│Number.isInt?│
└──┬─────────┬┘
   ↓ true   ↓ false
┌─────┐  ┌──────┐
│INT32│  │FLOAT32│ (写入Tag)
└──┬──┘  └───┬──┘
   └─────────┘
       ↓
┌──────────────┐
│  序列化完成   │
│ 有运行时开销  │
└──────────────┘
```

### 9.4 优化建议

#### 1. 类型细化

**优先使用细化类型**（`double`, `int32`）而非通用 `number`：

```typescript
// ✅ 推荐
fontSize(value: double)
maxLines(value: int32)

// ⚠️ 避免（除非必要）
someValue(value: number)
```

#### 2. 避免不必要的可选类型

```typescript
// ✅ 如果值总是存在，不要使用可选类型
required(value: int32)

// ⚠️ 避免不必要的可选
optional(value: int32 | undefined)  // 额外 1 字节 RuntimeType
```

#### 3. 减少联合类型的分支

```typescript
// ✅ 简单联合
type SimpleUnion = string | number  // 2 个分支

// ⚠️ 复杂联合
type ComplexUnion = A | B | C | D | E  // 5 个分支，更多判断
```

#### 4. 批量序列化

```typescript
// ✅ 一次序列化多个属性
const serializer = SerializerBase.hold()
serializer.writeInt32(value1)
serializer.writeString(value2)
serializer.writeBoolean(value3)
nativeCall(serializer.asBuffer(), serializer.length())
serializer.release()

// ⚠️ 避免多次调用
setAttribute1(value1)  // 创建并释放 serializer
setAttribute2(value2)  // 创建并释放 serializer
setAttribute3(value3)  // 创建并释放 serializer
```

---

## 10. 设计原则与最佳实践

### 10.1 核心设计原则

#### 1. 顺序一致性原则

**最重要的原则**：序列化和反序列化的字段顺序必须完全一致。

```typescript
// ✅ 正确：顺序一致
// 序列化
serializer.writeString(name)
serializer.writeInt32(age)
serializer.writeBoolean(active)

// 反序列化
const name = deserializer.readString()
const age = deserializer.readInt32()
const active = deserializer.readBoolean()

// ❌ 错误：顺序不一致
// 序列化
serializer.writeString(name)
serializer.writeInt32(age)
serializer.writeBoolean(active)

// 反序列化
const age = deserializer.readInt32()     // 错误！
const name = deserializer.readString()   // 错误！
const active = deserializer.readBoolean()
```

#### 2. 类型安全原则

使用强类型系统确保类型匹配：

```typescript
// ✅ 使用具体类型
setFontSize(value: double)
setMaxLines(value: int32)

// ⚠️ 避免过于宽泛的类型
setValue(value: any)  // 类型不安全
```

#### 3. 资源管理原则

始终释放序列化器资源：

```typescript
// ✅ 使用 try-finally
const serializer = SerializerBase.hold()
try {
    // 序列化操作
} finally {
    serializer.release()
}

// ✅ 或立即使用并释放
const serializer = SerializerBase.hold()
// 序列化操作
nativeCall(serializer.asBuffer(), serializer.length())
serializer.release()
```

#### 4. 无字段名原则

序列化时不包含字段名，只序列化值：

```typescript
// ✅ 只序列化值
interface Point { x: number; y: number }

// 序列化
serializer.writeNumber(point.x)
serializer.writeNumber(point.y)

// ❌ 不要序列化字段名
serializer.writeString("x")  // 浪费空间
serializer.writeNumber(point.x)
```

#### 5. 版本兼容性原则

添加新字段时要保持向后兼容：

```typescript
// 旧版本
interface Options {
    width: number;
    height: number;
}

// 新版本（向后兼容）
interface Options {
    width: number;
    height: number;
    depth?: number;  // 新增可选字段
}

// 序列化时：旧版本不会序列化 depth
// 反序列化时：新版本可以处理缺失的 depth
```

### 10.2 编码规范

#### 1. 变量命名

```typescript
// 序列化器类
export class StackOptions_serializer { }  // 使用 _serializer 后缀

// 临时变量
const valueTmpValue = value!              // 非空断言的临时变量
const valueTmpValueForIdx0 = ...          // 联合类型分支变量
const valueHolderForField = value.field   // 字段持有变量
```

#### 2. 代码结构

```typescript
// 标准结构
export class TypeName_serializer {
    public static write(buffer: SerializerBase, value: TypeName): void {
        let valueSerializer = buffer
        
        // 字段1
        const valueHolderForField1 = value.field1
        if (valueHolderForField1 !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            // 序列化 field1
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        // 字段2
        // ...
    }
    
    public static read(buffer: DeserializerBase): TypeName {
        let valueDeserializer = buffer
        
        // 字段1
        const field1_runtimeType = valueDeserializer.readInt8().toInt()
        let field1 = undefined
        if (field1_runtimeType != RuntimeType.UNDEFINED) {
            // 反序列化 field1
        }
        
        // 字段2
        // ...
        
        // 构造对象
        return { field1, field2, ... } as TypeName
    }
}
```

#### 3. 注释规范

```typescript
// ✅ 在关键位置添加注释
export class ComplexType_serializer {
    public static write(buffer: SerializerBase, value: ComplexType): void {
        // 字段1: name - 用户名称
        const valueHolderForName = value.name
        // ...
        
        // 字段2: options - 联合类型，可能是 OptionA 或 OptionB
        const valueHolderForOptions = value.options
        if (valueHolderForOptions instanceof OptionA) {
            // 分支1: OptionA
        } else if (valueHolderForOptions instanceof OptionB) {
            // 分支2: OptionB
        }
    }
}
```

### 10.3 测试策略

#### 1. 序列化/反序列化对称性测试

```typescript
// 测试：序列化再反序列化应该得到相同的值
const original: MyType = { field1: "test", field2: 42 }

const serializer = SerializerBase.hold()
MyType_serializer.write(serializer, original)
const buffer = serializer.asBuffer()
const length = serializer.length()
serializer.release()

const deserializer = new DeserializerBase(buffer, length)
const restored = MyType_serializer.read(deserializer)

assert(restored.field1 === original.field1)
assert(restored.field2 === original.field2)
```

#### 2. 边界情况测试

```typescript
// 测试 undefined
testSerialization(undefined)

// 测试空字符串
testSerialization("")

// 测试空数组
testSerialization([])

// 测试零值
testSerialization(0)

// 测试负数
testSerialization(-1)
```

#### 3. 联合类型所有分支测试

```typescript
// type ResourceColor = Color | number | string | Resource

// 测试所有分支
testSerialization(Color.Red)           // 分支1
testSerialization(0xFF0000)            // 分支2
testSerialization("#FF0000")           // 分支3
testSerialization($r('app.color.red')) // 分支4
```

---

## 11. 常见问题与解决方案

### 11.1 问题：字段顺序不一致

**症状**：反序列化后数据错乱

**原因**：序列化和反序列化的字段顺序不一致

**解决方案**：
```typescript
// ✅ 确保顺序一致
// 序列化
serializer.writeString(obj.name)
serializer.writeInt32(obj.age)

// 反序列化
const name = deserializer.readString()
const age = deserializer.readInt32()
```

### 11.2 问题：忘记释放序列化器

**症状**：内存泄漏

**原因**：没有调用 `release()`

**解决方案**：
```typescript
// ✅ 始终释放
const serializer = SerializerBase.hold()
try {
    // 使用 serializer
} finally {
    serializer.release()
}
```

### 11.3 问题：联合类型索引不匹配

**症状**：反序列化出错或得到错误的类型

**原因**：联合类型的索引在序列化和反序列化端不一致

**解决方案**：
```typescript
// ✅ 确保索引一致
// 序列化
if (value instanceof Type1) {
    serializer.writeInt8((0).toChar())  // 索引 0
} else if (value instanceof Type2) {
    serializer.writeInt8((1).toChar())  // 索引 1
}

// 反序列化
const selector = deserializer.readInt8()
if (selector == (0).toChar()) {
    // 读取 Type1
} else if (selector == (1).toChar()) {
    // 读取 Type2
}
```

### 11.4 问题：number 精度损失

**症状**：浮点数精度降低

**原因**：`writeNumber` 使用 `float32` (4 字节) 而非 `float64` (8 字节)

**解决方案**：
```typescript
// ✅ 需要高精度时使用 double
setFontSize(value: double)  // 使用 writeFloat64，8 字节精度

// ⚠️ 避免用 number（会降级到 float32）
setFontSize(value: number)  // 使用 writeNumber，可能降为 float32
```

### 11.5 问题：可选类型判断错误

**症状**：undefined 被序列化为对象

**原因**：没有正确处理 undefined

**解决方案**：
```typescript
// ✅ 正确处理 undefined
if (value !== undefined) {
    serializer.writeInt8(RuntimeType.OBJECT)
    // 序列化值
} else {
    serializer.writeInt8(RuntimeType.UNDEFINED)
}

// ❌ 错误：没有检查 undefined
serializer.writeInt8(RuntimeType.OBJECT)
// 直接序列化（可能是 undefined）
```

### 11.6 问题：回调序列化错误

**症状**：回调无法正确执行

**原因**：回调序列化/反序列化不完整

**解决方案**：
```typescript
// ✅ 完整的回调反序列化
const resource = deserializer.readCallbackResource()
const callPtr = deserializer.readPointer()
const callSyncPtr = deserializer.readPointer()

const callback = (...args) => {
    const argSerializer = SerializerBase.hold()
    argSerializer.writeInt32(resource.resourceId)
    argSerializer.writePointer(callPtr)
    argSerializer.writePointer(callSyncPtr)
    // 序列化参数
    InteropNativeModule._CallCallbackSync(...)
    argSerializer.release()
}
```

### 11.7 问题：数组长度错误

**症状**：数组元素丢失或读取过多

**原因**：数组长度没有正确序列化

**解决方案**：
```typescript
// ✅ 先写入长度
serializer.writeInt32(array.length)
for (const item of array) {
    // 序列化每个元素
}

// ✅ 先读取长度
const length = deserializer.readInt32()
const array = []
for (let i = 0; i < length; i++) {
    array.push(deserializeItem(deserializer))
}
```

### 11.8 问题：C++ 端类型映射错误

**症状**：C++ 端读取的值不正确

**原因**：C++ 类型与 ArkTS 类型不匹配

**解决方案**：
参考类型映射表，确保一致：

| ArkTS | C++ |
|-------|-----|
| `boolean` | `bool` |
| `int32` | `int32_t` |
| `float64` / `double` | `double` |
| `string` | `std::string` |

---

## 12. 完整代码示例

### 12.1 简单枚举类型

```typescript
// ==================== 类型定义 ====================
enum Alignment {
    TopStart = 0,
    Top = 1,
    TopEnd = 2,
    Start = 3,
    Center = 4,
    End = 5,
    BottomStart = 6,
    Bottom = 7,
    BottomEnd = 8,
}

interface StackOptions {
    alignContent?: Alignment;
}

// ==================== 序列化器 ====================
export class StackOptions_serializer {
    public static write(buffer: SerializerBase, value: StackOptions): void {
        let valueSerializer = buffer
        
        // alignContent 字段
        const valueHolderForAlignContent = value.alignContent
        if (valueHolderForAlignContent !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForAlignContentTmpValue = (valueHolderForAlignContent as Alignment)
            valueSerializer.writeInt32(valueHolderForAlignContentTmpValue.valueOf())
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
    }
    
    public static read(buffer: DeserializerBase): StackOptions {
        let valueDeserializer = buffer
        
        // 读取 alignContent
        const alignContentTmpBuf_runtimeType = valueDeserializer.readInt8().toInt()
        let alignContentTmpBuf: Alignment | undefined = undefined
        if ((alignContentTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            alignContentTmpBuf = Alignment.fromValue(valueDeserializer.readInt32())
        }
        
        const alignContentTmpResult: Alignment | undefined = alignContentTmpBuf
        let value: StackOptions = ({ alignContent: alignContentTmpResult } as StackOptions)
        return value
    }
}

// ==================== Peer 类 ====================
export class ArkStackPeer extends ArkCommonMethodPeer {
    setStackOptionsAttribute(options?: StackOptions): void {
        const thisSerializer = SerializerBase.hold()
        
        if (options !== undefined) {
            thisSerializer.writeInt8(RuntimeType.OBJECT)
            const optionsTmpValue = options!
            StackOptions_serializer.write(thisSerializer, optionsTmpValue)
        } else {
            thisSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        ArkUIGeneratedNativeModule._StackInterface_setStackOptions(
            this.peer.ptr, 
            thisSerializer.asBuffer(), 
            thisSerializer.length()
        )
        
        thisSerializer.release()
    }
}

// ==================== C++ 反序列化 ====================
void StackInterface_setStackOptions(void* peerPtr, uint8_t* buffer, int32_t length) {
    Deserializer deserializer(buffer, length);
    
    // 读取 options 的 RuntimeType
    int32_t optionsRuntimeType = deserializer.ReadInt8();
    
    if (optionsRuntimeType == RuntimeType::OBJECT) {
        // 读取 alignContent
        int32_t alignContentRuntimeType = deserializer.ReadInt8();
        
        std::optional<Alignment> alignContent;
        if (alignContentRuntimeType == RuntimeType::OBJECT) {
            int32_t alignValue = deserializer.ReadInt32();
            alignContent = static_cast<Alignment>(alignValue);
        }
        
        // 设置属性
        auto* stack = static_cast<StackComponent*>(peerPtr);
        if (alignContent.has_value()) {
            stack->SetAlignContent(alignContent.value());
        }
    }
}
```

### 12.2 复杂联合类型

```typescript
// ==================== 类型定义 ====================
enum Color {
    Red = 0,
    Green = 1,
    Blue = 2,
}

type ResourceColor = Color | number | string | Resource;

// ==================== Peer 类方法 ====================
export class ArkCheckboxPeer extends ArkCommonMethodPeer {
    setSelectedColorAttribute(value: ResourceColor | undefined): void {
        const thisSerializer = SerializerBase.hold()
        
        if (value !== undefined) {
            thisSerializer.writeInt8(RuntimeType.OBJECT)
            const valueTmpValue = value!
            
            if (valueTmpValue instanceof Color) {
                // 分支 0: Color
                thisSerializer.writeInt8((0).toChar())
                const valueTmpValueForIdx0 = valueTmpValue as Color
                thisSerializer.writeInt32(valueTmpValueForIdx0.getOrdinal())
                
            } else if (valueTmpValue instanceof number) {
                // 分支 1: number
                thisSerializer.writeInt8((1).toChar())
                const valueTmpValueForIdx1 = valueTmpValue as number
                thisSerializer.writeNumber(valueTmpValueForIdx1)
                
            } else if (valueTmpValue instanceof string) {
                // 分支 2: string
                thisSerializer.writeInt8((2).toChar())
                const valueTmpValueForIdx2 = valueTmpValue as string
                thisSerializer.writeString(valueTmpValueForIdx2)
                
            } else if (valueTmpValue instanceof Resource) {
                // 分支 3: Resource
                thisSerializer.writeInt8((3).toChar())
                const valueTmpValueForIdx3 = valueTmpValue as Resource
                Resource_serializer.write(thisSerializer, valueTmpValueForIdx3)
            }
        } else {
            thisSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        ArkUIGeneratedNativeModule._CheckboxAttribute_setSelectedColor(
            this.peer.ptr, 
            thisSerializer.asBuffer(), 
            thisSerializer.length()
        )
        
        thisSerializer.release()
    }
}

// ==================== C++ 反序列化 ====================
void CheckboxAttribute_setSelectedColor(void* peerPtr, uint8_t* buffer, int32_t length) {
    Deserializer deserializer(buffer, length);
    
    // 读取 RuntimeType
    int32_t runtimeType = deserializer.ReadInt8();
    
    if (runtimeType == RuntimeType::OBJECT) {
        // 读取联合类型索引
        int8_t unionSelector = deserializer.ReadInt8();
        
        ResourceColor color;
        switch (unionSelector) {
            case 0: {  // Color
                int32_t colorValue = deserializer.ReadInt32();
                color = ResourceColor::FromColor(static_cast<Color>(colorValue));
                break;
            }
            case 1: {  // number
                // 注意：number 需要读取 Tag
                uint8_t tag = deserializer.ReadInt8();
                if (tag == Tags::INT32) {
                    int32_t intValue = deserializer.ReadInt32();
                    color = ResourceColor::FromNumber(intValue);
                } else if (tag == Tags::FLOAT32) {
                    float floatValue = deserializer.ReadFloat32();
                    color = ResourceColor::FromNumber(floatValue);
                }
                break;
            }
            case 2: {  // string
                std::string strValue = deserializer.ReadString();
                color = ResourceColor::FromString(strValue);
                break;
            }
            case 3: {  // Resource
                void* resourcePtr = deserializer.ReadPointer();
                color = ResourceColor::FromResource(resourcePtr);
                break;
            }
        }
        
        auto* checkbox = static_cast<CheckboxComponent*>(peerPtr);
        checkbox->SetSelectedColor(color);
    }
}
```

### 12.3 带回调的复杂对象

```typescript
// ==================== 类型定义 ====================
type CustomBuilder = () => void;

interface CheckboxOptions {
    name?: string;
    group?: string;
    indicatorBuilder?: CustomBuilder;
}

// ==================== 序列化器 ====================
export class CheckboxOptions_serializer {
    public static write(buffer: SerializerBase, value: CheckboxOptions): void {
        let valueSerializer = buffer
        
        // 字段1: name
        const valueHolderForName = value.name
        if (valueHolderForName !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForNameTmpValue = valueHolderForName!
            valueSerializer.writeString(valueHolderForNameTmpValue)
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        // 字段2: group
        const valueHolderForGroup = value.group
        if (valueHolderForGroup !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForGroupTmpValue = valueHolderForGroup!
            valueSerializer.writeString(valueHolderForGroupTmpValue)
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        // 字段3: indicatorBuilder (回调)
        const valueHolderForIndicatorBuilder = value.indicatorBuilder
        if (valueHolderForIndicatorBuilder !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForIndicatorBuilderTmpValue = valueHolderForIndicatorBuilder!
            valueSerializer.holdAndWriteCallback(
                CallbackTransformer.transformFromCustomBuilder(valueHolderForIndicatorBuilderTmpValue)
            )
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
    }
    
    public static read(buffer: DeserializerBase): CheckboxOptions {
        let valueDeserializer = buffer
        
        // 读取 name
        const nameTmpBuf_runtimeType = valueDeserializer.readInt8().toInt()
        let nameTmpBuf: string | undefined = undefined
        if ((nameTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            nameTmpBuf = (valueDeserializer.readString() as string)
        }
        const nameTmpResult: string | undefined = nameTmpBuf
        
        // 读取 group
        const groupTmpBuf_runtimeType = valueDeserializer.readInt8().toInt()
        let groupTmpBuf: string | undefined = undefined
        if ((groupTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            groupTmpBuf = (valueDeserializer.readString() as string)
        }
        const groupTmpResult: string | undefined = groupTmpBuf
        
        // 读取 indicatorBuilder
        const indicatorBuilderTmpBuf_runtimeType = valueDeserializer.readInt8().toInt()
        let indicatorBuilderTmpBuf: CustomBuilder | undefined = undefined
        if ((indicatorBuilderTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            const indicatorBuilderTmpBuf_BufResource: CallbackResource = valueDeserializer.readCallbackResource()
            const indicatorBuilderTmpBuf_BufCall: KPointer = valueDeserializer.readPointer()
            const indicatorBuilderTmpBuf_BufCallSync: KPointer = valueDeserializer.readPointer()
            
            indicatorBuilderTmpBuf = (): void => {
                const indicatorBuilderTmpBuf_BufArgsSerializer = SerializerBase.hold()
                indicatorBuilderTmpBuf_BufArgsSerializer.writeInt32(indicatorBuilderTmpBuf_BufResource.resourceId)
                indicatorBuilderTmpBuf_BufArgsSerializer.writePointer(indicatorBuilderTmpBuf_BufCall)
                indicatorBuilderTmpBuf_BufArgsSerializer.writePointer(indicatorBuilderTmpBuf_BufCallSync)
                
                InteropNativeModule._CallCallbackSync(
                    10, 
                    737226752, 
                    indicatorBuilderTmpBuf_BufArgsSerializer.asBuffer(), 
                    indicatorBuilderTmpBuf_BufArgsSerializer.length()
                )
                
                indicatorBuilderTmpBuf_BufArgsSerializer.release()
                return
            }
        }
        const indicatorBuilderTmpResult: CustomBuilder | undefined = indicatorBuilderTmpBuf
        
        let value: CheckboxOptions = ({
            name: nameTmpResult, 
            group: groupTmpResult, 
            indicatorBuilder: indicatorBuilderTmpResult
        } as CheckboxOptions)
        return value
    }
}
```

### 12.4 数组序列化

```typescript
// ==================== 数组序列化 ====================
// ColorFilter 构造函数使用数组参数
export class ColorFilter {
    static construct(value: Array<number>): KPointer {
        const thisSerializer = SerializerBase.hold()
        
        // 写入数组长度
        thisSerializer.writeInt32((value.length).toInt())
        
        // 逐个写入元素
        for (let valueCounterI = 0; valueCounterI < value.length; valueCounterI++) {
            const valueTmpElement: number = value[valueCounterI]
            thisSerializer.writeNumber(valueTmpElement)
        }
        
        const retval = ArkUIGeneratedNativeModule._ColorFilter_construct(
            thisSerializer.asBuffer(), 
            thisSerializer.length()
        )
        
        thisSerializer.release()
        return retval
    }
}

// ==================== C++ 反序列化 ====================
void* ColorFilter_construct(uint8_t* buffer, int32_t length) {
    Deserializer deserializer(buffer, length);
    
    // 读取数组长度
    int32_t arrayLength = deserializer.ReadInt32();
    
    // 读取数组元素
    std::vector<double> values;
    values.reserve(arrayLength);
    
    for (int32_t i = 0; i < arrayLength; i++) {
        // 读取 number（需要处理 Tag）
        uint8_t tag = deserializer.ReadInt8();
        double value;
        
        if (tag == Tags::INT32) {
            int32_t intValue = deserializer.ReadInt32();
            value = static_cast<double>(intValue);
        } else if (tag == Tags::FLOAT32) {
            float floatValue = deserializer.ReadFloat32();
            value = static_cast<double>(floatValue);
        }
        
        values.push_back(value);
    }
    
    // 创建 ColorFilter
    return new ColorFilter(values);
}
```

---

## 13. 附录

### 13.1 Tags 枚举完整定义

```typescript
export enum Tags {
    UNDEFINED = 101,
    INT32 = 102,
    FLOAT32 = 103,
    STRING = 104,
    LENGTH = 105,
    RESOURCE = 106,
    OBJECT = 107,
}
```

### 13.2 RuntimeType 完整定义

```typescript
export final class RuntimeType {
    static readonly UNEXPECTED = -1
    static readonly NUMBER = 1
    static readonly STRING = 2
    static readonly OBJECT = 3
    static readonly BOOLEAN = 4
    static readonly UNDEFINED = 5
    static readonly BIGINT = 6
    static readonly FUNCTION = 7
    static readonly SYMBOL = 8
    static readonly MATERIALIZED = 9
}
```

### 13.3 常用类型序列化速查表

| 类型 | 序列化 | 反序列化 | 格式 |
|------|--------|---------|------|
| `boolean` | `writeBoolean(v)` | `readBoolean()` | 1 字节 |
| `int32` | `writeInt32(v)` | `readInt32()` | 4 字节 |
| `double` | `writeFloat64(v)` | `readFloat64()` | 8 字节 |
| `string` | `writeString(v)` | `readString()` | 4+N 字节 |
| `number` | `writeNumber(v)` | `readNumber()` | 1+4 字节 |
| `enum` | `writeInt32(v.valueOf())` | `Enum.fromValue(readInt32())` | 4 字节 |
| `Optional<T>` | `RuntimeType + T` | `check RuntimeType` | 1+N 字节 |
| `Union<T1\|T2>` | `RuntimeType + selector + T` | `check selector` | 2+N 字节 |
| `Array<T>` | `length + T[]` | `read length, then T[]` | 4+N 字节 |
| `Object` | `field1 + field2 + ...` | `field1, field2, ...` | N 字节 |
| `Callback` | `holdAndWriteCallback` | `resource + ptr + ptr` | 特殊 |
| `Pointer` | `writePointer` | `readPointer` | 8 字节 |

### 13.4 参考资料

- ArkTS 官方文档
- Koala 项目序列化设计文档
- 生成代码目录：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/`
- SerializerBase 源码：`@koalaui/interop`

---

## 14. 总结

### 14.1 核心要点

1. **SerializerBase 提供了完整的序列化 API**
   - 基础类型：writeInt8/32/64, writeFloat32/64, writeBoolean, writeString, writePointer
   - 特殊处理：writeNumber (运行时判断), holdAndWriteCallback, holdAndWriteObject
   - 生命周期：hold() → write → asBuffer()/length() → release()

2. **序列化格式严格依赖顺序**
   - 字段按固定顺序序列化和反序列化
   - 不序列化字段名，只序列化值
   - 使用 RuntimeType 和联合索引标记类型

3. **类型细化带来性能优势**
   - `double`/`int32` 优于 `number`
   - 无运行时判断、无额外 Tag、更高精度

4. **C++ 反序列化必须严格对应**
   - 相同的读取顺序
   - 正确的类型映射
   - 处理可选类型和联合类型

### 14.2 最佳实践总结

✅ **推荐做法**
- 使用细化类型（double, int32）
- 严格保持字段顺序一致
- 始终释放序列化器资源
- 为复杂类型编写序列化器类
- 添加必要的注释和文档

⚠️ **注意事项**
- 联合类型索引必须匹配
- 可选类型需要 RuntimeType 标记
- 回调需要完整的元数据
- number 类型有精度损失风险

❌ **避免的做法**
- 不一致的字段顺序
- 忘记释放序列化器
- 过度使用 number 类型
- 缺少错误处理

---

**文档版本**: 1.0  
**最后更新**: 2025-10-21  
**维护者**: ArkUI Team  
**适用项目**: Koala, ArkUI, 跨语言序列化对接

---

*本文档提供了 ArkTS 序列化机制的完整技术参考，可作为实现 CJ/C++ 反序列化的指导手册。*

