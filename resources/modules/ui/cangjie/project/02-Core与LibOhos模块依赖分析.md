# Core 与 LibOhos 模块依赖分析

**文档版本**: 1.0  
**最后更新**: 2025-12-04

---

## 目录

1. [模块定位](#1-模块定位)
2. [依赖关系类图](#2-依赖关系类图)
3. [详细依赖分析](#3-详细依赖分析)
4. [调用时序验证](#4-调用时序验证)
5. [使用决策指南](#5-使用决策指南)

---

## 1. 模块定位

### 1.1 三层架构总览

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              arkgen (应用层)                                 │
│  • 命令行入口                                                                │
│  • Cangjie 专用类型映射器 (CJTypeMapper)                                     │
│  • Cangjie 专用 Printer (覆盖 libohos)                                       │
│                                                                             │
│  依赖: @idlizer/core + @idlizer/libohos                                     │
└───────────────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                           libohos (业务层)                                   │
│  • IDL 生成器 (IDLVisitor)                                                  │
│  • 通用 Printer 实现                                                         │
│  • 组件/Peer 收集器                                                          │
│                                                                             │
│  依赖: @idlizer/core (58 个文件引用)                                         │
└───────────────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                             core (基础层)                                    │
│  • IDL 类型系统定义                                                          │
│  • 语言抽象 (Language 枚举)                                                  │
│  • LanguageWriter/ArgConvertor 体系                                         │
│  • Peer 数据模型                                                             │
│                                                                             │
│  依赖: 无上层依赖（纯基础设施）                                               │
└─────────────────────────────────────────────────────────────────────────────┘
```

### 1.2 职责边界对比

| 维度 | @idlizer/core | @idlizer/libohos |
|------|---------------|------------------|
| **定位** | 语言无关的编译器基础设施 | OpenHarmony/ArkUI 特定业务逻辑 |
| **知识** | 不包含 ArkUI 特定知识 | 了解组件结构、属性方法、回调约定 |
| **产物** | 类型定义、抽象接口、数据模型 | 具体的 Printer 实现、文件生成 |
| **可复用性** | 可用于任意 TS→目标语言 的场景 | 仅用于 ArkUI 生态 |
| **依赖方向** | 被 libohos/arkgen 依赖 | 依赖 core，被 arkgen 依赖 |

---

## 2. 依赖关系类图

### 2.1 核心类依赖关系

```
┌─────────────────────────────────────────────────────────────────────────────────────────┐
│                                     @idlizer/core                                        │
├─────────────────────────────────────────────────────────────────────────────────────────┤
│                                                                                         │
│  ┌─────────────────────┐     ┌─────────────────────┐     ┌─────────────────────┐       │
│  │    idl 模块         │     │  Language 枚举      │     │  PeerLibrary        │       │
│  ├─────────────────────┤     ├─────────────────────┤     ├─────────────────────┤       │
│  │ • IDLInterface      │     │ • TS                │     │ • files: IDLFile[]  │       │
│  │ • IDLMethod         │     │ • ARKTS             │     │ • language: Language│       │
│  │ • IDLEnum           │     │ • JAVA              │     │ • createLangWriter()│       │
│  │ • IDLCallback       │     │ • CangJie           │     │ • typeConvertor()   │       │
│  │ • IDLUnionType      │     │ • KOTLIN            │     └─────────┬───────────┘       │
│  │ • IDLOptionalType   │     │ • CPP               │               │                   │
│  │ • isUnionType()     │     └─────────────────────┘               │                   │
│  │ • isCallback()      │                                           │                   │
│  └─────────┬───────────┘                                           │                   │
│            │                                                       │                   │
│            │                    ┌──────────────────────────────────┘                   │
│            │                    │                                                       │
│            ▼                    ▼                                                       │
│  ┌─────────────────────────────────────────────┐     ┌─────────────────────┐           │
│  │           LanguageWriter (抽象)              │     │   ArgConvertor      │           │
│  ├─────────────────────────────────────────────┤     ├─────────────────────┤           │
│  │ • writeClass()                              │     │ • serialize()       │           │
│  │ • writeMethod()                             │     │ • deserialize()     │           │
│  │ • writeEnum()                               │     └─────────┬───────────┘           │
│  │ • makeCondition()                           │               │                       │
│  └─────────────────┬───────────────────────────┘               │                       │
│                    │                                           │                       │
│       ┌────────────┼────────────┬──────────────┐               │                       │
│       ▼            ▼            ▼              ▼               ▼                       │
│  ┌─────────┐ ┌─────────┐ ┌─────────┐ ┌─────────────┐ ┌─────────────────────┐           │
│  │CJLangWr │ │TsLangWr │ │JavaLang │ │CppLangWr    │ │ EnumConvertor       │           │
│  │         │ │         │ │Writer   │ │             │ │ ArrayConvertor      │           │
│  │ (仓颉)  │ │ (TS)    │ │ (Java)  │ │ (C++)       │ │ UnionConvertor      │           │
│  └─────────┘ └─────────┘ └─────────┘ └─────────────┘ │ OptionConvertor     │           │
│                                                       │ CallbackConvertor   │           │
│                                                       │ ... (29种)         │           │
│                                                       └─────────────────────┘           │
└─────────────────────────────────────────────────────────────────────────────────────────┘
                              ▲
                              │ import
                              │
┌─────────────────────────────┴───────────────────────────────────────────────────────────┐
│                                    @idlizer/libohos                                      │
├─────────────────────────────────────────────────────────────────────────────────────────┤
│                                                                                         │
│  ┌─────────────────────────────────────────────────────────────────────────────────┐   │
│  │                              IDLVisitor                                          │   │
│  ├─────────────────────────────────────────────────────────────────────────────────┤   │
│  │ 使用 core:                                                                       │   │
│  │  • import * as idl from '@idlizer/core/idl'                                     │   │
│  │  • import { ReferenceResolver } from '@idlizer/core'                            │   │
│  │  • import { capitalize, isDefined, ... } from '@idlizer/core'                   │   │
│  │                                                                                  │   │
│  │ 核心方法:                                                                        │   │
│  │  • visitPhase1(): idl.IDLFile                                                   │   │
│  │  • visitPhase2(siblings): idl.IDLFile                                           │   │
│  │  • visitInterface(): idl.IDLInterface                                           │   │
│  │  • visitMethod(): idl.IDLMethod                                                 │   │
│  └─────────────────────────────────────────────────────────────────────────────────┘   │
│                                                                                         │
│  ┌─────────────────────────────────────────────────────────────────────────────────┐   │
│  │                          Printer 体系 (使用 core)                                │   │
│  ├─────────────────────────────────────────────────────────────────────────────────┤   │
│  │                                                                                  │   │
│  │  ┌─────────────────┐  ┌─────────────────┐  ┌─────────────────┐                  │   │
│  │  │SerializerPrinter│  │NativeModulePr.  │  │OverloadsPrinter │                  │   │
│  │  ├─────────────────┤  ├─────────────────┤  ├─────────────────┤                  │   │
│  │  │使用:            │  │使用:            │  │使用:            │                  │   │
│  │  │• PeerLibrary    │  │• Language       │  │• LanguageWriter │                  │   │
│  │  │• Language       │  │• idl.*          │  │• PeerLibrary    │                  │   │
│  │  │• LanguageWriter │  │• LanguageWriter │  │• ArgConvertor   │                  │   │
│  │  │• idl.*          │  │                 │  │• idl.*          │                  │   │
│  │  └─────────────────┘  └─────────────────┘  └─────────────────┘                  │   │
│  │                                                                                  │   │
│  │  ┌─────────────────┐  ┌─────────────────┐  ┌─────────────────┐                  │   │
│  │  │InterfacePrinter │  │CallbacksPrinter │  │StructPrinter    │                  │   │
│  │  ├─────────────────┤  ├─────────────────┤  ├─────────────────┤                  │   │
│  │  │使用:            │  │使用:            │  │使用:            │                  │   │
│  │  │• idl.IDLInterface│  │• idl.*         │  │• idl.*          │                  │   │
│  │  │• PeerLibrary    │  │• PeerLibrary    │  │• LanguageWriter │                  │   │
│  │  └─────────────────┘  └─────────────────┘  └─────────────────┘                  │   │
│  └─────────────────────────────────────────────────────────────────────────────────┘   │
│                                                                                         │
│  ┌─────────────────────────────────────────────────────────────────────────────────┐   │
│  │                              收集器 (使用 core)                                   │   │
│  ├─────────────────────────────────────────────────────────────────────────────────┤   │
│  │ ComponentsCollector  │ PeersCollector    │ ImportsCollector                      │   │
│  │ 使用: idl.isInterface│ 使用: PeerClass   │ 使用: IDLEntry                        │   │
│  └─────────────────────────────────────────────────────────────────────────────────┘   │
│                                                                                         │
└─────────────────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 继承/实现关系图

```
                                @idlizer/core
┌─────────────────────────────────────────────────────────────────────────────┐
│                                                                             │
│   LanguageWriter (抽象基类)                                                  │
│   ├── CJLanguageWriter    ← Cangjie 语法实现                                │
│   ├── TsLanguageWriter    ← TypeScript 语法实现                             │
│   ├── JavaLanguageWriter  ← Java 语法实现                                   │
│   ├── CppLanguageWriter   ← C++ 语法实现                                    │
│   └── KotlinLanguageWriter← Kotlin 语法实现                                 │
│                                                                             │
│   ArgConvertor (接口)                                                        │
│   └── BaseArgConvertor (抽象基类)                                            │
│       ├── StringConvertor                                                   │
│       ├── NumberConvertor                                                   │
│       ├── BooleanConvertor                                                  │
│       ├── EnumConvertor                                                     │
│       ├── ArrayConvertor                                                    │
│       ├── TupleConvertor                                                    │
│       ├── UnionConvertor                                                    │
│       ├── OptionConvertor                                                   │
│       ├── CallbackConvertor                                                 │
│       ├── InterfaceConvertor                                                │
│       └── ... (29种)                                                        │
│                                                                             │
│   PeerClass (数据模型)                                                       │
│   PeerMethod (数据模型)                                                      │
│   PeerLibrary (容器)                                                        │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
                              ▲
                              │ extends / uses
                              │
                         @idlizer/libohos
┌─────────────────────────────────────────────────────────────────────────────┐
│                                                                             │
│   SerializerPrinter                                                         │
│   ├── constructor(library: PeerLibrary, language: Language)                 │
│   └── 使用 library.createLanguageWriter()                                   │
│                                                                             │
│   NativeModulePrinter                                                       │
│   ├── constructor(library: PeerLibrary, language: Language)                 │
│   └── 使用 idl.isUnionType(), idl.isCallback()                             │
│                                                                             │
│   OverloadsPrinter                                                          │
│   ├── constructor(library: PeerLibrary, writer: LanguageWriter)             │
│   └── 使用 ArgConvertor 进行序列化                                          │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 3. 详细依赖分析

### 3.1 文件级依赖统计

通过 grep 统计 import 语句，验证依赖方向：

```
core → libohos:    0 处  ✓ (core 不依赖上层)
libohos → core:  158 处  ← libohos 大量依赖 core
arkgen → core:    29 处  ← arkgen 直接依赖 core
arkgen → libohos: 13 处  ← arkgen 依赖 libohos
```

| 包 | 依赖 core 的引用数 | 依赖 libohos 的引用数 | 被依赖情况 |
|----|-------------------|---------------------|-----------|
| `core` | **0** | **0** | 被 libohos(158), arkgen(29) 依赖 |
| `libohos` | **158 处** | **0** | 被 arkgen(13) 依赖 |
| `arkgen` | **29 处** | **13 处** | 顶层应用 |

### 3.2 libohos 对 core 的具体依赖

按导入频率排序：

| 排名 | 导入模块 | 引用次数 | 用途 |
|------|---------|----------|------|
| 1 | `import * as idl from '@idlizer/core/idl'` | 7 次 | IDL 类型系统 |
| 2 | `import { Language } from '@idlizer/core'` | 4 次 | 语言枚举 |
| 3 | `import { PeerLibrary } from '@idlizer/core'` | 3 次 | Peer 库容器 |
| 4 | `import { LanguageWriter } from '@idlizer/core'` | 3 次 | 代码生成器 |
| 5 | `import { isDefined, capitalize, ... }` | 多次 | 工具函数 |

### 3.3 核心依赖场景分析

#### 场景 1：类型判断

```typescript
// libohos/src/peer-generation/printers/NativeModulePrinter.ts
import * as idl from '@idlizer/core/idl'

// 使用 core 的类型判断函数
if (idl.isUnionType(paramType)) {
    // 处理联合类型
}
if (idl.isCallback(declaration)) {
    // 处理回调类型
}
```

**依赖原因**：`idl.isUnionType()` 等类型判断函数是语言无关的，定义在 core 中便于所有语言共用。

#### 场景 2：代码生成

```typescript
// libohos/src/peer-generation/printers/SerializerPrinter.ts
import { PeerLibrary, Language, LanguageWriter, CppLanguageWriter } from '@idlizer/core'

constructor(library: PeerLibrary, language: Language) {
    // 使用 core 的 PeerLibrary 创建语言特定的 Writer
    this.writer = library.createLanguageWriter(language)
}
```

**依赖原因**：`LanguageWriter` 是代码生成的核心抽象，libohos 的 Printer 通过它生成各语言代码。

#### 场景 3：序列化

```typescript
// libohos/src/peer-generation/printers/OverloadsPrinter.ts
import { ArgConvertor } from '@idlizer/core'

// 使用 core 的 Convertor 进行序列化
const convertor = library.typeConvertor(param, type)
convertor.convertorSerialize(param, value, writer)
```

**依赖原因**：`ArgConvertor` 体系定义了统一的序列化协议，所有语言共用。

---

## 4. 调用时序验证

### 4.1 启用追踪

```bash
# 设置环境变量启用包追踪
PACKAGE_TRACE=true CJ_TYPE_TRACE=true node . \
  --api-version 99 --dts2peer \
  --input-dir ./tests/pay-subset-no-gesture \
  --output-dir ./out/trace \
  --language cangjie --generator-target arkoala
```

### 4.2 实际调用统计

基于 `pay-subset-no-gesture` 测试集（17 个 .d.ts 文件）的运行结果：

| 阶段 | 包 | 模块 | 调用次数 | 说明 |
|------|-----|------|----------|------|
| 1. 初始化 | `core` | `PeerLibrary` | 1 次 | 程序启动时创建 |
| 2. 解析 | `libohos` | `IDLVisitor.visitPhase1()` | 16 次 | 每个文件一次 |
| 3. 链接 | `libohos` | `IDLVisitor.visitPhase2()` | 16 次 | 每个文件一次 |
| 4. 类型映射 | `arkgen` | `CJTypeMapper` | 43 次 | 依赖 core.idl |
| 5. 代码生成 | `arkgen` | `PeersPrinter` | 78 次 | 依赖 core.Writer |

### 4.3 调用时序图

```
时间 ──────────────────────────────────────────────────────────────────────►

     ┌─────────────────┐
     │ core.PeerLibrary│ ← 第1步：初始化 Peer 库容器
     └────────┬────────┘
              │
              ▼
     ┌─────────────────────────────────────────────────────────┐
     │ libohos.IDLVisitor.visitPhase1()                        │ ← 第2步
     │   • button.d.ts                                         │
     │   • column.d.ts                                         │
     │   • common.d.ts                                         │
     │   • ... (共16个文件)                                     │
     │                                                          │
     │   内部调用: core.idl.createInterface(), core.idl.createMethod()
     └────────┬────────────────────────────────────────────────┘
              │
              ▼
     ┌─────────────────────────────────────────────────────────┐
     │ libohos.IDLVisitor.visitPhase2()                        │ ← 第3步
     │   解析跨文件引用 (16次)                                  │
     │                                                          │
     │   内部调用: core.ReferenceResolver                       │
     └────────┬────────────────────────────────────────────────┘
              │
              ▼
     ┌─────────────────────────────────────────────────────────┐
     │ arkgen.CJTypeMapper (43次)                              │ ← 第4步
     │                                                          │
     │   内部调用:                                               │
     │   • core.idl.isUnionType()                              │
     │   • core.idl.isOptionalType()                           │
     │   • core.idl.isCallback()                               │
     └────────┬────────────────────────────────────────────────┘
              │
              ▼
     ┌─────────────────────────────────────────────────────────┐
     │ arkgen.PeersPrinter.printPeerMethod() (78次)            │ ← 第5步
     │                                                          │
     │   内部调用:                                               │
     │   • core.PeerLibrary.createLanguageWriter()             │
     │   • core.PeerLibrary.typeConvertor()                    │
     │   • core.ArgConvertor.convertorSerialize()              │
     └─────────────────────────────────────────────────────────┘
```

### 4.4 验证日志示例

```
[core:PeerLibrary] ▶ 构造函数 | 语言: CangJie           
    ↓
[libohos:IDLVisitor] ▶ visitPhase1() 入口 | 文件: button.d.ts
[libohos:IDLVisitor] ▶ visitPhase1() 入口 | 文件: column.d.ts
... (16个文件)
    ↓
[libohos:IDLVisitor] ▶ visitPhase2() 入口 | 解析跨文件引用
... (16次)
    ↓
[arkgen:CJTypeMapper] ▶ 构造函数 | 使用 core.idl 进行类型判断
... (43次)
    ↓
[PeersPrinter:TRACE] ▶ printPeerMethod 入口
[PeersPrinter:TRACE]   方法: ButtonInterface.setButtonOptions
... (78次)
```

---

## 5. 使用决策指南

### 5.1 何时使用 core

| 场景 | 使用的 core 模块 | 示例代码 |
|------|-----------------|----------|
| 判断类型 | `@idlizer/core/idl` | `idl.isUnionType(type)` |
| 获取语言枚举 | `Language` | `Language.CangJie` |
| 创建 Peer 库 | `PeerLibrary` | `new PeerLibrary(Language.CJ, ...)` |
| 获取代码生成器 | `createLanguageWriter` | `library.createLanguageWriter()` |
| 获取类型转换器 | `typeConvertor` | `library.typeConvertor(param, type)` |
| 使用工具函数 | `util` | `capitalize()`, `isDefined()` |

### 5.2 何时使用 libohos

| 场景 | 使用的 libohos 模块 | 示例代码 |
|------|-------------------|----------|
| 解析 .d.ts 文件 | `IDLVisitor` | `visitor.visitPhase1()` |
| 生成 Peer 文件 | `PeersPrinter` | `printer.printPeer()` |
| 生成序列化器 | `SerializerPrinter` | `printer.print()` |
| 生成 FFI 声明 | `NativeModulePrinter` | `printer.printMethod()` |
| 收集组件 | `ComponentsCollector` | `collectComponents()` |
| 读取配置 | `DefaultConfiguration` | `peerGeneratorConfiguration` |

### 5.3 判断流程图

```
需要实现新功能
      │
      ▼
┌─────────────────────────────────────┐
│ 这个功能是语言无关的吗？            │
│ (不依赖特定 API/组件结构)           │
└─────────────┬───────────────────────┘
              │
    ┌─────────┴─────────┐
    │                   │
    ▼ 是                ▼ 否
┌─────────┐      ┌─────────────────────────────────────┐
│ 使用/   │      │ 这个功能是 OpenHarmony/ArkUI 特定的吗？│
│ 扩展    │      └─────────────┬───────────────────────┘
│ core    │                    │
└─────────┘          ┌─────────┴─────────┐
                     │                   │
                     ▼ 是                ▼ 否
              ┌─────────────┐      ┌─────────┐
              │ 使用/扩展   │      │ 使用/   │
              │ libohos     │      │ 扩展    │
              └─────────────┘      │ arkgen  │
                                   └─────────┘
```

### 5.4 典型错误用法

| 错误做法 | 正确做法 | 原因 |
|-----------|-----------|------|
| 在 core 中判断 `ButtonAttribute` | 在 libohos 中判断 | core 不应包含 ArkUI 知识 |
| 在 libohos 中定义新 Convertor | 在 core 中定义 | Convertor 是语言无关的 |
| 在 arkgen 中实现通用 IDL 解析 | 在 libohos 中实现 | IDL 解析应可复用 |
| 直接 `new CJLanguageWriter()` | 使用 `library.createLanguageWriter()` | 工厂方法保证一致性 |

---

## 附录：依赖关系验证命令

### A.1 验证依赖方向

```bash
# 验证 core 不依赖 libohos（应为 0）
grep -r "from.*@idlizer/libohos" core/src | wc -l
# 结果: 0 ✓

# 统计 libohos 对 core 的依赖
grep -r "from.*@idlizer/core" libohos/src | wc -l
# 结果: 158 处

# 统计 arkgen 的依赖
grep -r "from.*@idlizer/core" arkgen/src | wc -l    # 结果: 29 处
grep -r "from.*@idlizer/libohos" arkgen/src | wc -l # 结果: 13 处
```

### A.2 查看具体导入模块

```bash
# 查看 libohos 导入了 core 的哪些模块
grep -h "import.*from.*@idlizer/core" libohos/src/**/*.ts | \
  sed 's/import/\nimport/g' | grep "import" | sort | uniq -c | sort -rn | head -20
```

### A.3 启用包追踪日志

```bash
# 设置环境变量并运行
PACKAGE_TRACE=true CJ_TYPE_TRACE=true node . \
  --api-version 99 --dts2peer \
  --input-dir ./tests/pay-subset-no-gesture \
  --output-dir ./out/trace \
  --language cangjie --generator-target arkoala 2>&1 | \
  grep -E "\[core:|libohos:|arkgen:" | head -50
```

