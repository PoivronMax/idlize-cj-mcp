# CBG writeNumber 使用场景分析

## 🎯 **核心发现**

虽然 CBG 在组件属性方法中使用了精确的数值类型（`double`、`int32`），但在**序列化器类**中仍然大量使用 `writeNumber`！

---

## 📊 **writeNumber 使用场景**

### **场景 1：泛型 number 类型的接口**

```typescript
// units.ets 中的接口定义
export interface DirectionalEdgesT {
    start: number;    // ← 仍然是泛型 number
    end: number;      // ← 仍然是泛型 number
    top: number;      // ← 仍然是泛型 number
    bottom: number;   // ← 仍然是泛型 number
}

// 对应的序列化器
export class DirectionalEdgesT_serializer {
    public static write(buffer: SerializerBase, value: DirectionalEdgesT): void {
        let valueSerializer = buffer
        const valueHolderForStart = value.start
        valueSerializer.writeNumber(valueHolderForStart)  // ← 使用 writeNumber
        const valueHolderForEnd = value.end
        valueSerializer.writeNumber(valueHolderForEnd)    // ← 使用 writeNumber
        // ...
    }
}
```

### **场景 2：联合类型中的 number 分支**

```typescript
// 联合类型：string | number | Resource
if (valueHolderForTopTmpValue instanceof string) {
    valueSerializer.writeInt8((0).toChar())
    valueSerializer.writeString(valueHolderForTopTmpValueForIdx0)
} else if (valueHolderForTopTmpValue instanceof number) {
    valueSerializer.writeInt8((1).toChar())
    valueSerializer.writeNumber(valueHolderForTopTmpValueForIdx1)  // ← 使用 writeNumber
} else if (valueHolderForTopTmpValue instanceof Resource) {
    valueSerializer.writeInt8((2).toChar())
    Resource_serializer.write(valueSerializer, valueHolderForTopTmpValueForIdx2)
}
```

---

## 🔍 **详细分析**

### **为什么还有 number 类型？**

1. **组件属性方法**：已经精确化
   ```typescript
   // text.ets - 组件方法中使用精确类型
   setFontSizeAttribute(value: double | string | Resource | undefined): void {
       // ...
       thisSerializer.writeFloat64(valueTmpValue)  // ← 使用 writeFloat64
   }
   ```

2. **工具类型和接口**：仍使用泛型 number
   ```typescript
   // units.ets - 工具接口仍使用 number
   export interface DirectionalEdgesT {
       start: number;  // ← 泛型 number
       end: number;    // ← 泛型 number
   }
   ```

3. **联合类型分支**：number 作为联合类型的一个选项
   ```typescript
   // 类型定义：Length = string | number | Resource
   // 序列化时需要处理 number 分支
   ```

### **CBG 的类型处理策略**

```mermaid
graph TD
    A[原始 DTS] --> B[CBG 处理]
    B --> C[组件属性方法]
    B --> D[工具类型接口]
    B --> E[联合类型]
    
    C --> F[精确类型: double/int32]
    D --> G[保持 number]
    E --> H[包含 number 分支]
    
    F --> I[writeFloat64/writeInt32]
    G --> J[writeNumber]
    H --> K[writeNumber for number branch]
```

---

## 📋 **具体使用统计**

### **writeNumber 使用的文件类型**

| 文件类型 | 使用场景 | 示例 |
|----------|----------|------|
| **units.ets** | 工具类型序列化器 | `DirectionalEdgesT_serializer` |
| **组件.ets** | 联合类型 number 分支 | `Length = string \| number \| Resource` |
| **common.ets** | 通用类型序列化器 | 各种包含 number 的接口 |

### **writeNumber vs 精确类型方法**

```typescript
// ✅ 组件属性方法：使用精确类型
setFontSizeAttribute(value: double | string | Resource | undefined): void {
    if (valueTmpValue instanceof double) {
        thisSerializer.writeFloat64(valueTmpValue)  // ← 精确方法
    }
}

// ✅ 序列化器类：使用 writeNumber
export class SomeInterface_serializer {
    public static write(buffer: SerializerBase, value: SomeInterface): void {
        const someField = value.someField  // someField: number
        valueSerializer.writeNumber(someField)  // ← writeNumber
    }
}

// ✅ 联合类型分支：使用 writeNumber
if (value instanceof number) {
    thisSerializer.writeInt8((1).toChar())
    thisSerializer.writeNumber(value)  // ← writeNumber for number branch
}
```

---

## 🎯 **关键结论**

### **CBG 的双重策略**

1. **组件接口层**：类型精确化
   - 组件属性方法使用 `double`、`int32` 等精确类型
   - 序列化时使用对应的 `writeFloat64`、`writeInt32`

2. **工具类型层**：保持泛型
   - 工具接口、配置对象仍使用 `number`
   - 序列化时使用 `writeNumber`

### **为什么这样设计？**

1. **向后兼容**：工具类型需要保持与现有代码的兼容性
2. **灵活性**：某些场景下 `number` 的语义更合适
3. **渐进式迁移**：优先精确化最重要的组件属性

### **对 Cangjie 实现的启示**

```typescript
// Cangjie SerializerBase 需要同时支持两种方式

class SerializerBase {
    // ✅ 必须实现：精确类型方法
    public func writeFloat64(value: Float64): Void { ... }
    public func writeInt32(value: Int32): Void { ... }
    
    // ✅ 必须实现：泛型 number 方法
    public func writeNumber(value: Number): Void {
        // 根据实际值的类型选择合适的写入方法
        if (value is Float64) {
            writeFloat64(value as Float64)
        } else if (value is Int32) {
            writeInt32(value as Int32)
        } else {
            // 默认处理
            writeFloat64(value.toFloat64())
        }
    }
}
```

---

## 📊 **writeNumber 调用统计**

基于搜索结果，`writeNumber` 在以下文件中被大量使用：

### **高频使用文件**

| 文件 | 主要用途 | writeNumber 场景 |
|------|----------|------------------|
| `units.ets` | 工具类型序列化器 | `DirectionalEdgesT`, `BorderRadius` 等 |
| `common.ets` | 通用类型序列化器 | 各种配置对象 |
| `text.ets` | Text 组件 | 联合类型 number 分支 |
| `column.ets` | Column 组件 | 联合类型 number 分支 |
| `row.ets` | Row 组件 | 联合类型 number 分支 |

### **使用模式**

1. **纯 number 接口**：`writeNumber(value.field)`
2. **联合类型分支**：`if (value instanceof number) writeNumber(value)`
3. **数组元素**：`writeNumber(array[i])` where array: number[]

---

## 💡 **实际意义**

### **CBG 的策略是合理的**

1. **组件属性**：用户直接使用，需要类型安全 → 精确类型
2. **内部工具**：框架内部使用，需要灵活性 → 泛型 number
3. **联合类型**：兼容现有 API → 保留 number 选项

### **对我们的启示**

```typescript
// ✅ Cangjie 需要支持完整的序列化能力
writeFloat64()   // 精确类型 - 高优先级
writeInt32()     // 精确类型 - 高优先级
writeNumber()    // 泛型类型 - 同样重要！
```

**结论**：`writeNumber` 不是遗留问题，而是 CBG 有意保留的**双重类型策略**的重要组成部分！

---

*分析日期: 2025-10-22*  
*基于 CBG 生成代码的实际调用统计*
