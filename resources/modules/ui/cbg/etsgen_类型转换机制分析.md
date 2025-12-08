# etsgen 类型转换机制深度分析

## 概述

本文档深入分析 CBG `etsgen` 工具的 DTS → IDL 类型转换机制，重点关注 `number` 类型的细分逻辑。

## 核心发现

### 1. ArkTS SDK 使用具体数值类型

**关键洞察**：ArkTS SDK 的 `.d.ets` 文件本身就使用了具体的数值类型，而不是泛型的 `number`。

```typescript
// /cbg/idlize/sdk-patched-arkts/api/arkui/component/text.d.ets
export declare interface TextAttribute extends CommonMethod {
    fontSize(value: double | string | Resource | undefined): this;
    maxLines(value: int | undefined): this;
}

// /cbg/idlize/sdk-patched-arkts/api/arkui/component/common.d.ets  
export declare interface CommonMethod {
    opacity(value: double | Resource | undefined): this;
    zIndex(value: int | undefined): this;
    brightness(value: double | undefined): this;
}
```

### 2. ArkTS 原始类型映射

ArkTS 编译器将这些类型解析为具体的原始类型：

| ArkTS 类型 | Es2pandaPrimitiveType | IDL 类型 |
|------------|----------------------|----------|
| `int` | `PRIMITIVE_TYPE_INT` | `i32` |
| `double` | `PRIMITIVE_TYPE_DOUBLE` | `f64` |
| `float` | `PRIMITIVE_TYPE_FLOAT` | `f32` |
| `long` | `PRIMITIVE_TYPE_LONG` | `i64` |
| `short` | `PRIMITIVE_TYPE_SHORT` | `i16` |
| `byte` | `PRIMITIVE_TYPE_BYTE` | `i8` |

### 3. etsgen 转换流程

```typescript
// etsgen/src/generate.ts - 核心转换逻辑
serializeType(type: arkts.Type): idl.IDLType {
    // 处理 ArkTS 原始类型（int, double 等）
    if (arkts.isETSPrimitiveType(type))
        return this.serializePrimitive((type as arkts.ETSPrimitiveType).primitiveType)
    
    // 处理 TypeScript 类型引用
    if (arkts.isETSTypeReference(type)) {
        switch (name) {
            case 'number': return idl.IDLNumberType  // TypeScript number → 泛型 IDLNumberType
            case 'string': return idl.IDLStringType
            // ...
        }
    }
    // ...
}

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

## 转换路径对比

### 路径 1：ArkTS 具体类型 → IDL 具体类型 ✅

```
ArkTS SDK: fontSize(value: double | ...)
    ↓ ArkTS 编译器解析
arkts.ETSPrimitiveType { primitiveType: PRIMITIVE_TYPE_DOUBLE }
    ↓ etsgen.serializePrimitive()
IDL: attribute f64 fontSize
```

### 路径 2：TypeScript 泛型 → IDL 泛型 ❌

```
TypeScript: fontSize(value: number | ...)
    ↓ ArkTS 编译器解析  
arkts.ETSTypeReference { baseName: "number" }
    ↓ etsgen.serializeType() case 'number'
IDL: attribute NumberType fontSize  // 泛型，无法序列化
```

## 关键代码位置

### 1. 类型判断逻辑 (generate.ts:1236-1237)

```typescript
if (arkts.isETSPrimitiveType(type))
    return this.serializePrimitive((type as arkts.ETSPrimitiveType).primitiveType)
```

### 2. TypeScript number 处理 (generate.ts:1296)

```typescript
case 'number': return idl.IDLNumberType
```

### 3. 原始类型映射 (generate.ts:1356-1369)

```typescript
serializePrimitive(type: arkts.Es2pandaPrimitiveType): idl.IDLType {
    switch (type) {
        case arkts.Es2pandaPrimitiveType.PRIMITIVE_TYPE_INT: return idl.IDLI32Type
        case arkts.Es2pandaPrimitiveType.PRIMITIVE_TYPE_DOUBLE: return idl.IDLF64Type
        // ...
    }
}
```

## ArkTS SDK 数值类型使用模式

基于对 CBG SDK 的分析，ArkTS 使用以下模式：

### 整数类型 (int → i32)
```typescript
maxLines(value: int | undefined): this;
zIndex(value: int | undefined): this;
duration(value: int): this;
delay(value: int): this;
iterations(value: int): this;
gridCount: int;
deviceId: int;
```

### 浮点类型 (double → f64)  
```typescript
fontSize(value: double | string | Resource | undefined): this;
opacity(value: double | Resource | undefined): this;
brightness(value: double | undefined): this;
scale(value: double): this;
radius(value: double): this;
pressure: double;
x: double;
y: double;
```

### 长整型 (long → i64)
```typescript
timestamp: long;
unicode: long;
```

## 为什么 CBG 能正确转换

CBG 之所以能正确将 `number` 细分为 `i32`/`f64`，是因为：

1. **华为的 ArkTS SDK 本身就使用了具体的数值类型**（`int`, `double`）
2. **ArkTS 编译器** 能够识别这些具体类型并生成对应的 `ETSPrimitiveType`
3. **etsgen** 通过 `serializePrimitive()` 将这些类型映射到 IDL

## 对我们项目的启示

### 问题根源
我们的 DTS 文件使用 TypeScript 的泛型 `number`，而不是 ArkTS 的具体类型 `int`/`double`。

### 解决方案选项

#### 选项 1：修改 DTS 文件使用 ArkTS 类型
```typescript
// 当前（有问题）
interface TextAttribute {
    fontSize(value: number): this;
    maxLines(value: number): this;
}

// 修改后（可行）
interface TextAttribute {
    fontSize(value: double): this;
    maxLines(value: int): this;
}
```

#### 选项 2：实现 NumberTypeRefiner
在我们的代码生成管线中实现类型细分逻辑，将 `number` 根据属性名和上下文映射为具体类型。

#### 选项 3：使用 CBG 的 IDL 输出
直接使用 CBG 生成的 IDL 文件作为输入，跳过 DTS → IDL 转换。

## 技术细节

### ArkTS 编译器集成

CBG 通过以下方式集成 ArkTS 编译器：

```typescript
// generate.ts:88-112
arkts.initVisitsTable()
arkts.arktsGlobal.filePath = file
arkts.arktsGlobal.config = arkts.Config.create([
    '_',
    '--arktsconfig',
    configPath,
    // ...
]).peer
arkts.arktsGlobal.compilerContext = arkts.Context.createFromString(input)
arkts.proceedToState(arkts.Es2pandaContextState.ES2PANDA_STATE_PARSED)
const script = arkts.createETSModuleFromContext()
```

### 类型节点遍历

```typescript
// generate.ts:478-551
visitor(node: arkts.AstNode): arkts.AstNode {
    // 遍历 AST 节点，识别类型定义
    if (arkts.isTSInterfaceDeclaration(node)) {
        return this.processNode(this.visitInterfaceDeclaration, node)
    }
    // ...
}
```

## 结论

CBG 的 `number` 类型细分能力来源于：

1. **ArkTS SDK 的具体类型定义**：使用 `int`/`double` 而非 `number`
2. **ArkTS 编译器的类型推断**：将具体类型解析为 `ETSPrimitiveType`
3. **etsgen 的映射逻辑**：通过 `serializePrimitive()` 完成转换

要在我们的项目中实现类似功能，需要：
- 要么修改 DTS 文件使用 ArkTS 具体类型
- 要么实现自定义的 `NumberTypeRefiner` 进行后处理
- 要么直接使用 CBG 的 IDL 输出

推荐采用 **选项 2（NumberTypeRefiner）**，既保持了 DTS 的兼容性，又能实现精确的类型细分。
