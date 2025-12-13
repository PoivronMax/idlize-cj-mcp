# Printer 与 Writer 协作机制详解

**文档版本**: 1.0  
**最后更新**: 2025-12-04

---

## 目录

1. [模块概述](#1-模块概述)
2. [整体架构](#2-整体架构)
3. [Printer 模块详解](#3-printer-模块详解)
4. [Writer 模块详解](#4-writer-模块详解)
5. [Convertor 类型转换](#5-convertor-类型转换)
6. [完整协作流程](#6-完整协作流程)
7. [语言特性处理对比](#7-语言特性处理对比)
8. [代码生成示例](#8-代码生成示例)
9. [扩展性设计](#9-扩展性设计)

---

## 1. 模块概述

### 1.1 三大核心组件

| 组件 | 职责 | 位置 |
|------|------|------|
| **Printer** | 组织和遍历 IDL 数据，决定生成**什么**代码 | `libohos/src/peer-generation/printers/` |
| **Writer** | 生成具体语言的语法，决定**如何**生成代码 | `core/src/LanguageWriters/writers/` |
| **Convertor** | 将 IDL 类型转换为目标语言类型 | `core/src/LanguageWriters/ArgConvertors.ts` |

### 1.2 设计原则

```
┌──────────────────────────────────────────────────────────────────────────────┐
│                          职责分离原则                                         │
├──────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  Printer: "WHAT"                    Writer: "HOW"                            │
│  ─────────────────                  ────────────                             │
│  • 遍历 IDL 结构                    • 生成语言语法                            │
│  • 决定生成顺序                     • 管理缩进格式                            │
│  • 调用类型转换                     • 处理语言特性                            │
│  • 组织文件结构                     • 输出代码字符串                          │
│                                                                              │
│                        Convertor: "TYPE MAPPING"                             │
│                        ─────────────────────────                             │
│                        • IDL 类型 → 目标语言类型                              │
│                        • 序列化/反序列化逻辑                                  │
│                                                                              │
└──────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. 整体架构

### 2.1 模块层次结构

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              arkgen (应用层)                                 │
├─────────────────────────────────────────────────────────────────────────────┤
│  Printer 实现:                                                              │
│  ├── PeersPrinter.ts          → 生成 ArkXxxPeer.cj (覆盖 libohos)           │
│  ├── ComponentsPrinter.ts     → 生成 ArkXxxComponent.cj                     │
│  └── ModifierPrinter.ts       → 生成 Modifier 类                            │
└───────────────────────────────────────────────────────────────────────────────┘
                                    │ 依赖
                                    ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                           libohos (业务层)                                   │
├─────────────────────────────────────────────────────────────────────────────┤
│  Printer 实现:                                                              │
│  ├── SerializerPrinter.ts     → 生成 Xxx_serializer                         │
│  ├── NativeModulePrinter.ts   → 生成 FFI 声明                               │
│  ├── InterfacePrinter.ts      → 生成接口定义                                │
│  ├── StructPrinter.ts         → 生成结构体                                  │
│  ├── CallbacksPrinter.ts      → 生成回调类型                                │
│  ├── MaterializedPrinter.ts   → 生成 Builder 等物化类                       │
│  ├── OverloadsPrinter.ts      → 处理方法重载                                │
│  └── BridgeCcPrinter.ts       → 生成 C++ Bridge                             │
└───────────────────────────────────────────────────────────────────────────────┘
                                    │ 依赖
                                    ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                             core (基础层)                                    │
├─────────────────────────────────────────────────────────────────────────────┤
│  Writer 实现:                           Convertor 实现:                      │
│  ├── LanguageWriter.ts (抽象基类)       ├── ArgConvertors.ts (29种)          │
│  ├── CJLanguageWriter.ts               ├── StringConvertor                  │
│  ├── TsLanguageWriter.ts               ├── NumberConvertor                  │
│  ├── JavaLanguageWriter.ts             ├── EnumConvertor                    │
│  ├── KotlinLanguageWriter.ts           ├── ArrayConvertor                   │
│  ├── CppLanguageWriter.ts              ├── UnionConvertor                   │
│  └── ETSLanguageWriter.ts              └── CallbackConvertor                │
└─────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 数据流向图

```
┌──────────────┐    ┌──────────────┐    ┌──────────────┐    ┌──────────────┐
│   IDL 数据    │───►│   Printer    │───►│   Writer     │───►│  代码输出    │
│  (PeerLibrary)│    │  (遍历/组织)  │    │  (语法生成)   │    │  (.cj 文件)  │
└──────────────┘    └──────┬───────┘    └──────────────┘    └──────────────┘
                           │
                           ▼
                    ┌──────────────┐
                    │  Convertor   │
                    │  (类型转换)   │
                    └──────────────┘
```

---

## 3. Printer 模块详解

### 3.1 Printer 分类

#### 3.1.1 arkgen 层 Printer（Cangjie 专用）

| Printer | 输出文件 | 职责 |
|---------|---------|------|
| `PeersPrinter` | `ArkXxxPeer.cj` | 生成 Peer 类，覆盖 libohos 同名 Printer |
| `ComponentsPrinter` | `ArkXxxComponent.cj` | 生成 Component 组件类 |
| `ModifierPrinter` | `Modifier*.cj` | 生成修饰符相关类 |

#### 3.1.2 libohos 层 Printer（通用框架）

| Printer | 输出文件 | 职责 |
|---------|---------|------|
| `SerializerPrinter` | `Xxx_serializer` | 生成序列化/反序列化代码 |
| `NativeModulePrinter` | `ArkUINativeModule.cj` | 生成 FFI 声明 |
| `InterfacePrinter` | `Common.cj` | 生成接口/类定义 |
| `StructPrinter` | `XxxOptions.cj` | 生成结构体类 |
| `CallbacksPrinter` | `Callbacks.cj` | 生成回调类型别名 |
| `MaterializedPrinter` | `Builder*.cj` | 生成 Builder 等物化类 |
| `OverloadsPrinter` | - | 处理方法重载（辅助） |
| `BridgeCcPrinter` | `bridge_generated.cc` | 生成 C++ Bridge |
| `HeaderPrinter` | `*.h` | 生成 C++ 头文件 |

### 3.2 Printer 核心流程

```
┌──────────────────────────────────────────────────────────────────────────────┐
│                          Printer 执行流程                                     │
└──────────────────────────────────────────────────────────────────────────────┘

[1] 初始化
    │
    ├─► Printer.print(library: PeerLibrary)
    │       │
    │       ├─► 创建 LanguageWriter (根据目标语言)
    │       └─► 创建对应的 Visitor (如 CJPeerFileVisitor)
    │
[2] 遍历 IDL 声明
    │
    ├─► 遍历 library.files
    │       │
    │       └─► 遍历 file.entries
    │               │
    │               ├─► IDLInterface → visitInterface()
    │               ├─► IDLEnum → visitEnum()
    │               ├─► IDLCallback → visitCallback()
    │               └─► IDLTypedef → visitTypedef()
    │
[3] 生成代码
    │
    ├─► 对每个声明:
    │       │
    │       ├─► 调用 Convertor 进行类型转换
    │       ├─► 调用 Writer 生成语法
    │       └─► 收集到 PrinterResult
    │
[4] 返回结果
    │
    └─► PrinterResult { files: TargetFile[], ... }
```

### 3.3 关键 Visitor 类

```typescript
// arkgen/src/printers/PeersPrinter.ts

class CJPeerFileVisitor extends PeerFileVisitor {
    // 打印 Peer 类
    printPeer(peer: PeerClass): void {
        // 1. 打印导入
        this.printImports(peer, imports)
        
        // 2. 打印类定义
        this.writer.writeClass(peerName, () => {
            // 3. 打印构造函数
            this.printPeerConstructor(peer)
            
            // 4. 打印属性方法
            for (const method of peer.methods) {
                this.printPeerMethod(method)
            }
        }, parentName)
    }
    
    // 打印 Peer 方法
    printPeerMethod(method: PeerMethod): void {
        // 1. 类型映射 (使用 CJTypeMapper)
        const typeMapper = new CJTypeMapper(this.library)
        const paramConversions = method.args.map(arg => 
            typeMapper.convertParameterType(arg.type, arg.name, arg.optional)
        )
        
        // 2. 生成方法签名
        this.writer.writeMethod(methodName, params, returnType, () => {
            // 3. 生成序列化代码
            this.generateSerializationCode(method, paramConversions)
            
            // 4. 生成 Native 调用
            this.generateNativeCall(method)
        })
    }
}
```

---

## 4. Writer 模块详解

### 4.1 Writer 类层次结构

```
                         LanguageWriter (抽象基类)
                         core/src/LanguageWriters/LanguageWriter.ts
                                    │
        ┌───────────────┬───────────┼───────────┬───────────────┐
        │               │           │           │               │
        ▼               ▼           ▼           ▼               ▼
  CJLanguageWriter TsLanguageWriter JavaLangWr KotlinLangWr CppLanguageWriter
   (Cangjie 语法)   (TypeScript)    (Java)      (Kotlin)      (C++)
```

### 4.2 LanguageWriter 核心接口

```typescript
// core/src/LanguageWriters/LanguageWriter.ts

export abstract class LanguageWriter {
    protected printer: IndentedPrinter       // 缩进打印器
    protected resolver: ReferenceResolver    // 引用解析器
    public language: Language                // 目标语言
    
    // ========== 声明生成 ==========
    abstract writeClass(
        name: string,
        op: (writer: this) => void,
        extends_?: string,
        implements_?: string[]
    ): void
    
    abstract writeInterface(
        name: string,
        op: (writer: this) => void,
        extends_?: string
    ): void
    
    abstract writeEnum(
        name: string,
        op: (writer: this) => void
    ): void
    
    // ========== 成员生成 ==========
    abstract writeMethod(
        signature: MethodSignature,
        op?: (writer: this) => void,
        modifiers?: MethodModifier[]
    ): void
    
    abstract writeProperty(
        name: string,
        type: string,
        optional: boolean,
        op?: (writer: this) => void
    ): void
    
    // ========== 语句生成 ==========
    abstract makeCondition(
        condition: LanguageExpression,
        thenBranch: LanguageStatement,
        elseBranch?: LanguageStatement
    ): LanguageStatement
    
    abstract makeMethodCall(
        receiver: string,
        method: string,
        args: LanguageExpression[]
    ): LanguageExpression
    
    // ========== 输出管理 ==========
    print(line: string): void
    pushIndent(): void
    popIndent(): void
    getOutput(): string[]
}
```

### 4.3 CJLanguageWriter 实现特点

```typescript
// core/src/LanguageWriters/writers/CJLanguageWriter.ts

export class CJLanguageWriter extends LanguageWriter {
    
    // Cangjie 类定义
    writeClass(name, op, extends_, implements_) {
        // 输出: public open class ClassName <: ParentClass { ... }
        const extendsStr = extends_ ? ` <: ${extends_}` : ''
        this.print(`public open class ${name}${extendsStr} {`)
        this.pushIndent()
        op(this)
        this.popIndent()
        this.print('}')
    }
    
    // Cangjie 方法定义
    writeMethod(signature, op, modifiers) {
        // 输出: public func methodName(param: Type): ReturnType { ... }
        const params = signature.args.map((arg, i) => 
            `${signature.argName(i)}: ${this.getNodeName(arg)}`
        ).join(', ')
        const returnType = this.getNodeName(signature.returnType)
        this.print(`public func ${signature.name}(${params}): ${returnType} {`)
        this.pushIndent()
        if (op) op(this)
        this.popIndent()
        this.print('}')
    }
    
    // Cangjie 条件语句
    makeCondition(condition, thenBranch, elseBranch) {
        // 输出: if (let Some(x) <- x) { ... } else { ... }
        return new CJIfStatement(condition, thenBranch, elseBranch)
    }
    
    // Cangjie 类型名称
    getNodeName(type: IDLType): string {
        if (idl.isOptionalType(type)) {
            return `Option<${this.getNodeName(type.type)}>`
        }
        if (idl.isArrayType(type)) {
            return `ArrayList<${this.getNodeName(type.elementType)}>`
        }
        // ...
    }
}
```

### 4.4 IndentedPrinter 辅助类

```typescript
// core/src/IndentedPrinter.ts

export class IndentedPrinter {
    private output: string[] = []
    private indentLevel: number = 0
    private indentString: string = '    '  // 4 空格
    
    print(line: string): void {
        const indent = this.indentString.repeat(this.indentLevel)
        this.output.push(indent + line)
    }
    
    pushIndent(): void { this.indentLevel++ }
    popIndent(): void { this.indentLevel-- }
    
    getOutput(): string[] { return this.output }
}
```

---

## 5. Convertor 类型转换

### 5.1 Convertor 体系概览

```
                        ArgConvertor (接口)
                               │
                               ▼
                       BaseArgConvertor (抽象基类)
                               │
     ┌─────────────┬───────────┼───────────┬─────────────┐
     │             │           │           │             │
     ▼             ▼           ▼           ▼             ▼
  Primitive     Container   Struct     Union/Option  Callback
  Convertors    Convertors  Convertors  Convertors   Convertors
     │             │           │           │             │
     ├─String      ├─Array     ├─Interface ├─Union       └─Callback
     ├─Number      ├─Map       ├─Class     ├─Option      
     ├─Boolean     ├─Tuple     └─Enum                   
     └─Void        └─Buffer
```

### 5.2 类型转换示例

| IDL 类型 | TypeScript | Cangjie |
|----------|------------|---------|
| `string` | `string` | `String` |
| `boolean` | `boolean` | `Bool` |
| `number` | `number` | `Float64` |
| `int32` | `number` | `Int32` |
| `Array<T>` | `T[]` | `ArrayList<T>` |
| `T \| undefined` | `T?` | `Option<T>` |
| `A \| B` | `A \| B` | 收敛或重载 |
| `enum E` | `E` | `E` (序列化为 Int32) |

### 5.3 序列化协议

```typescript
// 序列化流程
convertorSerialize(param, value, writer) {
    // 1. 写入类型标记 (RuntimeType)
    writer.makeMethodCall('serializer', 'writeInt8', [RuntimeType.OBJECT])
    
    // 2. 写入实际数据
    switch (this.type) {
        case 'string':  writer.makeMethodCall('serializer', 'writeString', [value]); break
        case 'number':  writer.makeMethodCall('serializer', 'writeNumber', [value]); break
        case 'boolean': writer.makeMethodCall('serializer', 'writeBoolean', [value]); break
        case 'enum':    writer.makeMethodCall('serializer', 'writeInt32', [value.get()]); break
    }
}
```

---

## 6. 完整协作流程

### 6.1 时序图

```
┌─────────┐  ┌─────────┐  ┌─────────┐  ┌─────────┐  ┌─────────┐
│ Printer │  │ Visitor │  │Convertor│  │ Writer  │  │ Indented│
│         │  │         │  │         │  │         │  │ Printer │
└────┬────┘  └────┬────┘  └────┬────┘  └────┬────┘  └────┬────┘
     │            │            │            │            │
     │ [1] 创建 Writer                      │            │
     │────────────────────────────────────►│            │
     │                                      │            │
     │ [2] 创建 Visitor(Writer)             │            │
     │──────────►│                          │            │
     │            │                          │            │
     │ [3] visit(declaration)               │            │
     │──────────►│                          │            │
     │            │                          │            │
     │            │ [4] convertType(idlType) │            │
     │            │────────────►│           │            │
     │            │             │           │            │
     │            │ [5] 返回目标语言类型     │            │
     │            │◄────────────│           │            │
     │            │                          │            │
     │            │ [6] writeClass(name, callback)        │
     │            │────────────────────────►│            │
     │            │                          │            │
     │            │                          │ [7] print("class...")
     │            │                          │──────────►│
     │            │                          │            │
     │            │                          │ [8] pushIndent()
     │            │                          │──────────►│
     │            │                          │            │
     │            │ [9] 执行 callback (生成方法/属性)     │
     │            │◄───────────────────────────────────────
     │            │                          │            │
     │            │ [10] writeProperty/writeMethod        │
     │            │────────────────────────►│            │
     │            │                          │ [11] print(...)
     │            │                          │──────────►│
     │            │                          │            │
     │            │                          │ [12] popIndent()
     │            │                          │──────────►│
     │            │                          │ [13] print("}")
     │            │                          │──────────►│
     │            │                          │            │
     │ [14] getOutput()                      │            │
     │─────────────────────────────────────►│            │
     │                                       │ [15] getOutput()
     │                                       │──────────►│
     │                                       │            │
     │ [16] 返回代码字符串数组               │◄───────────│
     │◄──────────────────────────────────────│            │
```

### 6.2 代码执行示例

```typescript
// 1. Printer 入口
class CJPeersPrinter {
    print(library: PeerLibrary): PrinterResult {
        const writer = library.createLanguageWriter(Language.CJ)
        const visitor = new CJPeerFileVisitor(library, writer)
        
        for (const file of library.files) {
            visitor.visit(file)
        }
        
        return { files: visitor.getFiles() }
    }
}

// 2. Visitor 遍历
class CJPeerFileVisitor {
    visit(file: IDLFile): void {
        for (const entry of file.entries) {
            if (idl.isInterface(entry)) {
                this.visitInterface(entry)
            }
        }
    }
    
    visitInterface(decl: IDLInterface): void {
        // 3. 类型转换
        const typeMapper = new CJTypeMapper(this.library)
        
        // 4. 调用 Writer
        this.writer.writeClass(decl.name, () => {
            for (const prop of decl.properties) {
                const cjType = typeMapper.convert(prop.type)
                this.writer.writeProperty(prop.name, cjType, prop.optional)
            }
        })
    }
}

// 5. Writer 生成
class CJLanguageWriter {
    writeClass(name, op) {
        this.print(`public open class ${name} {`)
        this.pushIndent()
        op(this)  // 执行回调，生成成员
        this.popIndent()
        this.print('}')
    }
}
```

---

## 7. 语言特性处理对比

### 7.1 可选类型处理

**TypeScript**：
```typescript
// Visitor 处理
if (prop.optional) {
    writer.writeProperty(prop.name, prop.type, true)
}

// Writer 生成
writeProperty(name, type, optional) {
    this.print(`${name}${optional ? '?' : ''}: ${type};`)
}

// 输出
enabled?: boolean;
```

**Cangjie**：
```typescript
// Visitor 处理
const cjType = prop.optional ? `Option<${baseType}>` : baseType
writer.writeProperty(prop.name, cjType, false)

// Writer 生成
writeProperty(name, type, optional) {
    this.print(`${name}: ${type}`)
}

// 输出
enabled: Option<Bool>
```

### 7.2 数组类型处理

| 语言 | IDL | 转换结果 |
|------|-----|----------|
| TypeScript | `Array<string>` | `string[]` |
| Cangjie | `Array<string>` | `ArrayList<String>` |
| Java | `Array<string>` | `ArrayList<String>` |

### 7.3 联合类型处理

| 语言 | IDL | 转换结果 |
|------|-----|----------|
| TypeScript | `string \| number` | `string \| number` |
| Cangjie | `string \| number` | 生成 2 个重载方法 |

### 7.4 枚举类型处理

**TypeScript**：
```typescript
enum ButtonType {
    Normal = 0,
    Capsule = 1
}
```

**Cangjie**：
```cangjie
public enum ButtonType {
    Normal = 0
    Capsule = 1
    
    public func get(): Int32 { this.rawValue }
}
```

---

## 8. 代码生成示例

### 8.1 输入 IDL

```typescript
interface ButtonAttribute {
    type(value: ButtonType): ButtonAttribute;
    fontSize(value: number | string): ButtonAttribute;
}
```

### 8.2 TypeScript 生成

```typescript
// Visitor
this.writer.writeInterface("ButtonAttribute", () => {
    this.writer.writeMethod("type", [["value", "ButtonType"]], "ButtonAttribute")
    this.writer.writeMethod("fontSize", [["value", "number | string"]], "ButtonAttribute")
})

// 输出
interface ButtonAttribute {
    type(value: ButtonType): ButtonAttribute;
    fontSize(value: number | string): ButtonAttribute;
}
```

### 8.3 Cangjie 生成

**Component 层**：
```cangjie
public open class ArkButtonComponent <: ArkCommonMethodComponent {
    public func type_(value: Option<ButtonType>): This {
        this.getPeer().typeAttribute(value)
        return this
    }
    
    // 联合类型生成重载
    public func fontSize(value: Option<Float64>): This {
        this.getPeer().fontSizeAttribute0(value)
        return this
    }
    
    public func fontSize(value: Option<String>): This {
        this.getPeer().fontSizeAttribute1(value)
        return this
    }
}
```

**Peer 层**：
```cangjie
public open class ArkButtonPeer <: ArkCommonMethodPeer {
    public func typeAttribute(value: Option<ButtonType>): Unit {
        let thisSerializer: SerializerBase = SerializerBase.hold()
        if (let Some(value) <- value) {
            thisSerializer.writeInt8(RuntimeType.NUMBER.ordinal)
            thisSerializer.writeInt32(value.get())
        } else {
            thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
        }
        ArkUIGeneratedNativeModule._ButtonAttribute_setType(
            this.peer, thisSerializer.asArray(), thisSerializer.length()
        )
        thisSerializer.release()
    }
    
    public func fontSizeAttribute0(value: Option<Float64>): Unit {
        // selector = 0, 序列化 Float64
    }
    
    public func fontSizeAttribute1(value: Option<String>): Unit {
        // selector = 1, 序列化 String
    }
}
```

---

## 9. 扩展性设计

### 9.1 添加新语言支持

```
步骤 1: 实现 LanguageWriter
─────────────────────────────
  创建 NewLanguageWriter extends LanguageWriter
  实现 writeClass(), writeMethod(), writeProperty() 等

步骤 2: 实现 TypeNameConvertor
─────────────────────────────
  创建 NewTypeNameConvertor implements IdlNameConvertor
  实现类型名称转换逻辑

步骤 3: 实现 Visitor (可选)
─────────────────────────────
  如果需要特殊的遍历逻辑，创建新的 Visitor

步骤 4: 注册到系统
─────────────────────────────
  在 createLanguageWriter() 工厂函数中注册
```

### 9.2 添加新的 Printer

```
步骤 1: 创建 Printer 类
─────────────────────────────
  实现 print(library: PeerLibrary): PrinterResult

步骤 2: 创建对应的 Visitor
─────────────────────────────
  继承现有 Visitor 或创建新的

步骤 3: 注册到生成流程
─────────────────────────────
  在 generateArkoalaFromIdl() 中调用
```

---

## 附录

### A. 文件路径速查

| 组件 | 路径 |
|------|------|
| LanguageWriter (基类) | `core/src/LanguageWriters/LanguageWriter.ts` |
| CJLanguageWriter | `core/src/LanguageWriters/writers/CJLanguageWriter.ts` |
| ArgConvertors | `core/src/LanguageWriters/ArgConvertors.ts` |
| PeersPrinter (arkgen) | `arkgen/src/printers/PeersPrinter.ts` |
| ComponentsPrinter | `arkgen/src/printers/ComponentsPrinter.ts` |
| SerializerPrinter | `libohos/src/peer-generation/printers/SerializerPrinter.ts` |
| NativeModulePrinter | `libohos/src/peer-generation/printers/NativeModulePrinter.ts` |

### B. Printer 输出产物对照表

| Printer | 输出目录 | 文件命名 | 示例 |
|---------|---------|---------|------|
| PeersPrinter | `peers/` | `Ark{Component}Peer.cj` | `ArkButtonPeer.cj` |
| ComponentsPrinter | `components/` | `Ark{Component}.cj` | `ArkButton.cj` |
| SerializerPrinter | `commonPara/` | `Common.cj` | `Common.cj` |
| InterfacePrinter | `commonPara/` | `{Type}.cj` | `ButtonOptions.cj` |
| NativeModulePrinter | 根目录 | `ArkUINativeModule.cj` | `ArkUINativeModule.cj` |
| CallbacksPrinter | `commonPara/` | `Callbacks.cj` | `Callbacks.cj` |

### C. Writer 方法对照表

| 方法 | TypeScript 输出 | Cangjie 输出 |
|------|----------------|--------------|
| `writeClass(name, op, parent)` | `class Name extends Parent {}` | `public open class Name <: Parent {}` |
| `writeInterface(name, op)` | `interface Name {}` | `public interface Name {}` |
| `writeEnum(name, op)` | `enum Name {}` | `public enum Name {}` |
| `writeMethod(sig, op)` | `method(p: T): R {}` | `public func method(p: T): R {}` |
| `writeProperty(n, t, opt)` | `n?: t` / `n: t` | `n: Option<t>` / `n: t` |

