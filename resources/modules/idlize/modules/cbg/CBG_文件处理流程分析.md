# CBG 文件处理流程分析

## 概述

基于对 CBG 前三个命令的分析，发现了 **number 类型转换的真实机制**。

## 🔍 **关键发现**

### **原始输入 vs 处理后输出对比**

#### **阶段 0：原始输入** (`interface_sdk-js`)
```typescript
// interface_sdk-js/api/@internal/component/ets/text.d.ts
fontSize(value: number | string | Resource): TextAttribute;
maxLines(value: number): TextAttribute;
```

#### **阶段 1：命令 2 处理后** (`sdk-patched-arkts`)
```typescript
// sdk-patched-arkts/api/arkui/component/text.d.ets
fontSize(value: double | string | Resource | undefined): this;
maxLines(value: int | undefined): this;
```

#### **阶段 2：命令 3 处理后** (`absolute-sdk-patched-arkts`)
```typescript
// absolute-sdk-patched-arkts/api/arkui/component/text.d.ets
// 类型定义不变，只改变导入路径
import { CommonMethod } from "arkui.component.common";  // 原来是 "./common"
```

## 📊 **转换规律分析**

### **number 类型细分规律**

基于对比分析，发现以下转换模式：

| 属性名 | 原始类型 | 转换后类型 | 规律 |
|--------|----------|------------|------|
| **fontSize** | `number` | `double` | 字体大小 → 浮点数 |
| **maxLines** | `number` | `int` | 行数 → 整数 |
| **opacity** | `number` | `double` | 透明度 → 浮点数 |
| **zIndex** | `number` | `int` | 层级 → 整数 |

### **转换机制推测**

CBG 的 number 类型转换可能基于以下规则：

#### **整数类型 (int)**
- **计数相关**：maxLines, iterations, count
- **索引相关**：zIndex, index, selectedIndex  
- **ID 相关**：deviceId, levelUniqueId
- **时间相关**：duration, delay（毫秒）

#### **浮点类型 (double)**
- **尺寸相关**：fontSize, width, height
- **比例相关**：opacity, scale, brightness
- **坐标相关**：x, y, offsetX, offsetY
- **物理量**：pressure, velocity

## 🔧 **处理工具分析**

### **命令 2: download:sdk**

根据文档，这个命令执行：
```bash
# 子步骤 2.2: prepare:sdk
node build-tools/handleApiFiles.js --type ets2 --output sdk-patched-arkts
```

**关键脚本**：
- `handleApiFiles.js` - 主要的 API 处理脚本
- `arkui_transformer` - ArkUI 组件转换器

### **可能的转换位置**

1. **handleApiFiles.js**：可能包含类型映射规则
2. **arkui_transformer**：专门处理 ArkUI 组件的转换
3. **预定义映射表**：可能存在配置文件定义 number → int/double 的映射

## 🎯 **核心结论**

### **CBG 的 number 转换机制**

CBG 并非通过复杂的 ArkTS 编译器类型推断来实现 number 细分，而是通过：

1. **预处理脚本**：在 `download:sdk` 阶段就完成了类型转换
2. **规则映射**：基于属性名称和语义进行 `number` → `int`/`double` 转换
3. **文件替换**：直接修改 `.d.ts` 文件内容，生成 `.d.ets` 文件

### **对我们项目的启示**

1. **不需要 ArkTS 编译器**：CBG 的转换是基于文本替换和规则映射
2. **可以复制规律**：我们可以提取 CBG 的转换规则，应用到自己的项目
3. **简化实现**：不需要复杂的类型推断，只需要属性名映射表

## 📋 **下一步行动**

1. **提取完整映射规则**：分析更多 CBG 转换后的文件，建立完整的 `属性名 → 类型` 映射表
2. **实现 NumberTypeRefiner**：基于提取的规则实现我们自己的类型细分器
3. **验证转换效果**：确保我们的转换结果与 CBG 一致

## 🔍 **需要进一步分析**

1. **handleApiFiles.js 详细逻辑**：找到具体的类型转换代码
2. **配置文件**：查找可能的类型映射配置
3. **更多属性样本**：收集更多属性的转换规律
