## ArkTS 序列化机制深度解析

本稿对 ArkTS 端生成代码的序列化机制进行系统性梳理，仅聚焦 ArkTS 与 FFI 边界（不涉及 Cangjie 侧）。

---

## 一、FFI 函数签名的三种模式

- **实例方法（最常见）**: `(node, buffer, length)`
  - ArkTS：`ArkUIGeneratedNativeModule._Xxx(this.peer.ptr, buf, len)`
  - 用于组件实例属性设置、事件绑定等

- **静态方法（无实例）**: `(buffer, length)`
  - ArkTS：`ArkUIGeneratedNativeModule._Xxx(buf, len)`
  - 用于全局/扩展器能力，不依赖具体组件实例

- **混合模式（性能优化）**: `(node?, buffer, length, primitive1, ...)`
  - 原始类型（如 `int32/float64/pointer`）直接作为独立参数传递，复杂类型打包进 `buffer`

示例（节选）：

```typescript
// 实例方法：node + buffer + length
ArkUIGeneratedNativeModule._CheckboxAttribute_setSelect(this.peer.ptr, thisSerializer.asBuffer(), thisSerializer.length())

// 静态方法：buffer + length
ArkUIGeneratedNativeModule._AnimationExtender_OpenImplicitAnimation(thisSerializer.asBuffer(), thisSerializer.length())

// 混合模式：buffer + length + primitive
ArkUIGeneratedNativeModule._SystemOps_setFrameCallback(thisSerializer.asBuffer(), thisSerializer.length(), delayTime)
```

---

## 二、序列化数据流转（ArkTS 侧）

1) 获取序列化器：`const s = SerializerBase.hold()`
2) 写入数据：按类型策略写入 RuntimeType、Union 索引、实际数据
3) 调用 FFI：传递 `node? + buffer + length (+ primitives...)`
4) 释放资源：`s.release()`

数据流示意：

```
ArkTS: hold() -> write(...) -> callFFI(node?, buffer, length, ...) -> release()
```

---

## 三、类型驱动的序列化策略

### 3.1 Optional 可选类型

格式：`[RuntimeType:int8] + [Value if OBJECT]`

```typescript
if (value !== undefined) {
  s.writeInt8(RuntimeType.OBJECT)
  // 写入实际值 ...
} else {
  s.writeInt8(RuntimeType.UNDEFINED)
}
```

关键点：
- 任何可选字段都先写入 RuntimeType；OBJECT 时跟随真实值；UNDEFINED 时不写值

### 3.2 Union 联合类型

格式：`[RuntimeType:int8] + [UnionIndex:int8] + [BranchData]`

```typescript
s.writeInt8(RuntimeType.OBJECT)
if (v instanceof TypeA) {
  s.writeInt8((0).toChar())
  // 写 TypeA 数据
} else if (v instanceof TypeB) {
  s.writeInt8((1).toChar())
  // 写 TypeB 数据
}
```

关键点：
- 先写 RuntimeType，再写分支索引，最后按分支类型写入数据
- 分支顺序必须在读写两端严格一致

### 3.3 Enum 枚举类型

策略：作为对象值，序列化其序数值（int32）

```typescript
s.writeInt8(RuntimeType.OBJECT)
s.writeInt32(enumValue.valueOf())
```

### 3.4 数组

策略：`[Length:int32] + elements...`

```typescript
s.writeInt32(arr.length)
for (const x of arr) { s.writeNumber(x) }
```

### 3.5 对象（interface/class-like 数据）

策略：按字段顺序逐个写入；可选字段仍以 RuntimeType 头标记

```typescript
// serializer.write(buffer, value)
// 1) 可选字段写 RuntimeType
// 2) 基础/复杂字段按各自策略写入
```

### 3.6 回调（Callback）

策略：写入回调资源与调用指针三元组

```typescript
s.writeInt8(RuntimeType.OBJECT)
s.holdAndWriteCallback(callback) // 内部写入：CallbackResource + callPtr + callSyncPtr
```

---

## 四、三种 FFI 模式详解与示例

### 4.1 实例方法 `(node, buffer, length)`

用途：组件实例属性设置/事件绑定等

```typescript
setSelectedColorAttribute(value: ResourceColor | undefined): void {
  const s = SerializerBase.hold()
  if (value !== undefined) {
    s.writeInt8(RuntimeType.OBJECT)
    const v = value!
    if (v instanceof Color) { s.writeInt8((0).toChar()); s.writeInt32(v.getOrdinal()) }
    else if (v instanceof int32) { s.writeInt8((1).toChar()); s.writeInt32(v) }
    else if (v instanceof string) { s.writeInt8((2).toChar()); s.writeString(v) }
    else { s.writeInt8((3).toChar()); Resource_serializer.write(s, v as any) }
  } else {
    s.writeInt8(RuntimeType.UNDEFINED)
  }
  ArkUIGeneratedNativeModule._CheckboxAttribute_setSelectedColor(this.peer.ptr, s.asBuffer(), s.length())
  s.release()
}
```

要点：
- `this.peer.ptr` 作为实例 `node` 指针始终排在第一位
- buffer/length 紧随其后

### 4.2 静态方法 `(buffer, length)`

用途：全局扩展能力、与实例无关的操作

```typescript
// 仅序列化复杂参数至 buffer，然后调用静态 FFI
ArkUIGeneratedNativeModule._AnimationExtender_OpenImplicitAnimation(s.asBuffer(), s.length())
```

要点：
- 无 `node` 参数
- 所有参数都走序列化

### 4.3 混合模式 `(node?, buffer, length, primitive...)`

用途：需要同时传递复杂对象（入 buffer）与原始类型（直传）的性能优化场景

```typescript
// 示例：静态 + 原始参数直传
ArkUIGeneratedNativeModule._SystemOps_setFrameCallback(s.asBuffer(), s.length(), delayTime)

// 示例：实例 + 原始参数直传
ArkUIGeneratedNativeModule._LazyForEachOps_Sync(this.peer.ptr, totalCount, s.asBuffer(), s.length())
```

要点：
- 原始类型（int32/float64/pointer/boolean 等）不进入 buffer，直接作为独立参数
- 复杂类型（对象、回调、Union、数组）进入 buffer
- 参数顺序规范：`node? -> buffer -> length -> primitives...`

---

## 五、Union 与 Optional 的序列化格式小结

- Optional：`[RuntimeType:int8] + [Value if OBJECT]`
- Union：`[RuntimeType:int8] + [UnionIndex:int8] + [BranchData]`
- Enum：`
  - Optional 包装：先写 RuntimeType
  - 值：`writeInt32(enum.valueOf())`
`

实践要点：
- RuntimeType 与 UnionIndex 都使用 `int8`，体积小、解析快
- 分支索引必须稳定，严格与生成顺序一致

---

## 六、回调的序列化与调用链

写入（注册阶段）：

```typescript
s.writeInt8(RuntimeType.OBJECT)
s.holdAndWriteCallback(cb)
// => CallbackResource(resourceId) + callPtr + callSyncPtr 写入到 buffer
```

调用（被触发阶段，概念示意）：

```typescript
const proxy = (arg0: boolean) => {
  const a = SerializerBase.hold()
  a.writeInt32(resourceId)
  a.writePointer(callPtr)
  a.writePointer(callSyncPtr)
  a.writeBoolean(arg0)
  InteropNativeModule._CallCallbackSync(10, /* methodId */ 313269291, a.asBuffer(), a.length())
  a.release()
}
```

要点：
- 注册时仅传递“如何调用”的三元组；真正调用时再次走一次序列化

---

## 七、设计准则与最佳实践

- **顺序一致性**：写入与读取顺序必须完全一致（RuntimeType → UnionIndex → 数据）
- **类型分流**：
  - 原始类型直传，避免不必要的序列化
  - 复杂类型统一进 buffer，便于批量传输与演进
- **资源管理**：`hold()`/`release()` 配对，避免泄漏
- **可扩展性**：通过 serializer/readers 统一扩展新类型
- **稳定性**：Union 分支索引稳定、枚举取序数、可选统一写头

---

## 八、速查清单（Cheatsheet）

- FFI 形态：
  - 实例：`(node, buffer, length)`
  - 静态：`(buffer, length)`
  - 混合：`(node?, buffer, length, primitives...)`

- 写入 API 常用：
  - `writeInt8 / writeInt32 / writeFloat64 / writeBoolean / writeString / writeNumber / writePointer`
  - `holdAndWriteCallback / holdAndWriteObject`

- 模式模板：
  - Optional：`writeInt8(RuntimeType.OBJECT|UNDEFINED)`
  - Union：`writeInt8(OBJECT) + writeInt8(selector) + write(...)`
  - Enum：`writeInt8(OBJECT) + writeInt32(valueOf())`
  - Array：`writeInt32(len) + loop(write(...))`
  - Object：按字段顺序依次写（可选字段先写头）

---

最后更新：2025-11-03



