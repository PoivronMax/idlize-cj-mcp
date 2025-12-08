# Handwritten 机制详细分析

## 概述

在代码生成流程中，`handwritten` 目录包含无法自动生成或需要手动优化的核心代码。这些代码是 Arkoala 框架的基础设施层，生成的代码依赖它们实现完整功能。

本文档说明：
1. handwritten 代码的定义
2. 在代码生成流程中的替换时机
3. 替换的原因
4. 完整的数据流和调用关系

---

## 一、代码生成流程中的 Handwritten 位置

### 关键概念：两类 Handwritten 文件

handwritten 目录中的文件分为两类：

| 类别 | 数量 | 是否被 arkgen 生成 | 需要删除操作 | 示例 |
|-----|------|------------------|------------|------|
| 第一类：需要替换 | 5个 | 会生成（但质量差） | 需要（aftergen.js） | AttributeUpdater.ets |
| 第二类：纯手写 | 10+个 | 从不生成 | 不需要 | component/common.ets |

本文档主要关注第一类文件的替换机制，同时说明第二类文件的作用。

### 1.1 在整体流程中的位置

```
第一部分：SDK准备
    ↓
第二部分：命令1 (npm run go -C scraper)
    ↓
    命令3 (./go-main.sh)
        ↓
    步骤3.1: arkgen 代码生成
        ├── 生成 ArkTS Peer 代码 (component/*.ets)
        ├── 生成 C++ 桥接代码
        └── 生成框架代码
        ↓
    步骤3.2: aftergen.js 后处理  <- 这里执行替换
        └── 删除需要手写的文件的自动生成版本
        └── 确保使用预先编写好的 handwritten 版本
```

### 1.2 目录结构对比

生成前的目录结构：
```
scraper/out/generated/
├── sig/arkoala-arkts/arkui/generated/
│   ├── component/                    # 自动生成
│   │   ├── button.ets
│   │   ├── image.ets
│   │   └── ...
│   ├── framework/                    # 自动生成
│   │   ├── arkts/
│   │   └── cpp/
│   ├── AttributeUpdater.ets          # 自动生成但会被删除
│   ├── PeerNode.ets                  # 自动生成但会被删除
│   ├── component/
│   │   ├── customDialogController.ets    # 自动生成但会被删除
│   │   ├── extendableComponent.ets       # 自动生成但会被删除
│   │   └── nodeContainer.ets             # 自动生成但会被删除
│   └── handwritten/                  # 不会生成（留空）
```

替换后的目录结构：
```
external/arkoala-arkts/arkui/
├── generated/                        # 生成的代码
│   ├── component/
│   │   ├── button.ets                # 保留：import from "#handwritten"
│   │   └── ...
│   └── framework/
├── sdk/handwritten/                  # 手写代码（预先存在）
│   ├── AttributeUpdater.ets          # 手写版本
│   ├── component/
│   │   ├── common.ets                # 手写版本
│   │   └── base.ets                  # 手写版本
│   ├── ContentModifierHooks.ets      # 手写版本
│   └── ...
└── src/
    ├── PeerNode.ets                  # 手写版本（在不同位置）
    └── ...
```

---

## 二、替换时机详解

### 2.1 时间线

```
时刻 T0: arkgen 开始执行
    │
    ├─ 解析所有 IDL 文件
    ├─ 生成 component/*.ets (包括 button.ets)
    ├─ 生成 framework 代码
    ├─ 生成特殊文件（如 AttributeUpdater.ets）
    │
时刻 T1: arkgen 完成，输出到 scraper/out/generated/
    │
    ├─ 此时存在：
    │   ├── AttributeUpdater.ets (自动生成，质量差)
    │   ├── PeerNode.ets (自动生成，缺少优化)
    │   ├── component/button.ets (保留，import from "#handwritten")
    │   └── component/customDialogController.ets (自动生成，逻辑不完整)
    │
时刻 T2: aftergen.js 开始执行
    │
    ├─ 读取 aftergen-config.json
    ├─ 遍历 removehandwritten 列表
    ├─ 删除文件：
    │   ├── ✗ 删除 AttributeUpdater.ets
    │   ├── ✗ 删除 PeerNode.ets
    │   ├── ✗ 删除 component/customDialogController.ets
    │   ├── ✗ 删除 component/extendableComponent.ets
    │   └── ✗ 删除 component/nodeContainer.ets
    │
时刻 T3: 编译时 (es2abc 编译)
    │
    ├─ 读取 ui2abcconfig.json 的路径映射
    ├─ "#handwritten" → external/arkoala-arkts/arkui/sdk/handwritten/
    ├─ 使用预先编写的 handwritten 代码
    │   ├── ✓ 使用 handwritten/AttributeUpdater.ets
    │   ├── ✓ 使用 src/PeerNode.ets
    │   └── ✓ 使用 handwritten/component/common.ets
    │
时刻 T4: 运行时
    │
    └─ 生成的 button.ets + 手写的 AttributeUpdater.ets 协同工作
```

### 2.2 具体执行流程

#### 步骤 1: arkgen 代码生成（T0 → T1）

**命令**：
```bash
node ../../arkgen \
  --idl2peer \
  --language arkts \
  --output-dir /home/wentao/repo/idlize/scraper/out/generated \
  --input-files $(find /home/wentao/repo/idlize/scraper/out/idl -type f | tr '\n' ' ')
```

**arkgen 生成的内容**：

1. **组件代码**（保留）：
```typescript
// generated/component/button.ets
import { AttributeModifier, AttributeUpdater } from "#handwritten"

export class ArkButtonComponent {
    public attributeModifier(
        value: AttributeModifier<ButtonAttribute> | undefined
    ): this {
        // 依赖 handwritten 中的 AttributeModifier 接口
        return this
    }
}
```

2. **自动生成的 AttributeUpdater**（将被删除）：
```typescript
// generated/AttributeUpdater.ets (质量差，缺少优化)
export class AttributeUpdater<T> {
    // ✗ 简单实现，没有性能优化
    // ✗ 缺少状态管理逻辑
    // ✗ 没有与 runtime 的深度集成
    applyPressedAttribute(instance: T): void {
        // 空实现
    }
}
```

#### 步骤 2: aftergen.js 删除自动生成版本（T1 → T2）

**命令**：
```bash
node ../tools/aftergen.js /home/wentao/repo/idlize/scraper/out/generated
```

**aftergen.js 源码**：
```javascript
// scraper/tools/aftergen.js
const config = JSON.parse(fs.readFileSync('aftergen-config.json', 'utf8'))
const targetPath = path.join(inputPath, 'sig/arkoala-arkts/arkui/generated')

// 删除自动生成的低质量版本
config.removehandwritten.forEach(relativePath => {
    const fullPath = path.join(targetPath, relativePath)
    
    if (fs.existsSync(fullPath)) {
        fs.unlinkSync(fullPath)  // ← 删除操作发生在这里
        console.log(`Deleted file: ${fullPath}`)
    }
})
```

**配置文件**：
```json
// scraper/aftergen-config.json
{
    "removehandwritten": [
        "AttributeUpdater.ets",                    // ← 删除
        "PeerNode.ets",                            // ← 删除
        "component/customDialogController.ets",    // ← 删除
        "component/extendableComponent.ets",       // ← 删除
        "component/nodeContainer.ets"              // ← 删除
    ]
}
```

删除结果：
```diff
scraper/out/generated/sig/arkoala-arkts/arkui/generated/
├── component/
│   ├── button.ets                               保留
│   ├── image.ets                                保留
-   ├── customDialogController.ets               已删除
-   ├── extendableComponent.ets                  已删除
-   └── nodeContainer.ets                        已删除
├── framework/
│   └── ...                                      保留
- AttributeUpdater.ets                           已删除
- PeerNode.ets                                   已删除
└── handwritten/                                 (空目录)
```

#### 步骤 3: 编译时使用 handwritten（T2 → T3）

路径映射配置：
```json
// scraper/out/ui2abcconfig.json
{
    "compilerOptions": {
        "paths": {
            "#handwritten": ["../../external/arkoala-arkts/arkui/sdk/handwritten"],
            // 编译器通过这个路径找到手写代码
            "@koalaui/interop": ["../../external/interop/src/arkts"],
            "@koalaui/runtime": ["../../external/runtime/src"]
        }
    }
}
```

编译器解析过程：
```typescript
// button.ets 中的 import 语句
import { AttributeModifier, AttributeUpdater } from "#handwritten"

// 编译器查找过程：
// 1. 读取 ui2abcconfig.json
// 2. 发现 "#handwritten" 映射到 "external/arkoala-arkts/arkui/sdk/handwritten"
// 3. 解析路径：external/arkoala-arkts/arkui/sdk/handwritten/index.ets
// 4. 加载手写的 AttributeUpdater 类
```

手写代码的位置：
```
external/arkoala-arkts/arkui/
├── sdk/handwritten/
│   ├── index.ets                     ← 导出所有 handwritten 模块
│   ├── AttributeUpdater.ets          ← 手写版本（高质量）
│   ├── component/
│   │   ├── common.ets                ← 核心接口定义
│   │   └── base.ets                  ← CustomComponent 等
│   ├── ContentModifierHooks.ets
│   └── ...
└── src/
    └── PeerNode.ets                  ← 手写版本（不同目录）
```

---

## 三、为什么必须替换

### 3.1 自动生成的问题

#### 问题 1: 无法从 IDL 表达复杂逻辑

AttributeUpdater 的复杂性：

自动生成版本（简单但不完整）：
```typescript
// arkgen 自动生成的版本
export class AttributeUpdater<T> {
    applyPressedAttribute(instance: T): void {}
    applyFocusedAttribute(instance: T): void {}
}
```

手写版本（完整且优化）：
```typescript
// handwritten/AttributeUpdater.ets
import { memo, memo_stable } from "@koalaui/runtime/annotations"
import { InteropNativeModule } from "@koalaui/interop";

export class AttributeUpdater<T> implements AttributeModifier<T> {
    // ✓ 状态管理
    private _currentState: ComponentState = ComponentState.Normal
    attribute: T | undefined = undefined
    
    // ✓ 性能优化标记
    @memo_stable
    isUpdater(): boolean { return true }
    
    // ✓ 完整的生命周期
    initializeModifier(instance: T): void {
        this.attribute = instance
        this.applyNormalAttribute(instance)
    }
    
    // ✓ 状态转换逻辑
    applyPressedAttribute(instance: T): void {
        if (this._currentState === ComponentState.Pressed) return
        this._currentState = ComponentState.Pressed
        InteropNativeModule._NativeLog("AttributeUpdater.applyPressedAttribute")
        // 实际的状态应用逻辑
    }
    
    // ✓ 组件变化回调
    onComponentChanged(component: T): void {
        this.attribute = component
        // 重新应用当前状态
        this.applyCurrentState()
    }
    
    private applyCurrentState(): void {
        // 复杂的状态重新应用逻辑
    }
}
```

无法自动生成的原因：
1. 状态管理：需要追踪当前状态，避免重复应用
2. 性能优化：需要手动添加 memo 标记
3. 生命周期：需要处理组件的创建、更新、销毁
4. Native交互：需要调用 InteropNativeModule 的底层函数

#### 问题 2: 性能关键路径需要手动优化

PeerNode 的性能优化：

```typescript
// handwritten 中的 PeerNode (简化示例)
export class PeerNode {
    private static _idCounter: int32 = 0
    private static _nodePool: PeerNode[] = []  // ✓ 对象池优化
    
    // ✓ 使用对象池减少 GC 压力
    static create(name: string): PeerNode {
        if (this._nodePool.length > 0) {
            const node = this._nodePool.pop()!
            node.reset(name)
            return node
        }
        return new PeerNode(name)
    }
    
    // ✓ 批量更新优化
    private _pendingUpdates: Map<string, any> = new Map()
    private _isUpdating: boolean = false
    
    setAttribute(key: string, value: any): void {
        if (this._isUpdating) {
            // 收集批量更新
            this._pendingUpdates.set(key, value)
        } else {
            // 立即应用
            this.applyAttributeImmediate(key, value)
        }
    }
    
    // ✓ 与 Native 层的高效交互
    applyAttributeImmediate(key: string, value: any): void {
        const serializer = SerializerBase.hold()  // 复用 serializer
        // ... 序列化逻辑
        ArkUIGeneratedNativeModule._SetAttribute(this.ptr, serializer.asBuffer())
        serializer.release()  // 归还到池中
    }
}
```

自动生成无法做到的优化：
- 对象池管理
- 批量更新
- 序列化器复用
- 内存布局优化

#### 问题 3: 特殊组件的复杂生命周期

customDialogController 的复杂性：

```typescript
// handwritten/component/customDialogController.ets
export class CustomDialogController {
    private _isOpen: boolean = false
    private _dialogNode: PeerNode | null = null
    private _pendingCallbacks: (() => void)[] = []
    
    // ✓ 异步打开对话框
    open(): void {
        if (this._isOpen) return
        
        // 1. 创建对话框节点
        this._dialogNode = PeerNode.create("Dialog")
        
        // 2. 挂载到 UIContext
        const uiContext = getUIContext()
        uiContext.addDialog(this._dialogNode)
        
        // 3. 播放打开动画
        this.playOpenAnimation(() => {
            this._isOpen = true
            // 4. 执行待处理的回调
            this._pendingCallbacks.forEach(cb => cb())
            this._pendingCallbacks = []
        })
    }
    
    // ✓ 同步关闭对话框
    close(): void {
        if (!this._isOpen || !this._dialogNode) return
        
        // 1. 播放关闭动画
        this.playCloseAnimation(() => {
            // 2. 从 UIContext 移除
            const uiContext = getUIContext()
            uiContext.removeDialog(this._dialogNode!)
            
            // 3. 清理资源
            this._dialogNode?.dispose()
            this._dialogNode = null
            this._isOpen = false
        })
    }
    
    // ✓ 处理返回键
    onBackPress(): boolean {
        if (this.options.cancelOnBackPress) {
            this.close()
            return true  // 拦截返回键
        }
        return false
    }
    
    private playOpenAnimation(onComplete: () => void): void {
        // 复杂的动画逻辑
    }
}
```

无法自动生成的原因：
1. 异步控制：open/close 需要处理动画回调
2. 生命周期管理：节点的创建、挂载、卸载、销毁
3. 事件处理：拦截返回键等系统事件
4. 资源管理：确保对话框节点正确释放

#### 问题 4: 扩展性要求

extendableComponent 的设计：

```typescript
// handwritten/component/extendableComponent.ets
export abstract class ExtendableComponent {
    // ✓ 预留的扩展点
    protected onBeforeRender?(): void
    protected onAfterRender?(): void
    
    // ✓ 供子类重写的钩子
    protected shouldUpdate(oldProps: any, newProps: any): boolean {
        return true  // 默认总是更新
    }
    
    // ✓ 内部框架方法（不对用户暴露）
    _internalRender(): void {
        this.onBeforeRender?.()
        this.render()
        this.onAfterRender?.()
    }
    
    // ✓ 抽象方法，强制子类实现
    abstract render(): void
}

// 用户可以继承扩展
export class MyComponent extends ExtendableComponent {
    protected onBeforeRender(): void {
        console.log("Before render")
    }
    
    protected shouldUpdate(oldProps: any, newProps: any): boolean {
        // 自定义更新策略
        return oldProps.id !== newProps.id
    }
    
    render(): void {
        // 用户的渲染逻辑
    }
}
```

自动生成的问题：
- 无法预知用户需要什么扩展点
- 抽象方法的设计需要人工决策
- 框架内部方法和公开 API 的界限需要明确

### 3.2 必须替换的文件列表及原因

#### 重要说明

Handwritten 文件分为两类：

1. 需要替换的文件（5个）：这些文件会被 arkgen 自动生成，但质量不佳，需要在 aftergen.js 中删除，然后使用预先编写的手写版本
2. 从不生成的文件（10+个）：这些文件从来不会被 arkgen 生成，它们一直都是纯手写的，不需要删除操作

#### 第一类：需要替换的文件（列在 aftergen-config.json 中）

| 文件 | 替换原因 | 无法自动生成的功能 | 实际使用场景 |
|-----|---------|------------------|------------|
| **AttributeUpdater.ets** | 状态管理 + 性能优化 | • 状态转换逻辑<br>• memo 优化标记<br>• 生命周期管理<br>• Native 交互 | 组件状态样式 |
| **PeerNode.ets** | 性能关键路径 | • 对象池<br>• 批量更新<br>• 序列化器复用<br>• 内存管理 | 所有组件的底层节点 |
| **customDialogController.ets** | 异步生命周期 | • 动画回调<br>• 节点挂载/卸载<br>• 系统事件拦截<br>• 资源清理 | 对话框、弹窗 |
| **extendableComponent.ets** | 扩展性设计 | • 抽象方法<br>• 扩展点<br>• 内部/公开 API 分离 | 自定义组件基类 |
| **nodeContainer.ets** | 树形结构管理 | • 子节点添加/删除<br>• 节点遍历<br>• 布局计算<br>• 脏标记传播 | 容器组件（Column, Row） |

这5个文件的处理流程：
```
arkgen 生成（低质量） → aftergen.js 删除 → 使用 handwritten 目录中的高质量版本
```

#### 第二类：从不生成的 Handwritten 文件（不需要替换操作）

| 文件 | 作用 | 为什么不生成 |
|-----|------|------------|
| **component/common.ets** | 核心接口定义（AttributeModifier, GestureModifier） | IDL 无法描述接口的语义约束 |
| **component/base.ets** | 基础组件类（CustomComponent, BaseCustomComponent） | 涉及框架级别的生命周期设计 |
| **ContentModifierHooks.ets** | ContentModifier 接口和 hook 函数 | Hook 函数的实现在 native 层 |
| **ArkAnimation.ets** | 动画相关的工具函数和类型 | 复杂的动画时序控制逻辑 |
| **ArkPageTransition.ets** | 页面转场动画 | 涉及路由系统和动画的协同 |
| **ArkPageTransitionData.ets** | 页面转场数据结构 | 特殊的数据结构设计 |
| **ArkStateStyle.ets** | 状态样式（CustomStyles 等） | 样式系统的扩展点 |
| **Router.ets** | 路由功能 | 与框架路由系统的深度集成 |
| **ForeignFunctions.ets** | 外部函数接口（enterForeignContext 等） | Stub 函数，实际实现在 C++ 层 |
| **resources.ets** | 资源处理工具 | 资源系统的特殊处理逻辑 |
| **extractors.ets** | 类型提取器 | 运行时类型检查和转换 |
| **TestComponent.ets** | 测试组件 | 仅用于测试，不来自 IDL |
| **index.ets** | 导出所有 handwritten 模块 | 模块导出的统一入口 |

这些文件的特点：
- arkgen 不会尝试生成它们
- 它们提供框架级别的基础设施
- 它们定义了生成代码依赖的核心接口和类型
- 无需删除操作，直接使用

---

## 四、完整的数据流

### 4.1 编译时数据流

```
┌─────────────────────────────────────────────────────────────┐
│ 步骤 1: arkgen 生成代码                                      │
│                                                             │
│ IDL 文件 → arkgen → 生成目录                                │
│                        ├── component/button.ets (保留)      │
│                        ├── AttributeUpdater.ets (将被删除)  │
│                        └── PeerNode.ets (将被删除)          │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ 步骤 2: aftergen.js 清理                                     │
│                                                             │
│ 读取 aftergen-config.json                                   │
│   ├── 删除 AttributeUpdater.ets                             │
│   ├── 删除 PeerNode.ets                                     │
│   └── 删除其他 handwritten 文件                             │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ 步骤 3: 编译器解析 import                                    │
│                                                             │
│ button.ets:                                                 │
│   import { AttributeUpdater } from "#handwritten"          │
│                                                             │
│ 编译器查找:                                                  │
│   1. 读取 ui2abcconfig.json                                 │
│   2. 找到映射: "#handwritten" → "external/.../handwritten" │
│   3. 加载: external/.../handwritten/AttributeUpdater.ets   │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ 步骤 4: 生成 ABC 字节码                                      │
│                                                             │
│ button.ets (生成) + AttributeUpdater.ets (手写)             │
│           ↓                                                 │
│     编译为 .abc 文件                                         │
└─────────────────────────────────────────────────────────────┘
```

### 4.2 运行时数据流

```
┌─────────────────────────────────────────────────────────────┐
│ 用户代码                                                     │
│                                                             │
│ class MyButtonUpdater extends AttributeUpdater<Button> {   │
│     applyPressedAttribute(instance: Button) {              │
│         instance.backgroundColor(Color.Red)                │
│     }                                                       │
│ }                                                           │
│                                                             │
│ Button("Click Me")                                          │
│     .attributeModifier(new MyButtonUpdater())              │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ 生成的代码 (button.ets)                                      │
│                                                             │
│ export class ArkButtonComponent {                           │
│     attributeModifier(value: AttributeModifier) {          │
│         this._modifier = value  // 保存用户的修改器         │
│         if (value.isUpdater()) {                           │
│             value.initializeModifier(this)                 │
│         }                                                   │
│     }                                                       │
│ }                                                           │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ Handwritten 代码 (AttributeUpdater.ets)                     │
│                                                             │
│ export class AttributeUpdater<T> {                          │
│     initializeModifier(instance: T) {                      │
│         this.attribute = instance                          │
│         this.applyNormalAttribute(instance)                │
│     }                                                       │
│                                                             │
│     applyPressedAttribute(instance: T) {                   │
│         // 子类实现的逻辑被调用                             │
│     }                                                       │
│ }                                                           │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ 框架运行时                                                   │
│                                                             │
│ 1. 监听用户按下按钮事件                                      │
│ 2. 检测到状态变化: Normal → Pressed                         │
│ 3. 调用: modifier.applyPressedAttribute(buttonInstance)    │
│ 4. 用户的 MyButtonUpdater.applyPressedAttribute 被执行     │
│ 5. 设置背景色为红色                                         │
│ 6. 触发重新渲染                                             │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ C++ 层 (ACE Engine)                                         │
│                                                             │
│ ButtonModifier::SetBackgroundColor(Color::Red)             │
│ FrameNode::MarkDirtyNode(PROPERTY_UPDATE_RENDER)           │
│ RenderPipeline::RequestFrame()                             │
└─────────────────────────────────────────────────────────────┘
```

---

## 五、实际案例分析

### 案例 1: Button 组件的完整流程

#### 阶段 1: IDL 定义
```idl
// etsgen/out/idl/arkui/component/button.idl
package arkui.component.button;

interface ButtonAttribute {
    [MethodFunc]
    ButtonAttribute type(ButtonType value);
    
    [MethodFunc]
    ButtonAttribute attributeModifier(AttributeModifier<ButtonAttribute> value);
}
```

#### 阶段 2: arkgen 生成
```typescript
// scraper/out/generated/.../component/button.ets (生成后)
import { AttributeModifier, AttributeUpdater } from "#handwritten"

export class ArkButtonComponent implements ButtonAttribute {
    public type(value: ButtonType): this {
        this.getPeer()?.setTypeAttribute(value)
        return this
    }
    
    public attributeModifier(
        value: AttributeModifier<ButtonAttribute> | undefined
    ): this {
        // ✓ 这部分代码保留
        // 依赖 handwritten 中的 AttributeModifier
        return this
    }
}
```

同时生成了（但会被删除）：
```typescript
// scraper/out/generated/.../AttributeUpdater.ets (自动生成，将被删除)
export class AttributeUpdater<T> {
    applyPressedAttribute(instance: T): void {}
    // 简单实现，缺少优化
}
```

#### 阶段 3: aftergen.js 删除
```bash
node ../tools/aftergen.js /home/wentao/repo/idlize/scraper/out/generated

# 输出：
# Deleted file: .../generated/AttributeUpdater.ets
# Deleted file: .../generated/PeerNode.ets
# File cleanup completed
```

#### 阶段 4: 编译时链接
```json
// ui2abcconfig.json
{
    "paths": {
        "#handwritten": ["../../external/arkoala-arkts/arkui/sdk/handwritten"]
    }
}
```

编译器解析：
```
button.ets: import { AttributeUpdater } from "#handwritten"
    ↓
查找 ui2abcconfig.json
    ↓
找到映射: #handwritten → external/.../handwritten
    ↓
加载: external/.../handwritten/AttributeUpdater.ets (手写版本)
```

#### 阶段 5: 用户使用
```typescript
// 用户代码
import { Button } from '@arkoala/arkui'
import { AttributeUpdater } from '@arkoala/arkui'

class PressedButtonStyle extends AttributeUpdater<ButtonAttribute> {
    applyPressedAttribute(instance: ButtonAttribute): void {
        instance.type(ButtonType.Capsule)
        instance.backgroundColor(Color.Red)
    }
    
    applyNormalAttribute(instance: ButtonAttribute): void {
        instance.type(ButtonType.Normal)
        instance.backgroundColor(Color.Blue)
    }
}

// 使用
Button((attr) => {
    attr.attributeModifier(new PressedButtonStyle())
}, "Press Me")
```

运行时行为：
```
用户按下按钮
    ↓
ArkTS Runtime 检测到 Pressed 事件
    ↓
调用 modifier.applyPressedAttribute(buttonInstance)
    ↓
PressedButtonStyle.applyPressedAttribute 执行
    ↓
设置 type = Capsule, backgroundColor = Red
    ↓
PeerNode 序列化属性
    ↓
通过 InteropModule 传递到 C++
    ↓
ButtonModifier::SetType(Capsule)
ButtonModifier::SetBackgroundColor(Red)
    ↓
FrameNode 标记脏节点
    ↓
触发重新渲染
```

### 案例 2: ContentModifier 的工作原理

#### 生成的代码
```typescript
// generated/component/button.ets
import { ContentModifier, hookButtonContentModifier } from "#handwritten"

export class ArkButtonComponent {
    public contentModifier(value: ContentModifier<ButtonConfiguration> | undefined): this {
        if (this.checkPriority("contentModifier")) {
            hookButtonContentModifier(this, value)  // 调用 handwritten 中的 hook
        }
        return this
    }
}
```

#### Handwritten 中的实现
```typescript
// handwritten/ContentModifierHooks.ets
export interface ContentModifier<T> {
    applyContent(): WrappedBuilder<Array<T>>
}

// 这个函数是 stub，实际由 C++ 层实现
export function hookButtonContentModifier(
    receiver: object,
    value?: ContentModifier<object>
) {
    // 实际实现在 native 层
    // C++ 代码会：
    // 1. 获取 ContentModifier 的 applyContent 方法
    // 2. 调用获取 Builder 函数
    // 3. 将 Builder 注册到组件的渲染流程中
}
```

#### 用户使用
```typescript
// 用户代码
class MyButtonContent implements ContentModifier<ButtonConfiguration> {
    applyContent(): WrappedBuilder<Array<ButtonConfiguration>> {
        return wrapBuilder((config: ButtonConfiguration[]) => {
            // 自定义按钮内容
            Text(config[0].label)
            Image($r('app.media.icon'))
        })
    }
}

Button((attr) => {
    attr.contentModifier(new MyButtonContent())
}, "Custom")
```

---

## 六、总结

### 6.1 Handwritten 机制的核心价值

| 维度 | 自动生成 | Handwritten | 结合效果 |
|-----|---------|-------------|---------|
| **开发效率** | 快速生成重复代码 | 专注核心逻辑 | 最大化效率 |
| **性能** | 基本实现 | 关键路径优化 | 生产级性能 |
| **扩展性** | 固定模式 | 预留扩展点 | 灵活可扩展 |
| **维护性** | 自动更新 | 人工维护关键部分 | 平衡稳定性 |

### 6.2 替换时机总结

```
T0: arkgen 开始
    ├── 生成所有代码（包括低质量的 handwritten 部分）
    └── 完成时间：~30秒

T1: arkgen 完成 → T2: aftergen 开始
    ├── 间隔：立即
    └── 触发：go-main.sh 脚本

T2: aftergen 执行
    ├── 删除 5 个自动生成的文件
    └── 完成时间：~1秒

T3: 编译时
    ├── 编译器通过路径映射找到手写版本
    └── 链接：生成代码 + handwritten 代码

T4: 运行时
    └── 生成代码和手写代码协同工作
```

### 6.3 替换原因总结

**核心原因**：自动生成系统无法产生"生产级质量"的关键基础设施代码

**注意**：只有 **5个文件** 需要替换操作，其他 handwritten 文件从不生成

具体原因：
1. ✗ **无法表达复杂逻辑**：状态管理、异步控制、生命周期
2. ✗ **无法进行性能优化**：对象池、批量更新、内存布局
3. ✗ **无法处理特殊场景**：动画回调、系统事件、资源管理
4. ✗ **无法设计扩展性**：抽象方法、扩展点、API 边界
5. ✗ **无法深度集成**：与 Runtime、Native 层的紧密耦合

**两类 Handwritten 文件**：
- **需要替换的5个**：arkgen 会生成低质量版本 → 必须删除 → 使用高质量手写版本
- **其他10+个**：arkgen 从不生成 → 直接使用手写版本

### 6.4 设计哲学

**自动生成 + 手写 = 完整系统**

```
┌─────────────────┐         ┌─────────────────┐
│   自动生成部分   │         │  Handwritten    │
│                 │         │                 │
│ • 组件接口      │         │ • 状态管理      │
│ • 序列化代码    │ ──协同─→ │ • 性能优化      │
│ • 类型定义      │         │ • 生命周期      │
│ • 重复性工作    │         │ • 扩展性设计    │
└─────────────────┘         └─────────────────┘
        ↓                           ↓
    90% 代码量                   10% 代码量
    标准化、可预测              关键、需优化
```

### 6.5 最佳实践

1. **不要修改生成的代码**
   - 修改会在下次生成时丢失
   - 应该修改 IDL 或生成器配置

2. **谨慎修改 handwritten 代码**
   - 这些是核心基础设施
   - 影响所有生成的组件
   - 需要充分测试

3. **扩展时优先选择**
   - 简单重复 → 扩展 IDL + 重新生成
   - 复杂逻辑 → 添加新的 handwritten 模块
   - 特殊场景 → 继承 handwritten 基类

4. **维护 aftergen-config.json**
   - 添加新的核心类时更新配置
   - 确保自动生成版本被正确删除

---

## 附录

### A. 完整的文件清单

#### 生成且保留的文件
```
generated/
├── component/
│   ├── button.ets                # ✓ 生成并保留
│   ├── image.ets                 # ✓ 生成并保留
│   ├── text.ets                  # ✓ 生成并保留
│   └── ... (150+ 文件)
├── framework/
│   ├── ohos.base.ets             # ✓ 生成并保留
│   └── ...
└── enums.ets                     # ✓ 生成并保留
```

#### 生成但被删除的文件（需要替换）
```
generated/ (这些文件生成后立即被 aftergen.js 删除)
├── AttributeUpdater.ets                   ✗ 生成 → 删除 → 用 handwritten 版本
├── PeerNode.ets                           ✗ 生成 → 删除 → 用 handwritten 版本
└── component/
    ├── customDialogController.ets         ✗ 生成 → 删除 → 用 handwritten 版本
    ├── extendableComponent.ets            ✗ 生成 → 删除 → 用 handwritten 版本
    └── nodeContainer.ets                  ✗ 生成 → 删除 → 用 handwritten 版本
```

#### Handwritten 文件（预先存在，分两类）

**第一类：替换自动生成版本的文件**（对应上面被删除的5个文件）
```
handwritten/
├── AttributeUpdater.ets                   # 手写高质量版本（替换生成版本）
├── component/
│   ├── customDialogController.ets        # 手写高质量版本（替换生成版本）
│   ├── extendableComponent.ets           # 手写高质量版本（替换生成版本）
│   └── nodeContainer.ets                 # 手写高质量版本（替换生成版本）
└── (PeerNode.ets 在不同位置: src/PeerNode.ets)
```

**第二类：从不生成的纯手写文件**
```
handwritten/
├── index.ets                              # 模块导出入口（从不生成）
├── component/
│   ├── common.ets                         # 核心接口定义（从不生成）
│   └── base.ets                           # 基础组件类（从不生成）
├── ContentModifierHooks.ets               # ContentModifier 接口（从不生成）
├── ArkStateStyle.ets                      # 状态样式（从不生成）
├── ForeignFunctions.ets                   # 外部函数接口（从不生成）
├── ArkAnimation.ets                       # 动画工具（从不生成）
├── ArkPageTransition.ets                  # 页面转场（从不生成）
├── ArkPageTransitionData.ets              # 转场数据（从不生成）
├── Router.ets                             # 路由功能（从不生成）
├── resources.ets                          # 资源处理（从不生成）
├── extractors.ets                         # 类型提取（从不生成）
└── TestComponent.ets                      # 测试组件（从不生成）
```

**两类文件的关键区别**：
- **第一类**：arkgen **会生成** → aftergen.js **删除** → 使用手写版本
- **第二类**：arkgen **不会生成** → 直接使用手写版本

### B. 相关配置文件

```json
// scraper/aftergen-config.json
{
    "removehandwritten": [
        "AttributeUpdater.ets",
        "PeerNode.ets",
        "component/customDialogController.ets",
        "component/extendableComponent.ets",
        "component/nodeContainer.ets"
    ]
}
```

```json
// scraper/out/ui2abcconfig.json
{
    "compilerOptions": {
        "paths": {
            "#handwritten": ["../../external/arkoala-arkts/arkui/sdk/handwritten"],
            "#components": ["./framework/arkts"],
            "@koalaui/interop": ["../../external/interop/src/arkts"]
        }
    }
}
```

---

*文档生成日期: 2025-10-23*
*基于 CBG/IDLize 项目*

