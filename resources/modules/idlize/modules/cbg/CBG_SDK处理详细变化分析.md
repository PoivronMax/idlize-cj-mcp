# CBG SDK 处理详细变化分析

## 概述

本文档详细分析 CBG 从原始 `interface_sdk-js` 到处理后 `sdk-patched-arkts` 的所有修改变化，重点关注类型转换、文件结构和语法调整。

---

## 📊 **文件结构变化**

### **目录路径变化**

| 原始路径 | 处理后路径 | 说明 |
|----------|------------|------|
| `interface_sdk-js/api/@internal/component/ets/*.d.ts` | `sdk-patched-arkts/api/arkui/component/*.d.ets` | 路径重组织 |
| 135 个文件 | 131 个文件 | 部分文件合并或删除 |

### **文件扩展名变化**

- **原始**：`.d.ts` (TypeScript 声明文件)
- **处理后**：`.d.ets` (ArkTS 声明文件)

---

## 🔧 **语法和格式变化**

### **1. 文件头部变化**

#### **原始文件** (`interface_sdk-js`)
```typescript
/*
 * Copyright (c) 2021-2024 Huawei Device Co., Ltd.
 * ...
 */
/**
 * @file
 * @kit ArkUI
 */
```

#### **处理后文件** (`sdk-patched-arkts`)
```typescript
"use static"
/*
 * Copyright (c) 2021-2024 Huawei Device Co., Ltd.
 * ...
 */
/**
 * @file
 * @kit ArkUI
 * @arkts 1.2
 */
```

**变化**：
1. ✅ 添加 `"use static"` 指令
2. ✅ 添加 `@arkts 1.2` 标签

### **2. 导入语句变化**

#### **原始文件** - 无导入语句
```typescript
// interface_sdk-js/api/@internal/component/ets/text.d.ts
// 文件开头直接是接口定义，无导入语句
declare interface TextOverflowOptions {
  // ...
}
```

#### **处理后文件** - 添加完整导入
```typescript
// sdk-patched-arkts/api/arkui/component/text.d.ets
import { CommonMethod, ShadowOptions, Optional, Callback, AttributeModifier } from "./common";
import { CustomBuilder } from './builder';
import { EllipsisMode, TextCase, LineBreakStrategy, TextAlign, FontStyle, FontWeight, WordBreak, TextOverflow, CopyOptions, TextHeightAdaptivePolicy, TextSelectableMode } from "./enums";
import { Resource, ResourceColor, Font, Length, LengthMetrics } from "./units";
import { TextDataDetectorConfig, LayoutManager, FontSettingOptions, EditMenuOptions, SelectDataDetectorConfig } from "./textCommon";
import { DecorationStyleInterface, StyledString } from "./styledString";
import { SelectionMenuOptions } from "./richEditor";
import { memo, ComponentBuilder } from "./../stateManagement/runtime";
```

**变化**：
1. ✅ 添加所有必要的导入语句
2. ✅ 使用相对路径导入
3. ✅ 导入类型和接口定义

### **3. 接口声明变化**

#### **原始文件**
```typescript
declare interface TextOverflowOptions {
  overflow: TextOverflow;
}

declare interface TextAttribute {
  fontSize(value: number | string | Resource): TextAttribute;
}
```

#### **处理后文件**
```typescript
export declare interface TextOverflowOptions {
    overflow: TextOverflow;
}

export declare interface TextAttribute extends CommonMethod {
    default fontSize(value: double | string | Resource | undefined): this;
}
```

**变化**：
1. ✅ 添加 `export` 关键字
2. ✅ 添加 `extends CommonMethod` 继承
3. ✅ 添加 `default` 修饰符
4. ✅ 返回类型从 `TextAttribute` 改为 `this`
5. ✅ 参数类型添加 `undefined` 选项

---

## 🎯 **核心类型转换规律**

### **数值类型转换**

CBG 的类型转换遵循以下规律：

#### **整数类型** (`number` → `int`)

| 属性名 | 原始类型 | 转换后类型 | 语义 |
|--------|----------|------------|------|
| `maxLines` | `number` | `int` | 最大行数 |
| `zIndex` | `number` | `int` | 层级索引 |
| `duration` | `number` | `int` | 持续时间（毫秒） |
| `delay` | `number` | `int` | 延迟时间（毫秒） |
| `iterations` | `number` | `int` | 迭代次数 |
| `gridCount` | `number` | `int` | 网格数量 |
| `deviceId` | `number` | `int` | 设备ID |

#### **浮点类型** (`number` → `double`)

| 属性名 | 原始类型 | 转换后类型 | 语义 |
|--------|----------|------------|------|
| `fontSize` | `number` | `double` | 字体大小 |
| `opacity` | `number` | `double` | 透明度 |
| `brightness` | `number` | `double` | 亮度 |
| `saturation` | `number` | `double` | 饱和度 |
| `scale` | `number` | `double` | 缩放比例 |
| `radius` | `number` | `double` | 圆角半径 |
| `pressure` | `number` | `double` | 压力值 |
| `x`, `y`, `z` | `number` | `double` | 坐标值 |

### **转换规则总结**

```javascript
// CBG 的数值类型转换规则（推测）
const TYPE_CONVERSION_RULES = {
  // 整数规则：计数、索引、时间（毫秒）、ID
  "int": [
    /.*Lines$/,           // maxLines, minLines
    /.*Count$/,           // gridCount, itemCount  
    /.*Index$/,           // zIndex, selectedIndex
    /.*Id$/,              // deviceId, levelUniqueId
    /^(duration|delay|timeout|iterations)$/,  // 时间和次数
  ],
  
  // 浮点规则：尺寸、比例、坐标、物理量
  "double": [
    /.*Size$/,            // fontSize, minFontSize
    /^(opacity|brightness|saturation|contrast)$/, // 视觉效果
    /^(scale|radius|pressure)$/,  // 几何和物理量
    /^[xyz]$|.*[XYZ]$/,   // 坐标相关
    /.*Offset$/,          // 偏移量
  ]
};
```

---

## 📝 **具体文件对比示例**

### **text.d.ts → text.d.ets**

#### **原始文件关键部分**
```typescript
// interface_sdk-js/api/@internal/component/ets/text.d.ts

declare interface TextAttribute {
  /**
   * @param { number | string | Resource } value - Default value is 16fp
   */
  fontSize(value: number | string | Resource): TextAttribute;
  
  /**
   * @param { number } value
   */
  maxLines(value: number): TextAttribute;
}
```

#### **处理后文件关键部分**
```typescript
// sdk-patched-arkts/api/arkui/component/text.d.ets

export declare interface TextAttribute extends CommonMethod {
    /**
     * @param { double | string | Resource } value - Default value is 16fp
     */
    default fontSize(value: double | string | Resource | undefined): this;
    
    /**
     * @param { int } value
     */
    default maxLines(value: int | undefined): this;
}
```

### **button.d.ts → button.d.ets**

#### **文件头变化**
```typescript
// 原始文件
/**
 * @file
 * @kit ArkUI
 */

// 处理后文件  
"use static"
/**
 * @file
 * @kit ArkUI
 * @arkts 1.2
 */
```

#### **接口定义变化**
```typescript
// 原始文件
declare interface ButtonAttribute {
  fontSize(value: number | string | Resource): ButtonAttribute;
}

// 处理后文件
export declare interface ButtonAttribute extends CommonMethod {
  default fontSize(value: Length | undefined): this;
}
```

---

## 🔍 **特殊类型处理**

### **Length 类型的使用**

某些组件中，CBG 将 `number` 转换为更具体的 `Length` 类型：

```typescript
// 原始：number | string | Resource
// 处理后：Length | undefined

// Length 类型包含了数值、字符串和资源的组合
```

### **联合类型的扩展**

```typescript
// 原始类型
value: number | string | Resource

// 处理后类型  
value: double | string | Resource | undefined
//     ^^^^^^                      ^^^^^^^^^^^
//     细分类型                    添加可选
```

---

## 📋 **处理工具链分析**

### **负责转换的工具**

根据 CBG 文档，类型转换主要由以下工具完成：

1. **handleApiFiles.js**
   - 主要的 API 处理脚本
   - 负责文件格式转换和基础类型处理

2. **arkui_transformer**
   - ArkUI 组件专用转换器
   - 负责接口继承和方法修饰符处理

3. **补丁系统**
   - 应用特定版本的修复补丁
   - 处理已知的 SDK 问题

### **转换流程**

```
原始 interface_sdk-js
    ↓ [复制到临时目录]
runner/out/cloned-sdk
    ↓ [应用补丁]
runner/out/cloned-sdk (打补丁后)
    ↓ [handleApiFiles.js --type ets2]
sdk-patched-arkts (ArkTS API 12)
    ↓ [arkui_transformer]
sdk-patched-arkts/api/arkui/component (最终结果)
```

---

## 🎯 **关键发现和结论**

### **1. 类型转换不是推断，而是规则映射**

CBG 的 `number` 类型细分基于：
- ✅ **属性名称模式匹配**
- ✅ **语义分析规则**
- ❌ ~~复杂的编译器类型推断~~

### **2. 转换是系统性的**

所有文件都经过了一致的处理：
- 文件头部标准化
- 导入语句补全
- 接口声明规范化
- 类型系统升级

### **3. 保持向后兼容**

处理后的文件：
- 保留了所有原始功能
- 添加了 `undefined` 可选性
- 使用 `this` 返回类型支持链式调用

### **4. 为 IDL 生成优化**

所有变化都是为了：
- 简化后续的 IDL 生成
- 提供更精确的类型信息
- 支持多语言代码生成

---

## 💡 **对我们项目的启示**

### **1. 可以直接使用处理结果**

CBG 已经完成了所有复杂的类型转换工作，我们可以：
- ✅ 直接使用 `sdk-patched-arkts/*.d.ets` 文件
- ✅ 跳过自己实现类型推断
- ✅ 获得与 CBG 完全一致的结果

### **2. 理解转换规律**

如果需要自己实现类型转换，可以参考 CBG 的规律：
- 基于属性名称的模式匹配
- 语义驱动的类型选择
- 系统性的文件处理流程

### **3. 工具链集成**

可以考虑：
- 使用 CBG 的预处理结果作为输入
- 集成 `etsgen` 进行 IDL 转换
- 在 IDL 基础上生成 Cangjie 代码

---

## 📈 **统计数据**

| 项目 | 原始 | 处理后 | 变化 |
|------|------|--------|------|
| **文件数量** | 135 | 131 | -4 |
| **文件扩展名** | `.d.ts` | `.d.ets` | 格式升级 |
| **number 类型** | 泛型 | `int`/`double` | 类型细分 |
| **导入语句** | 无 | 完整 | 依赖明确 |
| **接口修饰符** | `declare` | `export declare` | 模块化 |

---

*文档生成日期: 2025-10-22*  
*基于 CBG IDLize 2.1.7 版本分析*
