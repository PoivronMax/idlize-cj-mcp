# .d.ts vs .d.ets 语法差异全量分析

## 概述

本文档全面分析 TypeScript 声明文件 (`.d.ts`) 和 ArkTS 声明文件 (`.d.ets`) 之间的语法差异。

---

## 🎯 **核心差异总结**

| 差异项 | `.d.ts` | `.d.ets` | 影响 |
|--------|---------|----------|------|
| **文件指令** | 无 | `"use static"` | ArkTS 静态编译指令 |
| **版本标记** | 无 | `@arkts 1.2` | ArkTS 版本标识 |
| **导入语句** | 很少或无 | 完整导入 | 模块依赖明确 |
| **导出修饰符** | `declare` | `export declare` | 模块化支持 |
| **方法修饰符** | 无 | `default` | ArkTS 方法标识 |
| **返回类型** | 具体类型 | `this` | 链式调用支持 |
| **数值类型** | `number` | `double`/`int32`/`int64` | 类型细分 |
| **可选性** | 部分 | 全部 `\| undefined` | 增强可选性 |

---

## 📋 **详细语法差异**

### **1. 文件头部差异**

#### **.d.ts 文件头部**
```typescript
/*
 * Copyright (c) 2024 Huawei Device Co., Ltd.
 * ...
 */

// ========== 枚举定义 ==========
declare enum TextDecorationType {
    None,
    Underline,
}
```

#### **.d.ets 文件头部**
```typescript
"use static"  // ✅ ArkTS 静态编译指令
/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
 * ...
 */
/**
 * @file
 * @kit ArkUI
 * @arkts 1.2  // ✅ ArkTS 版本标记
 */
import { CommonMethod, ShadowOptions } from "./common";  // ✅ 完整导入
```

**差异**：
1. ✅ `.d.ets` 添加 `"use static"` 指令
2. ✅ `.d.ets` 添加 `@arkts 1.2` 版本标记
3. ✅ `.d.ets` 包含完整的导入语句

### **2. 接口声明差异**

#### **.d.ts 接口声明**
```typescript
declare interface DecorationStyleInterface {
    type: TextDecorationType;
    color?: ResourceColor;
}

interface TextInterface {
    (content?: ResourceStr): TextAttribute;
}
```

#### **.d.ets 接口声明**
```typescript
export declare interface DecorationStyleInterface {  // ✅ export
    type: TextDecorationType;
    color?: ResourceColor;
}

export declare interface TextInterface {  // ✅ export
    (content?: ResourceStr): TextAttribute;
}
```

**差异**：
1. ✅ `.d.ets` 所有接口添加 `export` 关键字
2. ✅ 支持模块化导出

### **3. 方法声明差异**

#### **.d.ts 方法声明**
```typescript
interface TextAttribute {
    fontSize(value: number | ResourceStr): TextAttribute;
    maxLines(value: number): TextAttribute;
    onClick(event: (event: ClickEvent) => void): TextAttribute;
}
```

#### **.d.ets 方法声明**
```typescript
export declare interface TextAttribute extends CommonMethod {
    default fontSize(value: double | string | Resource | undefined): this;  // ✅ 多项变化
    default maxLines(value: int32 | undefined): this;
    default onClick(event: ((event: ClickEvent) => void) | undefined, distanceThreshold: double | undefined): this;
}
```

**差异**：
1. ✅ 添加 `default` 方法修饰符
2. ✅ 数值类型细分：`number` → `double`/`int32`
3. ✅ 返回类型改为 `this`（支持链式调用）
4. ✅ 所有参数添加 `| undefined`（增强可选性）
5. ✅ 接口继承 `CommonMethod`

### **4. 枚举声明差异**

#### **.d.ts 枚举声明**
```typescript
declare enum TextDecorationType {
    None,
    Underline,
    Overline,
}
```

#### **.d.ets 枚举声明**
```typescript
export declare enum TextDecorationType {  // ✅ export
    /**
     * None decoration.
     * @syscap SystemCapability.ArkUI.ArkUI.Full
     * @since 20
     */
    None,
    Underline,
    Overline,
}
```

**差异**：
1. ✅ 添加 `export` 关键字
2. ✅ 添加详细的 JSDoc 注释
3. ✅ 添加 `@syscap` 和 `@since` 标记

### **5. 类型定义差异**

#### **.d.ts 类型定义**
```typescript
declare type Length = string | number | Resource;
declare type ResourceColor = Color | number | string | Resource;

declare interface Font {
    size?: Length;
    weight?: FontWeight | number | string;
}
```

#### **.d.ets 类型定义**
```typescript
export declare type Length = string | double | Resource;  // ✅ number → double
export declare type ResourceColor = Color | int32 | string | Resource;  // ✅ number → int32

export declare interface Font {
    size?: Length;
    weight?: FontWeight | int32 | string;  // ✅ number → int32
}
```

**差异**：
1. ✅ 数值类型细分：根据语义将 `number` 转换为 `double`/`int32`/`int64`
2. ✅ 添加 `export` 关键字

### **6. 导入导出差异**

#### **.d.ts 导入导出**
```typescript
// 通常没有导入语句，或者很少
declare type Resource = import('./resource').Resource;

// 没有显式导出
```

#### **.d.ets 导入导出**
```typescript
// 完整的导入语句
import { CommonMethod, ShadowOptions, Optional } from "./common";
import { CustomBuilder } from './builder';
import { EllipsisMode, TextCase, LineBreakStrategy } from "./enums";
import { Resource, ResourceColor, Font, Length } from "./units";

// 显式导出
export declare interface TextAttribute extends CommonMethod {
    // ...
}

export { Text };  // 导出组件
```

**差异**：
1. ✅ `.d.ets` 包含完整的导入语句
2. ✅ 所有接口、类型、枚举都显式导出
3. ✅ 支持模块化的依赖管理

---

## 🔢 **数值类型转换规律**

### **转换规则**

| 原始类型 | 转换后类型 | 应用场景 | 示例 |
|----------|------------|----------|------|
| `number` | `double` | 尺寸、比例、坐标 | `fontSize`, `opacity`, `x`, `y` |
| `number` | `int32` | 计数、索引、时间 | `maxLines`, `zIndex`, `duration` |
| `number` | `int64` | ID、时间戳 | `id`, `timestamp` |
| `number[]` | `double[]` | 数值数组 | `ColorFilter` 构造函数 |

### **转换示例**

```typescript
// .d.ts 原始定义
interface TextAttribute {
    fontSize(value: number | string): TextAttribute;      // 字体大小
    maxLines(value: number): TextAttribute;               // 行数
    opacity(value: number): TextAttribute;                // 透明度
    zIndex(value: number): TextAttribute;                 // 层级
}

// .d.ets 转换后
export declare interface TextAttribute extends CommonMethod {
    default fontSize(value: double | string | undefined): this;    // number → double
    default maxLines(value: int32 | undefined): this;             // number → int32
    default opacity(value: double | Resource | undefined): this;   // number → double
    default zIndex(value: int32 | undefined): this;               // number → int32
}
```

---

## 🎯 **关键语法特性对比**

### **1. 静态编译支持**

| 特性 | `.d.ts` | `.d.ets` |
|------|---------|----------|
| **编译指令** | ❌ 无 | ✅ `"use static"` |
| **版本标记** | ❌ 无 | ✅ `@arkts 1.2` |
| **静态检查** | 部分 | 完整 |

### **2. 模块化支持**

| 特性 | `.d.ts` | `.d.ets` |
|------|---------|----------|
| **导入语句** | 很少 | 完整 |
| **导出修饰符** | ❌ 无 | ✅ `export` |
| **依赖管理** | 隐式 | 显式 |

### **3. 类型系统**

| 特性 | `.d.ts` | `.d.ets` |
|------|---------|----------|
| **数值类型** | 泛型 `number` | 细分 `double`/`int32`/`int64` |
| **可选性** | 部分 `?` | 全部 `\| undefined` |
| **链式调用** | 具体类型 | `this` 返回类型 |

### **4. 方法定义**

| 特性 | `.d.ts` | `.d.ets` |
|------|---------|----------|
| **方法修饰符** | ❌ 无 | ✅ `default` |
| **继承关系** | 独立 | ✅ `extends CommonMethod` |
| **参数可选性** | 手动 `?` | 自动 `\| undefined` |

---

## 💡 **实际影响分析**

### **1. 编译器兼容性**

- **TypeScript 编译器**：只能处理 `.d.ts`
- **ArkTS 编译器**：可以处理 `.d.ets`，对 `.d.ts` 支持有限
- **etsgen 工具**：专门处理 `.d.ets` 文件

### **2. 类型安全性**

- **.d.ts**：类型检查相对宽松
- **.d.ets**：类型检查更严格，数值类型细分提高安全性

### **3. 开发体验**

- **.d.ts**：传统 TypeScript 开发体验
- **.d.ets**：增强的链式调用、更好的 IDE 支持

### **4. 工具链集成**

- **.d.ts**：与 TypeScript 工具链完全兼容
- **.d.ets**：需要 ArkTS 工具链支持

---

## 🚀 **迁移建议**

### **从 .d.ts 迁移到 .d.ets**

1. **添加文件头指令**：
   ```typescript
   "use static"
   /**
    * @arkts 1.2
    */
   ```

2. **补全导入语句**：
   ```typescript
   import { CommonMethod } from "./common";
   import { ResourceColor, Length } from "./units";
   ```

3. **添加导出修饰符**：
   ```typescript
   export declare interface MyInterface {
       // ...
   }
   ```

4. **更新方法签名**：
   ```typescript
   // 原始
   fontSize(value: number): MyAttribute;
   
   // 更新后
   default fontSize(value: double | undefined): this;
   ```

5. **细分数值类型**：
   - 尺寸相关：`number` → `double`
   - 计数相关：`number` → `int32`
   - ID 相关：`number` → `int64`

### **兼容性考虑**

- **向后兼容**：`.d.ets` 包含更多信息，通常向后兼容
- **工具支持**：确保使用支持 `.d.ets` 的工具链
- **渐进迁移**：可以逐步迁移，不需要一次性全部更改

---

## 📊 **统计数据**

基于对 CBG SDK 的分析：

| 差异类型 | 影响文件数 | 变化比例 |
|----------|------------|----------|
| **添加文件指令** | 100% | 所有文件 |
| **添加导入语句** | ~80% | 大部分文件 |
| **数值类型细分** | ~60% | 包含 number 的文件 |
| **添加 undefined** | ~90% | 几乎所有方法 |
| **方法修饰符** | ~70% | 组件属性方法 |

---

*文档生成日期: 2025-10-22*  
*基于 CBG SDK 和 Cangjie Subset 对比分析*
