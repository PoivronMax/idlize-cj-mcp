# Cangjie vs ArkTS 序列化基础能力详细对比分析

## 概述

本文档详细对比了 `cbg/idlize/external/interop` 项目中 Cangjie 和 ArkTS 两套序列化/反序列化基础能力实现，逐文件分析功能差异、协议兼容性问题和 Cangjie 端的缺失能力。

## 文件结构对比

### ArkTS 端文件清单
```
arkts/
├── SerializerBase.ts      (425行) - 核心序列化器
├── DeserializerBase.ts    (259行) - 核心反序列化器  
├── InteropNativeModule.ts (82行)  - 原生接口声明
├── InteropTypes.ts        (37行)  - 类型定义
├── ResourceManager.ts     (107行) - 资源生命周期管理
├── MaterializedBase.ts    (27行)  - 物化对象基类
├── Finalizable.ts         (110行) - GC终结器管理
├── NativeBuffer.ts        (82行)  - 原生缓冲区封装
├── callback.ts            (93行)  - 回调注册/调用
├── events.ts              (79行)  - 事件循环处理
├── index.ts               (27行)  - 模块导出
└── loadLibraries.ts       (32行)  - 动态库加载
```

### Cangjie 端文件清单
```
cangjie/
├── SerializerBase.cj      (370行) - 核心序列化器
├── DeserializerBase.cj    (163行) - 核心反序列化器
├── InteropNativeModule.cj (260行) - 原生接口封装
├── InteropTypes.cj        (39行)  - 类型定义
├── ResourceManager.cj     (79行)  - 资源生命周期管理
├── MaterializedBase.cj    (47行)  - 物化对象基类
├── Tag.cj                 (30行)  - 序列化标签枚举
├── InteropOps.cj          (94行)  - 回调操作(类似callback.ts)
├── events.cj              (80行)  - 事件循环处理
└── cjpm.toml              (26行)  - 包管理配置
```

## 核心能力对比分析

### 1. SerializerBase - 序列化器核心

#### 1.1 自定义序列化扩展机制

**ArkTS 实现（完整）:**
```typescript
// 支持链式注册自定义序列化器
export abstract class CustomSerializer {
    protected supported: Array<string>
    constructor(supported: Array<string>) {
        this.supported = supported
    }
    supports(kind: string): boolean { return this.supported.includes(kind) }
    abstract serialize(serializer: SerializerBase, value: object, kind: string): void
    next: CustomSerializer | undefined = undefined
}

// 静态注册链
private static customSerializers: CustomSerializer | undefined = new DateSerializer()
static registerCustomSerializer(serializer: CustomSerializer) {
    if (SerializerBase.customSerializers == undefined) {
        SerializerBase.customSerializers = serializer
    } else {
        let current = SerializerBase.customSerializers
        while (current!.next != undefined) {
            current = current!.next
        }
        current!.next = serializer
    }
}

// 分发调用
final writeCustomObject(kind: string, value: object) {
    let current = SerializerBase.customSerializers
    while (current) {
        if (current!.supports(kind)) {
            current!.serialize(this, value, kind)
            return
        }
        current = current!.next
    }
    this.writeInt8(Tags.UNDEFINED.valueOf())
}

// 内置Date序列化器
class DateSerializer extends CustomSerializer {
    constructor() {
        super(new Array<string>("Date"))
    }
    serialize(serializer: SerializerBase, value: object, kind: string): void {
        serializer.writeString((value as Date).toISOString())
    }
}
```

**Cangjie 实现（不完整）:**
```cangjie
// 抽象类定义存在
public abstract class CustomSerializer {
    public var supported: Array<String>
    init(supported: Array<String>) {
        this.supported = supported
    }
    public func supports(kind: String): Bool { return this.supported.contains(kind) }
    public func serialize(serializer: SerializerBase, value: Object, kind: String): Unit {}
    var next: ?CustomSerializer = Option.None
}

// 注册方法未实现
static func registerCustomSerializer(serializer: CustomSerializer) {
    // Improve: 
}

// 分发直接写UNDEFINED
public func writeCustomObject(kind: String, value: Any): Unit {
    var current = SerializerBase.customSerializers
    // Improve:
    println("Unsupported custom serialization for ${kind}, write undefined")
    this.writeInt8(Tag.UNDEFINED.value)
}
```

**缺失能力:** Cangjie 端自定义序列化扩展完全不可用，无法注册Date等自定义类型序列化器。

#### 1.2 ArrayBuffer 序列化

**ArkTS 实现（完整）:**
```typescript
final writeBuffer(value: ArrayBuffer) {
    this.holdAndWriteObject(value)
    const ptr = InteropNativeModule._GetNativeBufferPointer(value)
    this.writePointer(ptr)
    this.writeInt64(value.byteLength)
}
```

**Cangjie 实现（缺失）:**
```cangjie
public func writeBuffer(_buffer: Array<UInt8>) {
    // let resourceId = ResourceHolder.instance().registerAndHold(_buffer)
    // this.writeCallbackResource(CallbackResource(resourceId, 0, 0))
    // unsafe {
    //     let ptr = acquireArrayRawData(_buffer).pointer
    //     this.writePointer(UInt64(ptr.toUIntNative()))
    //     this.writeInt64(_buffer.size)
    // }
}
```

**缺失能力:** Cangjie 端 `writeBuffer` 方法体完全被注释，无法序列化二进制数据。

#### 1.3 Promise 回调封装

**ArkTS 实现（完整）:**
```typescript
final holdAndWriteCallbackForPromise<T>(hold: pointer = 0, release: pointer = 0, call: pointer = 0): [Promise<T>, ResourceId] {
    let resourceId: ResourceId = 0
    const promise = new Promise<T>((resolve: (value: T | PromiseLike<T>) => void, reject: (err: Error) => void) => {
        const callback = (value?: T | undefined, err?: string[] | undefined) => {
            if (err !== undefined)
                reject(new Error(err!.join(';')))
            else
                resolve(value!)
        }
        resourceId = this.holdAndWriteCallback(callback, hold, release, call)
    })
    return [promise, resourceId]
}

final holdAndWriteCallbackForPromiseVoid(hold: pointer = 0, release: pointer = 0, call: pointer = 0): [Promise<void>, ResourceId] {
    let resourceId: ResourceId = 0
    const promise = new Promise<void>((resolve: (value: PromiseLike<void>) => void, reject: (err: Error) => void) => {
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

**Cangjie 实现（占位）:**
```cangjie
public func holdAndWriteCallbackForPromise<T>(hold: KPointer, release: KPointer, call: KPointer): PromiseAndResourceId<T> {
    var resourceId: ResourceId = 0
    let promise = { => }  // 空闭包占位
    return PromiseAndResourceId<T>(promise, resourceId)
}

public func holdAndWriteCallbackForPromiseVoid(hold: KPointer, release: KPointer, call: KPointer, callSync: KPointer): PromiseAndResourceId<Unit> {
    var resourceId: ResourceId = 0
    let promise = { => }  // 空闭包占位
    return PromiseAndResourceId<Unit>(promise, resourceId)
}
```

**缺失能力:** Cangjie 端 Promise 封装仅为占位实现，无法提供异步回调能力。

#### 1.4 数据类型序列化协议差异

#### 1.4.1 数值类型序列化策略根本不同

**ArkTS 的精确类型策略:**

ArkTS 采用**精确类型映射**策略，根据具体的数值语义选择对应的序列化方法：

```typescript
// 1. 智能分发的 writeNumber (泛型场景)
final writeNumber(value: number | undefined) {
    if (value == undefined) {
        this.writeTag(Tags.UNDEFINED)
        return
    }
    if (Number.isInteger(value)) {
        this.writeTag(Tags.INT32)
        this.writeInt32(value.toInt())
    } else {
        this.writeInt8(Tags.FLOAT32)
        this.writeFloat32(value.toFloat())
    }
}

// 2. 精确类型方法 (组件属性场景)
final writeInt8(value: int32) {
    let pos = this._position
    let newPos = pos + 1
    if (newPos > this._last) {
        this.updateCapacity(1)
        pos = this._position
        newPos = pos + 1
    }
    unsafeMemory.writeInt8(pos, value.toByte())
    this._position = newPos
}

final writeInt32(value: int32) {
    let pos = this._position
    let newPos = pos + 4
    if (newPos > this._last) {
        this.updateCapacity(4)
        pos = this._position
        newPos = pos + 4
    }
    unsafeMemory.writeInt32(pos, value)
    this._position = newPos
}

final writeFloat32(value: float32) {
    let pos = this._position
    let newPos = pos + 4
    if (newPos > this._last) {
        this.updateCapacity(4)
        pos = this._position
        newPos = pos + 4
    }
    unsafeMemory.writeFloat32(pos, value)
    this._position = newPos
}

final writeFloat64(value: double) {
    let pos = this._position
    let newPos = pos + 8
    if (newPos > this._last) {
        this.updateCapacity(8)
        pos = this._position
        newPos = pos + 8
    }
    unsafeMemory.writeFloat64(pos, value)
    this._position = newPos
}
```

**ArkTS 类型使用场景分析:**

| 序列化方法 | 使用频率 | 主要场景 | 示例 |
|------------|----------|----------|------|
| `writeInt8()` | 极高 | 类型标记、联合类型索引 | `RuntimeType.OBJECT`, `(0).toChar()` |
| `writeInt32()` | 高 | 枚举值、计数、索引 | `maxLines`, `zIndex`, `enumValue.valueOf()` |
| `writeFloat64()` | 高 | 组件尺寸、坐标属性 | `fontSize`, `opacity`, `x`, `y` |
| `writeNumber()` | 中 | 工具类型、兼容性场景 | `DirectionalEdgesT` 字段 |
| `writeFloat32()` | 低 | 特定图形计算 | 相对较少使用 |

**Cangjie 的不完整实现:**

```cangjie
// 1. 多个重载方法，处理逻辑分散且有错误
public func writeNumber(value: ?Float32): Unit {
    if (let Some(value) <- value) {
        if(value == Float32(Int32(value))) {
            this.writeNumber(Int32(value))  // 递归调用其他重载
        } else {
            this.writeTag(Tag.FLOAT32.value)
            this.writeInt32(Int64(value.toBits()))  // 错误：写入位模式而非浮点值
        }
    }
    else {
        this.writeTag(Tag.UNDEFINED.value)
    }
}

public func writeNumber(value: ?Float64): Unit {
    if (let Some(value) <- value) {
        if(value == Float64(Int32(value))) {
            this.writeNumber(Int32(value))
        } else {
            this.writeTag(Tag.FLOAT32.value)  // 错误：Float64降级为FLOAT32标签
            this.writeInt32(Int64(Float32(value).toBits()))  // 错误：精度损失+位模式
        }
    }
    else {
        this.writeTag(Tag.UNDEFINED.value)
    }
}

public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    this.position += 4  // 严重错误：仅移动位置，未写入数据！
}

// 缺失 writeFloat64 方法
```

#### 1.4.2 协议不兼容问题详析

**1. 浮点数写入方式错误**

ArkTS vs Cangjie 浮点数处理对比：

```typescript
// ArkTS (正确)
final writeFloat32(value: float32) {
    // ... 容量检查
    unsafeMemory.writeFloat32(pos, value)  // 直接写入浮点值
    this._position = newPos
}

final writeFloat64(value: double) {
    // ... 容量检查  
    unsafeMemory.writeFloat64(pos, value)  // 直接写入双精度值
    this._position = newPos
}
```

```cangjie
// Cangjie (错误)
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    this.position += 4  // 仅移动位置，数据丢失！
}

// writeFloat64 方法完全缺失

// 在 writeNumber 中的错误处理
this.writeInt32(Int64(value.toBits()))  // 将浮点位模式当作整数写入
```

**2. 类型标签不一致**

```typescript
// ArkTS 标签定义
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

```cangjie
// Cangjie 标签定义
public open class Tag {
    public static var UNDEFINED: Tag = Tag(101)  // 一致
    public static var INT32: Tag = Tag(102)      // 一致
    public static var FLOAT32: Tag = Tag(103)    // 一致
    // ... 但使用方式有问题
}

// 问题：Float64 数据使用 FLOAT32 标签
this.writeTag(Tag.FLOAT32.value)  // Float64 被错误标记为 FLOAT32
```

**3. 精度损失问题**

```cangjie
// Cangjie 中 Float64 → Float32 的精度损失
public func writeNumber(value: ?Float64): Unit {
    // ...
    this.writeTag(Tag.FLOAT32.value)  // 标签降级
    this.writeInt32(Int64(Float32(value).toBits()))  // 精度损失：Float64 → Float32
}
```

#### 1.4.3 数值类型映射策略差异

**ArkTS 的双重策略:**

1. **组件属性接口**: 使用精确类型 (`double`, `int32`) + 对应精确序列化方法
2. **工具类型**: 保留 `number` + 使用智能分发的 `writeNumber`

```typescript
// 组件属性 (text.d.ets)
default fontSize(value: double | string | Resource | undefined): this;  // ← double
default maxLines(value: int32 | undefined): this;                       // ← int32

// 生成的序列化代码
if (valueTmpValue instanceof double) {
    thisSerializer.writeFloat64(valueTmpValue)  // ← 精确方法
}

// 工具类型 (DirectionalEdgesT)
export class DirectionalEdgesT_serializer {
    public static write(buffer: SerializerBase, value: DirectionalEdgesT): void {
        valueSerializer.writeNumber(value.start)   // ← 智能分发
        valueSerializer.writeNumber(value.end)     // ← 智能分发
    }
}
```

**Cangjie 缺乏策略一致性:**

Cangjie 端没有对应的精确类型策略，所有数值都依赖有缺陷的 `writeNumber` 重载。

#### 1.4.4 布尔类型协议差异

**ArkTS:**
```typescript
final writeBoolean(value: boolean | undefined) {
    // ...
    if (value == undefined)
        unsafeMemory.writeInt8(pos, Tags.UNDEFINED);      // 101
    else if (value == true)
        unsafeMemory.writeInt8(pos, VALUE_TRUE.toByte()); // 1
    else if (value == false)
        unsafeMemory.writeInt8(pos, VALUE_FALSE.toByte());// 0
}
```

**Cangjie:**
```cangjie
public func writeBoolean(value: ?Bool): Unit {
    this.checkCapacity(1)
    if(let Some(value) <- value) {
        SerializerBase.writeu8(this._buffer, this.position, this._length, if (value) {1} else {0})
    }
    else {
        SerializerBase.writeu8(this._buffer, this.position, this._length, RuntimeType.UNDEFINED.ordinal) // -1
    }
    this.position++
}
```

**协议不兼容:** Cangjie 的 undefined 布尔值写入 `-1`，而 ArkTS 写入 `101`，导致跨端反序列化失败。

**字符串编码差异:**

**ArkTS:**
```typescript
final writeString(value: string) {
    const encodedLength = unsafeMemory.getStringSizeInBytes(value)
    // ...
    if (encodedLength > 0)
        unsafeMemory.writeString(pos + 4, value)
    // 添加C风格字符串终止符
    unsafeMemory.writeInt8(pos + encodedLength + 4, 0)
    unsafeMemory.writeInt32(pos, encodedLength + 1)  // 长度包含终止符
    this._position = pos + encodedLength + 4 + 1
}
```

**Cangjie:**
```cangjie
public func writeString(value: String): Unit {
    this.checkCapacity(Int32(4 + value.size * 4 + 1))
    let encodedLength = InteropNativeModule._ManagedStringWrite(value, this.asBuffer(), this._length, this.position + 4)
    this.writeInt32(encodedLength)  // 长度不包含终止符
    this.position += encodedLength  // 未添加终止符
}
```

**协议不兼容:** Cangjie 字符串编码缺少 C 风格 `\0` 终止符，长度计算也不一致。

#### 1.5 内存管理和工具方法

**ArkTS 提供的便捷方法:**
```typescript
final toArray(): byte[] {
    const len = this.length()
    let result = new byte[len]
    for (let i = 0; i < len; i++) {
        result[i] = unsafeMemory.readInt8(this._buffer + i)
    }
    return result
}

public final dispose() {
    InteropNativeModule._Free(this._buffer)
    this._buffer = nullptr
}

// 动态扩容机制
private final updateCapacity(value: int32) {
    let buffSize = this._length
    const minSize = buffSize + value
    const resizedSize = Math.max(minSize, Math.round(3 * buffSize / 2)).toInt()
    // ... 复制数据到新缓冲区
    InteropNativeModule._Free(oldBuffer)
}
```

**Cangjie 缺失:**
- 无 `toArray()` 方法
- 无显式 `dispose()` 方法
- 扩容机制较简单，无优化的增长策略

### 2. DeserializerBase - 反序列化器核心

#### 2.1 自定义反序列化扩展

**ArkTS 实现（完整）:**
```typescript
private static customDeserializers: CustomDeserializer | undefined = new DateDeserializer()

static registerCustomDeserializer(deserializer: CustomDeserializer) {
    let current = DeserializerBase.customDeserializers
    if (current == undefined) {
        DeserializerBase.customDeserializers = deserializer
    } else {
        while (current!.next != undefined) {
            current = current!.next
        }
        current!.next = deserializer
    }
}

final readCustomObject(kind: string): object {
    let current = DeserializerBase.customDeserializers
    while (current) {
        if (current!.supports(kind)) {
            return current!.deserialize(this, kind)
        }
        current = current!.next
    }
    const tag = this.readInt8()
    throw Error(`${kind} is not supported`)
}

// 内置Date反序列化器
class DateDeserializer extends CustomDeserializer {
    constructor() {
        super("Date")
    }
    deserialize(serializer: DeserializerBase, kind: string): Date {
        return new Date(serializer.readString())
    }
}
```

**Cangjie 实现（缺失）:**
```cangjie
public func readCustomObject(kind: String): Object {
    throw Exception("readCustomObject")  // 直接抛异常
}
```

**缺失能力:** Cangjie 端完全不支持自定义反序列化。

#### 2.2 ArrayBuffer 反序列化

**ArkTS 实现（完整）:**
```typescript
final readBuffer(): ArrayBuffer {
    const resource = this.readCallbackResource()
    const data = this.readPointer()
    const length = this.readInt64()
    InteropNativeModule._CallCallbackResourceHolder(resource.hold, resource.resourceId)
    return InteropNativeModule._MaterializeBuffer(data, length, resource.resourceId, resource.hold, resource.release)
}
```

**Cangjie 实现（占位）:**
```cangjie
public func readBuffer(): Array<UInt8> {
    return Array<UInt8>()  // 返回空数组
}
```

**缺失能力:** Cangjie 端无法反序列化二进制缓冲区数据。

#### 2.3 数据类型反序列化协议差异

**数字反序列化 - ArkTS:**
```typescript
final readNumber(): number | undefined {
    const pos = this._position
    const tag = this.readInt8().toInt()
    switch (tag) {
        case Tags.UNDEFINED.valueOf():
            return undefined;  // 支持undefined
        case Tags.INT32.valueOf():
            return this.readInt32()
        case Tags.FLOAT32.valueOf():
            return this.readFloat32()
        default:
            throw new Error(`Unknown number tag: ${tag}`)
    }
}
```

**数字反序列化 - Cangjie:**
```cangjie
public func readNumber(): Float64 {
    let tag = this.readInt8()
    if (tag == Tag.UNDEFINED.value) {
        throw Exception("Read number can't return undefined.")  // 不支持undefined
    } else if (tag == Tag.INT32.value) {
        return Float64(this.readInt32())
    } else if (tag == Tag.FLOAT32.value) {
        return Float64(this.readFloat32())
    } else {
        throw Exception("Unknown number tag: ${tag}")
    }
}
```

**协议不兼容:** Cangjie 不支持 undefined 数字值，会直接抛异常。

**布尔反序列化差异:**

**ArkTS:**
```typescript
final readBoolean(): boolean {
    // ...
    const value = unsafeMemory.readInt8(pos);
    if (value == Tags.UNDEFINED)  // 101
        return false;
    return value == 1
}
```

**Cangjie:**
```cangjie
public func readBoolean(): Bool {
    var byteVal = DeserializerBase.readu8(this.buffer, this.position, this.length)
    this.position += 1
    return byteVal == 1  // 不处理undefined情况
}
```

**协议不兼容:** Cangjie 不处理 undefined 布尔值情况。

#### 2.4 内存管理

**ArkTS:**
```typescript
constructor(buffer: KUint8ArrayPtr|KSerializerBuffer, length: int32) {
    if (buffer instanceof KUint8ArrayPtr) {
        const newBuffer = InteropNativeModule._Malloc(length)
        this._isOwnBuffer = true  // 标记自有缓冲区
        for (let i = 0; i < length; i++) {
            unsafeMemory.writeInt8(newBuffer + i, buffer[i].toByte())
        }
        this._buffer = newBuffer
    } else {
        this._buffer = buffer
    }
    // ...
}

public final dispose() {
    if (this._isOwnBuffer) {
        InteropNativeModule._Free(this._buffer)  // 释放自有缓冲区
        this._buffer = 0
        this._position = 0
    }
}
```

**Cangjie:**
```cangjie
public init(buffer: Array<UInt8>, length: Int32) {
    this.buffer = InteropNativeModule._Malloc(length)
    for (i in 0..length) {
        DeserializerBase.writeu8(this.buffer, i, length, buffer[Int64(i)])
    }
    this.length = length
}
// 无dispose方法，存在内存泄露风险
```

**缺失能力:** Cangjie 端无内存释放机制，可能导致内存泄露。

### 3. InteropNativeModule - 原生接口层

#### 3.1 ArkTS 独有的原生方法

**缓冲区相关:**
```typescript
native static _MaterializeBuffer(data: KPointer, length: int64, resourceId: int32, hold: KPointer, release: KPointer): ArrayBuffer
native static _GetNativeBufferPointer(data: ArrayBuffer): KPointer
native static _CopyArray(data: KPointer, length: int64, args: KUint8ArrayPtr): void
```

**内存管理:**
```typescript
native static _GetMallocFinalizer(): KPointer
native static _ReportMemLeaks(): void
```

**回调管理:**
```typescript
native static _HoldCallbackResource(resourceId: int32): void
native static _CallbackAwait(pipeline: KPointer): Object
native static _UnblockCallbackWait(pipeline: KPointer): void
```

**虚拟机管理:**
```typescript
native static _SetForeignVMContext(context: KPointer): void
```

#### 3.2 方法签名差异

**LoadVirtualMachine 参数不一致:**

**ArkTS (4参数):**
```typescript
native static _LoadVirtualMachine(arg0: int32, arg1: string, arg2: string, arg3: string): int32
```

**Cangjie (3参数):**
```cangjie
func LoadVirtualMachine(arg0: Int32, arg1: CString, arg2: CString): Int32
```

#### 3.3 Cangjie 缺失的关键方法

Cangjie 端 `foreign` 声明中完全缺失以下方法:
- `MaterializeBuffer` - 阻断ArrayBuffer反序列化
- `GetNativeBufferPointer` - 阻断ArrayBuffer序列化  
- `GetMallocFinalizer` - 阻断GC终结器机制
- `HoldCallbackResource` - 影响资源生命周期管理
- `CallbackAwait`/`UnblockCallbackWait` - 阻断异步等待机制
- `SetForeignVMContext` - 影响跨VM调用
- `CopyArray`/`ReportMemLeaks` - 影响内存管理工具

### 4. ResourceManager - 资源生命周期管理

#### 4.1 Disposable 资源管理

**ArkTS 实现（完整）:**
```typescript
export interface Disposable {
    dispose(): void;
}

export class ResourceHolder {
    private static disposables = new Array<Disposable>();
    private static disposablesSize = 0

    static register(resource: Disposable) {
        if (ResourceHolder.disposablesSize < ResourceHolder.disposables.length) {
            ResourceHolder.disposables[ResourceHolder.disposablesSize] = resource
        } else {
            ResourceHolder.disposables.push(resource)
        }
        ResourceHolder.disposablesSize++
    }

    static unregister(resource: Disposable) {
        const index = ResourceHolder.disposables.indexOf(resource);
        if (index !== -1 && index < ResourceHolder.disposablesSize) {
            if (index !== ResourceHolder.disposablesSize - 1) {
                ResourceHolder.disposables[index] = ResourceHolder.disposables[ResourceHolder.disposablesSize - 1];
            }
            ResourceHolder.disposablesSize--;
        }
    }

    static disposeAll() {
        for (let i = 0; i < ResourceHolder.disposablesSize; ++i) {
            ResourceHolder.disposables[i].dispose()
        }
        ResourceHolder.disposablesSize = 0
    }

    static compactDisposables() {
        ResourceHolder.disposables = ResourceHolder.disposables.slice(0, ResourceHolder.disposablesSize);
    }
}
```

**Cangjie 实现（缺失）:**
```cangjie
public class ResourceHolder {
    // 无Disposable接口和相关管理方法
    // 无register/unregister/disposeAll/compactDisposables
}
```

#### 4.2 资源注册逻辑错误

**ArkTS (正确):**
```typescript
public registerAndHold(resource: object): ResourceId {
    const resourceId = ResourceHolder.nextResourceId++
    this.resources.set(resourceId, {
        resource: resource,
        holdersCount: 1,  // 正确的初始计数
    })
    return resourceId
}
```

**Cangjie (错误):**
```cangjie
public func registerAndHold(resource: Any): ResourceId {
    ResourceHolder.nextResourceId += 1
    let resourceId = ResourceHolder.nextResourceId
    this.resources.add(resourceId, ResourceInfo(resource, resourceId))  // 错误：应该是holdersCount=1
    return resourceId
}
```

**Bug:** Cangjie 将 `resourceId` 作为 `holdersCount` 传入，导致资源计数错误。

### 5. MaterializedBase & Finalizable - 对象生命周期

#### 5.1 GC 终结器机制

**ArkTS 实现（完整）:**
```typescript
import { finalizerRegister, finalizerUnregister, Thunk } from "@koalaui/common"

class NativeThunk implements Thunk {
    finalizer: pointer
    obj: pointer
    name: string|undefined

    clean() {
        if (this.obj != nullptr) {
            this.destroyNative(this.obj, this.finalizer)
        }
        this.obj = nullptr
    }

    destroyNative(ptr: pointer, finalizer: pointer): void {
        InteropNativeModule._InvokeFinalizer(ptr, finalizer)
    }
}

export class Finalizable {
    ptr: pointer
    finalizer: pointer
    cleaner: NativeThunk|undefined = undefined
    managed: boolean

    init(ptr: pointer, finalizer: pointer, managed: boolean) {
        this.ptr = ptr
        this.finalizer = finalizer
        this.managed = managed

        if (managed) {
            if (this.ptr == nullptr) throw new Error("Can't have nullptr ptr")
            if (this.finalizer == nullptr) throw new Error("Managed finalizer is 0")

            const thunk = new NativeThunk(ptr, finalizer, handle)
            finalizerRegister(this, thunk)  // 注册到GC
            this.cleaner = thunk
        }
    }

    close() {
        if (this.ptr == nullptr) {
            throw new Error(`Closing a closed object: ` + this.toString())
        } else if (this.cleaner == undefined) {
            throw new Error(`No thunk assigned to ` + this.toString())
        } else {
            finalizerUnregister(this)  // 从GC注销
            this.cleaner!.clean()
            this.cleaner = undefined
            this.ptr = nullptr
        }
    }
}
```

**Cangjie 实现（简化）:**
```cangjie
public open class Finalizable {
    public var ptr: KPointer
    public var finalizer: KPointer

    public Finalizable(ptr: KPointer, finalizer: KPointer) {
        this.ptr = ptr
        this.finalizer = finalizer
    }
    // 无GC集成，无自动清理机制
}
```

**缺失能力:** Cangjie 端无 GC 终结器集成，无法自动清理原生资源。

#### 5.2 NativeBuffer 封装

**ArkTS:**
```typescript
export final class NativeBuffer {
    public data: pointer
    public length: int64
    protected finalizable: Finalizable

    constructor(length: int64) {
        this(InteropNativeModule._Malloc(length), length, InteropNativeModule._GetMallocFinalizer())
    }

    constructor(data: pointer, length: int64, destroy: pointer) {
        this.data = data
        this.length = length
        this.finalizable = new Finalizable(data, destroy)  // 自动管理生命周期
    }
}

export class KBuffer implements Disposable {
    private _buffer: KSerializerBuffer
    private readonly _length: int64
    private readonly _owned: boolean
    
    dispose(): void {
        if (this._owned && this._buffer != nullptr) {
            InteropNativeModule._Free(this._buffer)
            this._buffer = nullptr
        }
    }
}
```

**Cangjie:**
```cangjie
// 无对应的NativeBuffer/KBuffer实现
// 导致缓冲区管理能力缺失
```

### 6. Events - 事件循环处理

#### 6.1 缓冲区管理差异

**ArkTS:**
```typescript
const bufferSize = 8 * 1024  // 8KB缓冲区
const buffer = new KBuffer(bufferSize)
const deserializer = new DeserializerBase(buffer.buffer, bufferSize)

function checkSingleEvent(): boolean {
    deserializer.resetCurrentPosition()
    let result = InteropNativeModule._CheckCallbackEvent(buffer.buffer, bufferSize)
    if (result == 0)
        return false
    // ... 事件处理
}
```

**Cangjie:**
```cangjie
let bufferSize: Int32 = 1024  // 仅1KB缓冲区
let buffer = Array<UInt8>(Int64(bufferSize), repeat: 0)  // 固定数组
let deserializer = DeserializerBase(buffer, bufferSize)

public func checkSingleEvent(): Bool {
    deserializer.resetCurrentPosition()
    let result = InteropNativeModule._CheckCallbackEvent(deserializer.asBuffer(), bufferSize)
    if (result == 0) {
        return false
    }
    // ... 事件处理
}
```

**差异:** Cangjie 缓冲区容量仅为 ArkTS 的 1/8，且使用固定数组而非可管理的 KBuffer。

### 7. Callback - 回调注册机制

#### 7.1 错误处理策略差异

**ArkTS (严格):**
```typescript
call(id: int32, args: KSerializerBuffer, length: int32): int32 {
    const record = this.callbacks.get(id)
    if (!record) {
        console.log(`Callback ${id} is not known`)
        throw new Error(`Disposed or unwrapped callback called (id = ${id})`)  // 抛异常
    }
    if (record.autoDisposable) {
        this.dispose(id)
    }
    return record.callback(args, length)
}
```

**Cangjie (宽松):**
```cangjie
func call(id: Int32, args: KSerializerBuffer, length: Int32): Int32 {
    let record = this.callbacks.get(id)
    if (let Some(record) <- record) {
        if (record.autoDisposable) {
            this.dispose(id)
        }
        return record.callback(args, length)
    } else {
        println("Callback ${id} is not known")
        return 0  // 静默返回0，不抛异常
    }
}
```

**差异:** Cangjie 对未知回调采用静默失败策略，可能掩盖程序错误。

## 数值类型序列化策略深度对比

### ArkTS 的完整数值类型体系

基于对 CBG 生成代码的深入分析，ArkTS 建立了一套完整的**精确数值类型序列化体系**：

#### 精确类型映射表

| 声明类型 | 语义场景 | 序列化方法 | 内存占用 | 使用频率 |
|----------|----------|------------|----------|----------|
| **int8** | 类型标记、联合索引 | `writeInt8()` | 1 byte | 极高 |
| **int32** | 计数、索引、枚举 | `writeInt32()` | 4 bytes | 高 |
| **int64** | ID、时间戳、指针 | `writeInt64()` | 8 bytes | 中 |
| **float32** | 单精度计算 | `writeFloat32()` | 4 bytes | 低 |
| **double** | 尺寸、坐标、比例 | `writeFloat64()` | 8 bytes | 高 |
| **number** | 泛型数值 | `writeNumber()` | 可变 | 中 |

#### ArkTS 双重策略详解

**策略1: 组件属性 → 精确类型**
```typescript
// text.d.ets - 组件声明使用精确类型
default fontSize(value: double | string | Resource | undefined): this;  // ← double
default maxLines(value: int32 | undefined): this;                       // ← int32

// 生成的序列化代码使用对应精确方法
if (valueTmpValue instanceof double) {
    thisSerializer.writeFloat64(valueTmpValue)  // ← 精确序列化
}
if (valueTmpValue instanceof int32) {
    thisSerializer.writeInt32(valueTmpValue)    // ← 精确序列化
}
```

**策略2: 工具类型 → 智能分发**
```typescript
// DirectionalEdgesT { start: number, end: number, top: number, bottom: number }
export class DirectionalEdgesT_serializer {
    public static write(buffer: SerializerBase, value: DirectionalEdgesT): void {
        valueSerializer.writeNumber(value.start)   // ← 智能分发
        valueSerializer.writeNumber(value.end)     // ← 智能分发
        valueSerializer.writeNumber(value.top)     // ← 智能分发
        valueSerializer.writeNumber(value.bottom)  // ← 智能分发
    }
}

// writeNumber 的智能分发逻辑
final writeNumber(value: number | undefined) {
    if (value === undefined) {
        this.writeTag(Tags.UNDEFINED)
        return
    }
    if (Number.isInteger(value) && value >= INT32_MIN && value <= INT32_MAX) {
        this.writeTag(Tags.INT32)
        this.writeInt32(value.toInt())
    } else {
        this.writeTag(Tags.FLOAT32)
        this.writeFloat32(value.toFloat())
    }
}
```

### Cangjie 的不完整数值体系

#### 缺失的精确类型方法

```cangjie
// ❌ 缺失：writeInt64 方法
// ❌ 缺失：writeFloat64 方法  
// ❌ 错误：writeFloat32 仅移动位置
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    this.position += 4  // 数据丢失！
}

// ❌ 错误：writeNumber 重载逻辑有缺陷
public func writeNumber(value: ?Float64): Unit {
    if (let Some(value) <- value) {
        if(value == Float64(Int32(value))) {
            this.writeNumber(Int32(value))
        } else {
            this.writeTag(Tag.FLOAT32.value)  // 错误：Float64 → FLOAT32 标签
            this.writeInt32(Int64(Float32(value).toBits()))  // 错误：精度损失+位模式
        }
    }
    else {
        this.writeTag(Tag.UNDEFINED.value)
    }
}
```

#### 数值序列化错误分析

**1. 浮点数处理错误**
- `writeFloat32`: 只移动位置，不写数据
- `writeNumber(Float64)`: 降级为 FLOAT32 标签，造成精度损失
- 缺失 `writeFloat64`: 无法处理双精度浮点数

**2. 位模式错误**
```cangjie
// 错误：将浮点数的位表示当作整数写入
this.writeInt32(Int64(value.toBits()))
// 正确应该是：直接写入浮点值
// unsafeMemory.writeFloat32(pos, value)
```

**3. 类型标签混乱**
```cangjie
// Float64 数据错误使用 FLOAT32 标签
this.writeTag(Tag.FLOAT32.value)  // 应该有 FLOAT64 标签
```

### 数值序列化协议兼容性问题

#### 数据格式不兼容

| 数据类型 | ArkTS 格式 | Cangjie 格式 | 兼容性 |
|----------|------------|--------------|--------|
| **Float32** | `[FLOAT32:103][4字节浮点值]` | `[FLOAT32:103][位置移动,无数据]` | ❌ 不兼容 |
| **Float64** | `[FLOAT64:?][8字节双精度值]` | `[FLOAT32:103][4字节位模式]` | ❌ 不兼容 |
| **Int32** | `[INT32:102][4字节整数]` | `[INT32:102][4字节整数]` | ✅ 兼容 |
| **Boolean undefined** | `[UNDEFINED:101]` | `[UNDEFINED:-1]` | ❌ 不兼容 |

#### 跨端反序列化失败场景

```typescript
// ArkTS 序列化一个 double 值 3.14159
writeFloat64(3.14159)
// 格式: [FLOAT64_TAG][8字节: 0x400921FB4D12D84A]

// Cangjie 尝试反序列化
readNumber()  // 期望读取 FLOAT64 标签，但可能遇到错误格式
```

## 缺失能力优先级分析

### 🔴 高优先级（阻断性缺失）

1. **数值类型序列化体系缺失**
   - **writeFloat64 方法完全缺失**: 无法序列化双精度浮点数
   - **writeFloat32 实现错误**: 仅移动位置，数据丢失
   - **writeNumber 逻辑错误**: 精度损失、位模式错误、标签混乱
   - **影响**: 所有涉及数值的组件属性序列化失败
   - **位置**: `SerializerBase.cj` 297-326行

2. **ArrayBuffer 序列化/反序列化**
   - 缺失原生方法: `_MaterializeBuffer`, `_GetNativeBufferPointer`
   - 影响: 无法传输二进制数据
   - 位置: `SerializerBase.writeBuffer()`, `DeserializerBase.readBuffer()`

3. **数据类型协议不兼容**
   - 布尔undefined值: Cangjie写入-1，ArkTS写入101
   - 字符串编码: Cangjie缺少\0终止符
   - 影响: 跨端数据交换失败

4. **自定义序列化扩展链**
   - Cangjie端注册方法未实现
   - 影响: 无法序列化Date等自定义类型

### 🟡 中优先级（功能性缺失）

4. **Promise异步回调封装**
   - Cangjie端仅占位实现
   - 影响: 无法提供现代异步编程接口

5. **GC终结器机制**
   - 缺失原生方法: `_GetMallocFinalizer`
   - 影响: 原生资源可能泄露

6. **资源管理扩展**
   - 无Disposable接口和批量管理
   - registerAndHold逻辑错误
   - 影响: 资源生命周期管理不完善

### 🟢 低优先级（易用性缺失）

7. **工具方法和内存管理**
   - 缺少toArray(), dispose()等便捷方法
   - 事件缓冲区容量较小(1KB vs 8KB)
   - 影响: 开发体验和性能

8. **错误处理一致性**
   - 回调错误处理策略不一致
   - 影响: 调试和问题定位

## 修复建议

### 短期修复（协议兼容性）

#### 1. **修复数值类型序列化体系（最高优先级）**

**1.1 修复 writeFloat32 实现:**
```cangjie
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    let arr = Array<UInt8>(4, repeat: 0)
    value.toBits().writeLittleEndian(arr)  // 写入浮点位模式
    for (idx in 0..4) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), this._length, Int32(arr[idx]))
    }
    this.position += 4
}
```

**1.2 添加 writeFloat64 方法:**
```cangjie
public func writeFloat64(value: Float64): Unit {
    this.checkCapacity(8)
    let arr = Array<UInt8>(8, repeat: 0)
    value.toBits().writeLittleEndian(arr)  // 写入双精度位模式
    for (idx in 0..8) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), this._length, Int32(arr[idx]))
    }
    this.position += 8
}
```

**1.3 添加 writeInt64 方法:**
```cangjie
public func writeInt64(value: Int64): Unit {
    this.checkCapacity(8)
    let arr = Array<UInt8>(8, repeat: 0)
    value.writeLittleEndian(arr)
    for (idx in 0..8) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), this._length, Int32(arr[idx]))
    }
    this.position += 8
}
```

**1.4 修复 writeNumber 智能分发:**
```cangjie
public func writeNumber(value: ?Float64): Unit {
    if (let Some(value) <- value) {
        // 检查是否为整数且在 Int32 范围内
        if (value == Float64(Int32(value)) && value >= Int32.MIN_VALUE && value <= Int32.MAX_VALUE) {
            this.writeTag(Tag.INT32.value)
            this.writeInt32(Int32(value))
        } else {
            // 使用 Float64 而非 Float32
            this.writeTag(Tag.FLOAT64.value)  // 需要添加 FLOAT64 标签
            this.writeFloat64(value)
        }
    } else {
        this.writeTag(Tag.UNDEFINED.value)
    }
}
```

**1.5 添加缺失的标签:**
```cangjie
public open class Tag {
    public static var UNDEFINED: Tag = Tag(101)
    public static var INT32: Tag = Tag(102)
    public static var FLOAT32: Tag = Tag(103)
    public static var STRING: Tag = Tag(104)
    public static var LENGTH: Tag = Tag(105)
    public static var RESOURCE: Tag = Tag(106)
    public static var OBJECT: Tag = Tag(107)
    public static var FLOAT64: Tag = Tag(108)  // 新增
    public static var INT64: Tag = Tag(109)    // 新增
}
```

#### 2. **修复布尔值undefined协议:**
```cangjie
public func writeBoolean(value: ?Bool): Unit {
    this.checkCapacity(1)
    if(let Some(value) <- value) {
        SerializerBase.writeu8(this._buffer, this.position, this._length, if (value) {1} else {0})
    }
    else {
        SerializerBase.writeu8(this._buffer, this.position, this._length, Tag.UNDEFINED.value)  // 使用101而非-1
    }
    this.position++
}
```

#### 3. **修复字符串编码:**
```cangjie
public func writeString(value: String): Unit {
    this.checkCapacity(Int32(4 + value.size * 4 + 1))
    let encodedLength = InteropNativeModule._ManagedStringWrite(value, this.asBuffer(), this._length, this.position + 4)
    // 添加终止符
    SerializerBase.writeu8(this._buffer, this.position + 4 + encodedLength, this._length, 0)
    this.writeInt32(encodedLength + 1)  // 长度包含终止符
    this.position += encodedLength + 1
}
```

### 中期修复（功能补齐）

4. **实现自定义序列化注册:**
```cangjie
private static var customSerializers: ?CustomSerializer = Option.None

static func registerCustomSerializer(serializer: CustomSerializer) {
    if (let Some(current) <- SerializerBase.customSerializers) {
        var node = current
        while (let Some(next) <- node.next) {
            node = next
        }
        node.next = Option.Some(serializer)
    } else {
        SerializerBase.customSerializers = Option.Some(serializer)
    }
}
```

5. **补充缺失的原生方法声明:**
```cangjie
foreign {
    func MaterializeBuffer(data: KPointer, length: Int64, resourceId: Int32, hold: KPointer, release: KPointer): ArrayBuffer
    func GetNativeBufferPointer(data: ArrayBuffer): KPointer
    func GetMallocFinalizer(): KPointer
    // ... 其他缺失方法
}
```

### 长期修复（架构完善）

6. **实现完整的GC终结器机制**
7. **添加Disposable资源管理接口**
8. **实现Promise异步回调封装**
9. **优化内存管理和工具方法**

## 结论

Cangjie 端序列化能力相比 ArkTS 端存在显著缺失，主要体现在:

1. **数值类型序列化体系缺失** - 这是最严重的问题
   - `writeFloat64` 方法完全缺失，无法序列化双精度浮点数
   - `writeFloat32` 实现错误，仅移动位置不写数据
   - `writeNumber` 逻辑错误，存在精度损失、位模式错误、标签混乱
   - 直接导致所有涉及数值的组件属性（fontSize、opacity、坐标等）序列化失败

2. **协议兼容性问题** - 数据类型编码不一致，导致跨端通信失败
   - 布尔undefined值: Cangjie写入-1，ArkTS写入101
   - 字符串编码: Cangjie缺少C风格\0终止符
   - 浮点数格式: 完全不兼容的编码方式

3. **核心功能缺失** - ArrayBuffer、自定义序列化、Promise封装等关键能力缺失

4. **原生接口不完整** - 缺少关键的原生方法支撑（9个方法缺失）

5. **资源管理薄弱** - 无GC集成，资源泄露风险高

6. **工程质量差异** - 错误处理、内存管理、工具方法等方面存在差距

### 修复优先级建议

**🔴 紧急修复（阻断性）:**
1. **数值类型序列化体系** - 修复 writeFloat32/64、writeInt64、writeNumber
2. **协议兼容性** - 修复布尔值、字符串编码不一致问题

**🟡 重要修复（功能性）:**
3. **ArrayBuffer 支持** - 补充原生方法，实现二进制数据传输
4. **自定义序列化扩展** - 实现注册机制，支持Date等类型

**🟢 优化修复（完善性）:**
5. **Promise异步封装** - 提供现代异步编程接口
6. **GC终结器机制** - 完善资源生命周期管理

**数值类型序列化是基础中的基础**，必须优先修复，否则整个 CBG 组件系统的 Cangjie 端都无法正常工作。

---

## 补充发现：深度分析后的遗漏问题

### 1. 反序列化端的关键缺陷

#### 1.1 readNumber 返回类型不兼容

**ArkTS (完整支持):**
```typescript
final readNumber(): number | undefined {
    const pos = this._position
    const tag = this.readInt8().toInt()
    switch (tag) {
        case Tags.UNDEFINED.valueOf():
            return undefined;  // ✅ 支持undefined
        case Tags.INT32.valueOf():
            return this.readInt32()
        case Tags.FLOAT32.valueOf():
            return this.readFloat32()
        default:
            throw new Error(`Unknown number tag: ${tag}`)
    }
}
```

**Cangjie (类型不兼容):**
```cangjie
public func readNumber(): Float64 {  // ❌ 固定返回Float64，无法表示undefined
    let tag = this.readInt8()
    if (tag == Tag.UNDEFINED.value) {
        throw Exception("Read number can't return undefined.")  // ❌ 直接抛异常
    } else if (tag == Tag.INT32.value) {
        return Float64(this.readInt32())
    } else if (tag == Tag.FLOAT32.value) {
        return Float64(this.readFloat32())
    } else {
        throw Exception("Unknown number tag: ${tag}")
    }
}
```

**问题分析:**
- Cangjie的`readNumber`不支持返回undefined，导致可选数值字段反序列化直接失败
- 所有数值统一转为Float64，可能丢失Int32的精确性

#### 1.2 CustomDeserializer 扩展机制完全缺失

**ArkTS 完整实现:**
```typescript
export abstract class CustomDeserializer {
    protected supported: string
    supports(kind: string): boolean { return this.supported.includes(kind) }
    abstract deserialize(serializer: DeserializerBase, kind: string): object
    next: CustomDeserializer | undefined = undefined
}

class DateDeserializer extends CustomDeserializer {
    constructor() { super("Date") }
    deserialize(serializer: DeserializerBase, kind: string): Date {
        return new Date(serializer.readString())
    }
}

// 注册链
private static customDeserializers: CustomDeserializer | undefined = new DateDeserializer()

// 分发逻辑
final readCustomObject(kind: string): object {
    let current = DeserializerBase.customDeserializers
    while (current) {
        if (current!.supports(kind)) {
            return current!.deserialize(this, kind)
        }
        current = current!.next
    }
    const tag = this.readInt8()
    throw Error(`${kind} is not supported`)
}
```

**Cangjie 缺失:**
```cangjie
public func readCustomObject(kind: String): Object {
    throw Exception("readCustomObject")  // ❌ 完全未实现
}
```

**影响:** 无法反序列化Date等自定义类型。

### 2. 字节序处理确认（无问题）

Cangjie正确使用小端字节序，与ArkTS/C++/Kotlin端一致：

```cangjie
// 写入端
value.writeLittleEndian(arr)  // ✅ 正确

// 读取端  
Int32.readLittleEndian(arr)   // ✅ 正确
```

### 3. 内存对齐处理（安全）

Cangjie通过逐字节读取+小端解析的方式天然避免了对齐问题：

```cangjie
let arr = Array<UInt8>(4, {i => UInt8(DeserializerBase.readu8(...))})
return Int32.readLittleEndian(arr)
```

这比C++端的条件编译对齐处理更加安全可靠。

### 4. BigInt 支持缺失（影响较小）

**ArkTS 支持:**
```typescript
export final class RuntimeType {
    static readonly BIGINT = 6  // ✅ 支持BigInt
}
```

**Cangjie:**
```cangjie
public enum RuntimeType {
    |BIGINT  // 6 - ✅ 定义存在，但无对应的 writeBigInt/readBigInt 方法
}
```

**影响:** 当前组件API中少见BigInt，暂不是阻塞问题。

### 5. 缺失能力完整对照表

| 类别 | 缺失能力 | 严重程度 | 影响范围 | 位置 |
|------|----------|----------|----------|------|
| **数值序列化** | writeFloat64方法 | 🔴 极高 | 所有double类型属性 | SerializerBase.cj |
| **数值序列化** | writeFloat32实现错误 | 🔴 极高 | 所有float32类型属性 | SerializerBase.cj:297-300 |
| **数值序列化** | writeNumber逻辑错误 | 🔴 极高 | 所有number类型属性 | SerializerBase.cj:215-259 |
| **数值反序列化** | readNumber不支持undefined | 🔴 高 | 可选数值字段 | DeserializerBase.cj:146-156 |
| **自定义序列化** | CustomSerializer注册 | 🔴 高 | Date等自定义类型 | SerializerBase.cj:80-82 |
| **自定义反序列化** | CustomDeserializer机制 | 🔴 高 | Date等自定义类型 | DeserializerBase.cj:129-131 |
| **资源管理** | registerAndHold计数错误 | 🔴 高 | 资源生命周期 | ResourceManager.cj:65-70 |
| **ArrayBuffer序列化** | writeBuffer实现 | 🟡 中 | 二进制数据传输 | SerializerBase.cj:334-342 |
| **ArrayBuffer反序列化** | readBuffer实现 | 🟡 中 | 二进制数据传输 | DeserializerBase.cj:138-140 |
| **Promise** | 异步回调封装 | 🟡 中 | 异步API | SerializerBase.cj:186-201 |
| **原生方法** | _MaterializeBuffer等 | 🟡 中 | ArrayBuffer支持 | InteropNativeModule.cj |
| **Disposable** | 资源管理接口 | 🟢 低 | 资源批量释放 | ResourceManager.cj |
| **GC终结器** | Finalizable机制 | 🟢 低 | 自动资源清理 | MaterializedBase.cj |
| **BigInt** | BigInt序列化 | 🟢 低 | 大整数场景 | SerializerBase.cj |
| **工具方法** | toArray/dispose等 | 🟢 低 | 开发体验 | SerializerBase.cj |

### 6. 修正的优先级矩阵

**🔴 P0 级 - 阻断性（不修复则系统不可用）:**

1. **writeFloat64 方法添加**
   - 代码行: SerializerBase.cj 新增
   - 修复时长: 30分钟
   - 测试覆盖: 所有double类型属性

2. **writeFloat32 实现修复**
   - 代码行: SerializerBase.cj:297-300
   - 修复时长: 15分钟
   - 测试覆盖: 所有float32类型属性

3. **writeNumber 智能分发修复**
   - 代码行: SerializerBase.cj:215-259
   - 修复时长: 45分钟
   - 测试覆盖: 所有number类型属性

4. **readNumber 支持undefined**
   - 代码行: DeserializerBase.cj:146-156
   - 修复时长: 30分钟
   - 测试覆盖: 可选数值字段

**🔴 P1 级 - 高优先级（严重功能缺失）:**

5. **CustomSerializer 注册机制**
   - 代码行: SerializerBase.cj:80-82
   - 修复时长: 1小时
   - 测试覆盖: Date序列化

6. **CustomDeserializer 完整实现**
   - 代码行: DeserializerBase.cj 新增
   - 修复时长: 1.5小时
   - 测试覆盖: Date反序列化

7. **registerAndHold 计数修复**
   - 代码行: ResourceManager.cj:65-70
   - 修复时长: 10分钟
   - 测试覆盖: 资源生命周期

8. **布尔值/字符串协议兼容**
   - 代码行: SerializerBase.cj:310-332
   - 修复时长: 30分钟
   - 测试覆盖: 基础类型序列化

**🟡 P2 级 - 中优先级（功能性缺失）:**

9. **ArrayBuffer 序列化/反序列化**
10. **Promise 异步封装**
11. **原生方法补充**

**🟢 P3 级 - 低优先级（优化性）:**

12. **Disposable 资源管理接口**
13. **GC 终结器机制**
14. **工具方法补齐**

### 7. 估算修复工作量

| 优先级 | 任务数 | 预计工时 | 测试工时 | 总计 |
|--------|--------|----------|----------|------|
| P0 | 4个 | 2小时 | 2小时 | 4小时 |
| P1 | 4个 | 3.5小时 | 2.5小时 | 6小时 |
| P2 | 3个 | 4小时 | 3小时 | 7小时 |
| P3 | 3个 | 3小时 | 2小时 | 5小时 |
| **总计** | **14个** | **12.5小时** | **9.5小时** | **22小时** |

**建议:** 分3个阶段进行：
- **阶段1 (1-2天)**: P0级修复 + 核心测试
- **阶段2 (2-3天)**: P1级修复 + 完整测试
- **阶段3 (3-4天)**: P2/P3级修复 + 优化

---

## 最终结论与行动建议

经过全面深度分析，Cangjie端序列化能力的问题可以精确归纳为：

### 核心问题（三大类）

**1. 数值类型处理体系缺陷（最严重）**
- writeFloat64 完全缺失
- writeFloat32 只移动位置不写数据
- writeNumber 逻辑错误（精度损失+位模式+标签混乱）
- readNumber 不支持undefined
- **影响范围**: 估计80%以上的组件属性无法正常工作

**2. 扩展机制完全缺失**
- CustomSerializer 注册未实现
- CustomDeserializer 完全未实现  
- **影响范围**: Date等自定义类型无法跨端传输

**3. 协议兼容性问题**
- 布尔undefined使用错误标签值（-1 vs 101）
- 字符串缺少C风格终止符
- ResourceHolder计数逻辑错误
- **影响范围**: 基础类型跨端通信失败

### 行动建议

1. **立即启动P0级修复** - 在1-2天内完成数值类型序列化体系修复
2. **尽快完成P1级修复** - 在1周内补齐扩展机制和协议兼容性
3. **规划P2/P3修复** - 在2周内完成功能性和优化性修复
4. **建立测试体系** - 每个修复必须有对应的单元测试和集成测试
5. **文档同步更新** - 修复后更新API文档和使用指南

### 关键风险

- **风险1**: P0级问题未修复前，Cangjie端基本不可用
- **风险2**: 修复过程中可能引入新的兼容性问题
- **风险3**: 缺乏完整测试覆盖可能导致隐藏问题

### 成功标准

- ✅ 所有组件的数值类型属性（fontSize、opacity、坐标等）可正常序列化/反序列化
- ✅ Date等自定义类型可跨端传输
- ✅ 可选字段（undefined）正确处理
- ✅ 与ArkTS端数据格式100%兼容
- ✅ 所有核心功能有测试覆盖

**修复 Cangjie 序列化能力是整个 CBG 组件系统 Cangjie 端可用性的基础，建议作为最高优先级任务立即启动。**
