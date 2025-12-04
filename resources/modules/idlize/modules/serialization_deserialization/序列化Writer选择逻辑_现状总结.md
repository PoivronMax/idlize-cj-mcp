# 序列化 Writer 选择逻辑 - 现状总结

## 文档信息
- **创建日期**：2025-01-27
- **基于调查**：对生成的 Cangjie 代码的实际分析
- **状态**：✅ 已确认现状

---

## 🔍 关键发现

### ✅ 确认：我们的工具**确实**生成序列化代码！

通过查看生成的 `.cj` 文件，确认我们的工具生成了完整的序列化逻辑。

---

## 📂 生成代码的位置

### 1. **组件类（Component）**
**路径**：`out/cangjie/generated/sig/arkoala-cj/cjv2/src/components/*.cj`

**内容**：只有接口调用，不包含序列化代码
```cangjie
// ArkCommonMethod.cj
public func backdropBlur(value: Float64, options!: Option<BlurOptions> = Option.None): This {
    this.getPeer().backdropBlurAttribute(value, options)  // 调用 Peer 层
    return this
}
```

### 2. **Peer 层（Peer）**  ⚠️ **序列化代码在这里！**
**路径**：`out/cangjie/generated/sig/arkoala-cj/cjv2/src/peers/*Peer.cj`

**内容**：包含序列化代码
```cangjie
// ArkColumnAttributePeer.cj
public func alignItemsAttribute(value: HorizontalAlign): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
    thisSerializer.writeInt32(value.get())  // ⚠️ 序列化方法在这里！
    ArkUIGeneratedNativeModule._ColumnAttribute_setAlignItems(
        this.peer.ptr, 
        thisSerializer.asBuffer(), 
        thisSerializer.length()
    )
    thisSerializer.release()
}
```

### 3. **回调序列化（Callback）**
**路径**：`out/cangjie/generated/sig/arkoala-cj/framework/cangjie/src/Main.cj`

**内容**：回调函数的序列化代码
```cangjie
public func readCallback_Number_Void(deserializer: DeserializerBase): ((parameter: Float64) -> Unit) {
    let _resource: CallbackResource = deserializer.readCallbackResource()
    let _call: UInt64 = deserializer.readPointer()
    let _callSync: UInt64 = deserializer.readPointer()
    return { parameter: Float64 => 
        let _argsSerializer: SerializerBase = SerializerBase.hold();
        _argsSerializer.writeInt32(_resource.resourceId);
        _argsSerializer.writePointer(_call);
        _argsSerializer.writePointer(_callSync);
        _argsSerializer.writeNumber(parameter);  // ⚠️ Float64 使用 writeNumber！
        // ...
    }
}
```

---

## ⚠️ 当前问题：所有 Float64 都使用 writeNumber

### 观察到的模式

**回调参数中的 Float64**：
```cangjie
_argsSerializer.writeNumber(parameter);  // ⚠️ Float64 → writeNumber
```

**枚举类型使用 writeInt32**：
```cangjie
thisSerializer.writeInt32(value.get())  // ✅ Int32 → writeInt32
```

### 问题分析

当前生成的代码中：
- ✅ `Int32` 类型 → 使用 `writeInt32`（正确）
- ⚠️ `Float64` 类型 → 使用 `writeNumber`（**不区分来源**）

**应该的行为**：
- `Float64<from:double>` → 应该使用 `writeFloat64`
- `Float64<from:number>` → 应该使用 `writeNumber`

---

## 🎯 需要修改的位置

### 1. Peer 层的属性方法序列化

**需要查找**：
- 生成 `*AttributePeer.cj` 文件的代码
- 具体在哪里决定使用 `writeNumber` 还是 `writeFloat64`

**可能的位置**：
- `libohos/src/peer-generation/printers/`
- 某个 Peer 生成器或模板

### 2. 回调序列化代码生成

**位置**：`Main.cj` 中的 `readCallback_*` 函数

**需要修改**：
- 根据参数的 `sourceType` 选择 writer
- 如果 `sourceType === 'double'` → `writeFloat64`
- 如果 `sourceType === 'number'` → `writeNumber`

---

## 📝 生成器代码搜索线索

### 关键字搜索

```bash
# 搜索生成 writeNumber 的代码
grep -r "writeNumber" libohos/src/

# 搜索生成 Peer 类的代码
grep -r "AttributePeer\|Peer\.cj" libohos/src/

# 搜索回调生成代码
grep -r "readCallback" libohos/src/
```

### 可能的文件

基于之前的搜索结果：
1. `libohos/src/peer-generation/printers/InterfacePrinter.ts`
   - 包含 `CJInterfacesVisitor`
   
2. `libohos/src/peer-generation/printers/` 目录
   - 可能有专门的 Peer 生成器

3. `arkgen/src/printers/` 目录
   - `ComponentsPrinter.ts`
   - `PeersPrinter.ts`

---

## 🔄 修改策略

### 方案：在生成序列化代码时根据 `sourceType` 选择 writer

**核心逻辑**：

```typescript
function selectWriter(cjType: string, sourceType?: string): string {
    if (cjType === 'Float64') {
        // 关键：根据 sourceType 选择
        if (sourceType === 'number') {
            return 'writeNumber';     // 兼容模式
        } else if (sourceType === 'double') {
            return 'writeFloat64';    // 精确模式
        }
        // 默认：如果没有 sourceType 信息，使用 writeFloat64
        return 'writeFloat64';
    }
    
    if (cjType === 'Float32') return 'writeFloat32';
    if (cjType === 'Int32') return 'writeInt32';
    if (cjType === 'Int64') return 'writeInt64';
    if (cjType === 'Bool' || cjType === 'Boolean') return 'writeBoolean';
    if (cjType === 'String') return 'writeString';
    
    return 'writePointer';  // 对象类型
}
```

**应用位置**：

1. **Peer 属性方法生成器**
   - 在生成 `*Attribute` 方法时
   - 使用 `selectWriter(paramType.cjType, paramType.sourceType)`

2. **回调序列化生成器**
   - 在生成 `readCallback_*` 函数时
   - 对每个参数使用 `selectWriter`

---

## 🎯 下一步行动

### 1. 找到 Peer 生成器代码

```bash
# 搜索生成 "public func XXXAttribute" 的代码
grep -r "Attribute.*func\|writeNumber" libohos/src/peer-generation/

# 或者搜索 Peer 类生成相关
grep -r "Peer.*class\|AttributePeer" libohos/src/
```

### 2. 找到回调生成器代码

```bash
# 搜索生成 "readCallback" 的代码
grep -r "readCallback\|writeNumber" libohos/src/ arkgen/src/
```

### 3. 定位到具体的生成函数

- 找到生成序列化代码的函数
- 确认如何传递 `TypeConversionResult` 信息
- 实现 `selectWriter` 逻辑

---

## 📊 预期修改效果

### 修改前

```cangjie
// 所有 Float64 都用 writeNumber
public func backdropBlurAttribute(value: Float64, options: Option<BlurOptions>): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeNumber(value)  // ❌ 不区分来源
    // ...
}
```

### 修改后

```cangjie
// double → writeFloat64
public func backdropBlurAttribute(value: Float64, options: Option<BlurOptions>): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeFloat64(value)  // ✅ 精确序列化（来自 double）
    // ...
}

// number → writeNumber
public func someNumberMethod(value: Float64): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeNumber(value)  // ✅ 兼容序列化（来自 number）
    // ...
}
```

---

## 📝 总结

### ✅ 已确认

1. 我们的工具**确实生成序列化代码**（在 Peer 层）
2. 序列化代码在 `*AttributePeer.cj` 文件中
3. 当前所有 `Float64` 都使用 `writeNumber`

### ⏳ 需要做

1. 找到生成 Peer 序列化代码的位置
2. 实现 `selectWriter` 逻辑
3. 根据 `sourceType` 生成不同的 writer 调用

### 🎯 核心目标

让生成的代码能够区分：
- `Float64<from:double>` → `writeFloat64`
- `Float64<from:number>` → `writeNumber`

---

**文档版本**: v1.0  
**创建日期**: 2025-01-27  
**状态**: ✅ 现状已确认，待实现修改

