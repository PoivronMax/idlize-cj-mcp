# IDLize 工程架构与 Cangjie 生成流程详解

**文档版本**: 1.1  
**最后更新**: 2025-12-04

> **本文档定位**：工程架构分析的总述文档，回答"代码是如何生成的"这一核心问题。
> - 如需了解"生成什么样的代码"，请参阅外层 `语法转换规则说明/` 目录下的业务规则文档
> - 如需深入特定主题，请参阅本目录下的专题文档（02-05）

---

## 目录

**第一部分：架构概览**
1. [项目定位与核心目标](#1-项目定位与核心目标)
2. [核心模块职责与内部结构](#2-核心模块职责与内部结构)
3. [端到端生成流程详解](#3-端到端生成流程详解)
4. [函数调用时序图](#4-函数调用时序图)

**第二部分：类型转换体系概述**
5. [类型转换体系概述](#5-类型转换体系概述)

**第三部分：调试与参考**
6. [调试技巧与常见问题](#6-调试技巧与常见问题)
7. [关键设计决策](#7-关键设计决策)

**附录**
- [A. 模块间数据流图](#a-模块间数据流图)
- [B. 关键文件路径速查](#b-关键文件路径速查)
- [C. 日志验证结果](#c-日志验证结果)

---

## 1. 项目定位与核心目标

### 1.1 项目定位

IDLize 是 ArkTS 生态到 Cangjie 生态的自动化桥梁，负责将 OpenHarmony 的 TypeScript 定义文件（`.d.ts`）自动转换为仓颉语言（Cangjie）代码。

### 1.2 核心目标

| 目标 | 说明 |
|------|------|
| **零手动** | 实现 UI 组件接口的 100% 自动化生成 |
| **全覆盖** | 覆盖 HarmonyOS 庞大的 API 集合 |
| **高性能** | 基于序列化的跨语言调用，兼顾性能与解耦 |
| **双语一致** | 生成的 Cangjie API 与 ArkTS 保持语义一致 |

### 1.3 当前产物规模

- **测试集**: `pay-subset-no-gesture`（17 个 .d.ts 文件）
- **生成规模**: 356 个 .cj 文件 / 71,249 行代码
- **覆盖率**: 高频语法特性 97.1%

---

## 2. 核心模块职责与内部结构

### 2.1 模块划分概览

IDLize 采用三层分层架构，从通用到特定逐级细化：

```
┌─────────────────────────────────────────────────────────────────────────┐
│                              arkgen (应用层)                             │
│  • 命令行入口 (App Entry)                                               │
│  • Cangjie 类型映射 (CJTypeMapper)                                      │
│  • Cangjie 代码生成 (CJ Printers)                                       │
└─────────────────────────────────────────────────────────────────────────┘
                                    │ 依赖
                                    ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                           libohos (业务层)                               │
│  • IDL 生成器 (TS → IDL)                                                │
│  • 通用 Peer 生成框架                                                    │
│  • 组件元数据提取                                                        │
│  • C++ Bridge 代码生成                                                   │
└─────────────────────────────────────────────────────────────────────────┘
                                    │ 依赖
                                    ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                             core (基础层)                                │
│  • IDL 类型系统定义 (The "IR")                                          │
│  • 抽象打印器 (LanguageWriter)                                          │
│  • 基础工具库 (配置、日志、解析)                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Core 与 LibOhos 的本质区别

> 详细内容参见 **[02-Core与LibOhos模块依赖分析.md](./02-Core与LibOhos模块依赖分析.md)**

#### 2.2.1 职责边界对比

| 维度 | @idlizer/core | @idlizer/libohos |
|------|---------------|------------------|
| **定位** | 语言无关的编译器基础设施 | OpenHarmony/ArkUI 特定业务逻辑 |
| **知识** | 不包含 ArkUI 特定知识 | 了解组件结构、属性方法、回调约定 |
| **产物** | 类型定义、抽象接口、数据模型 | 具体的 Printer 实现、文件生成 |
| **可复用性** | 可用于任意 TS→目标语言 的场景 | 仅用于 ArkUI 生态 |

这种划分的核心原则是：core 作为编译器基础设施，不应该包含任何领域特定的知识。

#### 2.2.2 Core 包核心导出

```
@idlizer/core 导出内容
├── 【IDL 类型系统】← 定义类型时使用
│   └── idl.ts: IDLInterface, IDLMethod, IDLEnum, IDLUnionType, isUnionType()...
│
├── 【语言抽象层】← 需要判断目标语言时使用
│   └── Language.ts: Language.CJ, Language.TS, Language.JAVA...
│
├── 【LanguageWriter 体系】← 生成代码时使用
│   ├── LanguageWriter.ts: 抽象基类
│   ├── CJLanguageWriter.ts: Cangjie 语法实现
│   ├── TsLanguageWriter.ts: TypeScript 语法实现
│   └── JavaLanguageWriter.ts: Java 语法实现
│
├── 【ArgConvertor 体系】← 序列化/反序列化时使用
│   ├── ArgConvertors.ts: 29种 Convertor 定义
│   └── convertors/*.ts: 各语言的类型名转换器
│
├── 【Peer 数据模型】← 构建 Peer 对象时使用
│   ├── PeerLibrary.ts: Peer 库容器
│   ├── PeerClass.ts: 单个 Peer 类描述
│   ├── PeerMethod.ts: Peer 方法描述
│   └── PeerFile.ts: Peer 文件描述
│
└── 【工具函数】← 通用辅助功能
    ├── util.ts: throwException, capitalize, isDefined...
    ├── config.ts: generatorConfiguration
    └── unions.ts: UnionRuntimeTypeChecker
```

**使用示例**：

```typescript
// 使用 core：判断类型、生成语言无关的代码结构
import * as idl from '@idlizer/core/idl'
import { Language, LanguageWriter, PeerLibrary } from '@idlizer/core'

if (idl.isUnionType(type)) { ... }           // 类型判断
const writer = new CJLanguageWriter(...)     // 代码生成
const library = new PeerLibrary(Language.CJ) // Peer 管理
```

#### 2.2.3 LibOhos 包核心导出

```
@idlizer/libohos 导出内容
├── 【IDL 生成器】← 解析 .d.ts 时使用
│   └── IDLVisitor.ts: TS AST → IDL 中间表示
│
├── 【Printer 体系】← 生成具体文件时使用
│   ├── PeersPrinter.ts: 生成 ArkXxxPeer.cj
│   ├── SerializerPrinter.ts: 生成 Xxx_serializer
│   ├── NativeModulePrinter.ts: 生成 FFI 声明
│   ├── InterfacePrinter.ts: 生成接口/类定义
│   ├── CallbacksPrinter.ts: 生成回调类型别名
│   ├── BridgeCcPrinter.ts: 生成 C++ Bridge
│   └── HeaderPrinter.ts: 生成 .h 头文件
│
├── 【收集器】← 分析组件结构时使用
│   ├── ComponentsCollector.ts: 识别 UI 组件
│   ├── PeersCollector.ts: 收集需生成的 Peer
│   └── ImportsCollector.ts: 收集 import 依赖
│
├── 【配置】← 自定义生成行为时使用
│   └── DefaultConfiguration.ts: 默认配置项
│
└── 【文件生成器】← 调度输出时使用
    ├── FileGenerators.ts: 文件生成调度
    └── LayoutManager.ts: 输出路径管理
```

**使用示例**：

```typescript
// 使用 libohos：解析 .d.ts、生成具体文件
import { IDLVisitor, SerializerPrinter, peerGeneratorConfiguration } from '@idlizer/libohos'

const visitor = new IDLVisitor(program, typeChecker)  // 解析 TS
visitor.visitPhase1()                                   // 第一轮遍历
const printer = new SerializerPrinter(library, lang)   // 生成序列化器
```

#### 2.2.4 两包协作关系图

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              arkgen (应用层)                                 │
│                                                                             │
│  使用 libohos:                      使用 core:                              │
│  • IDLVisitor 解析 .d.ts           • Language.CJ 指定目标语言              │
│  • SerializerPrinter 生成序列化器   • CJLanguageWriter 生成 CJ 代码         │
│  • NativeModulePrinter 生成 FFI    • PeerLibrary 管理 Peer 数据            │
│  • peerGeneratorConfiguration      • ArgConvertor 处理序列化               │
└───────────────────────────────────────┬─────────────────────────────────────┘
                                        │
                                        ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                           libohos (业务层)                                   │
│                                                                             │
│  【输入】接收 core 提供的:          【输出】提供给 arkgen:                   │
│  • IDLType 类型判断函数             • IDLVisitor 解析 TS                    │
│  • LanguageWriter 生成代码          • 各种 Printer 生成文件                 │
│  • PeerLibrary 数据模型             • Collector 收集组件信息                │
│  • ArgConvertor 序列化逻辑          • 配置系统                              │
└───────────────────────────────────────┬─────────────────────────────────────┘
                                        │
                                        ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                             core (基础层)                                    │
│                                                                             │
│  【纯定义】不依赖任何上层:                                                   │
│  • IDL 类型系统定义 (What is a type?)                                       │
│  • 语言枚举 (What languages exist?)                                         │
│  • Writer/Convertor 接口 (How to write/convert?)                            │
│  • Peer 数据模型 (What is a Peer?)                                          │
└─────────────────────────────────────────────────────────────────────────────┘
```

#### 2.2.5 使用决策速查表

| 需求场景 | 使用包 | 具体模块 |
|----------|--------|----------|
| 判断类型是否为 UnionType | `core` | `idl.isUnionType()` |
| 获取目标语言枚举 | `core` | `Language.CJ` |
| 生成 Cangjie 语法代码 | `core` | `CJLanguageWriter` |
| 序列化参数值 | `core` | `ArgConvertor.convertorSerialize()` |
| 创建 Peer 库容器 | `core` | `new PeerLibrary()` |
| 解析 .d.ts 文件 | `libohos` | `IDLVisitor` |
| 生成 Peer 类文件 | `libohos` | `PeersPrinter` |
| 生成序列化器代码 | `libohos` | `SerializerPrinter` |
| 生成 FFI 声明 | `libohos` | `NativeModulePrinter` |
| 收集组件列表 | `libohos` | `ComponentsCollector` |
| 读取生成器配置 | `libohos` | `peerGeneratorConfiguration` |

#### 2.2.6 日志验证：包调用时序

通过设置环境变量 `PACKAGE_TRACE=true` 可以追踪各包的调用情况。

**启用命令**：
```bash
PACKAGE_TRACE=true node . --api-version 99 --dts2peer \
  --input-dir ./tests/pay-subset-no-gesture \
  --output-dir ./out/package-trace-test \
  --language cangjie --generator-target arkoala
```

**调用统计结果**（基于 pay-subset-no-gesture 测试集）：

| 包 | 模块 | 调用次数 | 说明 |
|----|------|----------|------|
| `core` | `PeerLibrary` | 1 次 | 程序启动时初始化一次 |
| `libohos` | `IDLVisitor.visitPhase1()` | 16 次 | 每个 .d.ts 文件调用一次 |
| `libohos` | `IDLVisitor.visitPhase2()` | 16 次 | 每个 .d.ts 文件调用一次 |
| `arkgen` | `CJTypeMapper` | 43 次 | 类型映射阶段调用 |
| `arkgen` | `PeersPrinter.printPeerMethod()` | 78 次 | Peer 方法生成 |

**调用时序**：

```
[core:PeerLibrary] ▶ 构造函数 | 语言: CangJie           ← 第1步：初始化 Peer 库
    │
    ▼
[libohos:IDLVisitor] ▶ visitPhase1() | button.d.ts      ← 第2步：解析各 .d.ts
[libohos:IDLVisitor] ▶ visitPhase1() | column.d.ts
[libohos:IDLVisitor] ▶ visitPhase1() | common.d.ts
... (共16个文件)
    │
    ▼
[libohos:IDLVisitor] ▶ visitPhase2() | 解析跨文件引用    ← 第3步：解析引用
... (16次)
    │
    ▼
[arkgen:CJTypeMapper] ▶ 构造函数 | 使用 core.idl        ← 第4步：类型映射
... (43次)
    │
    ▼
[PeersPrinter:TRACE] ▶ printPeerMethod 入口             ← 第5步：生成 Peer 方法
[PeersPrinter:TRACE]   方法: ButtonInterface.setButtonOptions
... (78次)
```

**验证结论**：
- `core.PeerLibrary` 在最开始调用，作为整个生成流程的数据容器
- `libohos.IDLVisitor` 负责解析所有 `.d.ts` 文件，将 TS AST 转换为 IDL
- `arkgen.CJTypeMapper` 在代码生成阶段被调用，内部依赖 `core.idl` 的类型判断函数
- `arkgen.PeersPrinter` 负责生成 Peer 类方法，覆盖 libohos 的同名 Printer

---

### 2.3 @idlizer/core 模块详解

**位置**: `core/src/`

#### 2.3.1 IDL 类型系统 (`idl.ts`)

定义了整个工具链使用的中间表示（IR）：

| 类型 | 说明 | 对应 TS 概念 |
|------|------|-------------|
| `IDLInterface` | 接口/类定义 | `interface` / `class` |
| `IDLMethod` | 方法定义 | 方法签名 |
| `IDLProperty` | 属性定义 | 成员属性 |
| `IDLEnum` | 枚举定义 | `enum` |
| `IDLCallback` | 回调函数类型 | `type Fn = () => void` |
| `IDLTypedef` | 类型别名 | `type Alias = ...` |
| `IDLUnionType` | 联合类型 | `A \| B` |
| `IDLOptionalType` | 可选类型 | `T?` / `T \| undefined` |
| `IDLReferenceType` | 类型引用 | 类型名称引用 |

#### 2.3.2 语言抽象层 (`Language.ts`)

```typescript
Language.TS      // TypeScript
Language.ARKTS   // ArkTS
Language.JAVA    // Java
Language.CJ      // Cangjie (仓颉)
Language.KOTLIN  // Kotlin
Language.CPP     // C++
```

#### 2.3.3 LanguageWriter 体系 (`LanguageWriters/`)

将"生成代码"这一动作与具体语言语法解耦。

| 文件 | 职责 |
|------|------|
| `LanguageWriter.ts` | 抽象基类：定义 `writeClass()`、`writeMethod()`、`makeAssign()` 等通用接口 |
| `writers/CJLanguageWriter.ts` | Cangjie 实现：`<:`继承、`func`方法、`match`表达式等 |
| `writers/TsLanguageWriter.ts` | TypeScript 实现 |
| `writers/JavaLanguageWriter.ts` | Java 实现 |
| `ArgConvertors.ts` | 参数序列化转换器 |
| `nameConvertor.ts` | 类型名称转换器 |

#### 2.3.4 Peer 生成基础框架 (`peer-generation/`)

定义 Peer 层的数据模型：

| 文件 | 定义内容 |
|------|----------|
| `PeerLibrary.ts` | Peer 库的容器，存储所有待生成的 Peer 类 |
| `PeerClass.ts` | 单个 Peer 类的描述模型 |
| `PeerMethod.ts` | Peer 方法的描述模型 |
| `PeerFile.ts` | Peer 文件的描述模型 |
| `LayoutManager.ts` | 输出文件路径管理 |

#### 2.3.5 联合类型处理 (`union/UnionTypeProcessor.ts`)

统一的联合类型处理逻辑：识别收敛模式、生成重载建议。

---

### 2.4 @idlizer/libohos 模块详解

**位置**: `libohos/src/`

#### 2.4.1 IDL 生成器 (`IDLVisitor.ts`)

将 TypeScript AST 转换为 IDL 中间表示。

| 方法 | 功能 |
|------|------|
| `visitPhase1()` | 第一轮遍历：收集类型声明、处理 `declare` 语句 |
| `visitPhase2()` | 第二轮遍历：解析类型引用、处理跨文件依赖 |
| `visitInterface()` | 处理 `interface` 和 `class` 声明 |
| `visitMethod()` | 处理方法签名，包括参数和返回类型 |
| `visitTypeAlias()` | 处理 `type` 类型别名 |
| `visitEnum()` | 处理 `enum` 枚举定义 |

#### 2.4.2 配置与默认值 (`DefaultConfiguration.ts`)

- 定义生成器的默认配置项
- Linter 规则配置
- 特殊类型处理规则

#### 2.4.3 Printer 体系 (`peer-generation/printers/`)

| Printer | 输出内容 | 说明 |
|---------|----------|------|
| `PeersPrinter.ts` | `ArkXxxPeer.cj` | Peer 类生成（通用框架，被 arkgen 覆盖） |
| `SerializerPrinter.ts` | `Xxx_serializer` | 类型的序列化/反序列化方法 |
| `NativeModulePrinter.ts` | FFI 声明 | `@FFI` 方法签名 |
| `InterfacePrinter.ts` | 接口/类定义 | 公共类型的类定义 |
| `CallbacksPrinter.ts` | 回调类型 | `typealias` 生成 |
| `StructPrinter.ts` | 结构体 | 数据类生成 |
| `BridgeCcPrinter.ts` | C++ Bridge | 生成 `bridge_generated.cc` |
| `HeaderPrinter.ts` | C++ Header | 生成 `.h` 头文件 |
| `MaterializedPrinter.ts` | 物化类 | Builder 等辅助类 |
| `OverloadsPrinter.ts` | 重载处理 | 处理方法重载的公共逻辑 |

#### 2.4.4 辅助收集器

| 文件 | 职责 |
|------|------|
| `ComponentsCollector.ts` | 收集组件定义（识别哪些是 UI 组件） |
| `PeersCollector.ts` | 收集需要生成 Peer 的类 |
| `ImportsCollector.ts` | 收集 import 依赖 |
| `DeclarationTargetCollector.ts` | 收集声明目标 |

---

### 2.5 arkgen 模块详解

**位置**: `arkgen/src/`

#### 2.5.1 入口与流程控制 (`app.ts`)

- 解析命令行参数（`--language cangjie`）
- 初始化 `ArkoalaPeerLibrary`
- 调度 `generate()` 函数
- 触发各 Printer 执行

#### 2.5.2 Cangjie 类型映射 (`declaration/`)

| 文件 | 职责 |
|------|------|
| `CJTypeMapper.ts` | 核心：TS 类型 → CJ 类型映射 |
| `CJCallbackTypeManager.ts` | 回调类型注册与去重 |

**CJTypeMapper 核心功能**：
- 基本类型映射（`string`→`String`）
- 精确数值映射（`number`→`Int32`/`Int64`/`Float64`）
- 联合类型收敛（`A|B`→语义类型或重载）
- 可选类型处理（`T?`→`Option<T>`）

#### 2.5.3 Cangjie 代码生成器 (`printers/`)

| Printer | 输出内容 | 覆盖关系 |
|---------|----------|----------|
| `PeersPrinter.ts` | `ArkXxxPeer.cj` | 覆盖 libohos 的同名 Printer |
| `ComponentsPrinter.ts` | `ArkXxxComponent.cj` | Cangjie 专用 |
| `ModifierPrinter.ts` | Modifier 类 | C++ Modifier 相关 |

---

## 3. 端到端生成流程详解

### 3.1 宏观数据流

```
.d.ts (TypeScript 定义)
   ↓ [解析 - TypeScript Compiler API]
TypeScript AST
   ↓ [转换 - IDLVisitor]
IDL 中间表示 (Interface/Enum/Callback)
   ↓ [映射 - CJTypeMapper]
Cangjie 类型系统 (String/Float64/Option<T>)
   ↓ [生成 - Printers]
Cangjie 源代码 (.cj 文件)
```

### 3.2 阶段详解

#### 阶段 0：命令行启动

```bash
cd arkgen
npm run compile
node . --api-version 99 --dts2peer \
  --input-dir ./tests/pay-subset-no-gesture \
  --output-dir ./out/cangjie/generated \
  --language cangjie --generator-target all
```

**入口文件**：`arkgen/src/main.ts` → `arkgen/src/app.ts`

---

#### 阶段 1：TypeScript 解析

**执行位置**：`core/src/idlize.ts` 中的 `generate()` 函数

| 步骤 | 动作 | 输入 | 输出 |
|------|------|------|------|
| 1.1 | 扫描输入目录 | `--input-dir` 路径 | `.d.ts` 文件列表 |
| 1.2 | 创建 TS Program | `.d.ts` 文件列表 | `ts.Program` |
| 1.3 | 获取 TypeChecker | `ts.Program` | `ts.TypeChecker` |

---

#### 阶段 2：IDL 中间表示生成

**执行位置**：`libohos/src/IDLVisitor.ts`

| 步骤 | 动作 | 涉及方法 | 输出 |
|------|------|----------|------|
| 2.1 | 创建 IDLVisitor | `new IDLVisitor()` | Visitor 实例 |
| 2.2 | 第一轮遍历 | `visitPhase1()` | 初步的 `IDLFile` |
| 2.3 | 处理接口声明 | `visitInterface()` | `IDLInterface` 列表 |
| 2.4 | 处理方法 | `visitMethod()` | `IDLMethod` 列表 |
| 2.5 | 处理枚举 | `visitEnum()` | `IDLEnum` 列表 |
| 2.6 | 处理类型别名 | `visitTypeAlias()` | `IDLTypedef` 列表 |
| 2.7 | 第二轮遍历 | `visitPhase2()` | 完整的 `IDLFile` |
| 2.8 | 建立父子关系 | `linkParentBack()` | 关联后的 IDL 树 |

---

#### 阶段 3：Peer 处理与收集

**执行位置**：`libohos/src/peer-generation/idl/IdlPeerProcessor.ts`

| 步骤 | 动作 | 说明 |
|------|------|------|
| 3.1 | 识别组件 | 从 IDL 中识别哪些是 UI 组件 |
| 3.2 | 创建 PeerClass | 为每个组件创建 Peer 模型 |
| 3.3 | 收集方法 | 提取属性设置方法、事件回调方法 |
| 3.4 | 处理继承 | 建立 Peer 类的继承关系 |

---

#### 阶段 4：Cangjie 类型映射

**执行位置**：`arkgen/src/declaration/CJTypeMapper.ts`

| 步骤 | 动作 | 示例 |
|------|------|------|
| 4.1 | 基本类型映射 | `string` → `String` |
| 4.2 | 精确数值映射 | `number` → `Float64`（或根据标注精确化） |
| 4.3 | 联合类型分析 | 识别 `Color \| number \| string` |
| 4.4 | 语义收敛判断 | 判断能否收敛为 `ResourceColor` |
| 4.5 | 重载标记 | 无法收敛时标记需要重载 |
| 4.6 | Option 包装 | `T?` → `Option<T>` |

---

#### 阶段 5：代码生成

**执行位置**：`arkgen/src/printers/*.ts`

##### 5.1 Peer 层生成

| 步骤 | 涉及类/方法 | 输出代码 |
|------|-------------|----------|
| 5.1.1 | `CJPeerFileVisitor.printPeer()` | `public open class ArkButtonPeer` |
| 5.1.2 | `printPeerConstructor()` | `init(peerPtr, id, name)` |
| 5.1.3 | `printCreateMethod()` | `public static func create()` |
| 5.1.4 | `printPeerMethod()` | `public func typeAttribute(value)` |
| 5.1.5 | 序列化代码注入 | `SerializerBase.hold()` / `writeXxx()` |
| 5.1.6 | Native 调用 | `ArkUIGeneratedNativeModule._ButtonAttribute_setType()` |

##### 5.2 Component 层生成

| 步骤 | 涉及类/方法 | 输出代码 |
|------|-------------|----------|
| 5.2.1 | `printComponent()` | `public open class ArkButtonComponent` |
| 5.2.2 | `printMethod()` | `public func type_(value): This` |
| 5.2.3 | 链式调用 | `this.getPeer().typeAttribute(value); return this` |
| 5.2.4 | `@Memo` 函数 | `@Memo public func ArkButton(...)` |

##### 5.3 CommonPara 层生成

| 步骤 | Printer | 输出内容 |
|------|---------|----------|
| 5.3.1 | `InterfacePrinter` | `ButtonOptions` 类定义 |
| 5.3.2 | `SerializerPrinter` | `ButtonOptions_serializer` 类 |
| 5.3.3 | `CJEnumWithGetter` | 枚举定义 + `get()`/`parse()` 方法 |

---

#### 阶段 6：文件输出

**执行位置**：`LayoutManager` + 文件系统写入

| 输出目录 | 内容 |
|----------|------|
| `components/` | `ArkButton.cj`, `ArkText.cj`, ... |
| `peers/` | `ArkButtonPeer.cj`, `ArkTextPeer.cj`, ... |
| `commonPara/` | `Common.cj`, `ButtonOptions.cj`, ... |
| `ArkUINativeModule.cj` | FFI 声明 |

---

## 4. 函数调用时序图

### 4.1 完整调用链时序图

```
┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────────┐  ┌──────────────┐
│ Terminal │  │ main.ts  │  │  app.ts  │  │   libohos    │  │   Printers   │
│  (npm)   │  │ (arkgen) │  │ (arkgen) │  │   (core)     │  │   (输出层)   │
└────┬─────┘  └────┬─────┘  └────┬─────┘  └──────┬───────┘  └──────┬───────┘
     │             │             │               │                  │
     │ npm run compile && node . --dts2peer ...  │                  │
     │─────────────>             │               │                  │
     │             │             │               │                  │
     │             │ arkgen(argv)│               │                  │
     │             │─────────────>               │                  │
     │             │             │               │                  │
     │             │             │ createCommand().parse()          │
     │             │             │───────────────│                  │
     │             │             │               │                  │
     │             │             │ new ArkoalaPeerLibrary(lang=CJ)  │
     │             │             │───────────────│                  │
     │             │             │               │                  │
     │             │             │ generate(baseDirs, inputFiles)   │
     │             │             │───────────────>                  │
     │             │             │               │                  │
     │             │             │               │ [对每个.d.ts文件] │
     │             │             │               │                  │
     │             │             │               │ ts.createProgram()
     │             │             │               │ (TS Compiler API)│
     │             │             │               │                  │
     │             │             │               │ new IDLVisitor() │
     │             │             │               │                  │
     │             │             │               │ visitor.visitPhase1()
     │             │             │               │   ├─ visitInterface()
     │             │             │               │   ├─ visitMethod()
     │             │             │               │   ├─ visitEnum()
     │             │             │               │   └─ visitTypeAlias()
     │             │             │               │                  │
     │             │             │               │ visitor.visitPhase2()
     │             │             │               │   └─ 解析跨文件引用
     │             │             │               │                  │
     │             │             │               │ linkParentBack() │
     │             │             │               │                  │
     │             │             │               │ idlLibrary.files.push()
     │             │             │               │                  │
     │             │             │               │ [文件处理完毕]    │
     │             │             │               │                  │
     │             │             │               │ fillSyntheticDeclarations()
     │             │             │               │                  │
     │             │             │               │ IdlPeerProcessor.process()
     │             │             │               │   ├─ 识别组件
     │             │             │               │   ├─ 创建PeerClass
     │             │             │               │   └─ 收集PeerMethod
     │             │             │               │                  │
     │             │             │ <───────────────────────────────────
     │             │             │   idlLibrary (填充完毕)          │
     │             │             │               │                  │
     │             │             │ generateTarget()                 │
     │             │             │ generateArkoalaFromIdl()         │
     │             │             │───────────────>                  │
     │             │             │               │                  │
     │             │             │               │ createPeersPrinter()
     │             │             │               │──────────────────>
     │             │             │               │ CJPeerFileVisitor.printFile()
     │             │             │               │   ├─ printImports()
     │             │             │               │   ├─ printPeer()
     │             │             │               │   │   ├─ printPeerConstructor()
     │             │             │               │   │   ├─ printCreateMethod()
     │             │             │               │   │   └─ printPeerMethod()
     │             │             │               │   │       ├─ CJTypeMapper.convert()
     │             │             │               │   │       └─ 序列化代码注入
     │             │             │               │   └─ → ArkButtonPeer.cj
     │             │             │               │                  │
     │             │             │               │ createComponentsPrinter()
     │             │             │               │ CJInterfacesVisitor.printFile()
     │             │             │               │   ├─ printComponent()
     │             │             │               │   ├─ printMemoFunction()
     │             │             │               │   └─ → ArkButton.cj
     │             │             │               │                  │
     │             │             │               │ createSerializerPrinter()
     │             │             │               │ SerializerPrinter.print()
     │             │             │               │   └─ → Common.cj
     │             │             │               │                  │
     │             │             │               │ createNativeModulePrinter()
     │             │             │               │ NativeModulePrinter.print()
     │             │             │               │   └─ → ArkUINativeModule.cj
     │             │             │               │                  │
     │             │             │ <──────────────────────────────────────────
     │             │             │   所有文件生成完毕               │
     │             │ <───────────│               │                  │
     │ <───────────│   退出      │               │                  │
```

### 4.2 关键函数调用链速查表

| 阶段 | 入口函数 | 所在文件 | 核心动作 |
|------|----------|----------|----------|
| **启动** | `arkgen(argv)` | `arkgen/src/app.ts` | 解析命令行参数 |
| **初始化** | `new ArkoalaPeerLibrary()` | `arkgen/src/ArkoalaPeerLibrary.ts` | 创建目标语言库容器 |
| **解析** | `generate()` | `core/src/idlize.ts` | 启动整体生成流程 |
| **AST解析** | `ts.createProgram()` | TypeScript Compiler API | 解析.d.ts为AST |
| **IDL生成** | `IDLVisitor.visitPhase1/2()` | `libohos/src/IDLVisitor.ts` | TS AST → IDL IR |
| **Peer处理** | `IdlPeerProcessor.process()` | `libohos/.../IdlPeerProcessor.ts` | 收集组件与方法 |
| **目标生成** | `generateArkoalaFromIdl()` | `arkgen/src/arkoala.ts` | 调度各Printer |
| **Peer输出** | `CJPeerFileVisitor.printFile()` | `arkgen/src/printers/PeersPrinter.ts` | 生成Peer类代码 |
| **类型映射** | `CJTypeMapper.convertParameterType()` | `arkgen/src/.../CJTypeMapper.ts` | TS类型→CJ类型 |
| **组件输出** | `CJInterfacesVisitor.printFile()` | `arkgen/src/printers/ComponentsPrinter.ts` | 生成Component代码 |
| **序列化** | `SerializerPrinter.print()` | `libohos/.../SerializerPrinter.ts` | 生成序列化器 |
| **FFI声明** | `NativeModulePrinter.print()` | `libohos/.../NativeModulePrinter.ts` | 生成Native声明 |

### 4.3 简化版调用链

```
npm run generate:cj
    │
    ▼
arkgen/src/main.ts
    │ require('./app').arkgen(process.argv)
    ▼
arkgen/src/app.ts :: arkgen()
    │
    ├─► createCommand().parse()          // 解析 --language cangjie
    │
    ├─► new ArkoalaPeerLibrary(Language.CJ)
    │
    ├─► generate()                        // core/src/idlize.ts
    │       │
    │       ├─► [foreach .d.ts]
    │       │       ├─► ts.createProgram()
    │       │       ├─► new IDLVisitor()
    │       │       ├─► visitor.visitPhase1()
    │       │       ├─► visitor.visitPhase2()
    │       │       └─► idlLibrary.files.push()
    │       │
    │       ├─► fillSyntheticDeclarations()
    │       ├─► IdlPeerProcessor.process()
    │       └─► onEnd() 回调
    │
    └─► generateArkoalaFromIdl()          // arkgen/src/arkoala.ts
            │
            ├─► PeersPrinter()            → peers/*.cj
            ├─► ComponentsPrinter()       → components/*.cj
            ├─► SerializerPrinter()       → commonPara/*.cj
            └─► NativeModulePrinter()     → ArkUINativeModule.cj
```

---

## 5. 类型转换体系概述

> 详细内容参见：
> - **[04-Convertor类型转换体系详解](./04-Convertor类型转换体系详解.md)**：Convertor 双体系架构、29种 Convertor 详解、序列化协议
> - **[05-联合类型与三层处理机制](./05-联合类型与三层处理机制.md)**：联合类型在 Component/Peer/Native 三层的处理差异

### 5.1 Convertor 双体系架构

IDLize 有两套 Convertor 体系，分工明确：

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

### 5.2 29 种 Convertor 速查表

| 分类 | Convertor | 处理的类型 | 序列化方法 |
|------|-----------|-----------|-----------|
| **基本类型** | `BooleanConvertor` | `boolean` | `writeBoolean()` |
| | `StringConvertor` | `string` | `writeString()` |
| | `NumberConvertor` | `number` | `writeNumber()` |
| | `NumericConvertor` | `int32/int64/float32/float64` | `writeInt32()/...` |
| | `VoidConvertor` | `void` | 空操作 |
| **容器类型** | `ArrayConvertor` | `Array<T>` | 长度 + 元素 |
| | `MapConvertor` | `Record<K,V>` | 大小 + 键值对 |
| | `TupleConvertor` | `[T1, T2]` | 按索引序列化 |
| **结构类型** | `EnumConvertor` | `enum` | `writeInt32()` (序号) |
| | `InterfaceConvertor` | `interface` | 遍历属性 |
| **联合/可选** | `UnionConvertor` | `A \| B \| C` | selector + 分支 |
| | `OptionConvertor` | `T \| undefined` | RuntimeType 标记 |
| **回调** | `CallbackConvertor` | `(args) => R` | `holdAndWriteCallback()` |

### 5.3 相关详细文档

| 文档 | 内容 |
|------|------|
| **[04-Convertor类型转换体系详解](./04-Convertor类型转换体系详解.md)** | TypeNameConvertor/ArgConvertor 双体系、29种 Convertor 详解、序列化协议、TS vs CJ 差异 |
| **[05-联合类型与三层处理机制](./05-联合类型与三层处理机制.md)** | 联合类型收敛规则、Component/Peer/Native 三层处理差异、各类型处理示例 |

---

## 6. 调试技巧与常见问题

### 6.1 启用详细日志

```bash
# 启用类型转换追踪日志
CJ_TYPE_TRACE=true node . --api-version 99 --dts2peer \
  --input-dir ./tests/pay-subset-no-gesture \
  --output-dir ./out/trace-test \
  --language cangjie --generator-target arkoala

# 启用详细日志
--verbose

# 启用调用日志  
--call-log

# 启用序列化数据输出
--dump-serialized
```

### 6.2 检查中间结果

```bash
# 查看生成的文件
ls -la ./out/sig/arkoala/arkui/src/generated/

# 检查特定文件
cat ./out/sig/arkoala/arkui/src/generated/peers/ArkButtonPeer.cj
```

### 6.3 验证输入文件

```bash
# 检查 TypeScript 语法
npx tsc --noEmit ./input.d.ts

# 查看编译错误
node . --dts2peer --input-files ./input.d.ts --verbose 2>&1 | grep -i error
```

### 6.4 常见错误和修复

#### 错误 1: 类型解析失败
```
Error: Expected to have an entry: AttributeModifier
```
**原因**: 无法解析类型引用  
**修复**: 检查类型声明是否完整，确保依赖文件包含在输入中

#### 错误 2: undefined 检查
```
Cannot read property 'parent' of undefined
```
**原因**: `type.parent` 可能为 undefined  
**修复**: 添加安全检查 `type.parent || undefined`

#### 错误 3: 节点类型检查
```
Unknown node type undefined
```
**原因**: node 可能为 undefined  
**修复**: 在相关函数中添加 undefined 检查

#### 错误 4: Convertor 转换失败
```
Unknown type IDLKind[type.kind]
```
**原因**: convertType 函数遇到未知类型  
**修复**: 在 convertType 函数中添加类型检查

### 6.5 性能优化建议

1. **缓存机制**: 利用 PeerLibrary 的缓存功能
2. **并行处理**: 对多个文件进行并行处理
3. **增量生成**: 只重新生成修改的文件
4. **内存管理**: 及时释放不需要的对象
5. **Convertor 优化**: 缓存类型转换结果

---

## 7. 关键设计决策

> 联合类型三层处理机制的详细内容参见 **[05-联合类型与三层处理机制](./05-联合类型与三层处理机制.md)**

### 7.1 为什么选择序列化而非直接 FFI？

| 维度 | 序列化方案 | 直接 FFI |
|------|-----------|----------|
| **解耦** | 语言侧与引擎侧版本可独立演进 | 强耦合 |
| **ABI 稳定** | 字节流协议比 C++ 结构体布局更稳定 | 布局敏感 |
| **跨语言** | ArkTS/Cangjie/Java 共用一套 Bridge | 需为每种语言适配 |
| **性能** | 有序列化开销 | 直接调用 |

### 7.2 为什么要有 Peer 层？

- **隔离变化**：Component 层关注开发者体验（API 友好性），Peer 层关注底层通信（稳定性）
- **状态管理**：Peer 对象作为 Native 对象的"影子"，管理生命周期和引用

### 7.3 联合类型处理原则

- **语义优先**：优先识别为 `ResourceColor`、`Length` 等领域对象
- **可用性优先**：通过重载（Overload）提供自然的调用体验
- **一致性**：确保 Component/Peer/Native 三层的类型对齐

---

## 附录

### A. 模块间数据流图

```
┌─────────────────────────────────────────────────────────────────────────┐
│                              arkgen (入口层)                             │
│  ┌─────────────┐    ┌─────────────────┐    ┌─────────────────────────┐ │
│  │   app.ts    │───►│  CJTypeMapper   │───►│  PeersPrinter (CJ版)    │ │
│  │  命令行解析  │    │   类型映射      │    │  ComponentsPrinter      │ │
│  └──────┬──────┘    └─────────────────┘    └───────────┬─────────────┘ │
│         │                                               │               │
└─────────┼───────────────────────────────────────────────┼───────────────┘
          │ 调用                                          │ 输出 .cj 文件
          ▼                                               ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                           libohos (业务层)                               │
│  ┌─────────────┐    ┌─────────────────┐    ┌─────────────────────────┐ │
│  │ IDLVisitor  │───►│ PeersCollector  │───►│  SerializerPrinter      │ │
│  │ TS→IDL 转换 │    │ 组件收集        │    │  NativeModulePrinter    │ │
│  └──────┬──────┘    └─────────────────┘    └─────────────────────────┘ │
│         │                                                               │
└─────────┼───────────────────────────────────────────────────────────────┘
          │ 依赖
          ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                             core (基础层)                                │
│  ┌─────────────┐    ┌─────────────────┐    ┌─────────────────────────┐ │
│  │   idl.ts    │    │ LanguageWriter  │    │ UnionTypeProcessor      │ │
│  │  IDL类型定义 │    │   抽象输出接口   │    │   联合类型处理          │ │
│  └─────────────┘    └─────────────────┘    └─────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────┘
```

### B. 关键文件路径速查

| 功能 | 文件路径 |
|------|----------|
| 命令行入口 | `arkgen/src/app.ts` |
| CJ 类型映射 | `arkgen/src/declaration/CJTypeMapper.ts` |
| Peer 生成 | `arkgen/src/printers/PeersPrinter.ts` |
| Component 生成 | `arkgen/src/printers/ComponentsPrinter.ts` |
| IDL 访问器 | `libohos/src/IDLVisitor.ts` |
| 序列化生成 | `libohos/src/peer-generation/printers/SerializerPrinter.ts` |
| Native 声明 | `libohos/src/peer-generation/printers/NativeModulePrinter.ts` |
| IDL 类型定义 | `core/src/idl.ts` |
| CJ 语言输出 | `core/src/LanguageWriters/writers/CJLanguageWriter.ts` |
| 联合类型处理 | `core/src/union/UnionTypeProcessor.ts` |

---

### C. 日志验证结果

通过设置环境变量 `CJ_TYPE_TRACE=true` 可以启用类型转换流程追踪日志。

### C.1 启用追踪日志

```bash
cd arkgen
CJ_TYPE_TRACE=true node . --api-version 99 --dts2peer \
  --input-dir ./tests/pay-subset-no-gesture \
  --output-dir ./out/trace-test \
  --language cangjie --generator-target arkoala
```

### C.2 日志输出示例

**CJTypeMapper 初始化日志**：
```
[CJTypeMapper:TRACE] ========== CJTypeMapper initialized ==========
[CJTypeMapper:TRACE] 实现位置: arkgen/src/declaration/CJTypeMapper.ts
```

**精确类型映射日志**：
```
[CJTypeMapper:TRACE] ▶ convertParameterType 入口
[CJTypeMapper:TRACE]   参数名: maxLines
[CJTypeMapper:TRACE]   输入类型: int32
[CJTypeMapper:TRACE]   isOptional: true
[CJTypeMapper:TRACE]   ✓ 精确类型映射: int32 → Int32
```

**联合类型收敛规则日志**：
```
[CJTypeMapper:TRACE]   ▶ applyUnionConvergenceRules 入口
[CJTypeMapper:TRACE]     tokens: String | Resource
[CJTypeMapper]     ✓ Rule: String+Resource convergence -> String

[CJTypeMapper:TRACE]   ▶ applyUnionConvergenceRules 入口
[CJTypeMapper:TRACE]     tokens: String | Number
[CJTypeMapper]     ✓ Rule: String+Number overloads (fixed Float64)
```

**Peer 层日志**：
```
[PeersPrinter:TRACE] ▶ printPeerMethod 入口
[PeersPrinter:TRACE]   方法: ButtonAttribute.fontSizeAttribute
[PeersPrinter:TRACE]   实现位置: PeersPrinter.ts:585
```

**Native 层日志**：
```
[NativeModulePrinter:TRACE] ▶ printMethod 入口 (CJ 分支)
[NativeModulePrinter:TRACE]   方法: ButtonAttribute.setFontSize
[NativeModulePrinter:TRACE]   实现位置: NativeModulePrinter.ts:216
```

### C.3 完整类型处理统计（基于 pay-subset-no-gesture 测试集）

```
============================================================
               类型处理完整统计报告
============================================================

【1. 基本类型映射】
    174 次: int32 → Int32
    163 次: double → Float64
     10 次: int64 → Int64
     10 次: float32 → Float32
     82 次: number → Float64 (兜底映射)

【2. 引用类型统计 (Top 15)】
     91 次: ResourceColor
     86 次: TextAttribute
     72 次: Length
     62 次: GridAttribute
     54 次: ListAttribute
     54 次: ImageAttribute
     36 次: Dimension
     34 次: ScrollAttribute
     33 次: LengthMetrics
     26 次: ButtonAttribute
     23 次: TransitionEffect
     23 次: Callback_Void
     18 次: ResourceStr
     14 次: GridItemAttribute
     14 次: ContentModifier

【3. 联合类型统计】
    100 次: 联合类型创建
    常见组合：
      14 次: f64 | String
       5 次: SheetSize | Length
       5 次: f64 | Resource
       4 次: ShadowOptions | ShadowStyle
       3 次: String | Resource
       3 次: Curve | String | ICurve
       2 次: FontWeight | number | String

【4. 元组类型统计】
      2 次: 元组类型处理

【5. 三层调用统计】
   5154 次: CJTypeMapper.convertParameterType() 入口
   1072 次: NativeModulePrinter.printMethod() 调用
    497 次: PeersPrinter.printPeerMethod() 调用
```

### C.4 验证结论

通过日志验证，确认文档中描述的实现位置和执行流程与实际代码运行一致：

| 验证项 | 状态 | 统计数据 |
|--------|------|----------|
| CJTypeMapper 入口 | ✓ | 5154 次调用 |
| 精确类型映射 | ✓ | 357 次 (int32/int64/float32/double) |
| 引用类型处理 | ✓ | 1239 次 |
| 联合类型创建 | ✓ | 100 次 |
| 元组类型处理 | ✓ | 2 次 |
| Peer 层方法生成 | ✓ | 497 次 |
| Native 层 FFI 生成 | ✓ | 1072 次 |
| 兜底类型映射 | 注意 | 82 次 (number → Float64) |

### C.5 关键发现

1. **引用类型最常见**：ResourceColor、TextAttribute、Length 等引用类型是最频繁处理的类型
2. **联合类型多样化**：100 次联合类型创建，涵盖 20+ 种不同组合
3. **兜底映射较多**：82 次 `number → Float64` 兜底，说明部分 API 未精确化
4. **回调类型预扫描**：CJCallbackTypeManager 进行预扫描以避免重复定义

