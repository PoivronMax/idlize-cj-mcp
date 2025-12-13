# CBG 精确数值类型序列化分析

## 🎯 **CBG 支持的精确数值类型**

基于对 CBG `SerializerBase.ts` 和生成代码的分析，CBG 支持以下精确数值类型：

---

## 📊 **完整的数值类型列表**

### **整数类型**

| 类型 | 位数 | 序列化方法 | 使用场景 |
|------|------|------------|----------|
| **int8** | 8位 | `writeInt8()` | 类型标记、枚举值、布尔值 |
| **int32** | 32位 | `writeInt32()` | 计数、索引、层级、枚举 |
| **int64** | 64位 | `writeInt64()` | ID、时间戳、指针 |

### **浮点类型**

| 类型 | 位数 | 序列化方法 | 使用场景 |
|------|------|------------|----------|
| **float32** | 32位 | `writeFloat32()` | 单精度浮点数 |
| **double** | 64位 | `writeFloat64()` | 尺寸、坐标、比例、透明度 |

### **特殊类型**

| 类型 | 序列化方法 | 使用场景 |
|------|------------|----------|
| **number** | `writeNumber()` | 泛型数值（自动分发） |
| **boolean** | `writeBoolean()` | 布尔值 |
| **pointer** | `writePointer()` | 内存指针（实际调用 writeInt64） |

---

## 🔍 **序列化操作详解**

### **1. int8 类型**

```typescript
// 用途：类型标记、联合类型索引
final writeInt8(value: int32) {
    this.ensureCapacity(1)
    const pos = this.position
    this.position += 1
    unsafeMemory.writeInt8(pos, value.toByte())
}

// 使用示例：
thisSerializer.writeInt8(RuntimeType.OBJECT)        // 类型标记
thisSerializer.writeInt8((0).toChar())              // 联合类型索引
thisSerializer.writeInt8(Tags.UNDEFINED.valueOf())  // undefined 标记
```

### **2. int32 类型**

```typescript
// 用途：计数、索引、枚举值
final writeInt32(value: int32) {
    this.ensureCapacity(4)
    const pos = this.position
    this.position += 4
    unsafeMemory.writeInt32(pos, value)
}

// 使用示例：
thisSerializer.writeInt32(valueTmpValue)                    // 直接 int32 值
thisSerializer.writeInt32(enumValue.valueOf())              // 枚举值
thisSerializer.writeInt32(enumValue.getOrdinal())           // 枚举序号
thisSerializer.writeInt32((array.length).toInt())           // 数组长度
```

### **3. int64 类型**

```typescript
// 用途：ID、时间戳、指针
final writeInt64(value: int64) {
    this.ensureCapacity(8)
    const pos = this.position
    this.position += 8
    unsafeMemory.writeInt64(pos, value)
}

// 使用示例：
thisSerializer.writeInt64(resourceId)     // 资源 ID
thisSerializer.writeInt64(timestamp)      // 时间戳
thisSerializer.writePointer(ptr)          // 指针（内部调用 writeInt64）
```

### **4. float32 类型**

```typescript
// 用途：单精度浮点数
final writeFloat32(value: float32) {
    this.ensureCapacity(4)
    const pos = this.position
    this.position += 4
    unsafeMemory.writeFloat32(pos, value)
}

// 使用场景：相对较少，主要在特定的图形计算中
```

### **5. double (float64) 类型**

```typescript
// 用途：双精度浮点数（最常用的浮点类型）
final writeFloat64(value: double) {
    this.ensureCapacity(8)
    const pos = this.position
    this.position += 8
    unsafeMemory.writeFloat64(pos, value)
}

// 使用示例：
thisSerializer.writeFloat64(fontSize)      // 字体大小
thisSerializer.writeFloat64(opacity)       // 透明度
thisSerializer.writeFloat64(x)             // X 坐标
thisSerializer.writeFloat64(y)             // Y 坐标
```

### **6. number 类型（智能分发）**

```typescript
// 用途：泛型数值，根据值的范围自动选择合适的类型
final writeNumber(value: number | undefined) {
    if (value === undefined) {
        this.writeTag(Tags.UNDEFINED)
        return
    }
    
    if (value.isInt() && value >= INT32_MIN && value <= INT32_MAX) {
        this.writeTag(Tags.INT32)
        this.writeInt32(value.toInt())
    } else {
        this.writeInt8(Tags.FLOAT32)
        this.writeFloat32(value.toFloat())
    }
}

// 智能分发逻辑：
// - 整数且在 int32 范围内 → writeInt32
// - 其他情况 → writeFloat32
```

---

## 🎯 **实际使用场景分析**

### **组件属性中的类型使用**

```typescript
// text.ets 中的实际例子

// 1. fontSize: double | string | Resource | undefined
setFontSizeAttribute(value: double | string | Resource | undefined): void {
    if (valueTmpValue instanceof double) {
        thisSerializer.writeInt8((0).toChar())           // 联合类型索引
        thisSerializer.writeFloat64(valueTmpValue)       // ← double → writeFloat64
    }
}

// 2. maxLines: int32 | undefined  
setMaxLinesAttribute(value: int32 | undefined): void {
    if (value !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        thisSerializer.writeInt32(valueTmpValue)         // ← int32 → writeInt32
    }
}

// 3. fontColor: ResourceColor (Color | int32 | string | Resource)
setFontColorAttribute(value: ResourceColor | undefined): void {
    if (valueTmpValue instanceof Color) {
        thisSerializer.writeInt8((0).toChar())
        thisSerializer.writeInt32(valueTmpValue.getOrdinal())  // ← 枚举 → writeInt32
    } else if (valueTmpValue instanceof int32) {
        thisSerializer.writeInt8((1).toChar())
        thisSerializer.writeInt32(valueTmpValue)         // ← int32 → writeInt32
    }
}
```

### **序列化器类中的类型使用**

```typescript
// 工具类型序列化器中的例子

// DirectionalEdgesT { start: number, end: number, top: number, bottom: number }
export class DirectionalEdgesT_serializer {
    public static write(buffer: SerializerBase, value: DirectionalEdgesT): void {
        valueSerializer.writeNumber(value.start)        // ← number → writeNumber
        valueSerializer.writeNumber(value.end)          // ← number → writeNumber
        valueSerializer.writeNumber(value.top)          // ← number → writeNumber
        valueSerializer.writeNumber(value.bottom)       // ← number → writeNumber
    }
}
```

---

## 📋 **类型映射规则**

### **CBG 的类型选择策略**

| 声明类型 | 语义场景 | 序列化方法 | 示例 |
|----------|----------|------------|------|
| **double** | 尺寸、坐标、比例 | `writeFloat64()` | fontSize, opacity, x, y |
| **int32** | 计数、索引、层级 | `writeInt32()` | maxLines, zIndex, count |
| **int64** | ID、时间戳 | `writeInt64()` | resourceId, timestamp |
| **枚举** | 枚举值 | `writeInt32(enum.valueOf())` | FontStyle, TextAlign |
| **Color** | 颜色枚举 | `writeInt32(color.getOrdinal())` | Color.Red, Color.Blue |
| **number** | 泛型数值 | `writeNumber()` | 工具类型中的数值字段 |

### **联合类型处理**

```typescript
// 联合类型的标准处理模式
if (value instanceof Type1) {
    thisSerializer.writeInt8((0).toChar())      // 类型索引
    thisSerializer.writeSpecificMethod(value)   // 对应的序列化方法
} else if (value instanceof Type2) {
    thisSerializer.writeInt8((1).toChar())      // 类型索引
    thisSerializer.writeSpecificMethod(value)   // 对应的序列化方法
}

// 具体例子：double | string | Resource
if (valueTmpValue instanceof double) {
    thisSerializer.writeInt8((0).toChar())
    thisSerializer.writeFloat64(valueTmpValue)  // ← double 分支
} else if (valueTmpValue instanceof string) {
    thisSerializer.writeInt8((1).toChar())
    thisSerializer.writeString(valueTmpValue)   // ← string 分支
} else if (valueTmpValue instanceof Resource) {
    thisSerializer.writeInt8((2).toChar())
    Resource_serializer.write(thisSerializer, valueTmpValue)  // ← Resource 分支
}
```

---

## 🔧 **序列化的技术细节**

### **内存布局**

```typescript
// 每种类型的内存占用
writeInt8():    1 byte   // 类型标记、索引
writeInt32():   4 bytes  // 整数、枚举、长度
writeInt64():   8 bytes  // ID、时间戳、指针
writeFloat32(): 4 bytes  // 单精度浮点
writeFloat64(): 8 bytes  // 双精度浮点
```

### **缓冲区管理**

```typescript
// 自动扩容机制
final writeFloat64(value: double) {
    this.ensureCapacity(8)          // 确保有足够空间
    const pos = this.position       // 当前写入位置
    this.position += 8              // 更新位置
    unsafeMemory.writeFloat64(pos, value)  // 写入数据
}
```

### **字节序**

CBG 使用**小端字节序**（Little Endian）进行序列化，这与大多数现代处理器架构一致。

---

## 💡 **对 Cangjie 实现的指导**

### **必须实现的方法**

```typescript
// ✅ 高优先级：组件属性常用
class SerializerBase {
    writeInt8(value: Int8): Void        // 类型标记、索引
    writeInt32(value: Int32): Void      // 计数、枚举
    writeFloat64(value: Float64): Void  // 尺寸、坐标
    writeString(value: String): Void    // 字符串
    writeBoolean(value: Boolean): Void  // 布尔值
}

// ✅ 中优先级：完整支持
writeInt64(value: Int64): Void      // ID、时间戳
writeFloat32(value: Float32): Void  // 单精度浮点

// ✅ 低优先级：特殊场景
writeNumber(value: Number): Void    // 智能分发
writeBuffer(value: ArrayBuffer): Void  // 二进制数据
writePointer(value: Pointer): Void  // 指针（调用 writeInt64）
```

### **智能分发实现**

```typescript
// Cangjie 中的 writeNumber 实现建议
public func writeNumber(value: Number): Void {
    match (value) {
        case is Int32 => {
            writeTag(Tags.INT32)
            writeInt32(value as Int32)
        }
        case is Float64 => {
            writeTag(Tags.FLOAT64)
            writeFloat64(value as Float64)
        }
        case is Float32 => {
            writeTag(Tags.FLOAT32)
            writeFloat32(value as Float32)
        }
        default => {
            // 默认转换为 Float64
            writeTag(Tags.FLOAT64)
            writeFloat64(value.toFloat64())
        }
    }
}
```

---

## 📊 **使用频率统计**

基于对 CBG 生成代码的分析：

| 序列化方法 | 使用频率 | 主要场景 |
|------------|----------|----------|
| `writeInt8()` | 极高 | 类型标记、联合类型索引 |
| `writeInt32()` | 高 | 枚举值、计数、索引 |
| `writeFloat64()` | 高 | 组件尺寸、坐标属性 |
| `writeString()` | 高 | 文本内容、资源路径 |
| `writeNumber()` | 中 | 工具类型、兼容性场景 |
| `writeInt64()` | 中 | 资源 ID、时间戳 |
| `writeFloat32()` | 低 | 特定图形计算 |
| `writeBuffer()` | 极低 | 二进制数据传输 |

---

## 🎯 **总结**

### **CBG 的精确类型策略**

1. **组件接口**：使用精确类型（double、int32）+ 对应的精确序列化方法
2. **工具类型**：保留 number + 使用智能分发的 writeNumber
3. **特殊场景**：根据具体需求选择合适的类型

### **序列化的核心原则**

1. **类型安全**：每种类型都有对应的序列化方法
2. **性能优化**：直接写入内存，避免不必要的转换
3. **兼容性**：支持泛型 number 的智能分发
4. **扩展性**：统一的序列化接口，便于添加新类型

这为 Cangjie 的 SerializerBase 实现提供了完整的参考蓝图！

---

*分析日期: 2025-10-22*  
*基于 CBG SerializerBase.ts 和生成代码分析*
