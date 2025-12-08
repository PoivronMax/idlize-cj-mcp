# CBG团队IDL工具分析总结

**分析日期**: 2025-01-XX  
**分析对象**: `/home/wentao/repo/cbg/idlize`  
**对比对象**: `/home/wentao/repo/our_idlize/idlize_cj`

---

## 📋 目录

1. [工具链架构对比](#工具链架构对比)
2. [类型转换机制对比](#类型转换机制对比)
3. [代码生成流程对比](#代码生成流程对比)
4. [Cangjie支持对比](#cangjie支持对比)
5. [关键差异总结](#关键差异总结)
6. [可借鉴的设计](#可借鉴的设计)

---

## 工具链架构对比

### CBG团队架构

```
┌─────────────────────────────────────────────────────────┐
│  阶段1: SDK准备 (runner)                                 │
│  - 下载SDK (download:sdk)                                │
│  - 转换为绝对路径 (absolute:sdk)                        │
│  - 打补丁和转换 (arkui_transformer)                     │
└───────────────────┬─────────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────────┐
│  阶段2: ETS → IDL (etsgen) ⭐ 类型转换发生在这里        │
│  - 解析 .d.ets 文件                                      │
│  - ETS基元 → i32/f64 (serializePrimitive)              │
│  - TS number → IDLNumberType (不自动细化)             │
│  输出: etsgen/out/idl/**/*.idl                          │
└───────────────────┬─────────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────────┐
│  阶段3: IDL扫描和配置 (scraper)                         │
│  - 依赖分析 (拓扑排序)                                   │
│  - 生成配置文件 (main-config.json)                       │
│  - 生成 go-main.sh 脚本                                  │
│  输出: scraper/out/                                      │
└───────────────────┬─────────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────────┐
│  阶段4: IDL → Peer代码 (arkgen)                         │
│  - 多语言支持: ArkTS/TS/Kotlin/Cangjie                   │
│  - 直接使用IDL类型，不再转换                             │
│  - 生成序列化代码 (writeInt32/writeNumber)              │
│  输出: scraper/out/generated/                           │
└─────────────────────────────────────────────────────────┘
```

### Our团队架构

```
┌─────────────────────────────────────────────────────────┐
│  阶段1: DTS输入                                          │
│  - 直接使用 .d.ts 文件                                   │
│  - 测试集: pay-subset / pay-subset-final                │
└───────────────────┬─────────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────────┐
│  阶段2: DTS → IDL (dtsgen/IDLVisitor)                   │
│  - TypeScript AST解析                                    │
│  - 生成IDL中间表示                                       │
└───────────────────┬─────────────────────────────────────┘
                    │
                    ▼
┌─────────────────────────────────────────────────────────┐
│  阶段3: IDL → 仓颉代码 (arkgen) ⭐ 类型转换发生在这里  │
│  - CJTypeMapper: 类型映射和转换                         │
│  - 语义分析: number → Float64/Int32/Int64              │
│  - 联合类型处理: Selector模式                           │
│  - 可选类型处理: Option<T>                              │
│  输出: out/cangjie/generated/                            │
└─────────────────────────────────────────────────────────┘
```

### 关键差异

| 维度 | CBG团队 | Our团队 |
|------|---------|---------|
| **类型转换时机** | etsgen阶段（ETS→IDL） | arkgen阶段（IDL→Cangjie） |
| **类型转换位置** | `etsgen/src/generate.ts` | `arkgen/src/declaration/CJTypeMapper.ts` |
| **输入格式** | `.d.ets` (ArkTS定义) | `.d.ts` (TypeScript定义) |
| **中间表示** | IDL (已细化类型) | IDL (泛型number) |
| **目标语言** | 多语言 (ArkTS/TS/Kotlin/Cangjie) | 单一语言 (Cangjie) |

---

## 类型转换机制对比

### CBG团队：在etsgen阶段转换

**核心逻辑**: `etsgen/src/generate.ts`

```typescript
// 1. ETS基元类型 → 精确IDL类型
serializePrimitive(type: arkts.Es2pandaPrimitiveType): idl.IDLType {
    switch (type) {
        case PRIMITIVE_TYPE_INT:    return idl.IDLI32Type
        case PRIMITIVE_TYPE_LONG:   return idl.IDLI64Type
        case PRIMITIVE_TYPE_FLOAT:  return idl.IDLF32Type
        case PRIMITIVE_TYPE_DOUBLE: return idl.IDLF64Type
    }
}

// 2. TS/ETS的number → IDLNumberType (不自动细化)
serializeType(type: string): idl.IDLType {
    case 'number': return idl.IDLNumberType  // 保持泛型
}
```

**特点**:
- ✅ ETS原生类型（int/double）直接映射为精确类型
- ⚠️ TypeScript的`number`保持为`IDLNumberType`（不自动细化）
- ✅ IDL作为单一真相来源，所有语言共享

**转换示例**:
```typescript
// 输入: button.d.ets
interface ButtonLabelStyle {
    maxLines?: number;        // TS number
    opacity?: double;          // ETS double
}

// 输出: button.idl
interface ButtonLabelStyle {
    [Optional]
    attribute number maxLines;  // ← 保持为number
    [Optional]
    attribute f64 opacity;      // ← 转换为f64
}
```

### Our团队：在arkgen阶段转换

**核心逻辑**: `arkgen/src/declaration/CJTypeMapper.ts`

```typescript
// 语义驱动的类型转换
convertParameterType(
    paramType: idl.IDLType,
    paramName: string,
    isOptional: boolean
): TypeConversionResult {
    // 1. 数字类型精确化（基于参数名）
    if (isNumberType(paramType)) {
        return convertNumberProperty({
            propertyName: paramName,
            isOptional
        })
    }
    
    // 2. 联合类型处理
    if (isUnionType(paramType)) {
        return convertUnionType(paramType, paramName)
    }
    
    // 3. 可选类型处理
    return applyOptionalHandling(conversion, isOptional)
}
```

**特点**:
- ✅ 基于参数名称的语义分析（正则匹配）
- ✅ 支持联合类型收敛（Color|number|string → ResourceColor）
- ✅ 支持重载生成（string|number → 两个方法）
- ✅ 完整的类型映射系统（72KB代码，1729行）

**转换示例**:
```typescript
// 输入: IDL中的number
fontSize?: number

// 输出: 仓颉代码
public func setFontSize(value: Float64): This  // 基于"fontSize"语义
public func setFontSize(value: String): This   // 联合类型重载
```

---

## 代码生成流程对比

### CBG团队：多阶段流水线

**阶段1: etsgen**
```bash
npm run run:sdk -C etsgen
# 输入: sdk-patched-arkts/api/**/*.d.ets
# 输出: etsgen/out/idl/**/*.idl
```

**阶段2: scraper**
```bash
npm run go -C scraper
# 输入: etsgen/out/idl/**/*.idl
# 输出: scraper/out/go-main.sh, main-config.json
```

**阶段3: arkgen**
```bash
cd scraper/out && ./go-main.sh
# 输入: scraper/out/idl/**/*.idl
# 输出: scraper/out/generated/sig/arkoala-arkts/
```

### Our团队：直接生成

**单阶段生成**
```bash
npm run run:cj:origin
# 输入: tests/cangjie-subset/**/*.d.ts
# 输出: out/cangjie/generated/
```

**特点**:
- 更简洁的流程
- 直接针对Cangjie优化
- 类型转换逻辑集中在CJTypeMapper

---

## Cangjie支持对比

### CBG团队：通用多语言框架

**代码位置**:
- `arkgen/src/ArkoalaPeerLibrary.ts` - 语言选择
- `arkgen/src/printers/PeersPrinter.ts` - 代码生成
- `arkgen/src/ArkoalaLayout.ts` - 文件布局

**支持方式**:
```typescript
// 通过Language枚举选择
case Language.CJ:
    return new CJLanguageWriter(printer, this, ...)
    return new ArkoalaCJTypeNameConvertor(this)
```

**生成命令**:
```bash
node arkgen \
  --idl2peer \
  --language cangjie \
  --arkts-extension .cj \
  ...
```

### Our团队：专门优化

**代码位置**:
- `arkgen/src/declaration/CJTypeMapper.ts` - 专门针对Cangjie的类型映射
- `arkgen/src/printers/PeersPrinter.ts` - Cangjie代码生成
- `arkgen/src/printers/ComponentsPrinter.ts` - Component层生成

**特点**:
- 专门针对Cangjie语言的类型系统优化
- 完整的联合类型→Selector模式转换
- 精确的数字类型映射（Float64/Int32/Int64）

---

## 关键差异总结

### 1. 类型转换时机

| 团队 | 转换时机 | 优势 | 劣势 |
|------|---------|------|------|
| **CBG** | etsgen阶段 | ✅ IDL作为单一真相来源<br>✅ 所有语言共享类型信息<br>✅ 类型转换逻辑集中 | ⚠️ 需要ETS基元类型支持<br>⚠️ TS number不自动细化 |
| **Our** | arkgen阶段 | ✅ 更灵活的语义分析<br>✅ 支持参数名推断<br>✅ 针对Cangjie优化 | ⚠️ 类型转换逻辑分散<br>⚠️ 需要为每种语言实现 |

### 2. 类型细化策略

**CBG团队**:
- 依赖ETS原生类型（int/double）
- TS number保持为泛型
- 在序列化时根据IDL类型选择方法

**Our团队**:
- 基于参数名称的语义分析
- 正则表达式模式匹配
- 完整的类型映射表

### 3. 代码生成架构

**CBG团队**:
- 多语言通用框架
- 语言特定的Writer和Convertor
- 统一的代码生成流程

**Our团队**:
- 专门针对Cangjie优化
- 三层架构（Component/Peer/CommonPara）
- 完整的序列化系统

---

## 可借鉴的设计

### 1. ✅ 多阶段流水线设计

**CBG的scraper阶段**提供了很好的依赖分析和配置生成能力：
- 拓扑排序依赖分析
- 自动生成配置文件
- 模块化构建脚本

**建议**: 可以考虑引入类似的依赖分析阶段，优化生成流程。

### 2. ✅ IDL作为单一真相来源

**CBG在etsgen阶段完成类型转换**，使得IDL成为所有语言的共同基础：
- 类型信息一致性
- 减少重复转换逻辑
- 便于多语言支持

**建议**: 可以考虑将部分类型转换逻辑前移到IDL生成阶段。

### 3. ✅ 多语言框架设计

**CBG的Language枚举和Writer模式**：
```typescript
switch (language) {
    case Language.ARKTS: return new ArkTSWriter(...)
    case Language.CJ: return new CJLanguageWriter(...)
    case Language.KOTLIN: return new KotlinWriter(...)
}
```

**建议**: 如果未来需要支持多语言，可以参考这种设计。

### 4. ✅ 配置驱动的生成

**CBG使用配置文件控制生成行为**：
- `main-config.json` - 主配置
- `generation-config/config-arkui.json` - 组件配置
- `references/ets-sdk.refs.json` - 引用映射

**建议**: 可以增强配置系统，支持更灵活的生成选项。

---

## 总结

### CBG团队的优势

1. **完整的工具链**: etsgen → scraper → arkgen 流水线清晰
2. **多语言支持**: 统一的框架支持多种目标语言
3. **类型转换前置**: 在IDL阶段完成类型细化，保证一致性
4. **依赖分析**: scraper提供强大的依赖分析和配置生成

### Our团队的优势

1. **专门优化**: 针对Cangjie语言的深度优化
2. **语义分析**: 基于参数名的智能类型推断
3. **完整映射**: 72KB的类型映射系统，覆盖各种场景
4. **简洁流程**: 直接生成，无需多阶段处理

### 建议

1. **借鉴CBG的依赖分析**: 可以考虑引入scraper类似的依赖分析工具
2. **类型转换时机**: 评估是否将部分类型转换前移到IDL生成阶段
3. **配置系统**: 增强配置驱动的生成能力
4. **多语言框架**: 如果未来需要，可以参考CBG的多语言框架设计

---

*文档生成日期: 2025-01-XX*  
*分析工具版本: IDLize 2.1.7 (CBG) / our_idlize (Our)*

