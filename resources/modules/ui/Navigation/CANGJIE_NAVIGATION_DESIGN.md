# Cangjie Navigation 组件设计文档

## 1. 概述

本文档基于 ArkTS Navigation 最简实现，设计适用于 Cangjie 语法的 Navigation 组件。目标是在 Cangjie 中实现与 ArkTS 相同的最简功能：
- **Navigation 组件**：用于显示导航界面
- **navDestination 函数**：用于注册页面映射
- **NavPathStack**：用于路径栈操作（pushPathByName, pop 等）

## 2. 用户使用示例（Cangjie 版本）

### 2.1 基本用法

```cangjie
@Entry
@Component
class NavigationDemo {
    @Provide("pathInfos")
    var pathInfos: NavPathStack = NavPathStack()

    @Builder
    func PageMap(name: String, param: ?Object): Unit {
        if (name == "page1") {
            PageOne()
        } else if (name == "page2") {
            PageTwo()
        }
    }

    func build(): Unit {
        Navigation(pathInfos) {
            // 主页面内容
        }
        .navDestination(this.PageMap)
    }
}
```

### 2.2 核心调用链

```
Navigation(pathInfos) { content }
  ↓
NavigationImpl(style, content_)
  ↓
ArkNavigationComponent
  ↓
setNavigationOptions(pathInfos)  // 绑定路径栈
  ↓
navDestination(PageMap)          // 注册页面映射
  ↓
pathInfos.pushPathByName(name, param)  // 推入新页面
```

## 3. 核心组件设计（Cangjie 版本）

### 3.1 Navigation 组件层

#### 3.1.1 NavigationImpl 函数

**文件**：`component/navigation.cj`

**Cangjie 实现**：
```cangjie
@Memo
public func Navigation(
    style: Option<(ArkNavigationComponent) -> Unit>,
    content_: Option<() -> Unit>
): Unit {
    let receiver = remember<ArkNavigationComponent>({ => 
        ArkNavigationComponent()
    })
    NodeAttach<ArkNavigationPeer>(
        { => ArkNavigationPeer.create(receiver) },
        { => 
            style?(receiver)
            content_?()
            receiver.applyAttributesFinish()
        },
        Option.None
    )
}
```

**关键差异**：
- 使用 `@Memo` 而不是 `@memo`
- 使用 `Option<T>` 而不是 `T | undefined`
- 使用 `{ => ... }` lambda 语法
- 使用 `option?()` 而不是 `option?.()`

#### 3.1.2 ArkNavigationComponent 类

**文件**：`component/navigation.cj`

**Cangjie 实现（最简版）**：
```cangjie
public class ArkNavigationComponent <: ArkCommonMethodComponent, NavigationAttribute {
    // 核心字段
    var _navDestination: (String, ?Object) -> Unit = 
        { name: String, param: ?Object =>
            InteropNativeModule._NativeLog("_navDestination attribute is undefined")
        }
    var _needSync: Bool = false

    public func getPeer(): ArkNavigationPeer {
        match (this.peer) {
            case Some(p) => p as ArkNavigationPeer
            case None => throw Error("Attribute function should be called in memo context")
        }
    }

    // 必需方法1：绑定路径栈
    public func setNavigationOptions(
        pathInfos: ?NavPathStack, 
        moduleInfo: ?NavigationModuleInfo
    ): ArkNavigationComponent {
        if (this.checkPriority("setNavigationOptions")) {
            hookSetNavigationOptions(this, pathInfos, moduleInfo)
        }
        return this
    }

    // 必需方法2：注册页面映射
    public func navDestination(value: ?PageMapBuilder): ArkNavigationComponent {
        if (this.checkPriority("navDestination")) {
            hookSetNavDestination(this, value)
        }
        return this
    }

    // 辅助方法
    public func updateNeedSync(needSync: Bool): Unit {
        this._needSync = needSync
    }

    public func isNeedSync(): Bool {
        return this._needSync
    }

    public func updateNavDestination(navdestination: PageMapBuilder): Unit {
        this._navDestination = navdestination
    }
}
```

**关键差异**：
- 使用 `class` 而不是 `export class`
- 使用 `<:` 而不是 `extends` 和 `implements`
- 使用 `?T` 而不是 `T | undefined`
- 使用 `match` 进行模式匹配处理 Option
- 使用 `var` 而不是 `let`（如果需要可变）

#### 3.1.3 ArkNavigationPeer 类

**文件**：`component/navigation.cj`

**Cangjie 实现（最简版）**：
```cangjie
public class ArkNavigationPeer <: ArkCommonMethodPeer {
    public init(peerPtr: KPointer, id: Int32, name: String = "", flags: Int32 = 0) {
        super.init(peerPtr, id, name, flags)
    }

    public static func create(
        component: ?ComponentBase, 
        flags: Int32 = 0
    ): ArkNavigationPeer {
        let peerId = PeerNode.nextId()
        let _peerPtr = unsafe {
            ArkUIGeneratedNativeModule._Navigation_construct(peerId, flags)
        }
        let _peer = ArkNavigationPeer(_peerPtr, peerId, "Navigation", flags)
        component?.setPeer(_peer)
        return _peer
    }

    public func setNavigationOptionsAttribute(
        pathInfos: ?NavPathStack, 
        moduleInfo: ?NavigationModuleInfo
    ): Unit {
        let thisSerializer = SerializerBase.hold()
        match (pathInfos) {
            case Some(pi) => {
                thisSerializer.writeInt8(RuntimeType.OBJECT)
                NavPathStack_serializer.write(thisSerializer, pi)
            }
            case None => {
                thisSerializer.writeInt8(RuntimeType.UNDEFINED)
            }
        }
        match (moduleInfo) {
            case Some(mi) => {
                thisSerializer.writeInt8(RuntimeType.OBJECT)
                NavigationModuleInfo_serializer.write(thisSerializer, mi)
            }
            case None => {
                thisSerializer.writeInt8(RuntimeType.UNDEFINED)
            }
        }
        unsafe {
            ArkUIGeneratedNativeModule._NavigationInterface_setNavigationOptions(
                this.peer.ptr, 
                thisSerializer.asBuffer(), 
                thisSerializer.length()
            )
        }
        thisSerializer.release()
    }
}
```

**关键差异**：
- 使用 `init` 而不是 `constructor`
- 使用 `match` 处理 Option 类型
- 使用 `unsafe` 块包裹 foreign 函数调用

#### 3.1.4 NavigationAttribute 接口

**文件**：`component/navigation.cj`

**Cangjie 实现（最简版）**：
```cangjie
public interface NavigationAttribute <: CommonMethod {
    func setNavigationOptions(
        pathInfos: ?NavPathStack, 
        moduleInfo: ?NavigationModuleInfo
    ): NavigationAttribute
    
    func navDestination(value: ?PageMapBuilder): NavigationAttribute
}
```

### 3.2 NavPathStack 层

#### 3.2.1 NavPathStack 类

**文件**：`component/navigation.cj`

**Cangjie 实现（最简版）**：
```cangjie
public class NavPathStack <: MaterializedBase {
    var peer: ?Finalizable = Option.None

    public init(peerPtr: KPointer) {
        this.peer = Finalizable(peerPtr, NavPathStack.getFinalizer())
    }

    public init() {
        this(NavPathStack.construct())
    }

    public static func construct(): KPointer {
        return unsafe {
            ArkUIGeneratedNativeModule._NavPathStack_construct()
        }
    }

    public static func getFinalizer(): KPointer {
        return unsafe {
            ArkUIGeneratedNativeModule._NavPathStack_getFinalizer()
        }
    }

    // 核心方法：通过名称推入路径
    public func pushPathByName(
        name: String, 
        param: ?Object, 
        animated: ?Bool
    ): Unit {
        this.pushPathByName0_serialize(name, param, animated)
    }

    private func pushPathByName0_serialize(
        name: String, 
        param: ?Object, 
        animated: ?Bool
    ): Unit {
        let thisSerializer = SerializerBase.hold()
        match (param) {
            case Some(p) => {
                thisSerializer.writeInt8(RuntimeType.OBJECT)
                thisSerializer.holdAndWriteObject(p)
            }
            case None => {
                thisSerializer.writeInt8(RuntimeType.UNDEFINED)
            }
        }
        match (animated) {
            case Some(a) => {
                thisSerializer.writeInt8(RuntimeType.OBJECT)
                thisSerializer.writeBoolean(a)
            }
            case None => {
                thisSerializer.writeInt8(RuntimeType.UNDEFINED)
            }
        }
        unsafe {
            ArkUIGeneratedNativeModule._NavPathStack_pushPathByName0(
                this.peer.getOrThrow().ptr, 
                name, 
                thisSerializer.asBuffer(), 
                thisSerializer.length()
            )
        }
        thisSerializer.release()
    }

    // 其他常用方法
    public func pop(result: ?Object, animated: ?Bool): ?NavPathInfo {
        // 实现省略...
    }

    public func size(): Int64 {
        // 实现省略...
    }

    public func getAllPathName(): Array<String> {
        // 实现省略...
    }

    public func getParamByIndex(index: Int64): ?Object {
        // 实现省略...
    }
}
```

**关键差异**：
- 使用 `match` 处理 Option 类型
- 使用 `getOrThrow()` 或模式匹配获取 Option 值
- 使用 `unsafe` 块包裹 foreign 函数调用

#### 3.2.2 NavPathInfo 类

**文件**：`component/navigation.cj`

**Cangjie 实现（最简版）**：
```cangjie
public class NavPathInfo <: MaterializedBase {
    var peer: ?Finalizable = Option.None

    public prop name: String {
        get {
            return this.getName_serialize()
        }
    }

    public prop param: ?Object {
        get {
            return this.getParam_serialize()
        }
    }

    public init(
        name: String, 
        param: ?Object, 
        onPop: ?((PopInfo) -> Unit), 
        isEntry: ?Bool
    ) {
        // 构造实现...
    }

    private func getName_serialize(): String {
        return unsafe {
            ArkUIGeneratedNativeModule._NavPathInfo_getName(
                this.peer.getOrThrow().ptr
            )
        }
    }

    private func getParam_serialize(): ?Object {
        let retval = unsafe {
            ArkUIGeneratedNativeModule._NavPathInfo_getParam(
                this.peer.getOrThrow().ptr
            )
        }
        // 反序列化实现...
    }
}
```

### 3.3 Hook 层

#### 3.3.1 hookSetNavigationOptions

**文件**：`hooks/index.cj`

**Cangjie 实现**：
```cangjie
public func hookSetNavigationOptions(
    component: ArkNavigationComponent, 
    pathInfos: ?NavPathStack, 
    moduleInfo: ?NavigationModuleInfo
): Unit {
    NavigationOpsHandWritten.hookSetNavigationOptionsImpl(component, pathInfos, moduleInfo)
}
```

#### 3.3.2 hookSetNavDestination

**文件**：`hooks/index.cj`

**Cangjie 实现**：
```cangjie
public func hookSetNavDestination(
    component: ArkNavigationComponent, 
    value: ?PageMapBuilder
): Unit {
    NavigationOpsHandWritten.hookSetNavDestinationImpl(component, value)
}
```

#### 3.3.3 NavigationOpsHandWritten（最简版）

**文件**：`hooks/NavigationOpsHandWritten.cj`

**Cangjie 实现（最简版）**：
```cangjie
public class NavigationOpsHandWritten {
    // 绑定路径栈和页面映射
    public static func hookSetNavigationOptionsImpl(
        component: ArkNavigationComponent, 
        pathInfos: ?NavPathStack, 
        moduleInfo: ?NavigationModuleInfo
    ): Unit {
        var info: NavPathStack = NavPathStack()
        match (pathInfos) {
            case Some(pi) => info = pi
            case None => {}
        }
        
        // 序列化并发送到 Native 层
        let thisSerializer = SerializerBase.hold()
        match (pathInfos) {
            case Some(pi) => {
                thisSerializer.writeInt8(RuntimeType.OBJECT)
                NavPathStack_serializer.write(thisSerializer, pi)
            }
            case None => {
                thisSerializer.writeInt8(RuntimeType.UNDEFINED)
            }
        }
        match (moduleInfo) {
            case Some(mi) => {
                thisSerializer.writeInt8(RuntimeType.OBJECT)
                NavigationModuleInfo_serializer.write(thisSerializer, mi)
            }
            case None => {
                thisSerializer.writeInt8(RuntimeType.UNDEFINED)
            }
        }
        
        let peerPtr = component.getPeer().peer.ptr
        unsafe {
            ArkUIGeneratedNativeModule._NavigationInterface_setNavigationOptions(
                peerPtr, 
                thisSerializer.asBuffer(), 
                thisSerializer.length()
            )
        }
        thisSerializer.release()

        // 关键：设置创建 NavDestination 的回调
        match (pathInfos) {
            case Some(pi) => {
                let currentRenderingComponent = ObserveSingleton.instance.renderingComponent
                let currentExtendableComponent = ExtendableComponent.current
                
                // 创建 NavDestination 的 updater
                let updater: (String, ?Object) -> PeerNode = 
                    { name: String, param: ?Object =>
                        createUiDetachedRoot(
                            { => ArkStackPeer.create(ArkStackComponent()) }, 
                            { =>
                                setNeedCreate(true)
                                let lastRenderingComponent = ObserveSingleton.instance.renderingComponent
                                let lastExtendableComponent = ExtendableComponent.current
                                ObserveSingleton.instance.renderingComponent = currentRenderingComponent
                                ExtendableComponent.current = currentExtendableComponent
                                
                                // 调用 navDestination builder
                                component._navDestination(name, param)
                                
                                setNeedCreate(false)
                                ObserveSingleton.instance.renderingComponent = lastRenderingComponent
                                ExtendableComponent.current = lastExtendableComponent
                            }
                        )
                    }
                
                // 设置创建回调
                NavExtender.setCreateNavDestinationCallback(pi, { index: Int32 =>
                    let names = pi.getAllPathName()
                    if (index < 0 || index >= names.size()) {
                        return 0
                    }
                    let param = pi.getParamByIndex(index)
                    let name = names[index]
                    let node = updater(name, param)
                    return node.peer.ptr
                })
                
                // 设置栈更新回调
                NavExtender.setUpdateStackCallback(pi, { =>
                    addPartialUpdate(
                        { =>
                            if (!component.isNeedSync()) {
                                return
                            }
                            component.updateNeedSync(false)
                            let size = pi.size() as Int32
                            let names = pi.getAllPathName()
                            for (var index: Int32 = 0; index < size; index++) {
                                if (NavExtender.checkNeedCreate(peerPtr, index)) {
                                    let param = pi.getParamByIndex(index)
                                    let node = updater(names[index], param)
                                    NavExtender.setNavDestinationNode(pi, index, node.peer.ptr)
                                }
                            }
                            NavExtender.syncStack(pi)
                        },
                        __context(),
                        { isBefore: Bool => }
                    )
                    component.updateNeedSync(true)
                })
            }
            case None => {}
        }
    }

    // 设置 navDestination builder
    public static func hookSetNavDestinationImpl(
        component: ArkNavigationComponent, 
        value: ?PageMapBuilder
    ): Unit {
        match (value) {
            case Some(v) => component.updateNavDestination(v)
            case None => {}
        }
    }
}
```

**关键差异**：
- 使用 `match` 处理所有 Option 类型
- 使用 `{ => ... }` lambda 语法
- 使用 `var` 声明可变变量

### 3.4 类型定义

#### 3.4.1 PageMapBuilder

**文件**：`component/builder.cj`

**Cangjie 实现**：
```cangjie
// Cangjie 中的 Builder 类型定义
// 注意：Cangjie 可能使用不同的 Builder 语法
public typealias PageMapBuilder = @Builder (String, ?Object) -> Unit
```

**注意**：Cangjie 的 `@Builder` 语法可能与 ArkTS 不同，需要根据实际 Cangjie 语法调整。

## 4. 关键语法差异总结

### 4.1 类型系统

| ArkTS | Cangjie | 说明 |
|-------|---------|------|
| `T \| undefined` | `Option<T>` 或 `?T` | 可选类型 |
| `undefined` | `Option.None` 或 `None<T>` | 空值 |
| `value ?? defaultValue` | `value ?? defaultValue` | 空值合并（相同） |

### 4.2 函数和 Lambda

| ArkTS | Cangjie | 说明 |
|-------|---------|------|
| `function` | `func` | 函数声明 |
| `() => {}` | `{ => }` | Lambda 语法 |
| `option?.()` | `option?()` | 可选调用 |

### 4.3 类和接口

| ArkTS | Cangjie | 说明 |
|-------|---------|------|
| `export class` | `public class` | 类声明 |
| `extends` | `<:` | 继承/实现 |
| `implements` | `<:` | 实现接口 |
| `constructor` | `init` | 构造函数 |

### 4.4 模式匹配

| ArkTS | Cangjie | 说明 |
|-------|---------|------|
| `if (value !== undefined)` | `match (value) { case Some(v) => ... case None => ... }` | Option 处理 |
| 三元运算符 | `match` 表达式 | 条件处理 |

### 4.5 注解

| ArkTS | Cangjie | 说明 |
|-------|---------|------|
| `@memo` | `@Memo` | 记忆化注解 |
| `@Builder` | `@Builder` | Builder 注解（可能不同） |

### 4.6 其他

| ArkTS | Cangjie | 说明 |
|-------|---------|------|
| `let` | `let` (不可变) / `var` (可变) | 变量声明 |
| `const` | `let` | 常量声明 |
| `throw new Error()` | `throw Error()` | 异常抛出 |

## 5. 实现注意事项

### 5.1 Option 类型处理

Cangjie 中必须使用 `match` 表达式处理 Option 类型：

```cangjie
// ✅ 正确
match (pathInfos) {
    case Some(pi) => {
        // 使用 pi
    }
    case None => {
        // 处理空值
    }
}

// ❌ 错误（ArkTS 风格）
if (pathInfos !== undefined) {
    // 这在 Cangjie 中不工作
}
```

### 5.2 Lambda 语法

Cangjie 使用 `{ => ... }` 而不是 `() => ...`：

```cangjie
// ✅ 正确
let updater = { name: String, param: ?Object =>
    // 实现
}

// ❌ 错误（ArkTS 风格）
let updater = (name: string, param: Object | undefined) => {
    // 这在 Cangjie 中不工作
}
```

### 5.3 Foreign 函数调用

Cangjie 中调用 foreign 函数必须在 `unsafe` 块中：

```cangjie
// ✅ 正确
let ptr = unsafe {
    ArkUIGeneratedNativeModule._Navigation_construct(peerId, flags)
}

// ❌ 错误
let ptr = ArkUIGeneratedNativeModule._Navigation_construct(peerId, flags)
```

### 5.4 类型转换

Cangjie 使用 `as` 进行类型转换，返回 `Option<T>`：

```cangjie
// ✅ 正确
match (this.peer) {
    case Some(p) => p as ArkNavigationPeer
    case None => throw Error("...")
}

// 或者使用 getOrThrow
let peer = this.peer.getOrThrow() as ArkNavigationPeer
```

## 6. 文件结构

```
cangjie-navigation/
├── component/
│   ├── navigation.cj          # Navigation 组件核心
│   │   ├── Navigation
│   │   ├── ArkNavigationComponent
│   │   ├── ArkNavigationPeer
│   │   ├── NavigationAttribute (简化版)
│   │   ├── NavPathStack (简化版)
│   │   └── NavPathInfo (简化版)
│   ├── builder.cj             # PageMapBuilder 类型
│   ├── stack.cj               # Stack 组件（NavDestination 容器）
│   └── idlize.cj               # NavExtender
├── hooks/
│   ├── index.cj                # Hook 函数导出
│   └── NavigationOpsHandWritten.cj  # 核心实现（简化版）
└── runtime/
    ├── ArkUIEntry.cj           # createUiDetachedRoot, addPartialUpdate
    ├── PeerNode.cj             # PeerNode
    └── stateManagement/         # ObserveSingleton, ExtendableComponent
```

## 7. 总结

Cangjie 版本的 Navigation 实现与 ArkTS 版本在功能上完全一致，主要差异在于：

1. **类型系统**：使用 `Option<T>` 替代 `T | undefined`
2. **语法风格**：使用 Cangjie 的语法特性（`match`, `{ => }`, `init` 等）
3. **安全性**：使用 `unsafe` 块包裹 foreign 函数调用
4. **模式匹配**：使用 `match` 表达式处理 Option 类型

核心逻辑和架构保持一致，只是语法层面的适配。


