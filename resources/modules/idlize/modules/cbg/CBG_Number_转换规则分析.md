# CBG Number 转换规则分析

## 概述

CBG 的 `etsgen` 工具通过 ArkTS 编译器将 TypeScript `number` 类型细分为具体的 IDL 数值类型。本文档分析了 CBG 的转换规则，为我们的 Cangjie 代码生成提供参考。

## CBG 转换流程

```
DTS (number) → ArkTS 编译器类型推断 → IDL (i32/f64/f32/i64) → Peer 代码生成
```

### 核心转换逻辑

```typescript
// CBG etsgen/src/generate.ts
if (arkts.isETSPrimitiveType(type))
    return this.serializePrimitive((type as arkts.ETSPrimitiveType).primitiveType)

serializePrimitive(type: arkts.Es2pandaPrimitiveType): idl.IDLType {
    switch (type) {
        case arkts.Es2pandaPrimitiveType.PRIMITIVE_TYPE_INT: return idl.IDLI32Type      // i32
        case arkts.Es2pandaPrimitiveType.PRIMITIVE_TYPE_DOUBLE: return idl.IDLF64Type  // f64
        case arkts.Es2pandaPrimitiveType.PRIMITIVE_TYPE_FLOAT: return idl.IDLF32Type   // f32
        case arkts.Es2pandaPrimitiveType.PRIMITIVE_TYPE_LONG: return idl.IDLI64Type    // i64
        // ...
    }
}
```

## 转换规则分析

### 1. 纯数值类型属性（无联合类型）

从 CBG IDL 输出中提取的纯数值类型映射：

#### i32 类型属性
```
_stub → i32                    // 占位符
delay → i32                    // 延迟时间（毫秒）
duration → i32                 // 持续时间（毫秒）
iterations → i32               // 迭代次数
maxLines → i32                 // 最大行数
zIndex → i32                   // 层级索引
width → i32                    // 宽度（像素，整数）
height → i32                   // 高度（像素，整数）
gridCount → i32                // 网格数量
levelUniqueId → i32            // 层级唯一ID
deviceId → i32                 // 设备ID
targetDisplayId → i32          // 目标显示ID
```

#### f64 类型属性
```
fontSize → f64                 // 字体大小
opacity → f64                  // 透明度 (0.0-1.0)
brightness → f64               // 亮度
saturation → f64               // 饱和度
scale → f64                    // 缩放比例
radius → f64                   // 圆角半径
pressure → f64                 // 压力值
x → f64                        // X坐标
y → f64                        // Y坐标
z → f64                        // Z坐标
width → f64                    // 宽度（浮点数）
height → f64                   // 高度（浮点数）
centerZ → f64                  // Z轴中心
perspective → f64              // 透视值
```

#### i64 类型属性
```
timestamp → i64                // 时间戳
unicode → i64                  // Unicode值
screenId → i64                 // 屏幕ID
```

### 2. 联合类型属性（包含 undefined/Resource）

常见的联合类型模式：

```idl
attribute ((f64 or String or Resource) or undefined) fontSize;
attribute (i32 or undefined) maxLines;
attribute ((f64 or Resource) or undefined) opacity;
attribute (i32 or undefined) zIndex;
attribute (f64 or String) width;
attribute (f64 or String) height;
```

### 3. 核心属性类型映射

基于 CBG IDL 输出的关键属性映射：

| 属性名 | IDL类型 | 说明 | 示例值 |
|--------|---------|------|--------|
| **fontSize** | `f64` | 字体大小，支持小数 | 16.5 |
| **maxLines** | `i32` | 最大行数，整数 | 3 |
| **opacity** | `f64` | 透明度，0.0-1.0 | 0.8 |
| **zIndex** | `i32` | 层级，整数 | 100 |
| **brightness** | `f64` | 亮度，浮点数 | 1.2 |
| **scale** | `f64` | 缩放比例 | 1.5 |
| **radius** | `f64` | 圆角半径 | 8.0 |
| **duration** | `i32` | 动画时长（毫秒） | 300 |
| **delay** | `i32` | 延迟时间（毫秒） | 100 |
| **iterations** | `i32` | 迭代次数 | 2 |
| **pressure** | `f64` | 触摸压力 | 0.5 |

### 4. 几何和坐标属性

```
x, y, z → f64                  // 3D坐标
globalX, globalY → f64         // 全局坐标
localX, localY → f64           // 局部坐标
offsetX, offsetY → f64         // 偏移量
width, height → f64            // 尺寸（浮点）
centerZ, perspective → f64     // 3D变换参数
```

### 5. 动画和交互属性

```
duration, delay → i32          // 时间（毫秒，整数）
iterations → i32               // 次数（整数）
tempo → f64                    // 节拍（浮点）
scale → f64                    // 缩放（浮点）
velocity, velocityX, velocityY → f64  // 速度（浮点）
```

## 推断规则总结

基于 CBG 的转换结果，可以总结以下规则：

### i32 类型（整数）
- **计数类型**：maxLines, iterations, gridCount, count
- **ID类型**：deviceId, levelUniqueId, targetDisplayId
- **时间类型**：duration, delay（毫秒）
- **索引类型**：zIndex, index, selectedIndex
- **像素类型**：width, height（当作为像素值时）

### f64 类型（浮点数）
- **比例类型**：opacity, brightness, saturation, scale
- **尺寸类型**：fontSize, radius, width, height（当作为尺寸时）
- **坐标类型**：x, y, z, offsetX, offsetY
- **物理量**：pressure, velocity, force
- **3D变换**：perspective, centerZ

### 特殊情况
- **Canvas 相关**：width, height 通常是 i32（像素）
- **文本相关**：fontSize 总是 f64
- **动画相关**：duration, delay 是 i32（毫秒），tempo, scale 是 f64

## 实现建议

为了在 Cangjie 代码生成中复现 CBG 的转换逻辑，建议：

1. **创建属性名映射表**：基于上述分析建立 `属性名 → 数值类型` 的映射
2. **实现上下文推断**：考虑属性所在的接口/组件类型
3. **默认规则**：未明确映射的 `number` 类型默认为 `f64`
4. **验证机制**：与 CBG IDL 输出进行对比验证

### 6. 方法参数类型

从 CBG IDL 中提取的方法参数数值类型：

```idl
// f64 类型参数
this onClick(..., (f64 or undefined) distanceThreshold);
this blur((f64 or undefined) blurRadius, ...);
this linearGradientBlur((f64 or undefined) value, ...);
this backdropBlur((f64 or undefined) radius, ...);
this minFontScale(((f64 or Resource) or undefined) scale);
this maxFontScale(((f64 or Resource) or undefined) scale);
this minFontSize(((f64 or String or Resource) or undefined) minSize);
this maxFontSize(((f64 or String or Resource) or undefined) maxSize);

// i32 类型参数
this cachedCount((i32 or undefined) count, ...);
this lanes(((i32 or LengthConstrain) or undefined) value, ...);
this maxLines(((i32 or Resource) or undefined) line);
this fontWeight(((i32 or FontWeight or String or Resource) or undefined) value);
this displayCount(((i32 or String or SwiperAutoFill) or undefined) value, ...);
this symbolEffect(..., (i32 or undefined) triggerValue);
this mesh(..., (i32 or undefined) column, (i32 or undefined) row);
```

### 7. 完整的属性名映射表

基于 CBG IDL 输出，建立完整的 `属性名 → IDL类型` 映射表：

```javascript
const NUMBER_TYPE_MAPPING = {
  // 文本相关 - f64
  "fontSize": "f64",
  "minFontSize": "f64", 
  "maxFontSize": "f64",
  "lineHeight": "f64",
  "letterSpacing": "f64",
  "wordSpacing": "f64",
  
  // 行数相关 - i32
  "maxLines": "i32",
  "lines": "i32",
  
  // 视觉效果 - f64
  "opacity": "f64",
  "brightness": "f64",
  "saturation": "f64",
  "contrast": "f64",
  "grayscale": "f64",
  "hueRotate": "f64",
  
  // 几何属性 - f64
  "radius": "f64",
  "scale": "f64",
  "scaleX": "f64",
  "scaleY": "f64",
  "rotate": "f64",
  "rotateX": "f64",
  "rotateY": "f64",
  "rotateZ": "f64",
  
  // 坐标和偏移 - f64
  "x": "f64",
  "y": "f64", 
  "z": "f64",
  "offsetX": "f64",
  "offsetY": "f64",
  "translateX": "f64",
  "translateY": "f64",
  "translateZ": "f64",
  
  // 层级和索引 - i32
  "zIndex": "i32",
  "index": "i32",
  "selectedIndex": "i32",
  "activeIndex": "i32",
  
  // 时间相关 - i32 (毫秒)
  "duration": "i32",
  "delay": "i32",
  "timeout": "i32",
  
  // 计数相关 - i32
  "count": "i32",
  "cachedCount": "i32",
  "gridCount": "i32",
  "iterations": "i32",
  
  // 尺寸相关 - 根据上下文
  "width": "f64",      // 默认 f64，Canvas 等特殊情况为 i32
  "height": "f64",     // 默认 f64，Canvas 等特殊情况为 i32
  
  // 物理量 - f64
  "pressure": "f64",
  "velocity": "f64",
  "velocityX": "f64",
  "velocityY": "f64",
  "force": "f64",
  
  // ID 相关 - i32
  "deviceId": "i32",
  "levelUniqueId": "i32",
  "targetDisplayId": "i32",
  
  // 特殊值 - i64
  "timestamp": "i64",
  "unicode": "i64",
  "screenId": "i64"
};

// 上下文相关的特殊规则
const CONTEXT_RULES = {
  "Canvas": {
    "width": "i32",    // Canvas 宽度是像素，用 i32
    "height": "i32"    // Canvas 高度是像素，用 i32
  }
};
```

## 实现策略

### 1. NumberTypeRefiner 设计

```typescript
class NumberTypeRefiner {
  private static readonly TYPE_MAPPING = NUMBER_TYPE_MAPPING;
  private static readonly CONTEXT_RULES = CONTEXT_RULES;
  
  static refineNumberType(
    propertyName: string, 
    contextType?: string
  ): 'i32' | 'f64' | 'i64' | 'f32' {
    // 1. 检查上下文特殊规则
    if (contextType && this.CONTEXT_RULES[contextType]?.[propertyName]) {
      return this.CONTEXT_RULES[contextType][propertyName];
    }
    
    // 2. 检查属性名映射
    if (this.TYPE_MAPPING[propertyName]) {
      return this.TYPE_MAPPING[propertyName];
    }
    
    // 3. 默认规则推断
    return this.inferByPattern(propertyName);
  }
  
  private static inferByPattern(propertyName: string): 'i32' | 'f64' {
    // 以 Count, Lines, Index 结尾的通常是 i32
    if (/(?:Count|Lines|Index|Id)$/i.test(propertyName)) {
      return 'i32';
    }
    
    // 以 Size, Scale, Opacity, Rate 结尾的通常是 f64
    if (/(?:Size|Scale|Opacity|Rate|Ratio|Factor)$/i.test(propertyName)) {
      return 'f64';
    }
    
    // 默认 f64
    return 'f64';
  }
}
```

### 2. 集成到代码生成

在 Cangjie 代码生成过程中：

1. **DTS 解析阶段**：识别 `number` 类型的属性
2. **类型细分阶段**：调用 `NumberTypeRefiner.refineNumberType()`
3. **序列化生成阶段**：根据细分结果生成对应的 writer 调用

```typescript
// 伪代码示例
function generateSerializer(property: Property): string {
  if (property.type === 'number') {
    const refinedType = NumberTypeRefiner.refineNumberType(
      property.name, 
      property.contextType
    );
    
    switch (refinedType) {
      case 'i32': return `writeInt32(${property.name})`;
      case 'f64': return `writeFloat64(${property.name})`;
      case 'i64': return `writeInt64(${property.name})`;
      case 'f32': return `writeFloat32(${property.name})`;
    }
  }
}
```

## 下一步

1. ✅ **完成 CBG 转换规则分析**
2. 🔄 **实现 NumberTypeRefiner 组件**
3. 🔄 **集成到 Cangjie 代码生成管线**
4. 🔄 **补齐 SerializerBase.cj 的 writeFloat32/writeFloat64 方法**
5. 🔄 **验证生成的序列化代码正确性**
