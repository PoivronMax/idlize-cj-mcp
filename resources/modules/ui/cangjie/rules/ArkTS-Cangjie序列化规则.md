# ArkTS → Cangjie 序列化规则

**文档版本**: v2.0  
**创建日期**: 2025-11-25  
**最后更新**: 2025-11-27  
**项目**: DTS → 仓颉代码生成  
**文档目标**: 系统说明 ArkTS 类型在 Cangjie 侧的序列化规则和编码细节，与《ArkTS-Cangjie 语法翻译说明》配套使用。

---

## 目录

1. [序列化系统概览](#1-序列化系统概览)
2. [序列化快速参考](#2-序列化快速参考)
3. [基础类型序列化](#3-基础类型序列化)
4. [复合类型序列化](#4-复合类型序列化)
5. [特殊类型序列化](#5-特殊类型序列化)
6. [两种序列化策略](#6-两种序列化策略)
7. [完整示例](#7-完整示例)
8. [性能与调试](#8-性能与调试)
9. [附录](#附录)

---

## 1. 序列化系统概览

### 1.1 序列化的作用与时机

序列化系统负责将 Cangjie 侧的数据结构转换为字节流，传递给 Native 层（C++/ArkUI）。整个系统采用**三层架构**：Component 层（用户 API）、Peer 层（序列化桥接）、Native 层（底层实现）。

**架构层次说明：**

```mermaid
flowchart TD
    A[Component 层<br/>ArkButtonComponent<br/>- 链式调用接口<br/>- 类型安全的参数<br/>- 返回 This 支持链式<br/>用户调用的 API] 
    B[Peer 层<br/>ArkButtonPeer<br/>- 持有 Native 对象指针 ptr<br/>- 执行参数序列化<br/>- 调用 Native 方法<br/>序列化桥接层]
    C[Native 层<br/>C++/ArkUI<br/>- 解析字节流<br/>- 执行实际渲染/逻辑<br/>底层实现]
    
    A -->|this.getPeer().xxxAttribute()| B
    B -->|ArkUIGeneratedNativeModule._Xxx<br/>ptr, buffer, length| C
```

**Peer 层基类结构：**

Peer 层所有类继承自 `PeerNode` 基类，该基类提供了 Native 对象指针的管理：

```cangjie
// PeerNode 基类（框架提供）
public open class PeerNode {
    public var ptr: UIntNative  // Native 对象指针
    
    public init(ptr: UIntNative) {
        this.ptr = ptr
    }
}

// 具体 Peer 类继承 PeerNode
public class ArkTextPeer <: PeerNode {
    // 继承了 ptr 属性，可以直接使用 this.ptr
    
    public func fontSizeAttribute(value: Option<Float64>): Unit {
        // 使用 this.ptr 调用 Native
    }
}
```

**序列化发生的时机：**

1. **Component 层调用 Peer 层方法时**：
   ```cangjie
   // Component 层 (ArkTextComponent.cj)
   public class ArkTextComponent <: ArkCommonMethodComponent {
       protected func getPeer(): ArkTextPeer {
           // 类型转换，获取具体 Peer
           if (let Some(peer) <- this.peer) {
               return match (peer as ArkTextPeer) { 
                   case Some(x) => x
                   case None => throw Exception("Cast failed")
               }
           } else { throw Exception("Peer not initialized") }
       }
       
       public func fontSize(value: Option<Float64>): This {
           this.getPeer().fontSizeAttribute(value)  // ← 委托给 Peer 层
           return this
       }
   }
   ```

2. **Peer 层执行序列化并调用 Native**：
   ```cangjie
   // Peer 层 (ArkTextPeer.cj)
   public class ArkTextPeer <: PeerNode {
       // 继承自 PeerNode，拥有 ptr 属性
       
       public func fontSizeAttribute(value: Option<Float64>): Unit {
           let serializer = SerializerBase.hold()
           
           // 序列化参数
           if (let Some(v) <- value) {
               serializer.writeInt8(RuntimeType.OBJECT.ordinal)
               serializer.writeFloat64(v)
           } else {
               serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
           }
           
           // 调用 Native 方法
           ArkUIGeneratedNativeModule._Text_fontSize(
               this.ptr,                    // Peer 的 Native 对象指针
               serializer.asBuffer(),       // 序列化后的字节数组
               serializer.length()          // 字节数组长度
           )
           serializer.release()
       }
   }
   ```

3. **参数类型作为方法参数传递时**：
   ```cangjie
   // 复杂对象使用专门的序列化器
   ButtonOptions_serializer.write(serializer, options)
   ```

**关键设计要点：**

- **Component 层**：不持有 Native 指针，不执行序列化，只负责 API 设计和类型安全
- **Peer 层**：持有 `ptr: UIntNative`（Native 对象指针），负责序列化和 Native 调用
- **职责分离**：Component 关注用户体验，Peer 关注数据传输，Native 关注实现细节
- **类型安全**：Component 使用强类型 Option，Peer 负责转换为字节流
- **生命周期**：Peer 的 ptr 由 Component 的 peer 字段管理，通过 `Finalizable` 确保正确释放

**序列化流程：**

```mermaid
flowchart TD
    A[Cangjie 对象] --> B[SerializerBase.hold<br/>获取序列化器]
    B --> C[writeXxx 方法<br/>写入类型标记和数据]
    C --> D[asBuffer<br/>转为字节数组]
    D --> E[Native 方法调用<br/>传递给 C++ 层]
    E --> F[release<br/>释放序列化器]
```

### 1.2 SerializerBase 核心 API

`SerializerBase` 是序列化的核心类，提供了写入各种类型数据的方法：

**基础类型写入：**

```cangjie
class SerializerBase {
    // 数值类型
    func writeInt8(value: Int8): Unit
    func writeInt32(value: Int32): Unit
    func writeInt64(value: Int64): Unit
    func writeFloat32(value: Float32): Unit
    func writeFloat64(value: Float64): Unit
    
    // 字符串和布尔
    func writeString(value: String): Unit
    func writeBool(value: Bool): Unit
    
    // 指针和句柄
    func writePointer(ptr: UIntNative): Unit
    func writeCallback(callback: Any): Unit
    
    // 缓冲区操作
    func asBuffer(): Array<UInt8>
    func length(): Int32
    
    // 生命周期管理
    static func hold(): SerializerBase
    func release(): Unit
}
```

**使用模式：**

```cangjie
// 1. 获取序列化器
let serializer = SerializerBase.hold()

// 2. 写入类型标记（RuntimeType）
serializer.writeInt8(RuntimeType.OBJECT.ordinal)

// 3. 写入实际数据
serializer.writeFloat64(100.0)

// 4. 调用 Native 方法
NativeModule.someMethod(serializer.asBuffer(), serializer.length())

// 5. 释放序列化器
serializer.release()
```

### 1.3 RuntimeType 类型标记

每个序列化的值前面都需要写入 `RuntimeType` 标记，告诉 Native 层如何解析数据：

```cangjie
enum RuntimeType {
    UNDEFINED    // undefined 值
    OBJECT       // 有效对象/值
    // ... 其他类型标记
}
```

**标记规则：**

- **有值时**：写入 `RuntimeType.OBJECT.ordinal`，然后写入实际数据
- **无值时**：写入 `RuntimeType.UNDEFINED.ordinal`，不写入数据

**示例：**

```cangjie
// 可选值序列化
let value: Option<Float64> = Option.Some(100.0)

if (let Some(v) <- value) {
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)  // 标记：有值
    serializer.writeFloat64(v)                         // 数据：100.0
} else {
    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)  // 标记：无值
}
```

### 1.4 与语法翻译文档的关系

本文档与《ArkTS-Cangjie 语法翻译说明》是配套文档，分工如下：

| 文档 | 关注点 | 内容 |
|------|--------|------|
| **语法翻译说明** | 类型映射、代码生成 | ArkTS 类型如何转换为 Cangjie 类型、类结构、方法签名 |
| **序列化规则**（本文档） | 数据传递、字节编码 | Cangjie 对象如何序列化为字节流、传递给 Native 层 |

**阅读建议：**

1. 先阅读《语法翻译说明》，理解类型转换和代码结构
2. 再阅读本文档，理解序列化细节
3. 两份文档交叉引用，互为补充

---

## 2. 序列化快速参考

### 2.1 类型-序列化方法映射表

| ArkTS 类型 | Cangjie 类型 | 序列化方法 | RuntimeType | 示例 |
|-----------|-------------|-----------|-------------|------|
| `int` | `Int32` | `writeInt32()` | OBJECT | `serializer.writeInt32(42)` |
| `long` | `Int64` | `writeInt64()` | OBJECT | `serializer.writeInt64(42)` |
| `float` | `Float32` | `writeFloat32()` | OBJECT | `serializer.writeFloat32(3.14)` |
| `double` | `Float64` | `writeFloat64()` | OBJECT | `serializer.writeFloat64(3.14)` |
| `number` | `Float64` | `writeFloat64()` | OBJECT | `serializer.writeFloat64(100.0)` |
| `string` | `String` | `writeString()` | OBJECT | `serializer.writeString("text")` |
| `boolean` | `Bool` | `writeBool()` | OBJECT | `serializer.writeBool(true)` |
| `void` | `Unit` | 不序列化 | - | - |
| `undefined` | - | 只写标记 | UNDEFINED | `serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)` |
| `T?` | `Option<T>` | 条件序列化 | OBJECT/UNDEFINED | 见 3.4 节 |
| `enum` | `enum` | `writeInt32(ordinal)` | OBJECT | `serializer.writeInt32(ButtonType.CAPSULE.ordinal)` |
| `A \| B` | `Selector` | 按分支序列化 | OBJECT | 见 4.2 节 |
| `Array<T>` | `ArrayList<T>` | 循环序列化 | OBJECT | 见 4.3 节 |
| `[T1, T2]` | `(T1, T2)` | 顺序序列化 | OBJECT | 见 4.3 节 |
| `interface` | `class` | 逐属性序列化 | OBJECT | 见 4.4 节 |
| `class` (有方法) | `class <: MaterializedBase` | `writePointer()` | OBJECT | 见 6.2 节 |
| `() => T` | 函数类型 | `writeCallback()` | OBJECT | 见 5.1 节 |
| `ArrayBuffer` | `Array<UInt8>` | `writeBuffer()` | OBJECT | 见 5.2 节 |

### 2.2 序列化决策树

```mermaid
flowchart TD
    Start[开始序列化一个值] --> CheckOption{是否为 Option<T>?}
    
    CheckOption -->|是| CheckSomeNone{检查 Some/None}
    CheckSomeNone -->|Some| WriteObject1[写 OBJECT<br/>继续序列化内部值]
    CheckSomeNone -->|None| WriteUndefined[写 UNDEFINED<br/>结束]
    
    CheckOption -->|否| CheckType{检查类型}
    
    CheckType -->|基础类型<br/>int/string/bool| WriteBasic[写 OBJECT + writeXxx value]
    CheckType -->|枚举类型| WriteEnum[写 OBJECT + writeInt32 ordinal]
    CheckType -->|联合类型 Selector| WriteSelector[写 OBJECT + writeInt32 selector<br/>+ 写对应分支值]
    CheckType -->|数组/元组| WriteArray[写 OBJECT + 循环序列化每个元素]
    CheckType -->|纯数据接口<br/>ButtonOptions| WriteInterface[写 OBJECT + 逐个序列化属性]
    CheckType -->|有方法的类<br/>Scroller| WritePointer[写 OBJECT + writePointer peer.ptr]
    CheckType -->|回调函数| WriteCallback[写 OBJECT + writeCallback callback]
```

### 2.3 常见场景速查

> **注意**：以下示例展示的是 **Peer 层**的序列化逻辑。在完整架构中，这些代码位于 Peer 类的 `xxxAttribute()` 方法中，由 Component 层通过 `this.getPeer().xxxAttribute(value)` 调用。

**场景 1：序列化可选的基础类型**
```cangjie
// fontSize?: double（Peer 层方法）
public func fontSizeAttribute(value: Option<Float64>): Unit {
    let serializer = SerializerBase.hold()
    if (let Some(v) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        serializer.writeFloat64(v)
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    ArkUIGeneratedNativeModule._Text_fontSize(this.ptr, serializer.asBuffer(), serializer.length())
    serializer.release()
}
```

**场景 2：序列化枚举**
```cangjie
// type?: ButtonType（Peer 层方法）
public func typeAttribute(value: Option<ButtonType>): Unit {
    let serializer = SerializerBase.hold()
    if (let Some(v) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        serializer.writeInt32(v.ordinal)  // 枚举用 ordinal
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    ArkUIGeneratedNativeModule._Button_type(this.ptr, serializer.asBuffer(), serializer.length())
    serializer.release()
}
```

**场景 3：序列化联合类型（Selector）**
```cangjie
// width?: Length（Peer 层方法，Length = string | double | Resource）
public func widthAttribute(value: Option<Length>): Unit {
    let serializer = SerializerBase.hold()
    if (let Some(v) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        Length_serializer.write(serializer, v)  // 使用专门的序列化器
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    ArkUIGeneratedNativeModule._CommonMethod_width(this.ptr, serializer.asBuffer(), serializer.length())
    serializer.release()
}
```

**场景 4：序列化配置对象**
```cangjie
// options?: ButtonOptions（Peer 层方法）
public func buttonOptionsAttribute(options: Option<ButtonOptions>): Unit {
    let serializer = SerializerBase.hold()
    if (let Some(opts) <- options) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        ButtonOptions_serializer.write(serializer, opts)  // 逐属性序列化
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    ArkUIGeneratedNativeModule._Button_options(this.ptr, serializer.asBuffer(), serializer.length())
    serializer.release()
}
```

---

## 3. 基础类型序列化

### 3.1 数值类型

#### 3.1.1 整数类型（int / long）

**ArkTS → Cangjie 映射：**
- `int` → `Int32`
- `long` → `Int64`

**序列化方法：**
```cangjie
// int 序列化
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeInt32(value)  // value: Int32

// long 序列化
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeInt64(value)  // value: Int64
```

**完整示例：**
```cangjie
// ArkTS: maxLines?: int
public func maxLines(value: Option<Int32>): This {
    this.getPeer().maxLinesAttribute(value)
    return this
}

// Peer 层（真正执行序列化）
public func maxLinesAttribute(value: Option<Int32>): Unit {
    let serializer = SerializerBase.hold()
    
    if (let Some(v) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        serializer.writeInt32(v)
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    ArkUIGeneratedNativeModule._Text_maxLines(
        this.ptr,
        serializer.asBuffer(),
        serializer.length()
    )
    serializer.release()
}
```

#### 3.1.2 浮点类型（float / double / number）

**ArkTS → Cangjie 映射：**
- `float` → `Float32`
- `double` → `Float64`
- `number` → `Float64`（标准 TypeScript 的 number）

**序列化方法：**
```cangjie
// float 序列化
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeFloat32(value)  // value: Float32

// double / number 序列化
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeFloat64(value)  // value: Float64
```

**完整示例：**
```cangjie
// ArkTS: opacity?: double
public func opacity(value: Option<Float64>): This {
    this.getPeer().opacityAttribute(value)
    return this
}

public func opacityAttribute(value: Option<Float64>): Unit {
    let serializer = SerializerBase.hold()
    
    if (let Some(v) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        serializer.writeFloat64(v)
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    ArkUIGeneratedNativeModule._CommonMethod_opacity(
        this.ptr,
        serializer.asBuffer(),
        serializer.length()
    )
    serializer.release()
}
```

### 3.2 字符串与布尔

#### 3.2.1 字符串（string）

**ArkTS → Cangjie 映射：**
- `string` → `String`

**序列化方法：**
```cangjie
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeString(value)  // value: String
```

**完整示例：**
```cangjie
// ArkTS: id?: string
public func id(value: Option<String>): This {
    this.getPeer().idAttribute(value)
    return this
}

public func idAttribute(value: Option<String>): Unit {
    let serializer = SerializerBase.hold()
    
    if (let Some(v) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        serializer.writeString(v)
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    ArkUIGeneratedNativeModule._CommonMethod_id(
        this.ptr,
        serializer.asBuffer(),
        serializer.length()
    )
    serializer.release()
}
```

#### 3.2.2 布尔（boolean）

**ArkTS → Cangjie 映射：**
- `boolean` → `Bool`

**序列化方法：**
```cangjie
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeBool(value)  // value: Bool
```

**完整示例：**
```cangjie
// ArkTS: enabled?: boolean
public func enabled(value: Option<Bool>): This {
    this.getPeer().enabledAttribute(value)
    return this
}

public func enabledAttribute(value: Option<Bool>): Unit {
    let serializer = SerializerBase.hold()
    
    if (let Some(v) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        serializer.writeBool(v)
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    ArkUIGeneratedNativeModule._CommonMethod_enabled(
        this.ptr,
        serializer.asBuffer(),
        serializer.length()
    )
    serializer.release()
}
```

### 3.3 void 与 undefined

#### 3.3.1 void / Unit

**说明：**
- `void` 表示函数无返回值
- 转换为 Cangjie 的 `Unit`
- **不需要序列化**

**示例：**
```cangjie
// ArkTS: scrollTo(options: ScrollOptions): void
public func scrollTo(options: ScrollOptions): Unit {
    // 序列化参数，调用 Native
    // 不需要序列化返回值
}
```

#### 3.3.2 undefined

**说明：**
- `undefined` 表示值不存在
- 通过 `RuntimeType.UNDEFINED` 标记表示
- **只写标记，不写数据**

**示例：**
```cangjie
// 可选值为 None 时
if (value.isNone()) {
    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)  // 只写标记
    // 不写任何数据
}
```

### 3.4 可选类型（Option<T>）

**ArkTS → Cangjie 映射：**
- `Type | undefined` → `Option<Type>`
- `property?: Type` → `property: Option<Type>`

**序列化规则：**

1. **有值（Some）**：写 `OBJECT` 标记 + 内部值
2. **无值（None）**：只写 `UNDEFINED` 标记

**通用模板：**
```cangjie
let value: Option<T> = ...

if (let Some(v) <- value) {
    // 有值：写标记 + 数据
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    // 序列化 v（根据 T 的类型选择方法）
    serializeValue(serializer, v)
} else {
    // 无值：只写标记
    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
}
```

> **为什么每次都要写 `RuntimeType.OBJECT`？**
>
> Option 类型在序列化时必须携带“存在性”信息，Native 端才能区分 `Some` 与 `None`。  
> `serializer.writeInt8(RuntimeType.OBJECT.ordinal)` 明确告诉解析器“接下来有一个有效值”；如果写成 `RuntimeType.UNDEFINED`，就表示这是 `Option.None`，后面不会再有任何数据字节。  
> 这一对标记是所有 Option 序列化逻辑的基础，不论值的实际类型是基础类型、枚举还是复杂对象，处理流程都完全一致。

**示例：不同类型的可选值**

```cangjie
// Option<Int32>
if (let Some(v) <- intValue) {
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeInt32(v)
} else {
    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
}

// Option<String>
if (let Some(v) <- stringValue) {
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeString(v)
} else {
    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
}

// Option<ButtonType> (枚举)
if (let Some(v) <- enumValue) {
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeInt32(v.ordinal)
} else {
    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
}

// Option<ButtonOptions> (对象)
if (let Some(v) <- objectValue) {
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    ButtonOptions_serializer.write(serializer, v)
} else {
    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
}
```

---

## 4. 复合类型序列化

### 4.1 枚举类型

**ArkTS → Cangjie 映射：**
```typescript
// ArkTS
enum ButtonType {
    Capsule = 0,
    Circle = 1,
    Normal = 2
}
```

```cangjie
// Cangjie
public enum ButtonType {
    CAPSULE  // ordinal = 0
    CIRCLE   // ordinal = 1
    NORMAL   // ordinal = 2
    
    public func ordinal(): Int32 { ... }
}
```

**序列化方法：**
```cangjie
// 枚举序列化：使用 ordinal() 方法
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeInt32(enumValue.ordinal)  // 写入枚举的序号
```

**完整示例：**
```cangjie
// ArkTS: type?: ButtonType
public func type_(value: Option<ButtonType>): This {
    this.getPeer().typeAttribute(value)
    return this
}

public func typeAttribute(value: Option<ButtonType>): Unit {
    let serializer = SerializerBase.hold()
    
    if (let Some(v) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        serializer.writeInt32(v.ordinal)  // ButtonType.CAPSULE.ordinal = 0
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    ArkUIGeneratedNativeModule._Button_type(
        this.ptr,
        serializer.asBuffer(),
        serializer.length()
    )
    serializer.release()
}
```

**注意事项：**

1. **ordinal 值必须与 ArkTS 一致**：Native 层根据 ordinal 值解析枚举
2. **不能序列化枚举名称**：只序列化 ordinal 数值
3. **版本兼容**：新增枚举值时，ordinal 值不能改变

### 4.2 联合类型（Selector）

**ArkTS → Cangjie 映射：**
```typescript
// ArkTS
type Length = string | double | Resource;
```

```cangjie
// Cangjie - Selector 类
public class Length {
    var selector: Int32  // 分支选择器
    var stringValue: Option<String>
    var doubleValue: Option<Float64>
    var resourceValue: Option<Resource>
    
    // 静态工厂方法
    public static func fromString(value: String): Length { ... }
    public static func fromDouble(value: Float64): Length { ... }
    public static func fromResource(value: Resource): Length { ... }
}
```

**序列化方法：**

联合类型使用专门的序列化器（`Length_serializer`），序列化流程：

1. 写入 `selector` 字段（表示当前是哪个分支）
2. 根据 `selector` 写入对应分支的值

**序列化器实现：**
```cangjie
// Length_serializer.cj
public class Length_serializer {
    public static func write(buffer: SerializerBase, value: Length): Unit {
        var serializer: SerializerBase = buffer
        
        // 1. 写入 selector（分支选择器）
        serializer.writeInt32(value.selector)
        
        // 2. 根据 selector 写入对应分支的值
        match (value.selector) {
            case 0 =>  // string 分支
                if (let Some(v) <- value.stringValue) {
                    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
                    serializer.writeString(v)
                } else {
                    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
                }
            
            case 1 =>  // double 分支
                if (let Some(v) <- value.doubleValue) {
                    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
                    serializer.writeFloat64(v)
                } else {
                    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
                }
            
            case 2 =>  // Resource 分支
                if (let Some(v) <- value.resourceValue) {
                    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
                    Resource_serializer.write(serializer, v)
                } else {
                    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
                }
            
            case _ =>
                throw Exception("Invalid selector value")
        }
    }
}
```

**使用示例：**
```cangjie
// ArkTS: width?: Length
public func width(value: Option<Length>): This {
    this.getPeer().widthAttribute(value)
    return this
}

public func widthAttribute(value: Option<Length>): Unit {
    let serializer = SerializerBase.hold()
    
    if (let Some(v) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        Length_serializer.write(serializer, v)  // 使用专门的序列化器
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    ArkUIGeneratedNativeModule._CommonMethod_width(
        this.ptr,
        serializer.asBuffer(),
        serializer.length()
    )
    serializer.release()
}
```

**字节流格式：**
```
[OBJECT标记] [selector值] [分支值的OBJECT/UNDEFINED标记] [分支值数据]
    1字节       4字节              1字节                    N字节
```

示例：`Length.fromDouble(100.0)` 序列化为：
```
[OBJECT] [1] [OBJECT] [100.0]
  ↑      ↑     ↑       ↑
  外层   分支  分支值  double数据
  标记   选择  标记    (8字节)
         (double)
```

### 4.3 数组与元组

#### 4.3.1 数组类型（Array<T>）

**ArkTS → Cangjie 映射：**
- `Array<T>` → `ArrayList<T>`
- `T[]` → `ArrayList<T>`

**序列化方法：**

循环序列化每个元素：

```cangjie
// 数组序列化模板
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeInt32(array.size)  // 写入数组长度

for (item in array) {
    // 序列化每个元素（根据元素类型选择方法）
    serializeItem(serializer, item)
}
```

**完整示例：**
```cangjie
// ArkTS: items?: int[]
public class Config {
    public var items: Option<ArrayList<Int32>>
}

// 序列化器
public class Config_serializer {
    public static func write(buffer: SerializerBase, value: Config): Unit {
        var serializer: SerializerBase = buffer
        
        // 序列化 items 数组
        let itemsValue = value.items
        if (let Some(arr) <- itemsValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(arr.size)  // 数组长度
            
            for (item in arr) {
                serializer.writeInt8(RuntimeType.OBJECT.ordinal)
                serializer.writeInt32(item)  // 每个 int 元素
            }
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
    }
}
```

#### 4.3.2 元组类型（Tuple）

**ArkTS → Cangjie 映射：**
- `[T1, T2]` → `(T1, T2)`
- `[int, int]` → `(Int32, Int32)`

**序列化方法：**

按顺序序列化每个元素：

```cangjie
// 元组序列化模板
serializer.writeInt8(RuntimeType.OBJECT.ordinal)

// 序列化第一个元素
serializeFirst(serializer, tuple.0)

// 序列化第二个元素
serializeSecond(serializer, tuple.1)

// ... 更多元素
```

**完整示例：**
```cangjie
// ArkTS: regularSize: [int, int]
public class GridLayoutOptions {
    public var regularSize: (Int32, Int32)  // 必选元组
}

// 序列化器
public class GridLayoutOptions_serializer {
    public static func write(buffer: SerializerBase, value: GridLayoutOptions): Unit {
        var serializer: SerializerBase = buffer
        
        // 序列化元组
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        serializer.writeInt32(value.regularSize.0)  // 第一个 int
        serializer.writeInt32(value.regularSize.1)  // 第二个 int
    }
}
```

**回调返回元组示例：**
```cangjie
// ArkTS: onGetSize?: (index: int) => [int, int]
public var onGetSize: Option<((index: Int32) -> (Int32, Int32))>

// 回调序列化（Native 层会调用回调，回调返回元组）
if (let Some(callback) <- value.onGetSize) {
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeCallback(callback)  // 序列化回调句柄
}
```

### 4.4 接口与类对象

#### 4.4.1 纯数据接口（如 ButtonOptions）

**序列化策略：逐属性序列化**

纯数据接口没有方法，只有属性，需要把所有属性值都序列化。

**示例：**
```typescript
// ArkTS
interface ButtonOptions {
    type?: ButtonType;
    stateEffect?: boolean;
    buttonStyle?: ButtonStyleMode;
}
```

```cangjie
// Cangjie 类
public class ButtonOptions {
    public var type_: Option<ButtonType>
    public var stateEffect: Option<Bool>
    public var buttonStyle: Option<ButtonStyleMode>
}

// 序列化器
public class ButtonOptions_serializer {
    public static func write(buffer: SerializerBase, value: ButtonOptions): Unit {
        var serializer: SerializerBase = buffer
        
        // 逐个序列化属性
        
        // 1. type_ 属性
        let typeValue = value.type_
        if (let Some(v) <- typeValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v.ordinal)  // 枚举用 ordinal
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // 2. stateEffect 属性
        let stateEffectValue = value.stateEffect
        if (let Some(v) <- stateEffectValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeBool(v)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // 3. buttonStyle 属性
        let buttonStyleValue = value.buttonStyle
        if (let Some(v) <- buttonStyleValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v.ordinal)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
    }
}
```

**关键点：**

1. **顺序固定**：属性序列化顺序必须与 Native 层解析顺序一致
2. **全部序列化**：即使属性为 `None`，也要写 `UNDEFINED` 标记
3. **递归序列化**：如果属性是复杂对象，递归调用其序列化器

#### 4.4.2 嵌套对象序列化

**示例：**
```typescript
// ArkTS
interface ButtonLabelStyle {
    font?: Font;  // Font 也是接口
    maxLines?: int;
}

interface Font {
    size?: Length;
    weight?: FontWeight;
}
```

```cangjie
// ButtonLabelStyle 序列化器
public class LabelStyle_serializer {
    public static func write(buffer: SerializerBase, value: LabelStyle): Unit {
        var serializer: SerializerBase = buffer
        
        // 序列化 font 属性（嵌套对象）
        let fontValue = value.font
        if (let Some(f) <- fontValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            Font_serializer.write(serializer, f)  // 递归调用 Font 序列化器
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // 序列化 maxLines 属性
        let maxLinesValue = value.maxLines
        if (let Some(v) <- maxLinesValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
    }
}

// Font 序列化器
public class Font_serializer {
    public static func write(buffer: SerializerBase, value: Font): Unit {
        var serializer: SerializerBase = buffer
        
        // 序列化 size 属性（联合类型）
        let sizeValue = value.size
        if (let Some(v) <- sizeValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            Length_serializer.write(serializer, v)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // 序列化 weight 属性
        let weightValue = value.weight
        if (let Some(v) <- weightValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v.ordinal)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
    }
}
```

---

## 5. 特殊类型序列化

### 5.1 回调函数

**ArkTS → Cangjie 映射：**
```typescript
// ArkTS
onClick?: (event?: ClickEvent) => void
```

```cangjie
// Cangjie
public var onClick: Option<((event: Option<ClickEvent>) -> Unit)>
```

**序列化方法：**

回调函数使用 `holdAndWriteCallback` 机制：

```cangjie
// 回调序列化模板
if (let Some(callback) <- callbackValue) {
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    holdAndWriteCallback(serializer, callback)  // 特殊的回调序列化
} else {
    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
}
```

**完整示例：**
```cangjie
// ArkTS: onClick?: (event?: ClickEvent) => void
public func onClick(event: Option<((event: Option<ClickEvent>) -> Unit)>): This {
    this.getPeer().onClickAttribute(event)
    return this
}

public func onClickAttribute(event: Option<((event: Option<ClickEvent>) -> Unit)>): Unit {
    let serializer = SerializerBase.hold()
    
    if (let Some(callback) <- event) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        holdAndWriteCallback(serializer, callback)  // 写入回调句柄
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    ArkUIGeneratedNativeModule._CommonMethod_onClick(
        this.ptr,
        serializer.asBuffer(),
        serializer.length()
    )
    serializer.release()
}
```

**holdAndWriteCallback 机制：**

1. **持有回调**：将 Cangjie 回调对象保存在全局表中，防止被 GC 回收
2. **写入句柄**：将回调的句柄（ID）写入序列化器
3. **Native 调用**：Native 层通过句柄调用 Cangjie 回调
4. **生命周期**：回调在组件销毁时自动释放

**注意事项：**

1. **不能直接序列化函数指针**：Cangjie 函数不能直接传递给 Native
2. **必须使用句柄机制**：通过句柄间接调用
3. **内存管理**：回调会被持有，直到组件销毁

### 5.2 ArrayBuffer 与二进制数据

**ArkTS → Cangjie 映射：**
```typescript
// ArkTS
callback?: (buffer: ArrayBuffer) => void
```

```cangjie
// Cangjie
public var callback: Option<((buffer: Array<UInt8>) -> Unit)>
```

**序列化方法：**

`ArrayBuffer` 在 Cangjie 中表示为 `Array<UInt8>`（字节数组）：

```cangjie
// ArrayBuffer 序列化模板
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeInt32(buffer.size)  // 写入字节数组长度

for (byte in buffer) {
    serializer.writeInt8(byte)  // 逐字节写入
}
```

**完整示例：**
```cangjie
// ArkTS: onMarshall?: (buffer: ArrayBuffer) => void
public class StyledString {
    public var onMarshall: Option<((buffer: Array<UInt8>) -> Unit)>
}

// 序列化器
public class StyledString_serializer {
    public static func write(buffer: SerializerBase, value: StyledString): Unit {
        var serializer: SerializerBase = buffer
        
        // 序列化 ArrayBuffer 回调
        let callbackValue = value.onMarshall
        if (let Some(callback) <- callbackValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            holdAndWriteCallback(serializer, callback)  // 回调句柄
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
    }
}
```

**ArrayBuffer 作为参数传递：**
```cangjie
// Native 调用 Cangjie 回调时传递 ArrayBuffer
// Cangjie 回调接收 Array<UInt8>
let callback: (Array<UInt8>) -> Unit = { buffer =>
    // buffer 是字节数组
    let size = buffer.size
    let firstByte = buffer[0]
    // ... 处理二进制数据
}
```

### 5.3 Promise 与异步回调

**ArkTS → Cangjie 映射：**

Promise 在 Cangjie 中转换为回调模式：

```typescript
// ArkTS
fromHtml(html: string): Promise<StyledString>
```

```cangjie
// Cangjie - 转换为回调
public static func fromHtml(
    html: String,
    onSuccess: (result: StyledString) -> Unit,
    onError: (error: String) -> Unit
): Unit
```

**序列化方法：**

Promise 方法需要序列化两个回调（成功和失败）：

```cangjie
// Promise 序列化模板
public static func fromHtml(
    html: String,
    onSuccess: (result: StyledString) -> Unit,
    onError: (error: String) -> Unit
): Unit {
    let serializer = SerializerBase.hold()
    
    // 1. 序列化 html 参数
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeString(html)
    
    // 2. 序列化成功回调
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    holdAndWriteCallbackForPromise(serializer, onSuccess)
    
    // 3. 序列化失败回调
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    holdAndWriteCallbackForPromise(serializer, onError)
    
    // 4. 调用 Native 异步方法
    ArkUIGeneratedNativeModule._StyledString_fromHtml(
        serializer.asBuffer(),
        serializer.length()
    )
    serializer.release()
}
```

**holdAndWriteCallbackForPromise：**

专门用于 Promise 回调的序列化，与普通回调的区别：

1. **一次性回调**：Promise 回调只会被调用一次
2. **自动释放**：回调执行后自动从全局表中移除
3. **错误处理**：支持成功和失败两个回调

**使用示例：**
```cangjie
// 调用异步方法
StyledString.fromHtml(
    "<b>Hello</b>",
    onSuccess: { result =>
        // 成功回调
        console.log("Got result: ${result}")
    },
    onError: { error =>
        // 失败回调
        console.log("Error: ${error}")
    }
)
```

---

## 6. 两种序列化策略

### 6.1 值序列化（纯数据 Interface）

**适用场景：**

纯数据接口，只有属性，没有方法，不需要调用 Native 层。

**识别特征：**

1. 只有属性定义，没有方法
2. 不继承 `MaterializedBase`
3. 没有 `peer` 指针
4. 命名通常是 `XxxOptions`、`XxxStyle`、`Font` 等

**序列化策略：逐属性序列化**

把对象的所有属性值都序列化到字节流中。

**示例：**
```typescript
// ArkTS
interface ButtonOptions {
    type?: ButtonType;
    stateEffect?: boolean;
}
```

```cangjie
// Cangjie 类
public class ButtonOptions {
    public var type_: Option<ButtonType>
    public var stateEffect: Option<Bool>
}

// 序列化器 - 值序列化
public class ButtonOptions_serializer {
    public static func write(buffer: SerializerBase, value: ButtonOptions): Unit {
        var serializer: SerializerBase = buffer
        
        // 逐个序列化属性值
        
        // 序列化 type_ 属性
        if (let Some(v) <- value.type_) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v.ordinal)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // 序列化 stateEffect 属性
        if (let Some(v) <- value.stateEffect) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeBool(v)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
    }
}
```

**字节流格式：**
```
[type_的标记] [type_的值] [stateEffect的标记] [stateEffect的值]
```

**特点：**

- 完整传递数据：Native 层获得所有属性值
- 无状态：不依赖 Native 对象
- 数据量大：所有属性都要序列化

### 6.2 指针序列化（有方法的 Class）

**适用场景：**

有方法的类，需要调用 Native 层方法，持有 Native 对象。这类对象与 Component/Peer 架构不同，它们**自身就是 Peer 的持有者**，直接封装 Native 对象。

**识别特征：**

1. 包含方法定义
2. 继承 `MaterializedBase`
3. 有 `peer` 指针（指向 Native 对象）
4. 命名通常是 `Scroller`、`XxxController` 等

**架构差异说明：**

与 Component/Peer 双层架构不同，这类工具类采用**单层架构**：

```mermaid
graph TB
    subgraph "Component/Peer 架构（UI 组件）"
        A[ArkButtonComponent<br/>Component 层（用户 API）<br/>peer: Peer]
        B[ArkButtonPeer<br/>Peer 层（持有 ptr）<br/>ptr: UIntNative]
        A -->|getPeer| B
    end
    
    subgraph "MaterializedBase 架构（工具类）"
        C[Scroller<br/>单层：既是 API 也持有 peer<br/>peer: Finalizable<br/>内含 ptr<br/>直接持有 Native 对象]
    end
```

**为什么采用不同架构？**

1. **UI 组件**（Button、Text）：
   - 需要链式调用（`.width().height().onClick()`）
   - 需要继承通用方法（CommonMethod）
   - 使用 Component/Peer 分离，Component 负责 API，Peer 负责序列化

2. **工具类**（Scroller、Controller）：
   - 不需要链式调用
   - 不需要继承通用方法
   - 直接持有 Native 对象，方法直接序列化并调用 Native

**序列化策略：只序列化指针**

只把 Native 对象的指针（peer.ptr）序列化，不序列化属性值。

**示例：**
```typescript
// ArkTS
declare class Scroller {
    constructor();
    scrollTo(options: ScrollOptions): void;
    scrollEdge(value: Edge): void;
}
```

```cangjie
// Cangjie 类
public open class Scroller <: MaterializedBase {
    var peer: Option<Finalizable> = Option.None  // Native 对象指针
    
    public init() {
        // 创建 Native 对象
        let peerAny = ArkUIGeneratedNativeModule._Scroller_constructor()
        this.peer = Option.Some(Finalizable(peerAny, { it =>
            ArkUIGeneratedNativeModule._Scroller_destructor(it)
        }))
    }
    
    public func scrollTo(options: ScrollOptions): Unit {
        // 方法调用时序列化参数
        let serializer = SerializerBase.hold()
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        ScrollOptions_serializer.write(serializer, options)
        
        if (let Some(peer) <- this.peer) {
            ArkUIGeneratedNativeModule._Scroller_scrollTo(
                peer.ptr,  // 使用 peer 指针
                serializer.asBuffer(),
                serializer.length()
            )
        }
        serializer.release()
    }
}

// 序列化器 - 指针序列化
public class Scroller_serializer {
    public static func write(buffer: SerializerBase, value: Scroller): Unit {
        var serializer: SerializerBase = buffer
        
        // 只序列化指针，不序列化属性
        serializer.writePointer(MaterializedBase.toPeerPtr(value))
    }
}
```

**字节流格式：**
```
[指针值]
8字节（64位系统）
```

**特点：**

- 数据量小：只传递指针
- 高效：Native 层直接使用现有对象
- 有状态：依赖 Native 对象的生命周期

### 6.3 策略选择判断

**决策流程：**

```mermaid
flowchart TD
    Start[这个类型需要序列化吗?] --> CheckMethod{是否有方法?}
    
    CheckMethod -->|有方法| PointerSerialization[指针序列化]
    PointerSerialization --> P1[继承 MaterializedBase]
    PointerSerialization --> P2[有 peer 指针]
    PointerSerialization --> P3[序列化器只写 writePointer]
    
    CheckMethod -->|无方法| ValueSerialization[值序列化]
    ValueSerialization --> V1[不继承任何基类]
    ValueSerialization --> V2[无 peer 指针]
    ValueSerialization --> V3[序列化器逐个写属性]
```

**对比表：**

| 特性 | 值序列化 | 指针序列化 |
|------|---------|-----------|
| **适用类型** | 纯数据 Interface | 有方法的 Class |
| **示例** | `ButtonOptions`, `Font` | `Scroller`, `SearchController` |
| **继承** | 无继承 | `<: MaterializedBase` |
| **peer 指针** | 无 | 有 |
| **序列化内容** | 所有属性值 | 只有指针 |
| **序列化方法** | 逐属性 `writeXxx()` | `writePointer()` |
| **字节流大小** | 较大（所有属性） | 很小（8字节） |
| **Native 层** | 重建对象 | 使用现有对象 |
| **生命周期** | 无状态 | 有状态（依赖 peer） |

**示例对比：**

```cangjie
// 值序列化示例
ButtonOptions_serializer.write(serializer, options)
// → 写入: [type标记][type值][stateEffect标记][stateEffect值]...
// → 字节数: 10-50 字节（取决于属性数量）

// 指针序列化示例
Scroller_serializer.write(serializer, scroller)
// → 写入: [指针值]
// → 字节数: 8 字节（固定）
```

---

## 7. 完整示例

### 7.1 ButtonOptions 序列化（值序列化）

**ArkTS 定义：**
```typescript
// button.d.ts
interface ButtonOptions {
    type?: ButtonType;
    stateEffect?: boolean;
    buttonStyle?: ButtonStyleMode;
    controlSize?: ControlSize;
    role?: ButtonRole;
}

enum ButtonType {
    Capsule = 0,
    Circle = 1,
    Normal = 2
}
```

**Cangjie 类定义：**
```cangjie
// ArkButtonOptions.cj
package idlize.commonPara

import std.collection.*
import Interop.*
import KoalaRuntime.*

public class ButtonOptions {
    public var type_: Option<ButtonType>
    public var stateEffect: Option<Bool>
    public var buttonStyle: Option<ButtonStyleMode>
    public var controlSize: Option<ControlSize>
    public var role: Option<ButtonRole>
    
    public init(
        type_: Option<ButtonType>,
        stateEffect: Option<Bool>,
        buttonStyle: Option<ButtonStyleMode>,
        controlSize: Option<ControlSize>,
        role: Option<ButtonRole>
    ) {
        this.type_ = type_
        this.stateEffect = stateEffect
        this.buttonStyle = buttonStyle
        this.controlSize = controlSize
        this.role = role
    }
}
```

**序列化器实现：**
```cangjie
// ArkButtonOptions_serializer.cj
package idlize.commonPara

import std.collection.*
import Interop.*
import KoalaRuntime.*

public class ButtonOptions_serializer {
    public static func write(buffer: SerializerBase, value: ButtonOptions): Unit {
        var serializer: SerializerBase = buffer
        
        // 1. 序列化 type_ 属性（枚举）
        let typeValue = value.type_
        if (let Some(v) <- typeValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v.ordinal)  // ButtonType 枚举的 ordinal
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // 2. 序列化 stateEffect 属性（布尔）
        let stateEffectValue = value.stateEffect
        if (let Some(v) <- stateEffectValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeBool(v)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // 3. 序列化 buttonStyle 属性（枚举）
        let buttonStyleValue = value.buttonStyle
        if (let Some(v) <- buttonStyleValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v.ordinal)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // 4. 序列化 controlSize 属性（枚举）
        let controlSizeValue = value.controlSize
        if (let Some(v) <- controlSizeValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v.ordinal)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // 5. 序列化 role 属性（枚举）
        let roleValue = value.role
        if (let Some(v) <- roleValue) {
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v.ordinal)
        } else {
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
    }
}
```

**使用示例：**
```cangjie
// 创建 ButtonOptions 对象
let options = ButtonOptions(
    type_: Option.Some(ButtonType.CAPSULE),
    stateEffect: Option.Some(true),
    buttonStyle: Option.None,
    controlSize: Option.None,
    role: Option.None
)

// 序列化
let serializer = SerializerBase.hold()
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
ButtonOptions_serializer.write(serializer, options)

// 传递给 Native
NativeModule.setButtonOptions(serializer.asBuffer(), serializer.length())
serializer.release()
```

**字节流格式：**
```
[OBJECT] [0] [OBJECT] [true] [UNDEFINED] [UNDEFINED] [UNDEFINED]
   ↑     ↑      ↑       ↑         ↑           ↑           ↑
  外层  type_  state   state    button     control      role
  标记  =CAPSULE Effect  Effect   Style       Size
        (ordinal=0) 标记   =true    无值        无值        无值
```

### 7.2 Scroller 序列化（指针序列化）

**ArkTS 定义：**
```typescript
// scroll.d.ts
declare class Scroller {
    constructor();
    scrollTo(options: ScrollOptions): void;
    scrollEdge(value: Edge): void;
    currentOffset(): CurrentOffsetResult;
}

interface ScrollOptions {
    xOffset?: double;
    yOffset?: double;
}
```

**Cangjie 类定义：**
```cangjie
// ArkScroller.cj
package idlize.commonPara

import std.collection.*
import Interop.*
import KoalaRuntime.*

public open class Scroller <: MaterializedBase {
    var peer: Option<Finalizable> = Option.None
    
    // 构造函数：创建 Native 对象
    public init() {
        let peerAny = ArkUIGeneratedNativeModule._Scroller_constructor()
        this.peer = Option.Some(Finalizable(peerAny, { it =>
            ArkUIGeneratedNativeModule._Scroller_destructor(it)
        }))
    }
    
    // 公开方法
    public func scrollTo(options: ScrollOptions): Unit {
        this.scrollTo_serialize(options)
    }
    
    public func scrollEdge(value: Edge): Unit {
        this.scrollEdge_serialize(value)
    }
    
    // 私有序列化方法
    private func scrollTo_serialize(options: ScrollOptions): Unit {
        let serializer = SerializerBase.hold()
        
        // 序列化参数
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        ScrollOptions_serializer.write(serializer, options)
        
        // 调用 Native 方法（使用 peer 指针）
        if (let Some(peer) <- this.peer) {
            ArkUIGeneratedNativeModule._Scroller_scrollTo(
                peer.ptr,
                serializer.asBuffer(),
                serializer.length()
            )
        }
        serializer.release()
    }
    
    private func scrollEdge_serialize(value: Edge): Unit {
        let serializer = SerializerBase.hold()
        
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        serializer.writeInt32(value.ordinal)
        
        if (let Some(peer) <- this.peer) {
            ArkUIGeneratedNativeModule._Scroller_scrollEdge(
                peer.ptr,
                serializer.asBuffer(),
                serializer.length()
            )
        }
        serializer.release()
    }
}
```

**序列化器实现：**
```cangjie
// ArkScroller_serializer.cj
package idlize.commonPara

import std.collection.*
import Interop.*
import KoalaRuntime.*

public class Scroller_serializer {
    public static func write(buffer: SerializerBase, value: Scroller): Unit {
        var serializer: SerializerBase = buffer
        
        // 只序列化指针，不序列化属性
        serializer.writePointer(MaterializedBase.toPeerPtr(value))
    }
}
```

**使用示例：**
```cangjie
// 创建 Scroller 对象
let scroller = Scroller()  // 创建 Native 对象

// 调用方法
scroller.scrollTo(ScrollOptions(
    xOffset: Option.Some(100.0),
    yOffset: Option.Some(200.0)
))

// 如果 Scroller 作为参数传递
let serializer = SerializerBase.hold()
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
Scroller_serializer.write(serializer, scroller)  // 只写指针

// 传递给 Native
NativeModule.setScroller(serializer.asBuffer(), serializer.length())
serializer.release()
```

**字节流格式：**
```
[指针值: 0x7fff12345678]
        8字节
```

### 7.3 Length 序列化（Selector）

**ArkTS 定义：**
```typescript
// units.d.ts
type Length = string | double | Resource;
```

**Cangjie 类定义：**
```cangjie
// Length.cj
package idlize.commonPara

import std.collection.*
import Interop.*
import KoalaRuntime.*

public class Length {
    var selector: Int32  // 分支选择器: 0=string, 1=double, 2=Resource
    var stringValue: Option<String>
    var doubleValue: Option<Float64>
    var resourceValue: Option<Resource>
    
    // 静态工厂方法
    public static func fromString(value: String): Length {
        return Length(
            selector: 0,
            stringValue: Option.Some(value),
            doubleValue: Option.None,
            resourceValue: Option.None
        )
    }
    
    public static func fromDouble(value: Float64): Length {
        return Length(
            selector: 1,
            stringValue: Option.None,
            doubleValue: Option.Some(value),
            resourceValue: Option.None
        )
    }
    
    public static func fromResource(value: Resource): Length {
        return Length(
            selector: 2,
            stringValue: Option.None,
            doubleValue: Option.None,
            resourceValue: Option.Some(value)
        )
    }
}
```

**序列化器实现：**
```cangjie
// Length_serializer.cj
package idlize.commonPara

import std.collection.*
import Interop.*
import KoalaRuntime.*

public class Length_serializer {
    public static func write(buffer: SerializerBase, value: Length): Unit {
        var serializer: SerializerBase = buffer
        
        // 1. 写入 selector（分支选择器）
        serializer.writeInt32(value.selector)
        
        // 2. 根据 selector 写入对应分支的值
        match (value.selector) {
            case 0 =>  // string 分支
                if (let Some(v) <- value.stringValue) {
                    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
                    serializer.writeString(v)
                } else {
                    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
                }
            
            case 1 =>  // double 分支
                if (let Some(v) <- value.doubleValue) {
                    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
                    serializer.writeFloat64(v)
                } else {
                    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
                }
            
            case 2 =>  // Resource 分支
                if (let Some(v) <- value.resourceValue) {
                    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
                    Resource_serializer.write(serializer, v)
                } else {
                    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
                }
            
            case _ =>
                throw Exception("Invalid Length selector: ${value.selector}")
        }
    }
}
```

**使用示例：**
```cangjie
// 创建不同分支的 Length
let lengthString = Length.fromString("100vp")
let lengthDouble = Length.fromDouble(100.0)
let lengthResource = Length.fromResource(Resource.fromId(123))

// 序列化 string 分支
let serializer1 = SerializerBase.hold()
serializer1.writeInt8(RuntimeType.OBJECT.ordinal)
Length_serializer.write(serializer1, lengthString)
// 字节流: [OBJECT] [0] [OBJECT] ["100vp"]
serializer1.release()

// 序列化 double 分支
let serializer2 = SerializerBase.hold()
serializer2.writeInt8(RuntimeType.OBJECT.ordinal)
Length_serializer.write(serializer2, lengthDouble)
// 字节流: [OBJECT] [1] [OBJECT] [100.0]
serializer2.release()

// 序列化 Resource 分支
let serializer3 = SerializerBase.hold()
serializer3.writeInt8(RuntimeType.OBJECT.ordinal)
Length_serializer.write(serializer3, lengthResource)
// 字节流: [OBJECT] [2] [OBJECT] [Resource数据...]
serializer3.release()
```

**字节流格式：**
```
// string 分支: Length.fromString("100vp")
[OBJECT] [0] [OBJECT] ["100vp"]
   ↑     ↑      ↑        ↑
  外层  selector 分支值  string数据
  标记  =0(string) 标记

// double 分支: Length.fromDouble(100.0)
[OBJECT] [1] [OBJECT] [100.0]
   ↑     ↑      ↑       ↑
  外层  selector 分支值 double数据
  标记  =1(double) 标记  (8字节)

// Resource 分支: Length.fromResource(...)
[OBJECT] [2] [OBJECT] [Resource的序列化数据...]
   ↑     ↑      ↑              ↑
  外层  selector 分支值      Resource对象
  标记  =2(Resource) 标记    的属性序列化
```

### 7.4 onClick 序列化（回调）

**ArkTS 定义：**
```typescript
// common.d.ts
onClick?: (event?: ClickEvent) => void

interface ClickEvent {
    x: double;
    y: double;
    timestamp: long;
}
```

**Cangjie 类型定义：**
```cangjie
// 回调类型
public type OnClickCallback = (event: Option<ClickEvent>) -> Unit

// ClickEvent 类
public class ClickEvent {
    public var x: Float64
    public var y: Float64
    public var timestamp: Int64
}
```

**回调序列化的特殊处理：**

> **说明**：回调类型的序列化与普通属性不同。由于 `holdAndWriteCallback` 需要在 Cangjie 侧保存回调引用（防止 GC 回收），这个操作必须在 Component 层完成，然后将序列化后的 buffer 传递给 Peer 层。这是回调的特殊处理方式。

**Component 层方法（回调特殊处理）：**
```cangjie
// ArkCommonMethodComponent.cj
public func onClick(event: Option<OnClickCallback>): This {
    let serializer = SerializerBase.hold()
    
    if (let Some(callback) <- event) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        holdAndWriteCallback(serializer, callback)  // 必须在 Component 层：保存回调到全局表
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    // 将已序列化的 buffer 传递给 Peer
    this.getPeer().onClickAttribute(serializer.asBuffer(), serializer.length())
    serializer.release()
    return this
}
```

**Peer 层方法（仅传递 buffer）：**
```cangjie
// ArkCommonMethodPeer.cj
public func onClickAttribute(buffer: Array<UInt8>, length: Int32): Unit {
    // Peer 层只负责调用 Native，不执行序列化
    ArkUIGeneratedNativeModule._CommonMethod_onClick(
        this.ptr,
        buffer,
        length
    )
}
```

**为什么回调需要特殊处理？**

1. **GC 保护**：`holdAndWriteCallback` 将回调保存到全局表，防止被垃圾回收
2. **句柄机制**：回调不能直接传递函数指针，需要通过句柄间接调用
3. **生命周期**：回调的生命周期由框架管理，而非序列化器

**使用示例：**
```cangjie
// 设置 onClick 回调
ArkButton(
    style: Option.Some({ attributes =>
        attributes.onClick(Option.Some({ event =>
            // 回调函数体
            if (let Some(e) <- event) {
                console.log("Clicked at (${e.x}, ${e.y})")
            }
        }))
    }),
    content_: Option.None
)
```

**回调执行流程：**

1. **序列化阶段**：
   - Cangjie 调用 `onClick(callback)`
   - `holdAndWriteCallback` 将回调保存到全局表
   - 写入回调句柄到序列化器
   - 传递给 Native 层

2. **Native 存储**：
   - Native 层保存回调句柄
   - 等待用户点击事件

3. **回调触发**：
   - 用户点击组件
   - Native 层创建 `ClickEvent` 对象
   - 通过句柄调用 Cangjie 回调
   - 传递 `ClickEvent` 参数

4. **回调执行**：
   - Cangjie 回调函数执行
   - 处理点击事件

**字节流格式：**
```
[OBJECT] [回调句柄ID]
   ↑          ↑
  标记    句柄值(Int64)
```

---

## 8. 性能与调试

### 8.1 序列化性能优化

**1. 减少序列化次数**

避免重复序列化相同的数据：

```cangjie
// 不推荐：每次都序列化
public func setStyle(style: ButtonStyle): This {
    this.fontSize(style.fontSize)      // 序列化1次
    this.fontColor(style.fontColor)    // 序列化1次
    this.fontWeight(style.fontWeight)  // 序列化1次
    return this
}

// 推荐：批量序列化
public func setStyle(style: ButtonStyle): This {
    let serializer = SerializerBase.hold()
    
    // 一次性序列化所有属性
    ButtonStyle_serializer.write(serializer, style)
    
    this.getPeer().setStyleAttribute(serializer.asBuffer(), serializer.length())
    serializer.release()
    return this
}
```

**2. 复用序列化器**

使用 `SerializerBase.hold()` 和 `release()` 管理序列化器生命周期：

```cangjie
// 正确的使用方式
let serializer = SerializerBase.hold()  // 获取序列化器
try {
    // 序列化操作
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeInt32(value)
    
    // 调用 Native
    NativeModule.someMethod(serializer.asBuffer(), serializer.length())
} finally {
    serializer.release()  // 确保释放
}
```

**3. 避免不必要的 Option 检查**

对于必选参数，直接序列化，不需要 Option 包装：

```cangjie
// 不必要的 Option
public func setSize(width: Option<Float64>, height: Option<Float64>): Unit {
    if (let Some(w) <- width) {
        // ...
    }
}

// 必选参数直接使用
public func setSize(width: Float64, height: Float64): Unit {
    let serializer = SerializerBase.hold()
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeFloat64(width)
    serializer.writeFloat64(height)
    // ...
    serializer.release()
}
```

**4. 批量序列化数组**

对于大数组，考虑使用批量写入方法：

```cangjie
// 数组序列化优化
public func writeIntArray(serializer: SerializerBase, array: ArrayList<Int32>): Unit {
    serializer.writeInt32(array.size)
    
    // 批量写入（如果 API 支持）
    for (item in array) {
        serializer.writeInt32(item)
    }
}
```

### 8.2 常见序列化错误

**错误 1：忘记写 RuntimeType 标记**

```cangjie
// 错误：缺少类型标记
serializer.writeInt32(value)

// 正确：先写标记
serializer.writeInt8(RuntimeType.OBJECT.ordinal)
serializer.writeInt32(value)
```

**错误 2：Option 处理不当**

```cangjie
// 错误：直接使用 Option 值
let value: Option<Int32> = Option.Some(42)
serializer.writeInt32(value)  // 编译错误！

// 正确：先解包 Option
if (let Some(v) <- value) {
    serializer.writeInt8(RuntimeType.OBJECT.ordinal)
    serializer.writeInt32(v)
} else {
    serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
}
```

**错误 3：枚举序列化错误**

```cangjie
// 错误：直接写枚举对象
serializer.writeInt32(ButtonType.CAPSULE)  // 类型错误！

// 正确：使用 ordinal
serializer.writeInt32(ButtonType.CAPSULE.ordinal)
```

**错误 4：忘记释放序列化器**

```cangjie
// 错误：忘记 release
let serializer = SerializerBase.hold()
serializer.writeInt32(value)
NativeModule.someMethod(serializer.asBuffer(), serializer.length())
// 内存泄漏！

// 正确：使用 try-finally
let serializer = SerializerBase.hold()
try {
    serializer.writeInt32(value)
    NativeModule.someMethod(serializer.asBuffer(), serializer.length())
} finally {
    serializer.release()
}
```

**错误 5：序列化顺序错误**

```cangjie
// 错误：属性顺序与 Native 层不一致
public class Options_serializer {
    public static func write(buffer: SerializerBase, value: Options): Unit {
        // 错误的顺序
        writeProperty2(buffer, value.property2)
        writeProperty1(buffer, value.property1)  // 顺序反了！
    }
}

// 正确：按照定义顺序序列化
public class Options_serializer {
    public static func write(buffer: SerializerBase, value: Options): Unit {
        // 正确的顺序
        writeProperty1(buffer, value.property1)
        writeProperty2(buffer, value.property2)
    }
}
```

### 8.3 调试技巧

**1. 打印序列化字节流**

```cangjie
public func debugSerialize(value: ButtonOptions): Unit {
    let serializer = SerializerBase.hold()
    
    ButtonOptions_serializer.write(serializer, value)
    
    let buffer = serializer.asBuffer()
    let length = serializer.length()
    
    // 打印字节流
    console.log("Serialized ${length} bytes:")
    for (i in 0..length) {
        console.log("  [${i}] = ${buffer[i]}")
    }
    
    serializer.release()
}
```

**2. 添加序列化日志**

```cangjie
public class ButtonOptions_serializer {
    public static func write(buffer: SerializerBase, value: ButtonOptions): Unit {
        var serializer: SerializerBase = buffer
        
        console.log("Serializing ButtonOptions:")
        
        // type_ 属性
        if (let Some(v) <- value.type_) {
            console.log("  type_: ${v.ordinal}")
            serializer.writeInt8(RuntimeType.OBJECT.ordinal)
            serializer.writeInt32(v.ordinal)
        } else {
            console.log("  type_: undefined")
            serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        
        // ... 其他属性
    }
}
```

**3. 验证序列化结果**

```cangjie
// 创建测试用例
public func testButtonOptionsSerialization(): Unit {
    let options = ButtonOptions(
        type_: Option.Some(ButtonType.CAPSULE),
        stateEffect: Option.Some(true),
        buttonStyle: Option.None,
        controlSize: Option.None,
        role: Option.None
    )
    
    let serializer = SerializerBase.hold()
    ButtonOptions_serializer.write(serializer, options)
    
    let buffer = serializer.asBuffer()
    let length = serializer.length()
    
    // 验证字节流
    assert(length > 0, "Buffer should not be empty")
    assert(buffer[0] == RuntimeType.OBJECT.ordinal, "First byte should be OBJECT")
    
    console.log("Serialization test passed")
    
    serializer.release()
}
```

**4. 使用断言检查**

```cangjie
public class Length_serializer {
    public static func write(buffer: SerializerBase, value: Length): Unit {
        var serializer: SerializerBase = buffer
        
        // 断言：selector 必须在有效范围内
        assert(value.selector >= 0 && value.selector <= 2, 
               "Invalid selector: ${value.selector}")
        
        serializer.writeInt32(value.selector)
        
        match (value.selector) {
            case 0 =>
                // 断言：string 分支必须有值
                assert(value.stringValue.isSome(), "String value must be Some")
                // ...
            // ...
        }
    }
}
```

**5. 对比 Native 层解析**

在 Native 层添加日志，对比序列化和反序列化结果：

```cpp
// Native C++ 代码
void parseButtonOptions(const uint8_t* buffer, size_t length) {
    size_t offset = 0;
    
    // 解析 type_
    uint8_t typeMarker = buffer[offset++];
    LOG("type_ marker: %d", typeMarker);
    
    if (typeMarker == RuntimeType::OBJECT) {
        int32_t typeValue = *(int32_t*)(buffer + offset);
        offset += 4;
        LOG("type_ value: %d", typeValue);
    }
    
    // ... 解析其他属性
}
```

---

## 附录

### A. RuntimeType 枚举完整列表

```cangjie
public enum RuntimeType {
    UNDEFINED    // 0: undefined 值
    OBJECT       // 1: 有效对象/值
    // ... 其他类型标记（根据实际实现）
    
    public func ordinal(): Int8 { ... }
}
```

**使用场景：**

| RuntimeType | 使用场景 | 说明 |
|------------|---------|------|
| `UNDEFINED` | Option.None | 表示值不存在 |
| `OBJECT` | Option.Some | 表示有效值 |

### B. SerializerBase API 参考

**基础类型写入：**

```cangjie
class SerializerBase {
    // 整数类型
    func writeInt8(value: Int8): Unit
    func writeInt16(value: Int16): Unit
    func writeInt32(value: Int32): Unit
    func writeInt64(value: Int64): Unit
    
    // 无符号整数
    func writeUInt8(value: UInt8): Unit
    func writeUInt16(value: UInt16): Unit
    func writeUInt32(value: UInt32): Unit
    func writeUInt64(value: UInt64): Unit
    
    // 浮点类型
    func writeFloat32(value: Float32): Unit
    func writeFloat64(value: Float64): Unit
    
    // 字符串和布尔
    func writeString(value: String): Unit
    func writeBool(value: Bool): Unit
    
    // 指针和句柄
    func writePointer(ptr: UIntNative): Unit
    func writeCallback(callback: Any): Unit
    
    // 缓冲区操作
    func asBuffer(): Array<UInt8>
    func length(): Int32
    func clear(): Unit
    
    // 生命周期管理
    static func hold(): SerializerBase
    func release(): Unit
}
```

**特殊函数：**

```cangjie
// 回调序列化
func holdAndWriteCallback(serializer: SerializerBase, callback: Any): Unit

// Promise 回调序列化
func holdAndWriteCallbackForPromise(serializer: SerializerBase, callback: Any): Unit

// MaterializedBase 指针转换
class MaterializedBase {
    static func toPeerPtr(obj: MaterializedBase): UIntNative
}
```

### C. FAQ

**Q1: 序列化器何时生成？**

A: 序列化器在代码生成阶段自动生成，每个需要序列化的类型都会生成对应的 `Xxx_serializer` 类。

**Q2: 为什么枚举要用 ordinal 而不是名称？**

A: 因为：
1. **性能**：ordinal 是整数，序列化和传输更高效
2. **兼容性**：Native 层使用整数枚举
3. **大小**：整数占用空间小（4字节 vs 字符串）

**Q3: Option.None 为什么只写标记不写数据？**

A: 因为 `None` 表示值不存在，不需要传递任何数据。Native 层看到 `UNDEFINED` 标记就知道这是一个空值。

**Q4: 为什么有方法的类只序列化指针？**

A: 因为：
1. **效率**：指针只有8字节，属性可能有很多
2. **一致性**：Native 层已经有这个对象，不需要重建
3. **状态同步**：Native 对象的状态已经是最新的

**Q5: 回调函数如何序列化？**

A: 使用 `holdAndWriteCallback` 机制：
1. 将回调保存到全局表（防止 GC）
2. 生成唯一句柄（ID）
3. 序列化句柄而非函数指针
4. Native 层通过句柄调用回调

**Q6: 如何调试序列化问题？**

A: 使用以下方法：
1. 打印字节流内容
2. 添加序列化日志
3. 使用断言检查
4. 对比 Native 层解析结果
5. 编写单元测试

**Q7: 序列化顺序重要吗？**

A: **非常重要**！序列化顺序必须与 Native 层解析顺序完全一致，否则会导致数据错乱。

**Q8: 可以跳过某些属性不序列化吗？**

A: 不可以。对于纯数据类，所有属性都必须序列化（包括 `None` 值），以保持与 Native 层的结构一致。

**Q9: 联合类型的 selector 值是如何确定的？**

A: selector 值按照类型定义的顺序分配：
```typescript
type Length = string | double | Resource;
//            ↑(0)    ↑(1)     ↑(2)
```

**Q10: 如何处理循环引用？**

A: 当前实现不支持循环引用。如果需要，应该：
1. 使用指针序列化（有方法的类）
2. 重新设计数据结构，避免循环引用

**Q11: Component 层和 Peer 层的职责边界是什么？**

A: 严格的职责分离：
- **Component 层**：
  - 提供用户友好的 API（链式调用、类型安全）
  - 不持有 Native 指针
  - 不执行序列化
  - 只负责调用 Peer 方法：`this.getPeer().xxxAttribute(value)`
- **Peer 层**：
  - 持有 Native 对象指针（`this.ptr`）
  - 执行参数序列化
  - 调用 Native 方法
  - 不关心 API 设计

**Q12: 为什么 Peer 方法可以直接用 `this.ptr`？**

A: 因为 Peer 类继承自 `PeerNode` 基类：
```cangjie
public open class PeerNode {
    public var ptr: UIntNative  // Native 对象指针
}

public class ArkTextPeer <: PeerNode {
    // 继承了 ptr，可以直接使用 this.ptr
}
```

**Q13: Scroller 为什么不用 Component/Peer 分离？**

A: 因为 Scroller 是工具类，不是 UI 组件：
- 不需要链式调用
- 不需要继承 CommonMethod
- 直接持有 Native 对象更简单高效
- 采用 `MaterializedBase` + `peer: Finalizable` 的单层架构

**Q14: 如何判断应该用哪种架构？**

A: 判断标准：
- **Component/Peer 双层**：UI 组件（Button、Text、Image）
  - 需要链式调用
  - 需要继承通用方法
  - 示例：`Button().width(100).onClick(...)`
- **MaterializedBase 单层**：工具类/控制器（Scroller、Controller）
  - 独立的方法调用
  - 不需要链式
  - 示例：`scroller.scrollTo(...)`

---

**文档状态**: 完整版  
**版本**: v2.0  
**最后更新**: 2025-11-27

