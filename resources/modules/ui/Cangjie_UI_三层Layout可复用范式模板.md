# Cangjie UI 三层 Layout 可复用范式模板

> 本文档提供 Cangjie UI 组件开发的三层架构可复用范式模板，基于 `ArkColumn` 组件的实际实现总结。这些范式可以推广到所有 UI 组件的开发中。

**基于**: Cangjie/KoalaRuntime 实现  
**参考实现**: `component/ArkColumn.cj`, `peernode/ArkColumnPeer.cj`, `commonpara/ClickEventInternal.cj`

---

## 目录

1. [范式概述](#范式概述)
2. [第一层：Component 层范式模板](#第一层component-层范式模板)
3. [第二层：Peer 层范式模板](#第二层peer-层范式模板)
4. [第三层：CommonPara 层范式模板](#第三层commonpara-层范式模板)
5. [范式应用指南](#范式应用指南)
6. [完整模板示例](#完整模板示例)

---

## 范式概述

Cangjie UI 组件开发遵循**固定的三层架构范式**，每层都有明确的职责和实现模式：

```
Component 层 (用户 API)
    ↓ 委托调用
Peer 层 (序列化桥接)
    ↓ 原生调用
CommonPara 层 (类型定义)
```

**核心原则**：
- **关注点分离**：每层只负责自己的职责
- **类型安全**：使用 Option 和类型转换保证安全
- **增量更新**：使用 @Memo 和 remember 实现记忆化
- **统一模式**：所有组件遵循相同的实现模式

---

## 第一层：Component 层范式模板

### 模板结构

```cangjie
// ========== 组件类定义 ==========
public open class [ComponentName]Component <: ArkCommonMethodComponent {
    // 1. getPeer() 方法：获取对应的 Peer 实例
    public override func getPeer(): [ComponentName]Peer {
        return (this.peer.getOrThrow() as [ComponentName]Peer).getOrThrow()
    }
    
    // 2. 属性设置方法：委托给 Peer 层，支持链式调用
    public func [attributeName](value: [ValueType]): This {
        this.getPeer().[attributeName]Attribute(Some(value))
        return this
    }
    
    // 3. 可选属性设置方法（如果属性是可选的）
    public func [attributeName](value!: Option<[ValueType]> = Option.None): This {
        this.getPeer().[attributeName]Attribute(value)
        return this
    }
    
    // 4. 属性应用完成回调
    protected open func applyAttributesFinish(): Unit {
        super.applyAttributesFinish()
    }
}

// ========== 工厂函数定义 ==========
@Memo
public func [ComponentName](
    style: Option<([ComponentName]Component) -> Unit>,
    content_: Option<() -> Unit>
): Unit {
    // 1. 使用 remember 创建组件实例（记忆化）
    let receiver = remember<[ComponentName]Component>({ => 
        [ComponentName]Component()
    })
    
    // 2. 使用 NodeAttach 挂载节点
    NodeAttach<[ComponentName]Peer>(
        // create lambda: 创建 Peer 节点
        { => [ComponentName]Peer.create(receiver) },
        // update lambda: 更新组件属性和内容
        { => 
            style?(receiver)              // 应用样式回调
            content_?()                    // 应用内容回调
            receiver.applyAttributesFinish()  // 完成属性应用
        },
        Options.None
    )
}
```

### 范式规律

#### 1. 组件类命名规范
- 类名：`[ComponentName]Component`
- Peer 类型：`[ComponentName]Peer`
- 工厂函数：`[ComponentName]`

#### 2. getPeer() 方法范式
```cangjie
public override func getPeer(): [ComponentName]Peer {
    return (this.peer.getOrThrow() as [ComponentName]Peer).getOrThrow()
}
```
**要点**：
- 使用 `getOrThrow()` 获取 peer
- 使用 `as` 进行类型转换
- 再次 `getOrThrow()` 确保转换成功

#### 3. 属性方法范式

**必需属性**（值类型）：
```cangjie
public func [attributeName](value: [ValueType]): This {
    this.getPeer().[attributeName]Attribute(Some(value))
    return this
}
```

**可选属性**（Option 类型）：
```cangjie
public func [attributeName](value!: Option<[ValueType]> = Option.None): This {
    this.getPeer().[attributeName]Attribute(value)
    return this
}
```

**要点**：
- 所有方法返回 `This` 支持链式调用
- 委托给 Peer 层的 `*Attribute()` 方法
- 值类型用 `Some(value)` 包装，Option 类型直接传递

#### 4. 工厂函数范式

**函数签名**：
```cangjie
@Memo
public func [ComponentName](
    style: Option<([ComponentName]Component) -> Unit>,
    content_: Option<() -> Unit>
): Unit
```

**实现模式**：
```cangjie
let receiver = remember<[ComponentName]Component>({ => 
    [ComponentName]Component()
})

NodeAttach<[ComponentName]Peer>(
    { => [ComponentName]Peer.create(receiver) },
    { => 
        style?(receiver)
        content_?()
        receiver.applyAttributesFinish()
    },
    Options.None
)
```

**要点**：
- 使用 `@Memo` 宏启用增量更新
- 使用 `remember<T>()` 创建组件实例
- 使用 `NodeAttach<PeerType>(create, update, options)` 模式
- update lambda 中按顺序执行：样式 → 内容 → 完成回调

---

## 第二层：Peer 层范式模板

### 模板结构

```cangjie
public open class [ComponentName]Peer <: ArkCommonMethodPeer {
    // 1. 构造函数
    init(peerPtr: UInt64, id: Int32, name: String) {
        super(peerPtr, id, name)
    }
    
    // 2. 静态工厂方法：创建 Peer 实例
    public static func create(component: Option<ComponentBase>, flags!: Int32 = 0): [ComponentName]Peer {
        let peerId = PeerNode.nextId()
        let _peerPtr = ArkUIGeneratedNativeModule._[ComponentName]_construct(peerId, flags)
        let _peer = [ComponentName]Peer(_peerPtr, peerId, "[ComponentName]")
        _peer.registerSelf()
        component?.setPeer(_peer)
        return _peer
    }
    
    // 3. 属性设置方法：序列化并调用原生函数
    public func [attributeName]Attribute(value: Option<[ValueType]>): Unit {
        let thisSerializer: SerializerBase = SerializerBase.hold()
        if (let Some(value) <- value) {
            thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
            // 根据类型选择序列化方式
            [序列化代码]
        } else {
            thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        ArkUIGeneratedNativeModule._[ComponentName]Attribute_set[AttributeName](
            this.peer.ptr, 
            thisSerializer.asBuffer(), 
            thisSerializer.length()
        )
        thisSerializer.release()
    }
}
```

### 范式规律

#### 1. Peer 类命名规范
- 类名：`[ComponentName]Peer`
- 继承：`ArkCommonMethodPeer`

#### 2. create() 方法范式
```cangjie
public static func create(component: Option<ComponentBase>, flags!: Int32 = 0): [ComponentName]Peer {
    let peerId = PeerNode.nextId()
    let _peerPtr = ArkUIGeneratedNativeModule._[ComponentName]_construct(peerId, flags)
    let _peer = [ComponentName]Peer(_peerPtr, peerId, "[ComponentName]")
    _peer.registerSelf()
    component?.setPeer(_peer)
    return _peer
}
```

**固定步骤**：
1. `PeerNode.nextId()` - 生成唯一 ID
2. `ArkUIGeneratedNativeModule._[ComponentName]_construct()` - 调用原生构造函数
3. 创建 Peer 实例
4. `registerSelf()` - 注册自身
5. `component?.setPeer(_peer)` - 关联组件和 Peer

#### 3. 属性序列化范式

**基础类型序列化**（Int32, Bool, Float64 等）：
```cangjie
public func [attributeName]Attribute(value: Option<[ValueType]>): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    if (let Some(value) <- value) {
        thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
        let valueTmpValue = value
        thisSerializer.write[Type](valueTmpValue.get())  // writeInt32, writeBoolean, writeFloat64 等
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    ArkUIGeneratedNativeModule._[ComponentName]Attribute_set[AttributeName](
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}
```

**复杂类型序列化**（需要类型标识）：
```cangjie
public func [attributeName]Attribute(value: Option<[ComplexType]>): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    if (let Some(value) <- value) {
        thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
        thisSerializer.writeInt8(Int8([typeId]))  // 类型标识：0, 1, 2...
        let valueTmpValue = value
        [ComplexType]_serializer.write(thisSerializer, valueTmpValue)
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    ArkUIGeneratedNativeModule._[ComponentName]Interface_set[AttributeName](
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}
```

**序列化流程固定模式**：
1. `SerializerBase.hold()` - 创建序列化器
2. 判断 `Option` 值：
   - `Some(value)` → 写入 `RuntimeType.OBJECT.ordinal` + 值
   - `None` → 写入 `RuntimeType.UNDEFINED.ordinal`
3. 调用原生函数：`ArkUIGeneratedNativeModule._*_*(ptr, buffer, length)`
4. `thisSerializer.release()` - 释放序列化器

---

## 第三层：CommonPara 层范式模板

### 模板结构

```cangjie
// ========== 接口定义 ==========
public interface [EventName] {
    public open mut prop [propertyName]: [PropertyType]
    public func [methodName](): [ReturnType]
}

// ========== 实现类 ==========
public open class [EventName]Internal <: BaseEventInternal & MaterializedBase & [EventName] {
    // 1. 属性实现：委托给私有访问方法
    public open mut prop [propertyName]: [PropertyType] {
        get() {
            return this.get[PropertyName]()
        }
        set([propertyName]) {
            this.set[PropertyName]([propertyName])
        }
    }
    
    // 2. 构造函数
    init(peerPtr: UInt64) {
        super(peerPtr)
    }
    init() {
        this([EventName]Internal.construct())
    }
    
    // 3. 静态构造方法
    static func construct(): UInt64 {
        let retval = ArkUIGeneratedNativeModule._[EventName]_construct()
        return retval
    }
    
    static func getFinalizer(): UInt64 {
        return ArkUIGeneratedNativeModule._[EventName]_getFinalizer()
    }
    
    public static func fromPtr(ptr: UInt64): [EventName]Internal {
        return [EventName]Internal(ptr)
    }
    
    // 4. 方法实现：委托给序列化方法
    public func [methodName](): [ReturnType] {
        let thisPeer = this
        thisPeer.[methodName]_serialize()
        return
    }
    
    // 5. 私有访问方法：调用序列化方法
    private func get[PropertyName](): [PropertyType] {
        return this.get[PropertyName]_serialize()
    }
    
    private func set[PropertyName]([propertyName]: [PropertyType]): Unit {
        let [propertyName]_casted: [PropertyType] = [propertyName]
        let thisPeer = this
        thisPeer.set[PropertyName]_serialize([propertyName]_casted)
        return
    }
    
    // 6. 序列化方法：调用原生模块函数
    private func get[PropertyName]_serialize(): [PropertyType] {
        let retval = ArkUIGeneratedNativeModule._[EventName]_get[PropertyName](
            if (let Some(peer) <- this.peer) { 
                peer.ptr 
            } else {
                throw Exception("")
            }
        )
        return retval
    }
    
    private func set[PropertyName]_serialize([propertyName]: [PropertyType]): Unit {
        ArkUIGeneratedNativeModule._[EventName]_set[PropertyName](
            if (let Some(peer) <- this.peer) { 
                peer.ptr 
            } else {
                throw Exception("")
            }, 
            [propertyName]
        )
    }
}

// ========== 序列化器 ==========
public class [EventName]_serializer {
    public static func write(buffer: SerializerBase, value: [EventName]): Unit {
        var valueSerializer: SerializerBase = buffer
        valueSerializer.writePointer(MaterializedBase.toPeerPtr(value))
    }
    
    public static func read(buffer: DeserializerBase): [EventName] {
        var valueDeserializer: DeserializerBase = buffer
        var ptr: UInt64 = valueDeserializer.readPointer()
        return [EventName]Internal.fromPtr(ptr)
    }
}
```

### 范式规律

#### 1. 接口定义范式
```cangjie
public interface [EventName] {
    public open mut prop [propertyName]: [PropertyType]
    public func [methodName](): [ReturnType]
}
```
**要点**：
- 使用 `public open mut prop` 定义可变属性
- 使用 `public func` 定义方法

#### 2. 实现类命名和继承
- 类名：`[EventName]Internal`
- 继承：`BaseEventInternal & MaterializedBase & [EventName]`

#### 3. 属性实现三层模式

**第一层：公开属性**
```cangjie
public open mut prop [propertyName]: [PropertyType] {
    get() { return this.get[PropertyName]() }
    set([propertyName]) { this.set[PropertyName]([propertyName]) }
}
```

**第二层：私有访问方法**
```cangjie
private func get[PropertyName](): [PropertyType] {
    return this.get[PropertyName]_serialize()
}

private func set[PropertyName]([propertyName]: [PropertyType]): Unit {
    let [propertyName]_casted: [PropertyType] = [propertyName]
    let thisPeer = this
    thisPeer.set[PropertyName]_serialize([propertyName]_casted)
    return
}
```

**第三层：序列化方法**
```cangjie
private func get[PropertyName]_serialize(): [PropertyType] {
    let retval = ArkUIGeneratedNativeModule._[EventName]_get[PropertyName](
        if (let Some(peer) <- this.peer) { peer.ptr } else { throw Exception("") }
    )
    return retval
}

private func set[PropertyName]_serialize([propertyName]: [PropertyType]): Unit {
    ArkUIGeneratedNativeModule._[EventName]_set[PropertyName](
        if (let Some(peer) <- this.peer) { peer.ptr } else { throw Exception("") },
        [propertyName]
    )
}
```

#### 4. 构造方法范式

**四种构造方式**：
1. `init(peerPtr: UInt64)` - 从指针创建
2. `init()` - 默认构造，调用 `construct()`
3. `static func construct(): UInt64` - 调用原生构造函数
4. `public static func fromPtr(ptr: UInt64)` - 从指针创建实例

#### 5. 序列化器范式
```cangjie
public class [EventName]_serializer {
    public static func write(buffer: SerializerBase, value: [EventName]): Unit {
        buffer.writePointer(MaterializedBase.toPeerPtr(value))
    }
    
    public static func read(buffer: DeserializerBase): [EventName] {
        let ptr: UInt64 = buffer.readPointer()
        return [EventName]Internal.fromPtr(ptr)
    }
}
```

**要点**：
- 静态类：`*_serializer`
- `write()`: 写入指针
- `read()`: 读取指针并创建实例

---

## 范式应用指南

### 创建新组件的步骤

#### 步骤 1: 创建 Component 层

1. 创建组件类：
   ```cangjie
   public open class [YourComponent]Component <: ArkCommonMethodComponent {
       public override func getPeer(): [YourComponent]Peer { ... }
       // 添加属性方法
   }
   ```

2. 创建工厂函数：
   ```cangjie
   @Memo
   public func [YourComponent](style: Option<([YourComponent]Component) -> Unit>, content_: Option<() -> Unit>): Unit {
       // 使用 remember + NodeAttach 模式
   }
   ```

#### 步骤 2: 创建 Peer 层

1. 创建 Peer 类：
   ```cangjie
   public open class [YourComponent]Peer <: ArkCommonMethodPeer {
       public static func create(component: Option<ComponentBase>, flags!: Int32 = 0): [YourComponent]Peer {
           // 固定创建流程
       }
       // 添加属性序列化方法
   }
   ```

2. 为每个属性创建 `*Attribute()` 方法，遵循序列化范式

#### 步骤 3: 创建 CommonPara 层（如需要）

1. 定义接口
2. 实现类（三层属性模式）
3. 创建序列化器

### 命名规范

| 层级 | 命名规则 | 示例 |
|------|---------|------|
| Component 类 | `[Name]Component` | `ArkColumnComponent` |
| Peer 类 | `[Name]Peer` | `ArkColumnPeer` |
| 工厂函数 | `[Name]` | `ArkColumn` |
| 属性方法 | `[attributeName]()` | `alignItems()` |
| Peer 属性方法 | `[attributeName]Attribute()` | `alignItemsAttribute()` |
| 事件接口 | `[EventName]` | `ClickEvent` |
| 事件实现 | `[EventName]Internal` | `ClickEventInternal` |
| 序列化器 | `[Name]_serializer` | `ClickEvent_serializer` |

### 常见模式检查清单

#### Component 层检查清单
- [ ] 继承 `ArkCommonMethodComponent`
- [ ] 实现 `getPeer(): [Name]Peer` 方法
- [ ] 所有属性方法返回 `This`
- [ ] 属性方法委托给 Peer 的 `*Attribute()` 方法
- [ ] 工厂函数使用 `@Memo` 宏
- [ ] 使用 `remember<T>()` 创建实例
- [ ] 使用 `NodeAttach<PeerType>(create, update, options)` 模式
- [ ] update lambda 中按顺序：样式 → 内容 → 完成回调

#### Peer 层检查清单
- [ ] 继承 `ArkCommonMethodPeer`
- [ ] 实现静态 `create(component, flags)` 方法
- [ ] create 方法包含：nextId → construct → registerSelf → setPeer
- [ ] 所有属性方法命名为 `*Attribute()`
- [ ] 序列化流程：hold → 判断 Option → 写入类型+值 → 调用原生 → release

#### CommonPara 层检查清单
- [ ] 接口定义使用 `public open mut prop`
- [ ] 实现类继承 `BaseEventInternal & MaterializedBase & [Interface]`
- [ ] 属性实现三层：公开属性 → 私有访问 → 序列化方法
- [ ] 实现四种构造方法
- [ ] 序列化器实现 `write()` 和 `read()` 方法

---

## 完整模板示例

### Component 层完整模板

```cangjie
package ohos.cj_components

import ohos.peernodes.*
import ohos.incremental_runtime.*
import ohos.cj_commonpara.*
import ohos.macro_memoize.*

public open class [ComponentName]Component <: ArkCommonMethodComponent {
    public override func getPeer(): [ComponentName]Peer {
        return (this.peer.getOrThrow() as [ComponentName]Peer).getOrThrow()
    }
    
    // 必需属性示例
    public func [attribute1](value: [Type1]): This {
        this.getPeer().[attribute1]Attribute(Some(value))
        return this
    }
    
    // 可选属性示例
    public func [attribute2](value!: Option<[Type2]> = Option.None): This {
        this.getPeer().[attribute2]Attribute(value)
        return this
    }
    
    protected open func applyAttributesFinish(): Unit {
        super.applyAttributesFinish()
    }
}

@Memo
public func [ComponentName](
    style: Option<([ComponentName]Component) -> Unit>,
    content_: Option<() -> Unit>
): Unit {
    let receiver = remember<[ComponentName]Component>({ => 
        [ComponentName]Component()
    })
    NodeAttach<[ComponentName]Peer>(
        { => [ComponentName]Peer.create(receiver) },
        { => 
            style?(receiver)
            content_?()
            receiver.applyAttributesFinish()
        },
        Options.None
    )
}
```

### Peer 层完整模板

```cangjie
package ohos.peernodes

import ohos.cj_serilization.*
import ohos.cj_commonpara.*
import ohos.base.*

public open class [ComponentName]Peer <: ArkCommonMethodPeer {
    init(peerPtr: UInt64, id: Int32, name: String) {
        super(peerPtr, id, name)
    }
    
    public static func create(component: Option<ComponentBase>, flags!: Int32 = 0): [ComponentName]Peer {
        let peerId = PeerNode.nextId()
        let _peerPtr = ArkUIGeneratedNativeModule._[ComponentName]_construct(peerId, flags)
        let _peer = [ComponentName]Peer(_peerPtr, peerId, "[ComponentName]")
        _peer.registerSelf()
        component?.setPeer(_peer)
        return _peer
    }
    
    // Int32 类型属性
    public func [attribute1]Attribute(value: Option<Int32>): Unit {
        let thisSerializer: SerializerBase = SerializerBase.hold()
        if (let Some(value) <- value) {
            thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
            let valueTmpValue = value
            thisSerializer.writeInt32(valueTmpValue.get())
        } else {
            thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        ArkUIGeneratedNativeModule._[ComponentName]Attribute_set[Attribute1](
            this.peer.ptr, 
            thisSerializer.asBuffer(), 
            thisSerializer.length()
        )
        thisSerializer.release()
    }
    
    // Bool 类型属性
    public func [attribute2]Attribute(value: Option<Bool>): Unit {
        let thisSerializer: SerializerBase = SerializerBase.hold()
        if (let Some(value) <- value) {
            thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
            let valueTmpValue = value
            thisSerializer.writeBoolean(valueTmpValue)
        } else {
            thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        ArkUIGeneratedNativeModule._[ComponentName]Attribute_set[Attribute2](
            this.peer.ptr, 
            thisSerializer.asBuffer(), 
            thisSerializer.length()
        )
        thisSerializer.release()
    }
    
    // 复杂类型属性（需要类型标识）
    public func [attribute3]Attribute(value: Option<[ComplexType]>): Unit {
        let thisSerializer: SerializerBase = SerializerBase.hold()
        if (let Some(value) <- value) {
            thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
            thisSerializer.writeInt8(Int8(0))  // 类型标识
            let valueTmpValue = value
            [ComplexType]_serializer.write(thisSerializer, valueTmpValue)
        } else {
            thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        ArkUIGeneratedNativeModule._[ComponentName]Interface_set[Attribute3](
            this.peer.ptr, 
            thisSerializer.asBuffer(), 
            thisSerializer.length()
        )
        thisSerializer.release()
    }
}
```

### CommonPara 层完整模板

```cangjie
package idlize.commonpara

import std.collection.*
import Interop.*
import KoalaRuntime.*

// 接口定义
public interface [EventName] {
    public open mut prop [property1]: [Type1]
    public open mut prop [property2]: [Type2]
    public func [method1](): Unit
}

// 实现类
public open class [EventName]Internal <: BaseEventInternal & MaterializedBase & [EventName] {
    // 属性1实现
    public open mut prop [property1]: [Type1] {
        get() { return this.get[Property1]() }
        set([property1]) { this.set[Property1]([property1]) }
    }
    
    // 属性2实现
    public open mut prop [property2]: [Type2] {
        get() { return this.get[Property2]() }
        set([property2]) { this.set[Property2]([property2]) }
    }
    
    // 构造方法
    init(peerPtr: UInt64) {
        super(peerPtr)
    }
    init() {
        this([EventName]Internal.construct())
    }
    
    static func construct(): UInt64 {
        return ArkUIGeneratedNativeModule._[EventName]_construct()
    }
    
    static func getFinalizer(): UInt64 {
        return ArkUIGeneratedNativeModule._[EventName]_getFinalizer()
    }
    
    public static func fromPtr(ptr: UInt64): [EventName]Internal {
        return [EventName]Internal(ptr)
    }
    
    // 方法实现
    public func [method1](): Unit {
        let thisPeer = this
        thisPeer.[method1]_serialize()
        return
    }
    
    // 私有访问方法
    private func get[Property1](): [Type1] {
        return this.get[Property1]_serialize()
    }
    
    private func set[Property1]([property1]: [Type1]): Unit {
        let [property1]_casted: [Type1] = [property1]
        let thisPeer = this
        thisPeer.set[Property1]_serialize([property1]_casted)
        return
    }
    
    // 序列化方法
    private func get[Property1]_serialize(): [Type1] {
        return ArkUIGeneratedNativeModule._[EventName]_get[Property1](
            if (let Some(peer) <- this.peer) { peer.ptr } else { throw Exception("") }
        )
    }
    
    private func set[Property1]_serialize([property1]: [Type1]): Unit {
        ArkUIGeneratedNativeModule._[EventName]_set[Property1](
            if (let Some(peer) <- this.peer) { peer.ptr } else { throw Exception("") },
            [property1]
        )
    }
}

// 序列化器
public class [EventName]_serializer {
    public static func write(buffer: SerializerBase, value: [EventName]): Unit {
        buffer.writePointer(MaterializedBase.toPeerPtr(value))
    }
    
    public static func read(buffer: DeserializerBase): [EventName] {
        let ptr: UInt64 = buffer.readPointer()
        return [EventName]Internal.fromPtr(ptr)
    }
}
```

---

## 关键设计原则总结

1. **一致性**：所有组件遵循相同的三层架构模式
2. **类型安全**：使用 Option 和类型转换保证安全
3. **职责分离**：每层只负责自己的职责
4. **可扩展性**：通过模板可以快速创建新组件
5. **可维护性**：统一的模式便于理解和维护

---

## 参考

- [Cangjie UI 三层 Layout 范式规律](./Cangjie_UI_三层Layout范式规律.md) - 详细架构说明
- [增量引擎调用流程总结](../incremental%20engine/增量引擎调用流程总结.md)
- [onClick 回调函数调用链分析](./onClick_Callback_Flow_Analysis.md)












