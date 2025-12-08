# Convertor 类型转换体系详解

**文档版本**: 1.0  
**最后更新**: 2025-12-04

---

## 目录

1. [概述](#1-概述)
2. [Convertor 双体系架构](#2-convertor-双体系架构)
3. [TypeNameConvertor 体系（类型名称转换）](#3-typenameconvertor-体系类型名称转换)
4. [ArgConvertor 体系（序列化转换）](#4-argconvertor-体系序列化转换)
5. [TypeScript vs Cangjie 转换差异对比](#5-typescript-vs-cangjie-转换差异对比)
6. [序列化协议详解](#6-序列化协议详解)
7. [完整转换流程示例](#7-完整转换流程示例)
8. [关键实现位置速查](#8-关键实现位置速查)

---

## 1. 概述

### 1.1 什么是 Convertor？

IDLize 中的 Convertor 是类型转换的核心机制，负责将 IDL 中间表示转换为目标语言的代码。

### 1.2 Convertor 的两个体系

IDLize 实际上有两套 Convertor 体系，分工明确：

| 体系 | 职责 | 核心类 | 输出 |
|------|------|--------|------|
| **TypeNameConvertor** | 类型名称转换 | `CJTypeNameConvertor`, `TSTypeNameConvertor` | 字符串（类型名） |
| **ArgConvertor** | 序列化/反序列化 | `StringConvertor`, `EnumConvertor`, `UnionConvertor` 等 | 语句（代码块） |

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                          Convertor 双体系架构                                │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│  ┌───────────────────────────────┐   ┌───────────────────────────────────┐ │
│  │    TypeNameConvertor 体系     │   │      ArgConvertor 体系             │ │
│  │   (类型名称 → 字符串)          │   │    (类型值 → 序列化代码)           │ │
│  ├───────────────────────────────┤   ├───────────────────────────────────┤ │
│  │ • convertOptional()          │   │ • convertorSerialize()            │ │
│  │ • convertUnion()             │   │ • convertorDeserialize()          │ │
│  │ • convertContainer()         │   │ • interopType() / nativeType()    │ │
│  │ • convertPrimitiveType()     │   │ • unionDiscriminator()            │ │
│  │ • convertTypeReference()     │   │                                   │ │
│  └───────────────┬───────────────┘   └──────────────────┬────────────────┘ │
│                  │                                      │                  │
│                  ▼                                      ▼                  │
│  ┌───────────────────────────────┐   ┌───────────────────────────────────┐ │
│  │ 输出: "Option<ButtonType>"    │   │ 输出: thisSerializer.writeInt32() │ │
│  │       "ArrayList<String>"     │   │       thisSerializer.writeString()│ │
│  │       "HashMap<String, Int>"  │   │       if (let Some(x) <- x) {...} │ │
│  └───────────────────────────────┘   └───────────────────────────────────┘ │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Convertor 双体系架构

### 2.1 类层次结构总览

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        TypeNameConvertor 体系                                │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│    IdlNameConvertor (接口)                                                  │
│           │                                                                 │
│           ├── TSTypeNameConvertor (TypeScript)                             │
│           │       └── TSInteropArgConvertor                                │
│           │                                                                 │
│           ├── CJTypeNameConvertor (Cangjie)                                │
│           │       ├── CJIDLTypeToForeignStringConvertor (FFI 专用)         │
│           │       └── CJInteropArgConvertor                                │
│           │                                                                 │
│           └── InteropArgConvertor (跨语言基类)                              │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│                         ArgConvertor 体系                                    │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                             │
│    ArgConvertor (接口)                                                      │
│           │                                                                 │
│           └── BaseArgConvertor (抽象基类)                                    │
│                   │                                                         │
│   ┌───────────────┼───────────────┬───────────────┬───────────────┐         │
│   │               │               │               │               │         │
│   ▼               ▼               ▼               ▼               ▼         │
│ Primitive    Container       Struct        Union/Option    Callback         │
│ Convertors   Convertors     Convertors     Convertors     Convertors        │
│                                                                             │
│ • Boolean    • Array        • Interface    • Union        • Callback        │
│ • String     • Map          • Class        • Option       • Function        │
│ • Number     • Tuple        • Enum         • TypeAlias                      │
│ • Numeric    • Buffer       • Object                                        │
│ • BigInt                    • Date                                          │
│ • Void/Undef                • Materialized                                  │
│ • Pointer                                                                   │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 两体系的协作关系

```
TypeScript .d.ts 输入
        │
        ▼
┌───────────────────┐
│    IDLVisitor     │
│  (TS AST → IDL)   │
└────────┬──────────┘
         │
         ▼  IDLType
┌────────────────────────────────────────────────────────────────────────────┐
│                                                                            │
│  ┌──────────────────────┐    ┌──────────────────────────────────────────┐ │
│  │ TypeNameConvertor    │    │         ArgConvertor                      │ │
│  │                      │    │                                          │ │
│  │  IDLType → 类型名    │    │  IDLType → 序列化代码                    │ │
│  │                      │    │                                          │ │
│  │  用于:               │    │  用于:                                   │ │
│  │  • 方法签名          │    │  • Peer 层序列化                         │ │
│  │  • 属性声明          │    │  • Serializer 类生成                     │ │
│  │  • 类型引用          │    │  • 反序列化逻辑                          │ │
│  └──────────┬───────────┘    └────────────────────┬─────────────────────┘ │
│             │                                      │                       │
└─────────────┼──────────────────────────────────────┼───────────────────────┘
              │                                      │
              ▼                                      ▼
      public func foo(           let thisSerializer = ...
        value: Option<String>    thisSerializer.writeString(value)
      ): This                    NativeModule._Xxx_setFoo(...)
```

---

## 3. TypeNameConvertor 体系（类型名称转换）

### 3.1 核心接口定义

```typescript
// core/src/LanguageWriters/nameConvertor.ts

// 类型转换器接口
export interface TypeConvertor<T> {
    convertOptional(type: IDLOptionalType): T       // 可选类型
    convertUnion(type: IDLUnionType): T             // 联合类型
    convertContainer(type: IDLContainerType): T     // 容器类型
    convertImport(type: IDLImport): T               // 导入类型
    convertTypeReference(type: IDLReferenceType): T // 引用类型
    convertTypeParameter(type: IDLTypeParameterType): T // 类型参数
    convertPrimitiveType(type: IDLPrimitiveType): T // 原始类型
}

// 声明转换器接口
export interface DeclarationConvertor<T> {
    convertInterface(node: IDLInterface): T         // 接口
    convertEnum(node: IDLEnum): T                   // 枚举
    convertCallback(node: IDLCallback): T           // 回调
    convertTypedef(node: IDLTypedef): T             // 类型别名
    convertMethod(node: IDLMethod): T               // 方法
    convertConstant(node: IDLConstant): T           // 常量
}

// 统一节点转换器
export interface NodeConvertor<T> extends TypeConvertor<T>, DeclarationConvertor<T> {}
```

### 3.2 转换分发器

```typescript
// 类型转换分发
export function convertType<T>(convertor: TypeConvertor<T>, type: IDLType): T {
    if (idl.isOptionalType(type)) return convertor.convertOptional(type)
    if (idl.isUnionType(type)) return convertor.convertUnion(type)
    if (idl.isContainerType(type)) return convertor.convertContainer(type)
    if (idl.isReferenceType(type)) return convertor.convertTypeReference(type)
    if (idl.isTypeParameterType(type)) return convertor.convertTypeParameter(type)
    if (idl.isPrimitiveType(type)) return convertor.convertPrimitiveType(type)
    throw new Error(`Unknown type ${type.kind}`)
}

// 声明转换分发
export function convertDeclaration<T>(convertor: DeclarationConvertor<T>, decl: IDLEntry): T {
    if (idl.isInterface(decl)) return convertor.convertInterface(decl)
    if (idl.isEnum(decl)) return convertor.convertEnum(decl)
    if (idl.isCallback(decl)) return convertor.convertCallback(decl)
    if (idl.isTypedef(decl)) return convertor.convertTypedef(decl)
    // ...
}
```

### 3.3 CJTypeNameConvertor 实现详解

**位置**: `core/src/LanguageWriters/convertors/CJConvertors.ts`

#### 3.3.1 基础类型映射表

```typescript
private static readonly BASIC_TYPE_MAPPING: Record<string, string> = {
    // void 类型
    'Unit': 'Unit', 'void': 'Unit',
    // 布尔类型
    'Bool': 'Bool', 'boolean': 'Bool',
    // 整数类型
    'Int32': 'Int32', 'Int64': 'Int64',
    'UInt8': 'UInt8', 'UInt16': 'UInt16', 'UInt32': 'UInt32', 'UInt64': 'UInt64',
    'int': 'Int32', 'long': 'Int64',
    // 浮点类型
    'Float32': 'Float32', 'Float64': 'Float64',
    // 字符串
    'String': 'String',
    // 指针
    'pointer': 'UInt64', 'Pointer': 'UInt64'
}
```

#### 3.3.2 关键方法实现

```typescript
// 可选类型转换
convertOptional(type: IDLOptionalType): string {
    return `Option<${this.convert(type.type)}>`
}

// 联合类型转换
convertUnion(type: IDLUnionType): string {
    // T | T[] 模式 → Array<T>
    if (type.types.length === 2) {
        const simplifiedType = this.detectSingleTypeWithArrayUnion(type.types[0], type.types[1])
        if (simplifiedType) return `Array<${simplifiedType}>`
    }
    // Union_* 类型展开为第一个成员
    if (type.name?.startsWith('Union_') && type.types?.length > 0) {
        return this.convert(type.types[0])
    }
    return type.name
}

// 容器类型转换
convertContainer(type: IDLContainerType): string {
    if (isSequence(type)) return `ArrayList<${convert(type.elementType[0])}>`
    if (isRecord(type)) return `HashMap<${key}, ${value}>`
    if (isPromise(type)) return `Any`
}

// 原始类型转换
convertPrimitiveType(type: IDLPrimitiveType): string {
    switch (type) {
        case idl.IDLStringType: return 'String'
        case idl.IDLBooleanType: return 'Bool'
        case idl.IDLNumberType: return 'Float64'
        case idl.IDLI32Type: return 'Int32'
        case idl.IDLI64Type: return 'Int64'
        case idl.IDLF32Type: return 'Float32'
        case idl.IDLF64Type: return 'Float64'
        case idl.IDLVoidType: return 'Unit'
        case idl.IDLAnyType: return 'Any'
        case idl.IDLDate: return 'DateTime'
        // ...
    }
}
```

#### 3.3.3 FFI 专用转换器

```typescript
// CJIDLTypeToForeignStringConvertor - 用于生成 foreign 函数签名
export class CJIDLTypeToForeignStringConvertor extends CJTypeNameConvertor {
    convert(type: IDLNode): string {
        if (isPrimitiveType(type)) {
            if (type === IDLStringType) return 'CString'  // String → CString
            if (type === IDLVoidType) return 'Unit'
        }
        if (isContainerType(type) && isSequence(type)) {
            return `CPointer<${this.convert(type.elementType[0])}>`
        }
        return super.convert(type)
    }
}
```

---

## 4. ArgConvertor 体系（序列化转换）

### 4.1 核心接口定义

```typescript
// core/src/LanguageWriters/ArgConvertors.ts

export interface ArgConvertor {
    param: string                       // 参数名
    idlType: idl.IDLType               // IDL 类型
    isScoped: boolean                  // 是否有作用域
    useArray: boolean                  // 是否使用数组
    runtimeTypes: RuntimeType[]        // 运行时类型标记
    
    // 核心方法
    convertorArg(param: string, writer: LanguageWriter): string
    convertorSerialize(param: string, value: string, writer: LanguageWriter): LanguageStatement
    convertorDeserialize(buffer: string, deserializer: string, assigner: ExpressionAssigner, writer: LanguageWriter): LanguageStatement
    
    // 类型信息
    interopType(): idl.IDLType         // 互操作类型
    nativeType(): idl.IDLType          // 原生类型
    targetType(writer: LanguageWriter): string
    
    // 联合类型支持
    unionDiscriminator(value: string, index: number, writer: LanguageWriter, duplicates: Set<string>): LanguageExpression|undefined
}
```

### 4.2 BaseArgConvertor 抽象基类

```typescript
export abstract class BaseArgConvertor implements ArgConvertor {
    constructor(
        public idlType: idl.IDLType,
        public runtimeTypes: RuntimeType[],
        public isScoped: boolean,
        public useArray: boolean,
        public param: string
    ) { }

    // 子类必须实现
    abstract convertorArg(param: string, writer: LanguageWriter): string
    abstract convertorSerialize(param: string, value: string, writer: LanguageWriter): LanguageStatement
    abstract convertorDeserialize(...): LanguageStatement
}
```

### 4.3 各类型 Convertor 详解

#### 4.3.1 基本类型 Convertor

| Convertor | IDL 类型 | RuntimeType | 序列化方法 |
|-----------|---------|-------------|-----------|
| `BooleanConvertor` | `IDLBooleanType` | `BOOLEAN` | `writeBoolean()` |
| `StringConvertor` | `IDLStringType` | `STRING` | `writeString()` |
| `NumberConvertor` | `IDLNumberType` | `NUMBER` | `writeNumber()` |
| `NumericConvertor` | `IDLI32/I64/F32/F64` | `NUMBER` | `writeInt32/Int64/Float32/Float64()` |
| `BigIntConvertor` | `IDLBigintType` | `BIGINT` | `writeInt64()` |
| `VoidConvertor` | `IDLVoidType` | `UNDEFINED` | 空操作 |
| `PointerConvertor` | `IDLPointerType` | `NUMBER` | `writePointer()` |

**StringConvertor 实现示例**:

```typescript
export class StringConvertor extends BaseArgConvertor {
    constructor(param: string) {
        super(idl.IDLStringType, [RuntimeType.STRING], false, true, param)
    }
    
    convertorSerialize(param: string, value: string, writer: LanguageWriter): LanguageStatement {
        const escapedValue = writer.escapeKeyword(value)
        return writer.makeStatement(
            writer.makeMethodCall(`${param}Serializer`, "writeString",
                [writer.makeString(escapedValue)]
            ))
    }
    
    convertorDeserialize(bufferName: string, deserializerName: string, assigneer: ExpressionAssigner, writer: LanguageWriter): LanguageStatement {
        return assigneer(writer.makeCast(
            writer.makeString(`${deserializerName}.readString()`),
            this.idlType, { optional: false }
        ))
    }
}
```

#### 4.3.2 枚举类型 Convertor

```typescript
export class EnumConvertor extends BaseArgConvertor {
    constructor(param: string, public enumEntry: idl.IDLEnum) {
        super(idl.createReferenceType(enumEntry),
            [idl.isStringEnum(enumEntry) ? RuntimeType.STRING : RuntimeType.NUMBER],
            false, true, param)
    }
    
    convertorSerialize(param: string, value: string, writer: LanguageWriter): LanguageStatement {
        // 枚举统一序列化为 Int32 序号，而非字符串值
        return writer.makeStatement(
            writer.makeMethodCall(`${param}Serializer`, "writeInt32",
                [writer.i32FromEnum(writer.makeString(value), this.enumEntry)]
            ))
    }
    
    interopType(): idl.IDLType {
        return idl.IDLI32Type  // 枚举在互操作层面是 Int32
    }
}
```

**生成的 Cangjie 代码**:
```cangjie
// 枚举序列化：value.get() 获取序号
thisSerializer.writeInt32(value.get())
```

#### 4.3.3 容器类型 Convertor

**ArrayConvertor**:
```typescript
export class ArrayConvertor extends BaseArgConvertor {
    constructor(param: string, public elementConvertor: ArgConvertor) {
        super(idl.createSequenceType(elementConvertor.idlType),
            [RuntimeType.OBJECT], true, true, param)
    }
    
    convertorSerialize(param: string, value: string, writer: LanguageWriter): LanguageStatement {
        // 1. 写入数组长度
        // 2. 遍历元素，递归序列化
        return writer.makeBlock([
            writer.makeMethodCall(`${param}Serializer`, "writeInt32", [length]),
            writer.makeLoop(counter, length, 
                this.elementConvertor.convertorSerialize(param, `${value}[${counter}]`, writer)
            )
        ])
    }
}
```

**生成的 Cangjie 代码**:
```cangjie
thisSerializer.writeInt32(value.size())  // 长度
for (item in value) {
    ResourceColor_serializer.write(thisSerializer, item)  // 递归
}
```

#### 4.3.4 Option/Union Convertor

**OptionConvertor**:
```typescript
export class OptionConvertor extends BaseArgConvertor {
    convertorSerialize(param: string, value: string, printer: LanguageWriter): LanguageStatement {
        return printer.makeCondition(
            printer.makeDefinedCheck(value),  // if (let Some(x) <- x)
            // Some 分支：写入 OBJECT 标记 + 值
            BlockStatement([
                printer.makeMethodCall(`${param}Serializer`, "writeInt8", [RuntimeType.OBJECT]),
                this.typeConvertor.convertorSerialize(param, value, printer)
            ]),
            // None 分支：仅写入 UNDEFINED 标记
            BlockStatement([
                printer.makeMethodCall(`${param}Serializer`, "writeInt8", [RuntimeType.UNDEFINED])
            ])
        )
    }
}
```

**生成的 Cangjie 代码**:
```cangjie
if (let Some(value) <- value) {
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)  // 1
    thisSerializer.writeInt32(value.get())                // 值
} else {
    thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)  // 0
}
```

**UnionConvertor**:
```typescript
export class UnionConvertor extends BaseArgConvertor {
    convertorSerialize(param: string, value: string, printer: LanguageWriter): LanguageStatement {
        // 生成多分支条件
        const branches = this.memberConvertors.map((conv, index) => ({
            expr: this.unionChecker.makeDiscriminator(value, index, printer),
            stmt: BlockStatement([
                printer.makeMethodCall(`${param}Serializer`, "writeInt8", [index]),  // selector
                conv.convertorSerialize(param, value, printer)  // 分支序列化
            ])
        }))
        return printer.makeMultiBranchCondition(branches, throwError)
    }
}
```

**生成的 Cangjie 代码**:
```cangjie
// Union: Float64 | FontWeight | String
match (value) {
    case Float64 => {
        thisSerializer.writeInt8(0)  // selector = 0
        thisSerializer.writeNumber(value as Float64)
    }
    case FontWeight => {
        thisSerializer.writeInt8(1)  // selector = 1
        thisSerializer.writeInt32((value as FontWeight).get())
    }
    case String => {
        thisSerializer.writeInt8(2)  // selector = 2
        thisSerializer.writeString(value as String)
    }
}
```

---

## 5. TypeScript vs Cangjie 转换差异对比

### 5.1 类型系统差异

| 特性 | TypeScript | Cangjie | 说明 |
|------|------------|---------|------|
| **可选类型** | `type \| undefined` | `Option<type>` | CJ 使用 Option 模式 |
| **联合类型** | `type1 \| type2` | 收敛或重载 | CJ 不支持原生联合类型 |
| **数组类型** | `Array<type>` / `type[]` | `ArrayList<type>` | CJ 使用集合类 |
| **映射类型** | `Map<key, value>` | `HashMap<key, value>` | CJ 使用 HashMap |
| **空值类型** | `undefined` | `Unit` | CJ 使用 Unit |
| **Promise** | `Promise<T>` | `Any` | CJ 暂不支持 |

### 5.2 原始类型映射对比

| IDL 类型 | TypeScript | Cangjie |
|----------|------------|---------|
| `IDLBooleanType` | `boolean` | `Bool` |
| `IDLStringType` | `string` | `String` |
| `IDLNumberType` | `number` | `Float64` |
| `IDLI32Type` | `int32` | `Int32` |
| `IDLI64Type` | `number` | `Int64` |
| `IDLF32Type` | `float32` | `Float32` |
| `IDLF64Type` | `number` | `Float64` |
| `IDLVoidType` | `void` | `Unit` |
| `IDLAnyType` | `any` | `Any` |
| `IDLDate` | `Date` | `DateTime` |
| `IDLPointerType` | `KPointer` | `UInt64` |
| `IDLBigintType` | `bigint` | `Int64` |

### 5.3 语法生成差异

| 语法元素 | TypeScript | Cangjie |
|----------|------------|---------|
| **Lambda** | `(params) => body` | `{params => body}` |
| **类型转换** | `value as Type` | `match (value as Type) { case Some(x) => x }` |
| **属性可选** | `name?: type` | `name: Option<type>` |
| **类继承** | `class A extends B implements C` | `class A <: B & C` |
| **方法定义** | `method(p: T): R {}` | `public func method(p: T): R {}` |

### 5.4 转换方法实现对比

#### 可选类型

**TSTypeNameConvertor**:
```typescript
convertOptional(type: IDLOptionalType): string {
    return `${this.convert(type.type)} | undefined`
}
```

**CJTypeNameConvertor**:
```typescript
convertOptional(type: IDLOptionalType): string {
    return `Option<${this.convert(type.type)}>`
}
```

#### 联合类型

**TSTypeNameConvertor**:
```typescript
convertUnion(type: IDLUnionType): string {
    return type.types.map(it => this.convert(it)).join(' | ')
}
```

**CJTypeNameConvertor**:
```typescript
convertUnion(type: IDLUnionType): string {
    // T | T[] → Array<T>
    if (type.types.length === 2) {
        const simplified = this.detectSingleTypeWithArrayUnion(...)
        if (simplified) return `Array<${simplified}>`
    }
    // Union_* → 第一个成员
    if (type.name?.startsWith('Union_')) {
        return this.convert(type.types[0])
    }
    return type.name
}
```

#### 容器类型

**TSTypeNameConvertor**:
```typescript
convertContainer(type: IDLContainerType): string {
    if (isSequence(type)) {
        switch (type.elementType[0]) {
            case IDLU8Type: return 'Uint8Array'
            case IDLI32Type: return 'Int32Array'
            default: return `Array<${this.convert(type.elementType[0])}>`
        }
    }
    if (isRecord(type)) return `Map<${key}, ${value}>`
    if (isPromise(type)) return `Promise<${element}>`
}
```

**CJTypeNameConvertor**:
```typescript
convertContainer(type: IDLContainerType): string {
    if (isSequence(type)) return `ArrayList<${convert(element)}>`
    if (isRecord(type)) {
        // 接口/枚举键 → HashMap<Int64, V>
        if (isInterface(keyType) || isEnum(keyType)) {
            return `HashMap<Int64, ${value}>`
        }
        return `HashMap<${key}, ${value}>`
    }
    if (isPromise(type)) return `Any`  // CJ 不支持 Promise
}
```

---

## 6. 序列化协议详解

### 6.1 RuntimeType 枚举

```typescript
export enum RuntimeType {
    UNDEFINED = 0,  // Option.None
    OBJECT    = 1,  // 有值
    BOOLEAN   = 2,
    NUMBER    = 3,
    STRING    = 4,
    BIGINT    = 5,
    FUNCTION  = 6,
    SYMBOL    = 7
}
```

### 6.2 序列化字节流格式

```
┌─────────────────────────────────────────────────────────────────┐
│                      通用序列化格式                              │
├─────────────────────────────────────────────────────────────────┤
│ [RuntimeType: Int8] [TypeData: 变长]                            │
│                                                                 │
│ RuntimeType 用于：                                               │
│   • Option 类型判断有值/无值                                     │
│   • Union 类型分支选择                                           │
│   • 类型动态判断                                                 │
└─────────────────────────────────────────────────────────────────┘
```

### 6.3 各类型序列化格式

| 类型 | 格式 | 示例 |
|------|------|------|
| `Option<T>` (None) | `[0]` | `0x00` |
| `Option<T>` (Some) | `[1][T_data]` | `0x01 + T序列化数据` |
| `Union<A,B,C>` | `[selector][branch_data]` | `0x01 + B序列化数据` |
| `String` | `[length:i32][utf8_bytes]` | `0x05 "hello"` |
| `Int32` | `[4 bytes]` | `0x00000001` |
| `Float64` | `[8 bytes]` | IEEE754 |
| `Bool` | `[1 byte]` | `0x00`/`0x01` |
| `Enum` | `[ordinal:i32]` | `0x00000002` |
| `Array<T>` | `[length:i32][T1][T2]...` | `0x03 + 3个元素` |

---

## 7. 完整转换流程示例

### 7.1 Button.type() 方法转换

**输入 (button.d.ts)**:
```typescript
interface ButtonAttribute {
    type(value: ButtonType | undefined): ButtonAttribute;
}
```

**TypeNameConvertor 输出** (方法签名):
```cangjie
public func type_(value: Option<ButtonType>): This
```

**ArgConvertor 输出** (序列化代码):
```cangjie
public func typeAttribute(value: Option<ButtonType>): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    if (let Some(value) <- value) {
        thisSerializer.writeInt8(RuntimeType.NUMBER.ordinal)  // 1
        thisSerializer.writeInt32(value.get())                // 枚举序号
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)  // 0
    }
    ArkUIGeneratedNativeModule._ButtonAttribute_setType(
        this.peer, thisSerializer.asArray(), thisSerializer.length()
    )
    thisSerializer.release()
}
```

### 7.2 fontWeight 联合类型转换

**输入**:
```typescript
fontWeight(value: number | FontWeight | string | undefined): TextAttribute;
```

**TypeNameConvertor 输出** (3 个重载):
```cangjie
public func fontWeight(value: Option<Float64>): This
public func fontWeight(value: Option<FontWeight>): This
public func fontWeight(value: Option<String>): This
```

**ArgConvertor 输出** (3 个 Peer 方法):
```cangjie
// selector = 0
public func fontWeightAttribute0(value: Option<Float64>): Unit {
    thisSerializer.writeInt8(0)
    if (let Some(value) <- value) {
        thisSerializer.writeNumber(value)
    }
    NativeModule._TextAttribute_setFontWeight0(...)
}

// selector = 1
public func fontWeightAttribute1(value: Option<FontWeight>): Unit {
    thisSerializer.writeInt8(1)
    if (let Some(value) <- value) {
        thisSerializer.writeInt32(value.get())
    }
    NativeModule._TextAttribute_setFontWeight1(...)
}

// selector = 2
public func fontWeightAttribute2(value: Option<String>): Unit {
    thisSerializer.writeInt8(2)
    if (let Some(value) <- value) {
        thisSerializer.writeString(value)
    }
    NativeModule._TextAttribute_setFontWeight2(...)
}
```

---

## 8. 关键实现位置速查

### 8.1 TypeNameConvertor 文件

| 功能 | 文件路径 |
|------|----------|
| 通用接口定义 | `core/src/LanguageWriters/nameConvertor.ts` |
| CJ 类型名转换 | `core/src/LanguageWriters/convertors/CJConvertors.ts` |
| TS 类型名转换 | `core/src/LanguageWriters/convertors/TSConvertors.ts` |
| C++ 类型名转换 | `core/src/LanguageWriters/convertors/CppConvertors.ts` |
| 互操作基类 | `core/src/LanguageWriters/convertors/InteropConvertors.ts` |

### 8.2 ArgConvertor 文件

| 功能 | 文件路径 | 行号 |
|------|----------|------|
| 接口定义 | `ArgConvertors.ts` | 54-72 |
| BaseArgConvertor | `ArgConvertors.ts` | 132-176 |
| BooleanConvertor | `ArgConvertors.ts` | 178-205 |
| StringConvertor | `ArgConvertors.ts` | 243-288 |
| EnumConvertor | `ArgConvertors.ts` | 290-350 |
| NumberConvertor | `ArgConvertors.ts` | 352-386 |
| NumericConvertor | `ArgConvertors.ts` | 388-430 |
| ArrayConvertor | `ArgConvertors.ts` | ~800 |
| MapConvertor | `ArgConvertors.ts` | ~864 |
| TupleConvertor | `ArgConvertors.ts` | ~698 |
| OptionConvertor | `ArgConvertors.ts` | ~1480 |
| UnionConvertor | `ArgConvertors.ts` | ~1553 |
| CallbackConvertor | `ArgConvertors.ts` | ~1961 |

### 8.3 Convertor 调用位置

| 场景 | 调用位置 | 使用的 Convertor |
|------|----------|------------------|
| 方法签名生成 | `ComponentsPrinter.ts` | `CJTypeNameConvertor` |
| Peer 方法生成 | `PeersPrinter.ts` | `ArgConvertor` |
| 序列化器生成 | `SerializerPrinter.ts` | `ArgConvertor` |
| FFI 声明生成 | `NativeModulePrinter.ts` | `CJIDLTypeToForeignStringConvertor` |
| 类型别名生成 | `InterfacePrinter.ts` | `CJTypeNameConvertor` |

---

## 附录：29 种 ArgConvertor 完整列表

| 分类 | Convertor | IDL 类型 | RuntimeType |
|------|-----------|---------|-------------|
| **基本类型** | `BooleanConvertor` | `boolean` | `BOOLEAN` |
| | `StringConvertor` | `string` | `STRING` |
| | `NumberConvertor` | `number` | `NUMBER` |
| | `NumericConvertor` | `int32/int64/float32/float64` | `NUMBER` |
| | `BigIntToU64Convertor` | `bigint` | `BIGINT` |
| | `PointerConvertor` | `pointer` | `NUMBER` |
| | `UndefinedConvertor` | `undefined` | `UNDEFINED` |
| | `VoidConvertor` | `void` | `UNDEFINED` |
| **容器类型** | `ArrayConvertor` | `Array<T>` | `OBJECT` |
| | `MapConvertor` | `Record<K, V>` | `OBJECT` |
| | `TupleConvertor` | `[T1, T2, ...]` | `OBJECT` |
| | `BufferConvertor` | `ArrayBuffer` | `OBJECT` |
| **结构类型** | `AggregateConvertor` | 聚合基类 | - |
| | `InterfaceConvertor` | `interface` | `OBJECT` |
| | `ClassConvertor` | `class` | `OBJECT` |
| | `EnumConvertor` | `enum` | `STRING/NUMBER` |
| | `ObjectConvertor` | `object` | `OBJECT` |
| | `DateConvertor` | `Date` | `NUMBER` |
| **联合/可选** | `UnionConvertor` | `A \| B \| C` | 动态 |
| | `OptionConvertor` | `T \| undefined` | 动态 |
| **函数/回调** | `FunctionConvertor` | 函数类型 | `FUNCTION` |
| | `CallbackConvertor` | 回调函数 | `FUNCTION` |
| **代理/包装** | `ProxyConvertor` | 代理基类 | - |
| | `TypeAliasConvertor` | `type Alias = ...` | 透明代理 |
| | `CustomTypeConvertor` | 自定义类型 | - |
| | `ImportTypeConvertor` | 导入类型 | - |
| | `MaterializedClassConvertor` | Materialized 类 | `OBJECT` |
| **互操作** | `CppInteropArgConvertor` | C++ 互操作 | - |
| | `CJInteropArgConvertor` | CJ 互操作 | - |

