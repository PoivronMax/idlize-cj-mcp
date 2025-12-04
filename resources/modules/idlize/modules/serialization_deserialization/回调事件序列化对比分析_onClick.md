# ArkTS vs Cangjie 回调事件序列化能力对比分析 - onClick 案例研究

## 概述

本文档深入分析 ArkTS 和 Cangjie 在回调事件(如 `onClick`)处理方面的序列化能力差异。由于 ArkTS 和 Cangjie 共享同一套 C++ 侧实现,因此本文重点对比两种语言前端的实现差异。

**关键说明**: 
- ArkTS 和 Cangjie 使用**相同的 C++ 层实现**
- 差异主要体现在各自的**前端语言绑定**和**序列化机制**上
- C++ 层代码位于: `cbg/idlize/external/arkoala-arkts/framework/native/src/generated/`

## 目录

- [第一部分: ArkTS 回调事件处理机制](#第一部分-arkts-回调事件处理机制)
- [第二部分: Cangjie 回调事件当前实现](#第二部分-cangjie-回调事件当前实现)

---

## 第一部分: ArkTS 回调事件处理机制

### 1.1 完整的工作流程图

```
┌────────────────────────────────────────────────────────────────┐
│                   用户代码 (ArkTS)                              │
│   Button("Click me").onClick((event: ClickEvent) => {          │
│       console.log(`Clicked at (${event.x}, ${event.y})`)       │
│   })                                                           │
└───────────────────────┬────────────────────────────────────────┘
                        │ 1. 回调函数注册
                        ↓
┌────────────────────────────────────────────────────────────────┐
│          CallbackRegistry.wrap() (ArkTS 前端)                  │
│   - 分配 callbackId: 1024                                      │
│   - 存储: Map<1024, CallbackRecord>                            │
│   📁 cbg/idlize/external/interop/src/arkts/callback.ts         │
└───────────────────────┬────────────────────────────────────────┘
                        │ 2. 序列化回调信息
                        ↓
┌────────────────────────────────────────────────────────────────┐
│     SerializerBase.holdAndWriteCallback() (ArkTS)              │
│   序列化格式 (36 字节):                                         │
│   [OBJECT:107][resourceId:1024][hold:0][release:0][call:0]    │
│   📁 cbg/idlize/external/interop/src/arkts/SerializerBase.ts   │
└───────────────────────┬────────────────────────────────────────┘
                        │ 3. FFI 调用
                        ↓
┌────────────────────────────────────────────────────────────────┐
│   ArkUIGeneratedNativeModule._CommonMethod_setOnClick()        │
│   📁 生成代码: component/common.ets                             │
└───────────────────────┬────────────────────────────────────────┘
                        │ 4. 传递到 C++ 层 (共享实现)
                        ↓
┌────────────────────────────────────────────────────────────────┐
│          C++ 层接收和存储 (ArkTS & Cangjie 共享)               │
│   - 反序列化 buffer: [107][1024][0][0][0]                     │
│   - 存储 callbackId: 1024 到组件属性                           │
│   📁 cbg/idlize/external/arkoala-arkts/framework/native/src/   │
│      generated/bridge_generated.cc                             │
│   📁 cbg/idlize/external/arkoala-arkts/framework/native/src/   │
│      generated/real_impl.cc                                    │
└───────────────────────┬────────────────────────────────────────┘
                        │ 5. 用户点击按钮
                        ↓
┌────────────────────────────────────────────────────────────────┐
│          C++ 层构造和序列化 ClickEvent (共享)                   │
│   - 创建 ClickEvent: x=100, y=200, timestamp=...              │
│   - 序列化为 buffer: [OBJECT][x:100][y:200][...]              │
│   📁 同上 C++ 文件                                              │
└───────────────────────┬────────────────────────────────────────┘
                        │ 6. 回调到 ArkTS 前端
                        ↓
┌────────────────────────────────────────────────────────────────┐
│         callCallback(id=1024, buffer, length) (ArkTS)          │
│   1) CallbackRegistry.call(1024, buffer, length)              │
│   2) 查找 callback: Map.get(1024) → callback 函数              │
│   3) 反序列化: buffer → ClickEvent 对象                        │
│   4) 执行: callback(clickEvent)                                │
│   📁 cbg/idlize/external/interop/src/arkts/callback.ts         │
└────────────────────────────────────────────────────────────────┘
```

### 1.2 回调注册机制

#### 1.2.1 CallbackRegistry 实现

**文件位置**: `cbg/idlize/external/interop/src/arkts/callback.ts`

```typescript
/*
 * Copyright (c) 2022-2024 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

import { KUint8ArrayPtr, KSerializerBuffer } from "./InteropTypes"
import { int32 } from "@koalaui/common"

// 回调函数类型定义
export type CallbackType = (args: KSerializerBuffer, length: int32) => int32

// 回调记录类
class CallbackRecord {
    public readonly callback: CallbackType
    public readonly autoDisposable: boolean  // 是否自动释放
    
    constructor(callback: CallbackType, autoDisposable: boolean) {
        this.callback = callback
        this.autoDisposable = autoDisposable
    }
}

// 回调注册中心（单例）
class CallbackRegistry {
    static INSTANCE = new CallbackRegistry()
    
    private callbacks = new Map<int32, CallbackRecord>()
    private id = 1024  // 起始 ID,避免与系统回调冲突
    
    constructor() {
        // 注册 ID=0 为空回调,用于调试
        this.callbacks.set(0, new CallbackRecord(
            (args: KSerializerBuffer, length: int32): int32 => {
                console.log(`Callback 0 called with args = ${args} and length = ${length}`)
                throw new Error(`Null callback called`)
            }, false)
        )
    }
    
    // 注册回调,返回唯一 ID
    wrap(callback: CallbackType, autoDisposable: boolean): int32 {
        const id = this.id++  // 自增分配 ID
        this.callbacks.set(id, new CallbackRecord(callback, autoDisposable))
        return id
    }
    
    // 注册系统回调(指定 ID)
    wrapSystem(id: int32, callback: CallbackType, autoDisposable: boolean): int32 {
        this.callbacks.set(id, new CallbackRecord(callback, autoDisposable))
        return id
    }
    
    // 调用回调
    call(id: int32, args: KSerializerBuffer, length: int32): int32 {
        const record = this.callbacks.get(id)
        if (!record) {
            console.log(`Callback ${id} is not known`)
            throw new Error(`Disposed or unwrapped callback called (id = ${id})`)
        }
        // 如果是单次回调,执行后自动释放
        if (record.autoDisposable) {
            this.dispose(id)
        }
        return record.callback(args, length)
    }
    
    // 释放回调
    dispose(id: int32) {
        this.callbacks.delete(id)
    }
}

// 公开接口
export function wrapCallback(callback: CallbackType, autoDisposable: boolean = true): int32 {
    return CallbackRegistry.INSTANCE.wrap(callback, autoDisposable)
}

export function wrapSystemCallback(id:int32, callback: CallbackType): int32 {
    return CallbackRegistry.INSTANCE.wrapSystem(id, callback, false)
}

export function disposeCallback(id: int32) {
    CallbackRegistry.INSTANCE.dispose(id)
}

export function callCallback(id: int32, args: KSerializerBuffer, length: int32): int32 {
    return CallbackRegistry.INSTANCE.call(id, args, length)
}
```

**关键特性**:
- ✅ **单例模式**: 全局唯一的回调注册中心
- ✅ **自增 ID**: 从 1024 开始,避免与系统保留 ID 冲突
- ✅ **自动释放**: `autoDisposable=true` 时,回调执行一次后自动销毁
- ✅ **类型安全**: 使用 `Map<int32, CallbackRecord>` 强类型存储
- ✅ **严格错误处理**: 未知回调 ID 会抛出异常

#### 1.2.2 回调注册过程详解

**从用户代码到 CallbackRegistry 的完整流程**

```typescript
// ============ 步骤 1: 用户代码 ============
Button("Click me").onClick((event: ClickEvent) => {
    console.log(`Clicked at (${event.x}, ${event.y})`)
})

// ============ 步骤 2: 组件方法调用 ============
// onClick() 方法实现 (生成代码)
public onClick(value: ((event: ClickEvent) => void) | undefined): this {
    if (this.checkPriority("onClick")) {
        const value_casted = value as ((event: ClickEvent) => void) | undefined
        // 调用 peer 对象的 setOnClickAttribute 方法
        this.getPeer()?.setOnClickAttribute(value_casted)
        return this
    }
    return this
}

// ============ 步骤 3: setOnClickAttribute 实现 ============
// 文件: component/common.ets (生成代码)
setOnClickAttribute(value: ((event: ClickEvent) => void) | undefined): void {
    const thisSerializer: SerializerBase = SerializerBase.hold()
    
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const valueTmpValue = value!
        
        // 🔑 关键步骤: 调用 holdAndWriteCallback
        // 这里会触发回调的注册
        thisSerializer.holdAndWriteCallback(valueTmpValue)
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    
    ArkUIGeneratedNativeModule._CommonMethod_setOnClick(
        this.peer.ptr,
        thisSerializer.asBuffer(),
        thisSerializer.length()
    )
    
    thisSerializer.release()
}

// ============ 步骤 4: holdAndWriteCallback 实现 ============
// 文件: SerializerBase.ts
final holdAndWriteCallback(
    callback: object,  // 这里的 callback 就是用户的 lambda 函数
    hold: pointer = 0,
    release: pointer = 0,
    call: pointer = 0,
    callSync: pointer = 0
): ResourceId {
    // 🔑 关键步骤: 调用 ResourceHolder.registerAndHold
    // 这会将用户的 lambda 函数注册到资源管理器
    const resourceId = ResourceHolder.instance().registerAndHold(callback)
    
    // 记录资源 ID
    this.addHeldResource(resourceId)
    
    // 序列化回调信息
    this.writeInt32(resourceId)
    this.writePointer(hold)
    this.writePointer(release)
    this.writePointer(call)
    this.writePointer(callSync)
    
    return resourceId
}

// ============ 步骤 5: ResourceHolder.registerAndHold ============
// 文件: ResourceManager.ts
public registerAndHold(resource: object): ResourceId {
    const resourceId = ResourceHolder.nextResourceId++
    
    // 🔑 关键步骤: 存储回调对象
    // resource 就是用户的 lambda 函数
    this.resources.set(resourceId, {
        resource: resource,      // 存储原始回调函数
        holdersCount: 1          // 初始引用计数为 1
    })
    
    return resourceId  // 返回分配的 ID (如 1024)
}
```

**关键说明**:

1. **用户 lambda 函数的存储位置**:
   ```typescript
   // 用户的原始 lambda
   (event: ClickEvent) => {
       console.log(`Clicked at (${event.x}, ${event.y})`)
   }
   
   // 被存储在 ResourceHolder 的 Map 中
   resources.set(1024, {
       resource: <用户的 lambda 函数>,
       holdersCount: 1
   })
   ```

2. **回调包装发生的时机**:
   - **注册时不包装**: 用户 lambda 直接存储到 `ResourceHolder`
   - **调用时才包装**: C++ 层回调时,才从 `ResourceHolder` 取出并包装

3. **实际的回调包装逻辑**:
   ```typescript
   // C++ 层回调到 ArkTS 时的入口
   // 文件: callback.ts
   export function callCallback(id: int32, args: KSerializerBuffer, length: int32): int32 {
       // 1. 从 ResourceHolder 获取用户的 lambda
       const userCallback = ResourceHolder.instance().get(id) as ((event: ClickEvent) => void)
       
       if (!userCallback) {
           throw new Error(`Callback ${id} not found`)
       }
       
       // 2. 反序列化事件参数
       const deserializer = new DeserializerBase(args, length)
       const event = ClickEvent_deserializer.read(deserializer)
       
       // 3. 调用用户的 lambda
       userCallback(event)
       
       return 0
   }
   ```

4. **为什么不使用 CallbackRegistry**:
   - 上面展示的 `CallbackRegistry` 是更底层的回调机制
   - 对于用户 lambda,ArkTS 使用 `ResourceHolder` 管理
   - `ResourceHolder` 提供了引用计数的资源管理能力
   - `CallbackRegistry` 主要用于系统级回调和特殊场景

5. **完整的数据流**:
   ```
   用户 lambda
      ↓
   onClick(lambda)
      ↓
   setOnClickAttribute(lambda)
      ↓
   holdAndWriteCallback(lambda)
      ↓
   ResourceHolder.registerAndHold(lambda)
      ↓
   Map.set(1024, {resource: lambda, holdersCount: 1})
      ↓
   返回 resourceId = 1024
      ↓
   序列化: [OBJECT][1024][0][0][0][0]
      ↓
   传递到 C++ 层,存储 callbackId = 1024
      ↓
   (用户点击按钮)
      ↓
   C++ 层调用: callCallback(1024, eventBuffer, length)
      ↓
   ResourceHolder.get(1024) → 获取 lambda
      ↓
   反序列化 eventBuffer → ClickEvent 对象
      ↓
   执行 lambda(clickEvent)
   ```

### 1.3 回调序列化机制

#### 1.3.1 holdAndWriteCallback 实现

**文件位置**: `cbg/idlize/external/interop/src/arkts/SerializerBase.ts`

```typescript
final holdAndWriteCallback(
    callback: object, 
    hold: pointer = 0,      // 资源持有函数指针(可选)
    release: pointer = 0,   // 资源释放函数指针(可选)
    call: pointer = 0,      // 同步调用函数指针(可选)
    callSync: pointer = 0   // 同步调用函数指针(可选,备用)
): ResourceId {
    // 1. 注册回调到资源管理器,获得 resourceId
    const resourceId = ResourceHolder.instance().registerAndHold(callback)
    
    // 2. 记录已持有的资源(用于后续自动释放)
    this.addHeldResource(resourceId)
    
    // 3. 序列化回调信息(共 36 字节)
    this.writeInt32(resourceId)    // 4 字节: 回调 ID
    this.writePointer(hold)        // 8 字节: hold 函数指针
    this.writePointer(release)     // 8 字节: release 函数指针
    this.writePointer(call)        // 8 字节: call 函数指针
    this.writePointer(callSync)    // 8 字节: callSync 函数指针
    
    return resourceId
}

// 辅助方法: 记录持有的资源
private final addHeldResource(resourceId: ResourceId) {
    if (this.heldResourcesCount >= this.heldResources.length)
        this.heldResources.push(resourceId)
    else
        this.heldResources[this.heldResourcesCount] = resourceId
    this.heldResourcesCount++
}

// 辅助方法: 释放持有的资源
private final releaseResources() {
    if (this.heldResourcesCount == 0) return
    for (let i = 0; i < this.heldResourcesCount; i++) {
        InteropNativeModule._ReleaseCallbackResource(this.heldResources[i])
    }
    this.heldResourcesCount = 0
}
```

**序列化格式详解**:

```
字节偏移  |  字节数  |  字段名      |  说明
----------|---------|-------------|----------------------------------
0         |  1      |  Type Tag   |  RuntimeType.OBJECT (107)
1         |  4      |  resourceId |  回调 ID (如 1024)
5         |  8      |  hold       |  资源持有函数指针 (通常为 0)
13        |  8      |  release    |  资源释放函数指针 (通常为 0)
21        |  8      |  call       |  同步调用函数指针 (通常为 0)
29        |  8      |  callSync   |  同步调用备用指针 (通常为 0)
----------|---------|-------------|----------------------------------
总计      |  37     |             |  1 + 36 字节
```

**注意**: 
- `hold`/`release`/`call`/`callSync` 指针在大多数场景下都是 0
- 这些指针主要用于 C++ 层的资源生命周期管理
- ArkTS 端通常不需要提供这些指针

### 1.4 onClick 实际使用示例

#### 1.4.1 生成的组件代码

**文件位置**: `cbg/idlize/scraper/out/generated/sig/arkoala-arkts/arkui/generated/component/saveButton.ets`

```typescript
// SaveButton 组件的 onClick 属性设置方法
setOnClickAttribute(value: SaveButtonCallback | undefined): void {
    // 1. 获取序列化器实例
    const thisSerializer: SerializerBase = SerializerBase.hold()
    
    if (value !== undefined) {
        // 2. 写入类型标记 (RuntimeType.OBJECT = 107)
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        
        const valueTmpValue = value!
        
        // 3. 序列化回调函数 (关键调用)
        //    - 注册回调到 CallbackRegistry
        //    - 序列化 resourceId 和资源管理指针
        thisSerializer.holdAndWriteCallback(valueTmpValue)
    } else {
        // undefined 处理
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    
    // 4. 调用 C++ Native 方法
    ArkUIGeneratedNativeModule._SaveButtonAttribute_setOnClick(
        this.peer.ptr,                  // 组件 C++ peer 对象指针
        thisSerializer.asBuffer(),      // 序列化 buffer
        thisSerializer.length()         // buffer 长度
    )
    
    // 5. 释放序列化器
    thisSerializer.release()
}
```

#### 1.4.2 用户代码调用流程

```typescript
// 用户代码
SaveButton({ icon: SaveIconStyle.FULL_FILLED })
    .onClick((event: SaveButtonClickEvent, result: SaveButtonOnClickResult) => {
        console.log("Button clicked!")
        console.log("Click event:", event)
    })

// 实际执行流程:
// 1. lambda 函数传递给 onClick() 方法
// 2. onClick() 内部调用 setOnClickAttribute(lambda)
// 3. CallbackRegistry.wrap(lambda) → 获得 ID 1024
// 4. holdAndWriteCallback() → 序列化 [107][1024][0][0][0][0]
// 5. C++ 层接收并存储 callbackId = 1024
```

### 1.5 事件触发和回调执行

#### 1.5.1 C++ 层回调前端

**文件位置**: `cbg/idlize/external/arkoala-arkts/framework/native/src/generated/bridge_generated.cc`

```cpp
// C++ 层触发回调的流程(简化示例)
void TriggerClickEvent(int32_t callbackId, float x, float y) {
    // 1. 创建序列化器
    SerializerBase serializer;
    
    // 2. 序列化事件对象
    serializer.writeInt8(RuntimeType::OBJECT);
    serializer.writeFloat64(x);    // event.x
    serializer.writeFloat64(y);    // event.y
    // ... 序列化其他事件属性
    
    // 3. 调用 ArkTS 回调
    int32_t result = CallArkTSCallback(
        callbackId,               // 回调 ID (1024)
        serializer.asBuffer(),    // 序列化的事件数据
        serializer.length()       // 数据长度
    );
}
```

#### 1.5.2 ArkTS 端反序列化和执行

**文件位置**: `cbg/idlize/external/interop/src/arkts/callback.ts`

```typescript
// 全局入口函数(由 C++ 层调用)
export function callCallback(id: int32, args: KSerializerBuffer, length: int32): int32 {
    return CallbackRegistry.INSTANCE.call(id, args, length)
}

// CallbackRegistry.call 实现
call(id: int32, args: KSerializerBuffer, length: int32): int32 {
    // 1. 查找回调函数
    const record = this.callbacks.get(id)
    if (!record) {
        console.log(`Callback ${id} is not known`)
        throw new Error(`Disposed or unwrapped callback called (id = ${id})`)
    }
    
    // 2. 自动释放(如果需要)
    if (record.autoDisposable) {
        this.dispose(id)
    }
    
    // 3. 执行回调
    //    注意: 这里的 callback 已经包含了反序列化逻辑
    //    生成代码会在注册时包装用户 lambda
    return record.callback(args, length)
}
```

#### 1.5.3 用户回调的包装(生成代码)

```typescript
// 生成的包装代码(概念示例)
function wrapClickEventCallback(userCallback: (event: ClickEvent) => void): CallbackType {
    return (args: KSerializerBuffer, length: int32): int32 => {
        // 1. 创建反序列化器
        const deserializer = new DeserializerBase(args, length)
        
        // 2. 读取类型标记
        const runtimeType = deserializer.readInt8().toInt()
        if (runtimeType !== RuntimeType.OBJECT) {
            throw new Error("Expected OBJECT type")
        }
        
        // 3. 反序列化 ClickEvent 对象
        const event = new ClickEvent()
        event.x = deserializer.readFloat64()
        event.y = deserializer.readFloat64()
        // ... 反序列化其他属性
        
        // 4. 调用用户回调
        userCallback(event)
        
        // 5. 返回 0 表示成功
        return 0
    }
}
```

### 1.6 Promise 回调封装

#### 1.6.1 Promise 回调实现

**文件位置**: `cbg/idlize/external/interop/src/arkts/SerializerBase.ts`

```typescript
// 返回 Promise 的回调封装
final holdAndWriteCallbackForPromise<T>(
    hold: pointer = 0, 
    release: pointer = 0, 
    call: pointer = 0
): [Promise<T>, ResourceId] {
    let resourceId: ResourceId = 0
    
    // 创建 Promise
    const promise = new Promise<T>((resolve, reject) => {
        // 包装用户 resolve/reject 为 callback
        const callback = (value?: T | undefined, err?: string[] | undefined) => {
            if (err !== undefined)
                reject(new Error(err!.join(';')))  // 错误处理
            else
                resolve(value!)  // 成功返回
        }
        // 注册并序列化回调
        resourceId = this.holdAndWriteCallback(callback, hold, release, call)
    })
    
    return [promise, resourceId]
}

// 返回 Promise<void> 的回调封装
final holdAndWriteCallbackForPromiseVoid(
    hold: pointer = 0, 
    release: pointer = 0, 
    call: pointer = 0
): [Promise<void>, ResourceId] {
    let resourceId: ResourceId = 0
    
    const promise = new Promise<void>((resolve, reject) => {
        const callback = (err?: string[] | undefined) => {
            if (err !== undefined)
                reject(new Error(err!.join(';')))
            else
                resolve(Promise.resolve())
        }
        resourceId = this.holdAndWriteCallback(callback, hold, release, call)
    })
    
    return [promise, resourceId]
}
```

#### 1.6.2 Promise 使用示例

```typescript
// 异步 API 使用 Promise 回调
async function readFileAsync(path: string): Promise<string> {
    const serializer = SerializerBase.hold()
    
    // 序列化文件路径
    serializer.writeString(path)
    
    // 创建 Promise 回调
    const [promise, resourceId] = serializer.holdAndWriteCallbackForPromise<string>()
    
    // 调用 Native 方法
    FileSystemNativeModule._ReadFile(serializer.asBuffer(), serializer.length())
    
    serializer.release()
    
    // 返回 Promise,可以用 await
    return promise
}

// 用户代码
const content = await readFileAsync("/data/config.json")
console.log("File content:", content)
```

### 1.7 资源管理

#### 1.7.1 ResourceHolder 实现

**文件位置**: `cbg/idlize/external/interop/src/arkts/ResourceManager.ts`

```typescript
// 资源信息
interface ResourceInfo {
    resource: object      // 资源对象(如回调函数)
    holdersCount: int32   // 引用计数
}

// 资源持有者(单例)
export class ResourceHolder {
    private static _instance: ResourceHolder
    
    private resources = new Map<ResourceId, ResourceInfo>()
    static nextResourceId: ResourceId = 1
    
    static instance(): ResourceHolder {
        if (!ResourceHolder._instance) {
            ResourceHolder._instance = new ResourceHolder()
        }
        return ResourceHolder._instance
    }
    
    // 注册并持有资源
    public registerAndHold(resource: object): ResourceId {
        const resourceId = ResourceHolder.nextResourceId++
        this.resources.set(resourceId, {
            resource: resource,
            holdersCount: 1  // 初始引用计数为 1
        })
        return resourceId
    }
    
    // 增加引用计数
    public hold(resourceId: ResourceId): void {
        const info = this.resources.get(resourceId)
        if (info) {
            info.holdersCount++
        }
    }
    
    // 减少引用计数,为 0 时释放
    public release(resourceId: ResourceId): void {
        const info = this.resources.get(resourceId)
        if (info) {
            info.holdersCount--
            if (info.holdersCount <= 0) {
                this.resources.delete(resourceId)
            }
        }
    }
    
    // 获取资源
    public get(resourceId: ResourceId): object | undefined {
        return this.resources.get(resourceId)?.resource
    }
}
```

---

## 第二部分: Cangjie 回调事件当前实现

### 2.1 Cangjie 完整工作流程

```
┌────────────────────────────────────────────────────────────────┐
│                   用户代码 (Cangjie)                            │
│   Button("Click me").onClick({event: ClickEvent =>             │
│       println("Clicked at (${event.x}, ${event.y})")           │
│   })                                                           │
└───────────────────────┬────────────────────────────────────────┘
                        │ 1. 回调函数注册
                        ↓
┌────────────────────────────────────────────────────────────────┐
│       CallbackRegistry.wrap() (Cangjie 前端)                   │
│   - 分配 callbackId: 1024                                      │
│   - 存储: HashMap<1024, CallbackRecord>                        │
│   📁 cbg/idlize/external/interop/src/cangjie/InteropOps.cj     │
└───────────────────────┬────────────────────────────────────────┘
                        │ 2. 序列化回调信息
                        ↓
┌────────────────────────────────────────────────────────────────┐
│    SerializerBase.holdAndWriteCallback() (Cangjie)             │
│   序列化格式 (36 字节): 与 ArkTS 相同                           │
│   [OBJECT:107][resourceId:1024][hold:0][release:0][call:0]    │
│   📁 cbg/idlize/external/interop/src/cangjie/SerializerBase.cj │
└───────────────────────┬────────────────────────────────────────┘
                        │ 3. FFI 调用
                        ↓
┌────────────────────────────────────────────────────────────────┐
│   InteropNativeModule (Cangjie FFI 绑定)                       │
│   📁 cbg/idlize/external/interop/src/cangjie/                  │
│      InteropNativeModule.cj                                    │
└───────────────────────┬────────────────────────────────────────┘
                        │ 4. 传递到 C++ 层 (与 ArkTS 共享)
                        ↓
┌────────────────────────────────────────────────────────────────┐
│          C++ 层接收和存储 (ArkTS & Cangjie 共享)               │
│   - 反序列化 buffer: [107][1024][0][0][0]                     │
│   - 存储 callbackId: 1024 到组件属性                           │
│   📁 cbg/idlize/external/arkoala-arkts/framework/native/src/   │
│      generated/bridge_generated.cc                             │
└───────────────────────┬────────────────────────────────────────┘
                        │ 5. 用户点击按钮
                        ↓
┌────────────────────────────────────────────────────────────────┐
│          C++ 层构造和序列化 ClickEvent (共享)                   │
│   - 创建 ClickEvent: x=100, y=200, timestamp=...              │
│   - 序列化为 buffer: [OBJECT][x:100][y:200][...]              │
└───────────────────────┬────────────────────────────────────────┘
                        │ 6. 回调到 Cangjie 前端
                        ↓
┌────────────────────────────────────────────────────────────────┐
│      callCallback(id=1024, buffer, length) (Cangjie)           │
│   1) CallbackRegistry.call(1024, buffer, length)              │
│   2) 查找 callback: HashMap.get(1024) → callback 函数          │
│   3) 反序列化: buffer → ClickEvent 对象                        │
│   4) 执行: callback(clickEvent)                                │
│   📁 cbg/idlize/external/interop/src/cangjie/InteropOps.cj     │
└────────────────────────────────────────────────────────────────┘
```

### 2.2 Cangjie 回调注册机制实现

#### 2.2.1 CallbackRegistry 当前实现

**文件位置**: `cbg/idlize/external/interop/src/cangjie/InteropOps.cj`

```cangjie
/*
 * Copyright (c) 2024 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 */
package Interop

import std.collection.*

// 回调函数类型定义
public type CallbackType = (args: KSerializerBuffer, length: Int32) -> Int32

// 回调记录类
class CallbackRecord {
    let callback: CallbackType
    let autoDisposable: Bool
    
    init(callback: CallbackType, autoDisposable: Bool) {
        this.callback = callback
        this.autoDisposable = autoDisposable
    }
}

// 回调注册中心(单例)
class CallbackRegistry {
    static var INSTANCE = CallbackRegistry()
    
    private var callbacks = HashMap<Int32, CallbackRecord>()
    private var id: Int32 = 1024  // 起始 ID,与 ArkTS 一致
    
    init() {
        // 注册 ID=0 为空回调
        this.callbacks.add(0, CallbackRecord(
            {args: KSerializerBuffer, length: Int32 =>
                println("Callback 0 called with args = ${args} and length = ${length}")
                throw Exception("Null callback called")
            }, false)
        )
    }
    
    // 注册回调,返回唯一 ID
    func wrap(callback: CallbackType, autoDisposable: Bool): Int32 {
        this.id += 1
        let id = this.id
        this.callbacks.add(id, CallbackRecord(callback, autoDisposable))
        return id
    }
    
    // 注册系统回调(指定 ID)
    func wrapSystem(id: Int32, callback: CallbackType, autoDisposable: Bool): Int32 {
        this.callbacks.add(id, CallbackRecord(callback, autoDisposable))
        return id
    }
    
    // 调用回调
    func call(id: Int32, args: KSerializerBuffer, length: Int32): Int32 {
        let record = this.callbacks.get(id)
        if (let Some(record) <- record) {
            if (record.autoDisposable) {
                this.dispose(id)
            }
            return record.callback(args, length)
        } else {
            // ⚠️ 关键差异:静默失败,不抛异常
            println("Callback ${id} is not known")
            return 0
        }
    }
    
    // 释放回调
    func dispose(id: Int32): Unit {
        this.callbacks.remove(id)
    }
}

// 公开接口
public func wrapCallback(callback: CallbackType): Int32 {
    wrapCallback(callback, true)
}

public func wrapCallback(callback: CallbackType, autoDisposable: Bool): Int32 {
    return CallbackRegistry.INSTANCE.wrap(callback, autoDisposable)
}

public func wrapSystemCallback(id: Int32, callback: CallbackType): Int32 {
    return CallbackRegistry.INSTANCE.wrapSystem(id, callback, false)
}

public func disposeCallback(id: Int32): Unit {
    CallbackRegistry.INSTANCE.dispose(id)
}

public func callCallback(id: Int32, args: KSerializerBuffer, length: Int32): Int32 {
    return CallbackRegistry.INSTANCE.call(id, args, length)
}
```

**与 ArkTS 的差异**:
- ✅ **基本结构相同**: 单例模式、自增 ID、自动释放机制
- ⚠️ **错误处理不同**: 未知回调 ID 不抛异常,仅打印日志并返回 0
- ✅ **类型安全**: 使用 `HashMap<Int32, CallbackRecord>` 强类型存储

#### 2.2.2 Cangjie 回调注册过程详解

**从用户代码到 ResourceHolder 的完整流程**

```cangjie
// ============ 步骤 1: 用户代码 ============
Button("Click me").onClick({event: ClickEvent =>
    println("Clicked at (${event.x}, ${event.y})")
})

// ============ 步骤 2: 组件方法调用 ============
// onClick() 方法实现 (生成代码)
public func onClick(value: ?((ClickEvent) -> Unit)): This {
    if (this.checkPriority("onClick")) {
        let value_casted = value
        // 调用 peer 对象的 setOnClickAttribute 方法
        this.getPeer()?.setOnClickAttribute(value_casted)
        return this
    }
    return this
}

// ============ 步骤 3: setOnClickAttribute 实现 ============
// 文件: 生成的组件代码
func setOnClickAttribute(value: ?((ClickEvent) -> Unit)): Unit {
    let serializer = SerializerBase.hold()
    
    if (let Some(callback) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        let valueTmpValue = callback
        
        // 🔑 关键步骤: 调用 holdAndWriteCallback
        // 这里会触发回调的注册
        serializer.holdAndWriteCallback(valueTmpValue)
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    // FFI 调用 C++ 层
    InteropNativeModule._CommonMethod_setOnClick(
        this.peer.ptr,
        serializer.asBuffer(),
        serializer.length()
    )
    
    serializer.release()
}

// ============ 步骤 4: holdAndWriteCallback 实现 ============
// 文件: SerializerBase.cj
public func holdAndWriteCallback(
    callback: Any,  // 这里的 callback 就是用户的 lambda 函数
    hold: KPointer,
    release: KPointer,
    call: KPointer,
    callSync: KPointer
): ResourceId {
    // 🔑 关键步骤: 调用 ResourceHolder.registerAndHold
    // 这会将用户的 lambda 函数注册到资源管理器
    let resourceId = ResourceHolder.instance().registerAndHold(callback)
    
    // 记录资源 ID
    this.addHeldResource(resourceId)
    
    // 序列化回调信息
    this.writeInt32(resourceId)
    this.writePointer(hold)
    this.writePointer(release)
    this.writePointer(call)
    this.writePointer(callSync)
    
    return resourceId
}

// 简化版本(默认参数为 0)
public func holdAndWriteCallback(callback: Any): ResourceId {
    return this.holdAndWriteCallback(callback, 0, 0, 0, 0)
}

// ============ 步骤 5: ResourceHolder.registerAndHold ============
// 文件: ResourceManager.cj
public func registerAndHold(resource: Any): ResourceId {
    ResourceHolder.nextResourceId += 1
    let resourceId = ResourceHolder.nextResourceId
    
    // 🔑 关键步骤: 存储回调对象
    // resource 就是用户的 lambda 函数
    // ⚠️ 注意: 当前实现有 bug,将 resourceId 误用为 holdersCount
    this.resources.add(resourceId, ResourceInfo(resource, resourceId))
    
    // 正确应该是: ResourceInfo(resource, 1)
    
    return resourceId  // 返回分配的 ID (如 1024)
}
```

**关键说明**:

1. **用户 lambda 函数的存储位置**:
   ```cangjie
   // 用户的原始 lambda
   {event: ClickEvent =>
       println("Clicked at (${event.x}, ${event.y})")
   }
   
   // 被存储在 ResourceHolder 的 HashMap 中
   resources.add(1024, ResourceInfo(
       resource: <用户的 lambda 函数>,
       holdersCount: 1024  // ⚠️ bug: 应该是 1
   ))
   ```

2. **回调包装发生的时机** (与 ArkTS 相同):
   - **注册时不包装**: 用户 lambda 直接存储到 `ResourceHolder`
   - **调用时才包装**: C++ 层回调时,才从 `ResourceHolder` 取出并包装

3. **实际的回调包装逻辑**:
   ```cangjie
   // C++ 层回调到 Cangjie 时的入口
   // 文件: InteropOps.cj
   public func callCallback(id: Int32, args: KSerializerBuffer, length: Int32): Int32 {
       // 1. 从 ResourceHolder 获取用户的 lambda
       let resourceOpt = ResourceHolder.instance().get(id)
       
       if (let Some(resource) <- resourceOpt) {
           let userCallback = resource as ((ClickEvent) -> Unit)
           
           // 2. 反序列化事件参数
           let deserializer = DeserializerBase(args, length)
           let event = ClickEvent_deserializer.read(deserializer)
           
           // 3. 调用用户的 lambda
           userCallback(event)
           
           return 0
       } else {
           println("Callback ${id} not found")
           return 0  // ⚠️ 静默失败
       }
   }
   ```

4. **与 ArkTS 的实现差异**:
   - ✅ **基本流程相同**: 都通过 `ResourceHolder` 管理用户 lambda
   - ❌ **ResourceHolder bug**: `holdersCount` 被错误设置为 `resourceId`
   - ⚠️ **错误处理宽松**: 未找到回调时不抛异常,仅返回 0
   - ✅ **序列化格式一致**: 与 ArkTS 完全相同的 37 字节格式

5. **完整的数据流** (与 ArkTS 平行):
   ```
   用户 lambda
      ↓
   onClick(lambda)
      ↓
   setOnClickAttribute(lambda)
      ↓
   holdAndWriteCallback(lambda)
      ↓
   ResourceHolder.registerAndHold(lambda)
      ↓
   HashMap.add(1024, ResourceInfo(lambda, 1024))  ⚠️ bug
      ↓
   返回 resourceId = 1024
      ↓
   序列化: [OBJECT][1024][0][0][0][0]  ✅ 与 ArkTS 格式一致
      ↓
   传递到 C++ 层,存储 callbackId = 1024  ✅ 共享 C++ 实现
      ↓
   (用户点击按钮)
      ↓
   C++ 层调用: CallCangjieCallback(1024, eventBuffer, length)
      ↓
   ResourceHolder.get(1024) → 获取 lambda
      ↓
   反序列化 eventBuffer → ClickEvent 对象
      ↓
   执行 lambda(clickEvent)
   ```

### 2.3 Cangjie 回调序列化机制

#### 2.3.1 holdAndWriteCallback 实现

**文件位置**: `cbg/idlize/external/interop/src/cangjie/SerializerBase.cj`

```cangjie
// 完整参数版本
public func holdAndWriteCallback(
    callback: Any,
    hold: KPointer,
    release: KPointer,
    call: KPointer,
    callSync: KPointer
): ResourceId {
    // 1. 注册回调到资源管理器
    let resourceId = ResourceHolder.instance().registerAndHold(callback)
    
    // 2. 记录持有的资源
    this.addHeldResource(resourceId)
    
    // 3. 序列化回调信息(与 ArkTS 格式完全一致)
    this.writeInt32(resourceId)    // 4 字节
    this.writePointer(hold)        // 8 字节
    this.writePointer(release)     // 8 字节
    this.writePointer(call)        // 8 字节
    this.writePointer(callSync)    // 8 字节
    
    return resourceId
}

// 默认参数版本(简化调用)
public func holdAndWriteCallback(callback: Any): ResourceId {
    return this.holdAndWriteCallback(callback, 0, 0, 0, 0)
}

// 辅助方法: 记录持有的资源
public func addHeldResource(resourceId: ResourceId): Unit {
    if (this.heldResourcesCount >= this.heldResources.size) {
        this.heldResources.append(resourceId)
    } else {
        this.heldResources[this.heldResourcesCount] = resourceId
    }
    this.heldResourcesCount += 1
}

// 辅助方法: 释放持有的资源
public func releaseResources(): Unit {
    if (this.heldResourcesCount == 0) {
        return
    }
    for (i in 0..this.heldResourcesCount) {
        InteropNativeModule._ReleaseCallbackResource(this.heldResources[i])
    }
    this.heldResourcesCount = 0
}
```

**序列化格式**: 与 ArkTS 完全一致 (37 字节总计)

### 2.4 Cangjie 资源管理实现

#### 2.4.1 ResourceHolder 当前实现

**文件位置**: `cbg/idlize/external/interop/src/cangjie/ResourceManager.cj`

```cangjie
package Interop

import std.collection.*

public type ResourceId = Int32

// 资源信息
class ResourceInfo {
    let resource: Any
    var holdersCount: Int32
    
    init(resource: Any, holdersCount: Int32) {
        this.resource = resource
        this.holdersCount = holdersCount
    }
}

// 资源持有者(单例)
public class ResourceHolder {
    private static var _instance: ?ResourceHolder = None
    
    private var resources = HashMap<ResourceId, ResourceInfo>()
    public static var nextResourceId: ResourceId = 1
    
    public static func instance(): ResourceHolder {
        if (let Some(inst) <- ResourceHolder._instance) {
            return inst
        } else {
            let inst = ResourceHolder()
            ResourceHolder._instance = Some(inst)
            return inst
        }
    }
    
    // ⚠️ 关键问题: registerAndHold 实现有 bug
    public func registerAndHold(resource: Any): ResourceId {
        ResourceHolder.nextResourceId += 1
        let resourceId = ResourceHolder.nextResourceId
        
        // ❌ 错误:将 resourceId 作为 holdersCount 传入
        //    应该是: ResourceInfo(resource, 1)
        this.resources.add(resourceId, ResourceInfo(resource, resourceId))
        
        return resourceId
    }
    
    // 增加引用计数
    public func hold(resourceId: ResourceId): Unit {
        if (let Some(info) <- this.resources.get(resourceId)) {
            info.holdersCount += 1
        }
    }
    
    // 减少引用计数
    public func release(resourceId: ResourceId): Unit {
        if (let Some(info) <- this.resources.get(resourceId)) {
            info.holdersCount -= 1
            if (info.holdersCount <= 0) {
                this.resources.remove(resourceId)
            }
        }
    }
    
    // 获取资源
    public func get(resourceId: ResourceId): ?Any {
        if (let Some(info) <- this.resources.get(resourceId)) {
            return Some(info.resource)
        }
        return None
    }
}
```

**关键问题**: 
- ❌ `registerAndHold` 中将 `resourceId` 误用为 `holdersCount`
- 正确应该是: `ResourceInfo(resource, 1)` (初始引用计数为 1)
- **影响**: 资源引用计数错误,可能导致内存泄漏或过早释放

### 2.5 Cangjie 与 ArkTS 的实现对比

#### 2.5.1 对比矩阵

| 功能模块 | ArkTS | Cangjie | 序列化格式兼容 | 功能完整性 |
|---------|-------|---------|--------------|-----------|
| **CallbackRegistry** | ✅ 完整 | ✅ 完整 | N/A | ✅ 基本一致 |
| **回调 ID 分配** | ✅ 1024+ | ✅ 1024+ | N/A | ✅ 一致 |
| **holdAndWriteCallback** | ✅ 完整 | ✅ 完整 | ✅ 完全兼容 | ✅ 一致 |
| **序列化格式** | 37 字节 | 37 字节 | ✅ 完全兼容 | ✅ 一致 |
| **ResourceHolder** | ✅ 正确 | ❌ 有 bug | N/A | ❌ 计数错误 |
| **错误处理** | ✅ 抛异常 | ⚠️ 静默失败 | N/A | ⚠️ 策略不同 |
| **autoDisposable** | ✅ 支持 | ✅ 支持 | N/A | ✅ 一致 |

#### 2.5.2 关键差异详解

**差异 1: ResourceHolder 计数 bug**

```cangjie
// Cangjie 当前实现 (错误)
public func registerAndHold(resource: Any): ResourceId {
    ResourceHolder.nextResourceId += 1
    let resourceId = ResourceHolder.nextResourceId  // 如 1024
    // ❌ 错误: holdersCount 被设置为 resourceId (1024)
    this.resources.add(resourceId, ResourceInfo(resource, resourceId))
    return resourceId
}

// 正确应该是
this.resources.add(resourceId, ResourceInfo(resource, 1))  // holdersCount = 1
```

**差异 2: 错误处理策略**

```typescript
// ArkTS: 严格模式
call(id: int32, args: KSerializerBuffer, length: int32): int32 {
    const record = this.callbacks.get(id)
    if (!record) {
        throw new Error(`Disposed callback called (id = ${id})`)  // ✅ 抛异常
    }
    return record.callback(args, length)
}
```

```cangjie
// Cangjie: 宽松模式
func call(id: Int32, args: KSerializerBuffer, length: Int32): Int32 {
    let record = this.callbacks.get(id)
    if (let Some(record) <- record) {
        return record.callback(args, length)
    } else {
        println("Callback ${id} is not known")
        return 0  // ⚠️ 静默失败
    }
}
```

### 2.6 Cangjie 实际使用示例

#### 2.6.1 同步回调 (onClick)

```cangjie
// Cangjie 用户代码
Button("Click me")
    .onClick({event: ClickEvent =>
        println("Clicked at (${event.x}, ${event.y})")
    })

// 生成的代码 (概念)
func setOnClickAttribute(value: ?(ClickEvent) -> Unit): Unit {
    let serializer = SerializerBase.hold()
    
    if (let Some(callback) <- value) {
        serializer.writeInt8(RuntimeType.OBJECT.ordinal)
        
        // 包装用户回调
        let wrappedCallback = {args: KSerializerBuffer, length: Int32 =>
            let deserializer = DeserializerBase(args, length)
            let event = ClickEvent_deserializer.read(deserializer)
            callback(event)
            return 0
        }
        
        serializer.holdAndWriteCallback(wrappedCallback)
    } else {
        serializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    // FFI 调用 C++ 层
    InteropNativeModule._CommonMethod_setOnClick(
        this.peer.ptr,
        serializer.asBuffer(),
        serializer.length()
    )
    
    serializer.release()
}
```

**兼容性**: ✅ 与 ArkTS 完全兼容 (如果修复 ResourceHolder bug)

### 2.7 C++ 层共享实现

#### 2.7.1 C++ 层文件位置

**关键文件**:
- `cbg/idlize/external/arkoala-arkts/framework/native/src/generated/bridge_generated.cc`
  - 自动生成的 FFI 桥接代码
  - 处理 ArkTS/Cangjie 与 C++ 之间的调用
  
- `cbg/idlize/external/arkoala-arkts/framework/native/src/generated/real_impl.cc`
  - 组件的实际实现代码
  - 事件处理和回调触发逻辑

- `cbg/idlize/external/arkoala-arkts/framework/native/src/generated/arkoala_api_generated.h`
  - C++ API 声明文件

- `cbg/idlize/external/arkoala-arkts/framework/native/src/generated/Serializers.h`
  - C++ 层的序列化/反序列化器定义

#### 2.7.2 C++ 层回调机制 (简化示例)

```cpp
// onClick 事件处理 (概念代码)
void CommonMethod_setOnClick(
    void* nodePtr, 
    uint8_t* buffer, 
    int32_t length
) {
    // 1. 反序列化回调信息
    DeserializerBase deserializer(buffer, length);
    
    RuntimeType type = deserializer.readInt8();
    if (type == RuntimeType::OBJECT) {
        int32_t callbackId = deserializer.readInt32();
        uint64_t hold = deserializer.readPointer();
        uint64_t release = deserializer.readPointer();
        uint64_t call = deserializer.readPointer();
        uint64_t callSync = deserializer.readPointer();
        
        // 2. 存储回调信息到组件节点
        auto* node = static_cast<ButtonNode*>(nodePtr);
        node->setOnClickCallback(callbackId);
    } else {
        // undefined: 清除回调
        auto* node = static_cast<ButtonNode*>(nodePtr);
        node->clearOnClickCallback();
    }
}

// 触发 onClick 事件
void ButtonNode::handleClick(float x, float y) {
    if (!hasOnClickCallback()) {
        return;
    }
    
    // 1. 创建序列化器
    SerializerBase serializer;
    
    // 2. 序列化 ClickEvent
    serializer.writeInt8(RuntimeType::OBJECT);
    serializer.writeFloat64(x);
    serializer.writeFloat64(y);
    // ... 序列化其他事件属性
    
    // 3. 调用前端回调 (ArkTS 或 Cangjie)
    int32_t result = CallFrontendCallback(
        this->onClickCallbackId_,
        serializer.asBuffer(),
        serializer.length()
    );
}
```

**关键点**:
- ✅ C++ 层对 ArkTS 和 Cangjie 透明
- ✅ 使用相同的序列化格式
- ✅ 通过回调 ID 机制解耦前端实现

---

## 总结

### ArkTS 实现特点

✅ **完整的同步回调机制**:
- 严格的类型安全
- 完善的错误处理
- 正确的资源生命周期管理

✅ **序列化格式**:
- 37 字节标准格式
- 跨 VM 边界传递
- 与 C++ 层完美集成

### Cangjie 当前实现

✅ **基本功能可用**:
- 回调注册机制完整
- 序列化格式与 ArkTS 兼容
- 同步回调 (onClick) 可正常工作

⚠️ **存在的问题**:
1. **ResourceHolder 计数 bug**: 可能导致内存泄漏
2. **错误处理宽松**: 可能隐藏潜在问题

### 兼容性结论

| 场景 | 兼容性 | 说明 |
|-----|--------|-----|
| **同步回调 (onClick)** | ✅ 兼容 | 修复 ResourceHolder bug 后完全兼容 |
| **序列化格式** | ✅ 完全兼容 | 37 字节格式一致 |
| **C++ 层调用** | ✅ 完全兼容 | 共享相同的 C++ 实现 |

---

**文档版本**: v2.0  
**创建日期**: 2025-01-24  
**最后更新**: 2025-01-24  
**作者**: AI Assistant  
**状态**: 待审阅
