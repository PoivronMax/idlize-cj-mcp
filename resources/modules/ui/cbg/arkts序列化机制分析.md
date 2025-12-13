# ArkTS 生成代码序列化机制分析

## 概述

通过分析 ArkTS 侧生成代码（`koala_projects/arkoala-arkts/arkui-ohos/generated/component/`）与 C++ 侧桥接文件（`our_idlize/koala_projects/arkoala-arkts/framework/native/src/generated/bridge_generated.cc`），整理序列化与反序列化的实现要点。ArkTS 负责序列化，反序列化发生在 C++ 侧。

---

## 一、核心序列化基类

### 1.0 ArkTS 与 C++ 方法对应关系

基于实际生成代码统计（`our_idlize` 项目），ArkTS 序列化方法与 C++ 反序列化方法的完整对应关系：

| ArkTS 序列化方法 | 使用次数 | C++ 反序列化方法 | 使用次数 | 数据类型 |
|-----------------|---------|-----------------|---------|---------|
| `writeInt8(value)` | 9192 | `readInt8()` | 2187 | int8 / RuntimeType / 联合索引 |
| `writeInt32(value)` | 1140 | `readInt32()` | 466 | int32 / 枚举值 / 数组长度 |
| `writeFloat64(value)` | 106 | `readFloat64()` | 46 | float64 |
| `writeBoolean(value)` | 253 | `readBoolean()` | 254 | boolean |
| `writeString(value)` | 357 | `readString()` | 366 | string |
| `writeNumber(value)` | 327 | `readNumber()` | 335 | number (double) |
| `writeBuffer(value)` | 7 | `readBuffer()` | 7 | 二进制缓冲区 |
| `writeCustomObject(value)` | 1 | `readCustomObject()` | 1 | 自定义对象 |
| `holdAndWriteCallback(cb)` | 645 | `readCallbackResource()` <br> `readPointerOrDefault()` × 2 | 502 <br> 1004 | 回调函数（资源ID + 函数指针 × 2） |
| `holdAndWriteObject(obj)` | 57 | `readObject()` | 29 | 持有对象引用 |
| `writePointer(ptr)` | 151 | *(通过 readPointerOrDefault)* | - | 原生指针 |

**说明**：
- `writeInt8` 用途广泛：RuntimeType 标记（OBJECT/UNDEFINED）、联合类型索引、char 类型
- `holdAndWriteCallback` 在 C++ 侧需要读取：`readCallbackResource()` + 两次 `readPointerOrDefault()`（call 与 callSync 指针）
- 数字差异（如 writeInt8=9192 vs readInt8=2187）是因为 ArkTS 侧每个可选/联合类型都写入 RuntimeType/索引标记

---

### 1.1 SerializerBase (ArkTS 侧)

来源：基于 `@koalaui/interop` 提供（接口能力概述，非逐字拷贝）

#### 写入方法 (Write Methods)

```typescript
// 基础类型写入
writeInt8(value: int8)          // 写入8位整数（RuntimeType/联合索引/char）
writeInt32(value: int32)        // 写入32位整数（枚举值/数组长度）
writeFloat64(value: float64)    // 写入64位浮点数
writeBoolean(value: boolean)    // 写入布尔值
writeString(value: string)      // 写入字符串
writeNumber(value: number)      // 写入数字（double）
writePointer(value: KPointer)   // 写入指针
writeBuffer(value: Buffer)      // 写入二进制缓冲区
writeCustomObject(value: any)   // 写入自定义对象

// 特殊对象写入
holdAndWriteCallback(callback)  // 持有并写入回调函数
holdAndWriteObject(object)      // 持有并写入对象
```

#### 生命周期方法

```typescript
SerializerBase.hold()           // 获取一个序列化器实例
asBuffer()                      // 获取序列化后的缓冲区
length()                        // 获取序列化数据长度
release()                       // 释放序列化器资源
```

### 1.2 DeserializerBase (C++ 侧)

来源：C++ 侧 `DeserializerBase` 类（位于 interop 库，被 `bridge_generated.cc` 引用）

#### 读取方法 (Read Methods)

```cpp
// 基础类型读取
int8_t readInt8()               // 读取8位整数
int32_t readInt32()             // 读取32位整数
double readFloat64()            // 读取64位浮点数
bool readBoolean()              // 读取布尔值
std::string readString()        // 读取字符串
double readNumber()             // 读取数字
void* readPointerOrDefault()    // 读取指针（带默认值）
Buffer readBuffer()             // 读取二进制缓冲区
void* readCustomObject()        // 读取自定义对象

// 特殊读取
void* readObject()              // 读取对象
CallbackResource readCallbackResource()  // 读取回调资源（返回 resourceId）
```

**C++ 实际使用示例**（`bridge_generated.cc:52-70`）：
```cpp
DeserializerBase thisDeserializer(thisArray, thisLength);
// 1. 读取 RuntimeType 标记
const auto runtimeType = static_cast<Ark_RuntimeType>(thisDeserializer.readInt8());
if (runtimeType != INTEROP_RUNTIME_UNDEFINED) {
    // 2. 读取联合类型索引
    const Ark_Int8 unionSelector = thisDeserializer.readInt8();
    // 3. 根据索引读取实际值
    if (unionSelector == 0) {
        value = static_cast<Ark_Color>(thisDeserializer.readInt32());
    } else if (unionSelector == 1) {
        value = static_cast<Ark_Number>(thisDeserializer.readNumber());
    } else if (unionSelector == 2) {
        value = static_cast<Ark_String>(thisDeserializer.readString());
    }
}
```

---

## 二、序列化模式详解

### 2.1 基本使用模式

在 Peer 类中设置属性时的标准序列化流程：

来源：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/checkbox.ets:61-79`

```typescript
// 示例：setSelectAttribute (checkbox.ets:61-79)
setSelectAttribute(value: boolean | Bindable<boolean> | undefined): void {
    // 1. 获取序列化器实例
    const thisSerializer : SerializerBase = SerializerBase.hold()
    
    // 2. 序列化参数
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue  = value!
        if (valueTmpValue instanceof boolean) {
            thisSerializer.writeInt8((0).toChar())  // 联合类型索引
            thisSerializer.writeBoolean(valueTmpValueForIdx0)
        } else if (valueTmpValue instanceof Bindable<boolean>) {
            thisSerializer.writeInt8((1).toChar())  // 联合类型索引
            Bindable_Boolean_serializer.write(thisSerializer, valueTmpValueForIdx1)
        }
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    
    // 3. 调用原生模块方法，传递序列化数据
    ArkUIGeneratedNativeModule._CheckboxAttribute_setSelect(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    
    // 4. 释放序列化器资源
    thisSerializer.release()
}
```

---

## 三、数据类型序列化策略

### 3.1 可选类型 (Optional)

来源：通用模式示例（模板代码，非直接拷贝）

```typescript
// 策略：先写入 RuntimeType 标记
if (value !== undefined) {
    thisSerializer.writeInt8(RuntimeType.OBJECT)
    // ... 写入实际值
} else {
    thisSerializer.writeInt8(RuntimeType.UNDEFINED)
}

// 反序列化
const value_runtimeType = valueDeserializer.readInt8().toInt()
let value : Type | undefined = undefined
if ((value_runtimeType) != (RuntimeType.UNDEFINED)) {
    value = // ... 读取实际值
}
```

### 3.2 联合类型 (Union Types)

来源（序列化）：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/checkbox.ets:86-102`  
来源（反序列化/C++）：`our_idlize/koala_projects/arkoala-arkts/framework/native/src/generated/bridge_generated.cc:52-70`（ResourceColor 联合类型读取示例）

```typescript
// 示例：ResourceColor = Color | number | string | Resource

// 序列化 (checkbox.ets:86-102)
if (valueTmpValue instanceof Color) {
    thisSerializer.writeInt8((0).toChar())      // 写入类型索引
    thisSerializer.writeInt32(valueTmpValue.getOrdinal())
} else if (valueTmpValue instanceof number) {
    thisSerializer.writeInt8((1).toChar())      // 写入类型索引
    thisSerializer.writeNumber(valueTmpValue)
} else if (valueTmpValue instanceof string) {
    thisSerializer.writeInt8((2).toChar())      // 写入类型索引
    thisSerializer.writeString(valueTmpValue)
} else if (valueTmpValue instanceof Resource) {
    thisSerializer.writeInt8((3).toChar())      // 写入类型索引
    Resource_serializer.write(thisSerializer, valueTmpValue)
}

// 反序列化 (units.ets:734-746)
const unionSelector : int32 = valueDeserializer.readInt8()
let result : Color | number | string | Resource | undefined
if (unionSelector == (0).toChar()) {
    result = Color.values()[valueDeserializer.readInt32()]
} else if (unionSelector == (1).toChar()) {
    result = (valueDeserializer.readNumber() as number)
} else if (unionSelector == (2).toChar()) {
    result = (valueDeserializer.readString() as string)
} else if (unionSelector == (3).toChar()) {
    result = Resource_serializer.read(valueDeserializer)
} else {
    throw new Error("One of the branches has to be chosen through deserialisation.")
}
```

**关键点：**
- 使用 `writeInt8` 写入类型索引（0, 1, 2, 3...）
- 联合类型的索引顺序必须在序列化和反序列化中保持一致

### 3.3 枚举类型 (Enum)

来源（序列化）：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/checkbox.ets:109-119`  
来源（反序列化/C++）：`our_idlize/koala_projects/arkoala-arkts/framework/native/src/generated/bridge_generated.cc:17592-17604`（StackAttribute_setAlignContent）

```typescript
// 序列化 (checkbox.ets:109-119)
thisSerializer.writeInt8(RuntimeType.OBJECT)
const valueTmpValue = (value as CheckBoxShape)
thisSerializer.writeInt32(valueTmpValue.valueOf())

// 反序列化 (stack.ets:163-167)
const alignContentTmpBuf_runtimeType = valueDeserializer.readInt8().toInt()
if ((alignContentTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
    alignContentTmpBuf = Alignment.fromValue(valueDeserializer.readInt32())
}
```

### 3.4 数组类型 (Array)

来源（序列化）：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/units.ets:50-54`  
来源（反序列化/C++）：数组读取通用模式示例，例如 `bridge_generated.cc:3700-3705`、`4238-4243`、`4399-4406` 等

```typescript
// 序列化 (units.ets:50-54)
thisSerializer.writeInt32((value.length).toInt())  // 先写入长度
for (let valueCounterI = 0; valueCounterI < value.length; valueCounterI++) {
    const valueTmpElement : number = value[valueCounterI]
    thisSerializer.writeNumber(valueTmpElement)    // 逐个写入元素
}

// 反序列化（对应模式）
const arrayLength = valueDeserializer.readInt32()
let result : number[] = []
for (let i = 0; i < arrayLength; i++) {
    result.push(valueDeserializer.readNumber())
}
```

### 3.5 对象类型 (Interface/Object)

来源：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/checkbox.ets:349-362`

```typescript
// 序列化器类模式 (checkbox.ets:349-362)
export class CheckBoxConfiguration_serializer {
    public static write(buffer: SerializerBase, value: CheckBoxConfiguration): void {
        let valueSerializer : SerializerBase = buffer
        
        // 逐个字段序列化
        const valueHolderForEnabled  = value.enabled
        valueSerializer.writeBoolean(valueHolderForEnabled)
        
        const valueHolderForContentModifier  = value.contentModifier
        valueSerializer.holdAndWriteObject(valueHolderForContentModifier)
        
        const valueHolderForName  = value.name
        valueSerializer.writeString(valueHolderForName)
        
        const valueHolderForSelected  = value.selected
        valueSerializer.writeBoolean(valueHolderForSelected)
        
        const valueHolderForTriggerChange  = value.triggerChange
        valueSerializer.holdAndWriteCallback(valueHolderForTriggerChange)
    }
    
    public static read(buffer: DeserializerBase): CheckBoxConfiguration {
        let valueDeserializer : DeserializerBase = buffer
        
        // 按照序列化顺序读取
        const enabledTmpResult : boolean = valueDeserializer.readBoolean()
        const contentModifierTmpResult = valueDeserializer.readObject() as ContentModifier<CheckBoxConfiguration>
        const nameTmpResult : string = valueDeserializer.readString() as string
        const selectedTmpResult : boolean = valueDeserializer.readBoolean()
        
        // 回调函数的反序列化（特殊处理）
        const triggerChangeTmpBufBufResource : CallbackResource = valueDeserializer.readCallbackResource()
        const triggerChangeTmpBufBufCall : KPointer = valueDeserializer.readPointer()
        const triggerChangeTmpBufBufCallSync : KPointer = valueDeserializer.readPointer()
        const triggerChangeTmpResult : ((value0: boolean) => void) = (value0: boolean):void => {
            const argsSerializer : SerializerBase = SerializerBase.hold();
            argsSerializer.writeInt32(triggerChangeTmpBufBufResource.resourceId);
            argsSerializer.writePointer(triggerChangeTmpBufBufCall);
            argsSerializer.writePointer(triggerChangeTmpBufBufCallSync);
            argsSerializer.writeBoolean(value0);
            InteropNativeModule._CallCallbackSync(10, 313269291, argsSerializer.asBuffer(), argsSerializer.length());
            argsSerializer.release();
            return;
        }
        
        // 构造对象
        let value : CheckBoxConfiguration = ({
            enabled: enabledTmpResult, 
            contentModifier: contentModifierTmpResult, 
            name: nameTmpResult, 
            selected: selectedTmpResult, 
            triggerChange: triggerChangeTmpResult
        } as CheckBoxConfiguration)
        return value
    }
}
```

**关键点：**
- 对象字段必须按固定顺序序列化和反序列化
- 不需要字段名，只需要值的顺序
- 可选字段需要先写入 RuntimeType 标记

### 3.6 回调函数 (Callbacks)

来源（序列化）：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/checkbox.ets:161-172`  
来源（反序列化/C++ 回调）：`bridge_generated.cc:393-399`、`406-412`、`420-425`（回调资源与指针读取模式）；`1449-1452`（impl_CheckboxAttribute_setOnChange 开头）

```typescript
// 序列化 (checkbox.ets:161-172)
setOnChangeAttribute(value: OnCheckboxChangeCallback | undefined): void {
    const thisSerializer : SerializerBase = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue  = value!
        thisSerializer.holdAndWriteCallback(valueTmpValue)  // 特殊方法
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
const callbackResource : CallbackResource = valueDeserializer.readCallbackResource()
const callPointer : KPointer = valueDeserializer.readPointer()
const callSyncPointer : KPointer = valueDeserializer.readPointer()

// 生成代理函数
const callback : ((value0: boolean) => void) = (value0: boolean):void => {
    const argsSerializer : SerializerBase = SerializerBase.hold();
    argsSerializer.writeInt32(callbackResource.resourceId);
    argsSerializer.writePointer(callPointer);
    argsSerializer.writePointer(callSyncPointer);
    argsSerializer.writeBoolean(value0);  // 序列化参数
    InteropNativeModule._CallCallbackSync(10, 313269291, argsSerializer.asBuffer(), argsSerializer.length());
    argsSerializer.release();
    return;
}
```

### 3.7 MaterializedBase 对象（带指针的对象）

来源（序列化/反序列化）：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/units.ets:255-259`

```typescript
// 序列化 (units.ets:255-259)
export class ColorFilter_serializer {
    public static write(buffer: SerializerBase, value: ColorFilter): void {
        let valueSerializer : SerializerBase = buffer
        valueSerializer.writePointer(toPeerPtr(value))  // 写入对象的原生指针
    }
    
    public static read(buffer: DeserializerBase): ColorFilter {
        let valueDeserializer : DeserializerBase = buffer
        let ptr : KPointer = valueDeserializer.readPointer()
        return ColorFilterInternal.fromPtr(ptr)  // 从指针重建对象
    }
}
```

---

## 四、序列化器类的组织结构

### 4.1 命名约定

来源：通用模板（代码生成约定，非直接拷贝）

```typescript
export class <TypeName>_serializer {
    public static write(buffer: SerializerBase, value: <TypeName>): void { ... }
    public static read(buffer: DeserializerBase): <TypeName> { ... }
}

// 示例：
CheckboxOptions_serializer
StackOptions_serializer
RowOptions_serializer
EdgeColors_serializer
```

### 4.2 序列化器的分类

1. **基础类型序列化器**：处理 interface/object 的序列化
   - `AccessibilityOptions_serializer`
   - `Bias_serializer`
   - `ChainWeightOptions_serializer`

2. **组件配置序列化器**：组件特定的配置对象
   - `CheckboxOptions_serializer`
   - `StackOptions_serializer`
   - `RowOptions_serializer`

3. **通用类型序列化器**：可复用的通用类型
   - `EdgeColors_serializer`
   - `LengthConstrain_serializer`
   - `Font_serializer`

4. **MaterializedBase 序列化器**：包含原生指针的对象
   - `ColorFilter_serializer`
   - `Resource_serializer`

---

## 五、Peer 类中的序列化应用

### 5.1 Peer 类结构

来源：概括示例（基于 `generated/component/checkbox.ets` 结构，非逐字拷贝）

```typescript
export class ArkCheckboxPeer extends ArkCommonMethodPeer {
    attributeSet?: CheckboxModifier;
    
    public constructor(peerPtr: KPointer, id: int32, name: string = "", flags: int32 = 0) {
        super(peerPtr, id, name, flags)
    }
    
    public static create(component?: ComponentBase, flags: int32 = 0): ArkCheckboxPeer {
        const peerId  = PeerNode.nextId()
        const _peerPtr  = ArkUIGeneratedNativeModule._Checkbox_construct(peerId, flags)
        const _peer  = new ArkCheckboxPeer(_peerPtr, peerId, 'Checkbox', flags)
        component?.setPeer(_peer)
        return _peer
    }
    
    // 各种 set<Property>Attribute 方法
    setSelectAttribute(value: boolean | Bindable<boolean> | undefined): void { ... }
    setSelectedColorAttribute(value: ResourceColor | undefined): void { ... }
    setShapeAttribute(value: CheckBoxShape | undefined): void { ... }
    // ...
}
```

### 5.2 属性设置方法模式

每个属性设置方法遵循以下模式：

来源：通用模板（代码生成风格，非直接拷贝）

```typescript
set<PropertyName>Attribute(value: <Type>): void {
    // 1. 创建序列化器
    const thisSerializer : SerializerBase = SerializerBase.hold()
    
    // 2. 序列化参数
    // ... 根据类型使用不同的序列化策略
    
    // 3. 调用原生方法
    ArkUIGeneratedNativeModule._<ComponentName>Attribute_set<PropertyName>(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    
    // 4. 释放资源
    thisSerializer.release()
}
```

---

## 六、完整示例分析

### 示例 1：简单枚举类型

来源（序列化）：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/stack.ets:57-68`  
来源（对应的序列化器）：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/stack.ets:149-172`

```typescript
// Alignment 枚举的序列化 (stack.ets:57-68)

// 序列化
setAlignContentAttribute(value: Alignment | undefined): void {
    const thisSerializer : SerializerBase = SerializerBase.hold()
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue  = (value as Alignment)
        thisSerializer.writeInt32(valueTmpValue.valueOf())
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    ArkUIGeneratedNativeModule._StackAttribute_setAlignContent(this.peer.ptr, thisSerializer.asBuffer(), thisSerializer.length())
    thisSerializer.release()
}

// 对应的序列化器 (stack.ets:149-172)
export class StackOptions_serializer {
    public static write(buffer: SerializerBase, value: StackOptions): void {
        let valueSerializer : SerializerBase = buffer
        const valueHolderForAlignContent  = value.alignContent
        if (valueHolderForAlignContent !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForAlignContentTmpValue  = (valueHolderForAlignContent as Alignment)
            valueSerializer.writeInt32(valueHolderForAlignContentTmpValue.valueOf())
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
    }
    
    public static read(buffer: DeserializerBase): StackOptions {
        let valueDeserializer : DeserializerBase = buffer
        const alignContentTmpBuf_runtimeType  = valueDeserializer.readInt8().toInt()
        let alignContentTmpBuf : Alignment | undefined = undefined
        if ((alignContentTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            alignContentTmpBuf = Alignment.fromValue(valueDeserializer.readInt32())
        }
        const alignContentTmpResult : Alignment | undefined = alignContentTmpBuf
        let value : StackOptions = ({alignContent: alignContentTmpResult} as StackOptions)
        return value
    }
}
```

### 示例 2：复杂联合类型

来源：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/row.ets:227-267`

```typescript
// RowOptions 的序列化 (row.ets:227-267)
export class RowOptions_serializer {
    public static write(buffer: SerializerBase, value: RowOptions): void {
        let valueSerializer : SerializerBase = buffer
        const valueHolderForSpace  = value.space  // space?: string | number
        if (valueHolderForSpace !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForSpaceTmpValue  = valueHolderForSpace!
            if (valueHolderForSpaceTmpValue instanceof string) {
                valueSerializer.writeInt8((0).toChar())
                valueSerializer.writeString(valueHolderForSpaceTmpValueForIdx0)
            } else if (valueHolderForSpaceTmpValue instanceof number) {
                valueSerializer.writeInt8((1).toChar())
                valueSerializer.writeNumber(valueHolderForSpaceTmpValueForIdx1)
            }
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
    }
    
    public static read(buffer: DeserializerBase): RowOptions {
        let valueDeserializer : DeserializerBase = buffer
        const spaceTmpBuf_runtimeType  = valueDeserializer.readInt8().toInt()
        let spaceTmpBuf : string | number | undefined = undefined
        if ((spaceTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            const spaceTmpBuf_UnionSelector : int32 = valueDeserializer.readInt8()
            let spaceTmpBuf_ : string | number | undefined
            if (spaceTmpBuf_UnionSelector == (0).toChar()) {
                spaceTmpBuf_ = (valueDeserializer.readString() as string)
            } else if (spaceTmpBuf_UnionSelector == (1).toChar()) {
                spaceTmpBuf_ = (valueDeserializer.readNumber() as number)
            } else {
                throw new Error("One of the branches for spaceTmpBuf_ has to be chosen through deserialisation.")
            }
            spaceTmpBuf = (spaceTmpBuf_ as string | number)
        }
        const spaceTmpResult : string | number | undefined = spaceTmpBuf
        let value : RowOptions = ({space: spaceTmpResult} as RowOptions)
        return value
    }
}
```

### 示例 3：带回调的配置对象

来源：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/checkbox.ets:386-448`

```typescript
// CheckboxOptions 的序列化 (checkbox.ets:386-448)
export interface CheckboxOptions {
    name?: string;
    group?: string;
    indicatorBuilder?: CustomBuilder;  // 回调函数
}

export class CheckboxOptions_serializer {
    public static write(buffer: SerializerBase, value: CheckboxOptions): void {
        let valueSerializer : SerializerBase = buffer
        
        // 字符串字段
        const valueHolderForName  = value.name
        if (valueHolderForName !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForNameTmpValue  = valueHolderForName!
            valueSerializer.writeString(valueHolderForNameTmpValue)
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        // 字符串字段
        const valueHolderForGroup  = value.group
        if (valueHolderForGroup !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForGroupTmpValue  = valueHolderForGroup!
            valueSerializer.writeString(valueHolderForGroupTmpValue)
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
        
        // 回调函数字段（需要转换）
        const valueHolderForIndicatorBuilder  = value.indicatorBuilder
        if (valueHolderForIndicatorBuilder !== undefined) {
            valueSerializer.writeInt8(RuntimeType.OBJECT)
            const valueHolderForIndicatorBuilderTmpValue  = valueHolderForIndicatorBuilder!
            valueSerializer.holdAndWriteCallback(
                CallbackTransformer.transformFromCustomBuilder(valueHolderForIndicatorBuilderTmpValue)
            )
        } else {
            valueSerializer.writeInt8(RuntimeType.UNDEFINED)
        }
    }
    
    public static read(buffer: DeserializerBase): CheckboxOptions {
        let valueDeserializer : DeserializerBase = buffer
        
        // 读取 name
        const nameTmpBuf_runtimeType  = valueDeserializer.readInt8().toInt()
        let nameTmpBuf : string | undefined = undefined
        if ((nameTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            nameTmpBuf = (valueDeserializer.readString() as string)
        }
        const nameTmpResult : string | undefined = nameTmpBuf
        
        // 读取 group
        const groupTmpBuf_runtimeType  = valueDeserializer.readInt8().toInt()
        let groupTmpBuf : string | undefined = undefined
        if ((groupTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            groupTmpBuf = (valueDeserializer.readString() as string)
        }
        const groupTmpResult : string | undefined = groupTmpBuf
        
        // 读取回调函数
        const indicatorBuilderTmpBuf_runtimeType  = valueDeserializer.readInt8().toInt()
        let indicatorBuilderTmpBuf : CustomBuilder | undefined = undefined
        if ((indicatorBuilderTmpBuf_runtimeType) != (RuntimeType.UNDEFINED)) {
            const indicatorBuilderTmpBuf_BufResource : CallbackResource = valueDeserializer.readCallbackResource()
            const indicatorBuilderTmpBuf_BufCall : KPointer = valueDeserializer.readPointer()
            const indicatorBuilderTmpBuf_BufCallSync : KPointer = valueDeserializer.readPointer()
            indicatorBuilderTmpBuf = ():void => {
                const indicatorBuilderTmpBuf_BufArgsSerializer : SerializerBase = SerializerBase.hold();
                indicatorBuilderTmpBuf_BufArgsSerializer.writeInt32(indicatorBuilderTmpBuf_BufResource.resourceId);
                indicatorBuilderTmpBuf_BufArgsSerializer.writePointer(indicatorBuilderTmpBuf_BufCall);
                indicatorBuilderTmpBuf_BufArgsSerializer.writePointer(indicatorBuilderTmpBuf_BufCallSync);
                InteropNativeModule._CallCallbackSync(10, 737226752, indicatorBuilderTmpBuf_BufArgsSerializer.asBuffer(), indicatorBuilderTmpBuf_BufArgsSerializer.length());
                indicatorBuilderTmpBuf_BufArgsSerializer.release();
                return;
            }
        }
        const indicatorBuilderTmpResult : CustomBuilder | undefined = indicatorBuilderTmpBuf
        
        let value : CheckboxOptions = ({
            name: nameTmpResult, 
            group: groupTmpResult, 
            indicatorBuilder: indicatorBuilderTmpResult
        } as CheckboxOptions)
        return value
    }
}
```

---

## 七、关键设计要点

### 7.1 类型安全

- 使用 TypeScript 的类型系统确保序列化和反序列化类型匹配
- 联合类型使用索引来区分具体类型
- 可选类型使用 `RuntimeType.UNDEFINED` 标记

### 7.2 顺序一致性

**最重要的原则：序列化和反序列化的字段顺序必须完全一致**

```typescript
// 来源：概念性错误示例（说明顺序要求，非直接拷贝）
// 错误示例：顺序不一致会导致数据错乱
// 序列化顺序：name -> group -> indicatorBuilder
// 反序列化顺序：group -> name -> indicatorBuilder  ❌ 错误！
```

### 7.3 资源管理

- 使用 `SerializerBase.hold()` 获取实例
- 使用完毕后必须调用 `release()` 释放资源
- 避免资源泄漏

```typescript
// 来源：通用资源管理模式（模板代码，非直接拷贝）
const thisSerializer : SerializerBase = SerializerBase.hold()
try {
    // ... 序列化操作
    ArkUIGeneratedNativeModule.someMethod(thisSerializer.asBuffer(), thisSerializer.length())
} finally {
    thisSerializer.release()  // 确保释放
}
```

### 7.4 联合类型索引管理

- 联合类型的每个分支都有一个唯一的索引（0, 1, 2, ...）
- 索引使用 `writeInt8((index).toChar())` 写入
- 索引顺序必须与类型定义顺序一致

### 7.5 回调函数处理

回调函数的序列化比较特殊：

1. **序列化端**：使用 `holdAndWriteCallback` 持有回调引用
2. **反序列化端**：
   - 读取 `CallbackResource`（包含资源ID）
   - 读取两个 `KPointer`（调用指针和同步调用指针）
   - 创建代理函数，在调用时：
     - 序列化参数
     - 调用 `InteropNativeModule._CallCallbackSync`
     - 释放序列化器

---

## 八、序列化数据格式

### 8.1 可选类型格式

```
[RuntimeType: int8] + [Data: 如果是OBJECT]

示例：
value = 42        → [OBJECT:1] [42:number]
value = undefined → [UNDEFINED:0]
```

### 8.2 联合类型格式

```
[RuntimeType: int8] + [UnionIndex: int8] + [Data]

示例：ResourceColor = Color | number | string | Resource
value = Color.Red    → [OBJECT:1] [0:char] [Red的ordinal:int32]
value = 0xFF0000     → [OBJECT:1] [1:char] [0xFF0000:number]
value = "#FF0000"    → [OBJECT:1] [2:char] ["#FF0000":string]
value = $r('app...') → [OBJECT:1] [3:char] [Resource序列化数据]
```

### 8.3 对象类型格式

```
[Field1] + [Field2] + [Field3] + ...

示例：StackOptions { alignContent?: Alignment }
{ alignContent: Alignment.Center } →
  [OBJECT:1] [Alignment.Center.valueOf():int32]

{ alignContent: undefined } →
  [UNDEFINED:0]
```

### 8.4 数组类型格式

```
[Length: int32] + [Element0] + [Element1] + ...

示例：[1, 2, 3]
→ [3:int32] [1:number] [2:number] [3:number]
```

### 8.5 回调类型格式

```
序列化端：
[RuntimeType: int8] + [Callback持有引用]

反序列化端需要读取：
[CallbackResource] + [CallPointer] + [CallSyncPointer]
```

---

## 九、与 C++ 反序列化的对接

### 9.1 数据传递

```typescript
// 来源：代表性调用点（模板化示例，非直接拷贝）
// ArkTS 端
ArkUIGeneratedNativeModule._CheckboxAttribute_setSelect(
    this.peer.ptr,              // C++ 对象指针
    thisSerializer.asBuffer(),   // 序列化数据缓冲区
    thisSerializer.length()      // 数据长度
)
```

C++ 端需要：
1. 接收指针、缓冲区、长度三个参数
2. 创建对应的反序列化器读取缓冲区
3. 按照相同的顺序和格式反序列化数据

### 9.2 C++ 反序列化器实际提供的方法

来源：C++ 侧 `DeserializerBase` 类（`bridge_generated.cc` 实际调用）

```cpp
// C++ 反序列化器实际方法签名（见本文档 1.2 节）
class DeserializerBase {
    int8_t readInt8();                      // 使用 2187 次
    int32_t readInt32();                    // 使用 466 次
    double readFloat64();                   // 使用 46 次
    bool readBoolean();                     // 使用 254 次
    std::string readString();               // 使用 366 次
    double readNumber();                    // 使用 335 次
    void* readPointerOrDefault(void* def);  // 使用 1004 次
    Buffer readBuffer();                    // 使用 7 次
    void* readCustomObject();               // 使用 1 次
    void* readObject();                     // 使用 29 次
    CallbackResource readCallbackResource();// 使用 502 次
};
```

### 9.3 类型映射（基于实际使用统计）

| ArkTS Type | ArkTS 序列化 | C++ 反序列化 | C++ Type | 备注 |
|-----------|-------------|-------------|----------|------|
| `boolean` | `writeBoolean` (253次) | `readBoolean()` (254次) | `bool` | 直接映射 |
| `int8` / char | `writeInt8` (9192次) | `readInt8()` (2187次) | `int8_t` | 含 RuntimeType/联合索引 |
| `int32` | `writeInt32` (1140次) | `readInt32()` (466次) | `int32_t` | 枚举值/数组长度 |
| `float64` | `writeFloat64` (106次) | `readFloat64()` (46次) | `double` | 浮点数 |
| `string` | `writeString` (357次) | `readString()` (366次) | `std::string` | 字符串 |
| `number` | `writeNumber` (327次) | `readNumber()` (335次) | `double` | JS number |
| `Buffer` | `writeBuffer` (7次) | `readBuffer()` (7次) | `Buffer` | 二进制缓冲 |
| `enum` | `writeInt32(valueOf())` | `readInt32()` → `enum` | `int32_t` → enum | 枚举序数 |
| `KPointer` | `writePointer` (151次) | `readPointerOrDefault()` | `void*` | 原生指针 |
| `Callback` | `holdAndWriteCallback` (645次) | `readCallbackResource()` + <br> `readPointerOrDefault()` × 2 | `CallbackResource` + <br> 函数指针 × 2 | 回调资源ID + call + callSync |
| `Object` | `holdAndWriteObject` (57次) | `readObject()` (29次) | `void*` | 对象引用 |

---

## 十、总结

### 10.1 SerializerBase/DeserializerBase 核心能力

**ArkTS 侧（SerializerBase）**:
1. **基础类型序列化**：writeInt8, writeInt32, writeFloat64, writeBoolean, writeString, writeNumber, writePointer
2. **特殊类型**：writeBuffer, writeCustomObject
3. **生命周期管理**：hold(), release()
4. **缓冲区访问**：asBuffer(), length()
5. **特殊对象处理**：holdAndWriteCallback(), holdAndWriteObject()

**C++ 侧（DeserializerBase）**:
1. **基础类型反序列化**：readInt8, readInt32, readFloat64, readBoolean, readString, readNumber
2. **特殊类型**：readBuffer, readCustomObject
3. **指针与对象**：readPointerOrDefault(), readObject()
4. **回调支持**：readCallbackResource()

### 10.2 序列化的关键原则

1. ✅ **顺序一致性**：序列化和反序列化的字段顺序必须完全一致
2. ✅ **类型标记**：可选类型使用 RuntimeType，联合类型使用索引
3. ✅ **资源管理**：使用 hold/release 模式管理序列化器生命周期
4. ✅ **类型安全**：使用 TypeScript 类型系统和 instanceof 检查
5. ✅ **扩展性**：序列化器类统一命名和结构，便于代码生成

### 10.3 代码生成要点

如果要生成类似的序列化代码（例如 CJ 版本），需要注意：

1. 为每个 interface/object 生成 `<TypeName>_serializer` 类
2. 实现 `write` 和 `read` 静态方法
3. 处理可选类型、联合类型、数组、回调等特殊情况
4. 保持字段序列化顺序一致
5. 正确映射 ArkTS 类型到目标语言类型
6. 实现对应的 Peer 类和属性设置方法

---

## 附录：常见序列化模式速查

### A.1 基础类型
```typescript
// 来源：速查模板（非直接拷贝）
thisSerializer.writeBoolean(value)
thisSerializer.writeInt32(value)
thisSerializer.writeString(value)
thisSerializer.writeNumber(value)
```

### A.2 可选类型
```typescript
// 来源：速查模板（非直接拷贝）
if (value !== undefined) {
    thisSerializer.writeInt8(RuntimeType.OBJECT)
    // 写入值
} else {
    thisSerializer.writeInt8(RuntimeType.UNDEFINED)
}
```

### A.3 联合类型
```typescript
// 来源：速查模板（非直接拷贝）
if (value instanceof Type1) {
    thisSerializer.writeInt8((0).toChar())
    // 写入 Type1 数据
} else if (value instanceof Type2) {
    thisSerializer.writeInt8((1).toChar())
    // 写入 Type2 数据
}
```

### A.4 枚举类型
```typescript
// 来源：速查模板（非直接拷贝）
thisSerializer.writeInt32(enumValue.valueOf())
```

### A.5 数组类型
```typescript
// 来源：速查模板（非直接拷贝）
thisSerializer.writeInt32((array.length).toInt())
for (let i = 0; i < array.length; i++) {
    // 写入 array[i]
}
```

### A.6 对象类型
```typescript
// 来源：速查模板（非直接拷贝）
// 逐个字段按顺序写入
thisSerializer.writeField1(obj.field1)
thisSerializer.writeField2(obj.field2)
// ...
```

### A.7 回调类型
```typescript
// 来源：速查模板（非直接拷贝）
thisSerializer.holdAndWriteCallback(callback)
```

### A.8 MaterializedBase 对象
```typescript
// 来源：速查模板（非直接拷贝）
thisSerializer.writePointer(toPeerPtr(obj))
```

---

**生成时间**：2025-01-18  
**分析基于**：`koala_projects/arkoala-arkts/arkui-ohos/generated/component/`


