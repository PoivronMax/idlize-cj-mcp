# 🔍 ArkTS 序列化机制深度解析

## 📋 目录

1. [FFI 函数签名的三种模式](#一ffi-函数签名的三种模式)
2. [序列化数据流转全过程](#二序列化数据流转全过程)
3. [Union 类型序列化深度剖析](#三union-类型序列化深度剖析)
4. [Optional 类型的序列化机制](#四optional-类型的序列化机制)
5. [回调函数的双向序列化](#五回调函数的双向序列化)
6. [C++ 侧反序列化实现](#六c-侧反序列化实现)
7. [关键设计决策分析](#七关键设计决策分析)
8. [总结](#八总结)

---

## 一、FFI 函数签名的三种模式

### 模式 1: 实例方法 - `(node, buffer, length)`

这是**最常见的模式**，用于组件实例的属性设置。

#### ArkTS 侧调用：

```typescript
setSelectAttribute(value: boolean | Bindable<boolean> | undefined): void {
    const thisSerializer : SerializerBase = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue  = value!
        if (valueTmpValue instanceof boolean) {
            thisSerializer.writeInt8((0).toChar())  // Union 分支索引
            const valueTmpValueForIdx0  = valueTmpValue as boolean
            thisSerializer.writeBoolean(valueTmpValueForIdx0)
        } else if (valueTmpValue instanceof Bindable<boolean>) {
            thisSerializer.writeInt8((1).toChar())  // Union 分支索引
            const valueTmpValueForIdx1  = valueTmpValue as Bindable<boolean>
            Bindable_Boolean_serializer.write(thisSerializer, valueTmpValueForIdx1)
        }
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    ArkUIGeneratedNativeModule._CheckboxAttribute_setSelect(
        this.peer.ptr,              // ✅ 参数1: node 指针
        thisSerializer.asBuffer(),   // ✅ 参数2: 序列化 buffer
        thisSerializer.length()      // ✅ 参数3: buffer 长度
    )
    thisSerializer.release()
}
```

#### C++ 侧接收：

```cpp
void impl_CheckboxGroupAttribute_setSelectAll(
    Ark_NativePointer thisPtr,      // ✅ 参数1: node 指针
    KSerializerBuffer thisArray,    // ✅ 参数2: 序列化 buffer
    int32_t thisLength              // ✅ 参数3: buffer 长度
) {
    Ark_NodeHandle self = reinterpret_cast<Ark_NodeHandle>(thisPtr);
    DeserializerBase thisDeserializer(thisArray, thisLength);
    
    // 读取 RuntimeType 标记
    const auto valueValueTempTmpBuf_runtimeType = 
        static_cast<Ark_RuntimeType>(thisDeserializer.readInt8());
    
    Opt_Union_Boolean_Bindable valueValueTempTmpBuf = {};
    valueValueTempTmpBuf.tag = (valueValueTempTmpBuf_runtimeType == INTEROP_RUNTIME_UNDEFINED) 
        ? INTEROP_TAG_UNDEFINED 
        : INTEROP_TAG_OBJECT;
        
    if ((valueValueTempTmpBuf_runtimeType) != (INTEROP_RUNTIME_UNDEFINED)) {
        // 读取 Union 分支索引
        const Ark_Int8 valueValueTempTmpBuf_UnionSelector = thisDeserializer.readInt8();
        Ark_Union_Boolean_Bindable valueValueTempTmpBuf_ = {};
        valueValueTempTmpBuf_.selector = valueValueTempTmpBuf_UnionSelector;
        
        if (valueValueTempTmpBuf_UnionSelector == 0) {
            valueValueTempTmpBuf_.value0 = thisDeserializer.readBoolean();
        } else if (valueValueTempTmpBuf_UnionSelector == 1) {
            valueValueTempTmpBuf_.value1 = Bindable_Boolean_serializer::read(thisDeserializer);
        } else {
            INTEROP_FATAL("One of the branches has to be chosen");
        }
        valueValueTempTmpBuf.value = valueValueTempTmpBuf_;
    }
    
    // 调用 C++ API
    GetNodeModifiers()->getCheckboxGroupModifier()->setSelectAll(
        self, &valueValueTemp);
}
KOALA_INTEROP_DIRECT_V3(CheckboxGroupAttribute_setSelectAll, 
                        Ark_NativePointer, KSerializerBuffer, int32_t)
```

**关键点**：
- ✅ `this.peer.ptr` 是组件实例的 C++ 对象指针
- ✅ 所有复杂参数（Union、Object、回调等）都序列化到 buffer 中
- ✅ `KOALA_INTEROP_DIRECT_V3` 宏定义了 FFI 绑定（3个参数，void 返回）

---

### 模式 2: 静态方法 - `(buffer, length)`

用于全局方法或不依赖实例的操作。

#### C++ 侧示例：

```cpp
void impl_AnimationExtender_OpenImplicitAnimation(
    KSerializerBuffer thisArray,    // ✅ 参数1: 序列化 buffer
    int32_t thisLength              // ✅ 参数2: buffer 长度
) {
    DeserializerBase thisDeserializer(thisArray, thisLength);
    // 反序列化所有参数...
}
KOALA_INTEROP_DIRECT_V2(AnimationExtender_OpenImplicitAnimation, 
                        KSerializerBuffer, int32_t)
```

**关键点**：
- ❌ **没有 `thisPtr` 参数**（静态方法）
- ✅ 所有参数都从 buffer 反序列化
- ✅ `KOALA_INTEROP_DIRECT_V2` 宏（2个参数，void 返回）

---

### 模式 3: 混合模式 - `(node?, buffer, length, primitive...)`

用于需要直接传递原始类型参数的场景（性能优化）。

#### C++ 侧示例：

**示例 1：原始类型在最后**

```cpp
void impl_SystemOps_setFrameCallback(
    KSerializerBuffer thisArray,    // ✅ 参数1: 序列化 buffer
    int32_t thisLength,             // ✅ 参数2: buffer 长度
    KInteropNumber delayTime        // ✅ 参数3: 原始类型直接传递
) {
    DeserializerBase thisDeserializer(thisArray, thisLength);
    // 从 buffer 反序列化回调函数
    Callback_Number_Void onFrameCallbackValueTemp = {...};
    Callback_Number_Void onIdleCallbackValueTemp = {...};
    
    // 调用 C++ API，混合使用反序列化参数和直接参数
    GetAccessors()->getSystemOpsAccessor()->setFrameCallback(
        &onFrameCallbackValueTemp, 
        &onIdleCallbackValueTemp, 
        &delayTime  // 直接传递的原始参数
    );
}
KOALA_INTEROP_DIRECT_V3(SystemOps_setFrameCallback, 
                        KSerializerBuffer, int32_t, KInteropNumber)
```

**示例 2：node 指针 + 原始类型 + buffer**

```cpp
void impl_LazyForEachOps_Sync(
    Ark_NativePointer node,         // ✅ 参数1: node 指针
    Ark_Int32 totalCount,           // ✅ 参数2: 原始类型直接传递
    KSerializerBuffer thisArray,    // ✅ 参数3: 序列化 buffer
    int32_t thisLength              // ✅ 参数4: buffer 长度
) {
    DeserializerBase thisDeserializer(thisArray, thisLength);
    // 反序列化复杂参数（回调函数）
    Callback_CreateItem creatorValueTemp = {...};
    Callback_RangeUpdate updaterValueTemp = {...};
    
    // 混合使用直接参数和反序列化参数
    GetAccessors()->getLazyForEachOpsAccessor()->Sync(
        node,           // 直接参数
        totalCount,     // 直接参数
        &creatorValueTemp,  // 反序列化参数
        &updaterValueTemp   // 反序列化参数
    );
}
KOALA_INTEROP_DIRECT_V4(LazyForEachOps_Sync, 
                        Ark_NativePointer, Ark_Int32, 
                        KSerializerBuffer, int32_t)
```

**关键点**：
- ✅ 原始类型（`Int32`, `Float64`, `pointer`）直接传递
- ✅ 复杂类型（对象、回调、Union）序列化到 buffer
- ✅ 这是**性能优化**：避免不必要的序列化开销

---

## 二、序列化数据流转全过程

### 完整的数据流图

```
ArkTS 侧                          FFI 边界                   C++ 侧
┌──────────────────┐              │                      ┌─────────────────┐
│ 1. 创建序列化器   │              │                      │                 │
│ SerializerBase   │              │                      │                 │
│   .hold()        │              │                      │                 │
└────────┬─────────┘              │                      │                 │
         │                        │                      │                 │
         ▼                        │                      │                 │
┌──────────────────┐              │                      │                 │
│ 2. 序列化参数     │              │                      │                 │
│ • RuntimeType    │              │                      │                 │
│ • Union索引      │              │                      │                 │
│ • 实际数据       │              │                      │                 │
└────────┬─────────┘              │                      │                 │
         │                        │                      │                 │
         ▼                        │                      │                 │
┌──────────────────┐              │                      │                 │
│ 3. 调用 FFI      │──────────────┼─────────────────────▶│ 4. 接收参数     │
│ • node pointer   │              │                      │ • thisPtr       │
│ • buffer         │              │                      │ • thisArray     │
│ • length         │              │                      │ • thisLength    │
└──────────────────┘              │                      └────────┬────────┘
                                  │                               │
         ┌────────────────────────┼───────────────────────────────┘
         │                        │
         ▼                        │
┌──────────────────┐              │                      ┌─────────────────┐
│ 5. 释放序列化器   │              │                      │ 6. 反序列化     │
│   .release()     │              │                      │ DeserializerBase│
└──────────────────┘              │                      │ • readInt8()    │
                                  │                      │ • readInt32()   │
                                  │                      │ • readBoolean() │
                                  │                      │ • readString()  │
                                  │                      └────────┬────────┘
                                  │                               │
                                  │                               ▼
                                  │                      ┌─────────────────┐
                                  │                      │ 7. 调用 C++ API │
                                  │                      │ GetNodeModifiers│
                                  │                      │   ->set...()    │
                                  │                      └─────────────────┘
```

---

## 三、Union 类型序列化深度剖析

### Union 类型的序列化格式

```
完整格式（Optional Union）：
┌───────────────┬──────────────┬────────────┐
│ RuntimeType   │ UnionSelector│ BranchData │
│ (int8)        │ (int8)       │ (varies)   │
│               │              │            │
│ OBJECT=1 或   │ 0/1/2/3...   │ 实际数据    │
│ UNDEFINED=0   │              │            │
└───────────────┴──────────────┴────────────┘
```

### 示例 1: `ResourceColor = Color | int32 | string | Resource`

#### ArkTS 序列化：

```typescript
setSelectedColorAttribute(value: ResourceColor | undefined): void {
    const thisSerializer : SerializerBase = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)  // ✅ 步骤1: 写 RuntimeType
        const valueTmpValue  = value!
        
        if (valueTmpValue instanceof Color) {
            thisSerializer.writeInt8((0).toChar())    // ✅ 步骤2: 写 Union 索引 0
            const valueTmpValueForIdx0  = valueTmpValue as Color
            thisSerializer.writeInt32(valueTmpValueForIdx0.getOrdinal())  // ✅ 步骤3: 写数据
        } else if (valueTmpValue instanceof int32) {
            thisSerializer.writeInt8((1).toChar())    // ✅ 步骤2: 写 Union 索引 1
            const valueTmpValueForIdx1  = valueTmpValue as int32
            thisSerializer.writeInt32(valueTmpValueForIdx1)
        } else if (valueTmpValue instanceof string) {
            thisSerializer.writeInt8((2).toChar())    // ✅ 步骤2: 写 Union 索引 2
            const valueTmpValueForIdx2  = valueTmpValue as string
            thisSerializer.writeString(valueTmpValueForIdx2)
        } else if (valueTmpValue instanceof Resource) {
            thisSerializer.writeInt8((3).toChar())    // ✅ 步骤2: 写 Union 索引 3
            const valueTmpValueForIdx3  = valueTmpValue as Resource
            Resource_serializer.write(thisSerializer, valueTmpValueForIdx3)
        }
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)  // ❌ undefined 情况
    }
    ArkUIGeneratedNativeModule._CheckboxAttribute_setSelectedColor(
        this.peer.ptr, thisSerializer.asBuffer(), thisSerializer.length())
    thisSerializer.release()
}
```

#### C++ 反序列化：

```cpp
void impl_AlphabetIndexerAttribute_setColor(
    Ark_NativePointer thisPtr, KSerializerBuffer thisArray, int32_t thisLength
) {
    Ark_NodeHandle self = reinterpret_cast<Ark_NodeHandle>(thisPtr);
    DeserializerBase thisDeserializer(thisArray, thisLength);
    
    // ✅ 步骤1: 读取 RuntimeType
    const auto valueValueTempTmpBuf_runtimeType = 
        static_cast<Ark_RuntimeType>(thisDeserializer.readInt8());
    
    Opt_ResourceColor valueValueTempTmpBuf = {};
    valueValueTempTmpBuf.tag = (valueValueTempTmpBuf_runtimeType == INTEROP_RUNTIME_UNDEFINED) 
        ? INTEROP_TAG_UNDEFINED 
        : INTEROP_TAG_OBJECT;
        
    if ((valueValueTempTmpBuf_runtimeType) != (INTEROP_RUNTIME_UNDEFINED)) {
        // ✅ 步骤2: 读取 Union 分支索引
        const Ark_Int8 valueValueTempTmpBuf_UnionSelector = thisDeserializer.readInt8();
        Ark_ResourceColor valueValueTempTmpBuf_ = {};
        valueValueTempTmpBuf_.selector = valueValueTempTmpBuf_UnionSelector;
        
        // ✅ 步骤3: 根据索引读取对应分支数据
        if (valueValueTempTmpBuf_UnionSelector == 0) {
            valueValueTempTmpBuf_.selector = 0;
            valueValueTempTmpBuf_.value0 = static_cast<Ark_Color>(thisDeserializer.readInt32());
        } else if (valueValueTempTmpBuf_UnionSelector == 1) {
            valueValueTempTmpBuf_.selector = 1;
            valueValueTempTmpBuf_.value1 = static_cast<Ark_Number>(thisDeserializer.readNumber());
        } else if (valueValueTempTmpBuf_UnionSelector == 2) {
            valueValueTempTmpBuf_.selector = 2;
            valueValueTempTmpBuf_.value2 = static_cast<Ark_String>(thisDeserializer.readString());
        } else if (valueValueTempTmpBuf_UnionSelector == 3) {
            valueValueTempTmpBuf_.selector = 3;
            valueValueTempTmpBuf_.value3 = Resource_serializer::read(thisDeserializer);
        } else {
            INTEROP_FATAL("Invalid union selector");
        }
        valueValueTempTmpBuf.value = valueValueTempTmpBuf_;
    }
    
    GetNodeModifiers()->getAlphabetIndexerModifier()->setColor(self, &valueValueTemp);
}
```

### C++ Union 数据结构

```cpp
// Union 类型定义
struct Ark_ResourceColor {
    int8_t selector;  // 当前激活的分支索引
    union {
        Ark_Color value0;      // 分支 0: Color 枚举
        Ark_Number value1;     // 分支 1: number (double)
        Ark_String value2;     // 分支 2: string
        Ark_Resource value3;   // 分支 3: Resource 对象
    };
};

// Optional 包装
struct Opt_ResourceColor {
    int8_t tag;  // INTEROP_TAG_UNDEFINED 或 INTEROP_TAG_OBJECT
    Ark_ResourceColor value;
};
```

---

## 四、Optional 类型的序列化机制

### 序列化格式

```
Optional<T> 格式：
┌───────────────┬──────────────┐
│ RuntimeType   │ Value        │
│ (int8)        │ (if OBJECT)  │
│               │              │
│ OBJECT=1  或  │ T 的序列化    │
│ UNDEFINED=0   │              │
└───────────────┴──────────────┘
```

### 示例：可选枚举类型

#### ArkTS 序列化：

```typescript
setAlignContentAttribute(value: Alignment | undefined): void {
    const thisSerializer : SerializerBase = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)  // 有值
        const valueTmpValue  = (value as Alignment)
        thisSerializer.writeInt32(valueTmpValue.valueOf())  // 枚举序数
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)  // 无值
    }
    ArkUIGeneratedNativeModule._StackAttribute_setAlignContent(
        this.peer.ptr, thisSerializer.asBuffer(), thisSerializer.length())
    thisSerializer.release()
}
```

#### C++ 反序列化模式：

```cpp
const auto runtimeType = static_cast<Ark_RuntimeType>(thisDeserializer.readInt8());
Opt_Alignment result = {};
result.tag = (runtimeType == INTEROP_RUNTIME_UNDEFINED) 
    ? INTEROP_TAG_UNDEFINED 
    : INTEROP_TAG_OBJECT;

if (runtimeType != INTEROP_RUNTIME_UNDEFINED) {
    result.value = static_cast<Ark_Alignment>(thisDeserializer.readInt32());
}
```

---

## 五、回调函数的双向序列化

回调函数的序列化是**最复杂的**，因为它涉及**双向通信**：
1. ArkTS → C++：注册回调
2. C++ → ArkTS：调用回调

### 阶段 1: 注册回调（ArkTS → C++）

#### ArkTS 序列化：

```typescript
setOnChangeAttribute(value: OnCheckboxChangeCallback | undefined): void {
    const thisSerializer : SerializerBase = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue  = value!
        thisSerializer.holdAndWriteCallback(valueTmpValue)  // ✅ 特殊方法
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
```

`holdAndWriteCallback` 实际写入三个值：
1. **CallbackResource**（包含 `resourceId`）
2. **Call 指针**（异步调用函数指针）
3. **CallSync 指针**（同步调用函数指针）

#### C++ 反序列化：

```cpp
void impl_CheckboxAttribute_setOnChange(
    Ark_NativePointer thisPtr, KSerializerBuffer thisArray, int32_t thisLength
) {
    Ark_NodeHandle self = reinterpret_cast<Ark_NodeHandle>(thisPtr);
    DeserializerBase thisDeserializer(thisArray, thisLength);
    
    const auto runtimeType = static_cast<Ark_RuntimeType>(thisDeserializer.readInt8());
    Opt_OnCheckboxChangeCallback callback = {};
    callback.tag = (runtimeType == INTEROP_RUNTIME_UNDEFINED) 
        ? INTEROP_TAG_UNDEFINED 
        : INTEROP_TAG_OBJECT;
        
    if (runtimeType != INTEROP_RUNTIME_UNDEFINED) {
        // ✅ 读取三个回调组件
        callback.value = {
            thisDeserializer.readCallbackResource(),  // resourceId
            reinterpret_cast<void(*)(const Ark_Int32, const Ark_Boolean)>(
                thisDeserializer.readPointerOrDefault(
                    reinterpret_cast<Ark_NativePointer>(
                        getManagedCallbackCaller(Kind_OnCheckboxChangeCallback)))),
            reinterpret_cast<void(*)(Ark_VMContext, const Ark_Int32, const Ark_Boolean)>(
                thisDeserializer.readPointerOrDefault(
                    reinterpret_cast<Ark_NativePointer>(
                        getManagedCallbackCallerSync(Kind_OnCheckboxChangeCallback))))
        };
    }
    
    GetNodeModifiers()->getCheckboxModifier()->setOnChange(self, &callback);
}
```

### 阶段 2: 调用回调（C++ → ArkTS）

当 C++ 侧需要触发回调时：

```cpp
// C++ 伪代码
void TriggerCheckboxChange(Opt_OnCheckboxChangeCallback* callback, bool checked) {
    if (callback->tag == INTEROP_TAG_OBJECT) {
        // 调用同步回调指针
        callback->value.callSync(
            vmContext,
            callback->value.resource.resourceId,
            checked
        );
    }
}
```

这会触发 ArkTS 侧的代理函数（在序列化器生成时创建）：

```typescript
// ArkTS 侧代理函数（由反序列化器生成）
const proxy = (value0: boolean): void => {
    const argsSerializer : SerializerBase = SerializerBase.hold();
    argsSerializer.writeInt32(callbackResource.resourceId);
    argsSerializer.writePointer(callPointer);
    argsSerializer.writePointer(callSyncPointer);
    argsSerializer.writeBoolean(value0);  // 回调参数
    InteropNativeModule._CallCallbackSync(10, 313269291, 
        argsSerializer.asBuffer(), argsSerializer.length());
    argsSerializer.release();
};
```

---

## 六、C++ 侧反序列化实现

### C++ Union 类型的完整处理流程

```cpp
// 第1步：读取 Optional 标记
const auto runtimeType = static_cast<Ark_RuntimeType>(thisDeserializer.readInt8());

Opt_ResourceColor result = {};
result.tag = (runtimeType == INTEROP_RUNTIME_UNDEFINED) 
    ? INTEROP_TAG_UNDEFINED 
    : INTEROP_TAG_OBJECT;

if (runtimeType != INTEROP_RUNTIME_UNDEFINED) {
    // 第2步：读取 Union 分支索引
    const Ark_Int8 unionSelector = thisDeserializer.readInt8();
    Ark_ResourceColor unionValue = {};
    unionValue.selector = unionSelector;
    
    // 第3步：根据索引读取对应类型
    switch (unionSelector) {
        case 0:  // Color 枚举
            unionValue.value0 = static_cast<Ark_Color>(thisDeserializer.readInt32());
            break;
        case 1:  // number
            unionValue.value1 = thisDeserializer.readNumber();
            break;
        case 2:  // string
            unionValue.value2 = thisDeserializer.readString();
            break;
        case 3:  // Resource 对象
            unionValue.value3 = Resource_serializer::read(thisDeserializer);
            break;
        default:
            INTEROP_FATAL("Invalid union selector");
    }
    
    result.value = unionValue;
}

// 第4步：调用 C++ API
GetNodeModifiers()->someModifier()->someMethod(node, &result);
```

---

## 七、关键设计决策分析

### 7.1 为什么 RuntimeType 和 Union 索引都是 `int8`？

- **内存效率**：只需要 1 字节标记类型
- **性能**：读写快速
- **足够的表达能力**：
  - RuntimeType：只需区分 `OBJECT` vs `UNDEFINED`
  - Union 索引：大部分 Union 少于 256 个分支

### 7.2 为什么原始类型有时直接传递，有时序列化？

**直接传递**（模式3）：
- ✅ **性能优化**：避免序列化/反序列化开销
- ✅ **FFI 友好**：原始类型可以直接映射到 C++ 类型
- ✅ **适用场景**：`Int32`, `Float64`, `pointer` 等

**序列化传递**：
- ✅ **必须**：复杂类型（对象、数组、Union）
- ✅ **统一**：所有参数在同一个 buffer 中，便于批量处理
- ✅ **扩展性**：未来可以轻松添加新类型

### 7.3 为什么回调需要三个指针？

```
CallbackResource:  resourceId（用于识别回调）
Call指针:          异步调用函数（用于事件循环）
CallSync指针:      同步调用函数（用于即时响应）
```

这种设计支持：
- ✅ 异步回调（不阻塞主线程）
- ✅ 同步回调（立即返回结果）
- ✅ 生命周期管理（通过 resourceId）

### 7.4 顺序一致性的重要性

**最关键的原则**：序列化和反序列化的顺序必须**完全一致**！

```typescript
// ✅ 正确：序列化顺序
writeInt8(RuntimeType.OBJECT)    // 1
writeInt8(unionSelector)          // 2
writeBoolean(value)               // 3
```

```cpp
// ✅ 正确：反序列化顺序必须相同
readInt8()  // 1
readInt8()  // 2
readBoolean()  // 3
```

```cpp
// ❌ 错误：顺序不匹配会导致数据错乱
readInt8()  // 1
readBoolean()  // 2 ❌ 错误！会读到 unionSelector 的值
readInt8()  // 3 ❌ 错误！会读到 boolean 的值
```

---

## 八、总结

### ArkTS 序列化的核心特点

#### 1. 三种 FFI 模式

- **实例方法**：`(node, buffer, length)`
  - 最常见，用于组件属性设置
- **静态方法**：`(buffer, length)`
  - 用于全局方法或不依赖实例的操作
- **混合模式**：`(node?, buffer, length, primitives...)`
  - 性能优化，原始类型直接传递

#### 2. 类型驱动的序列化策略

- **Optional**：RuntimeType 标记（OBJECT vs UNDEFINED）
- **Union**：RuntimeType + 分支索引
- **回调**：资源ID + 双指针（异步/同步）
- **对象**：字段顺序序列化

#### 3. 性能优化

- 原始类型直接传递（避免序列化开销）
- 复杂类型批量序列化（统一处理）
- buffer 复用机制（`hold()` / `release()`）

#### 4. 双向通信

- **ArkTS → C++**：参数序列化（注册回调、设置属性）
- **C++ → ArkTS**：回调序列化（事件触发、状态更新）

#### 5. 类型安全

- C++ 侧强类型 Union 结构（`selector` + `union`）
- RuntimeType 标记防止类型混淆
- selector 索引确保分支正确

### 核心优势

✅ **高效**：原始类型直接传递，减少序列化开销  
✅ **类型安全**：编译时类型检查 + 运行时标记验证  
✅ **可扩展**：统一的序列化框架，易于添加新类型  
✅ **双向通信**：完整支持 ArkTS ↔️ C++ 互操作  
✅ **内存高效**：紧凑的二进制格式，最小化传输数据量

这套序列化机制是 **高效、类型安全、可扩展** 的 FFI 通信方案！🎉

