# CBG团队完整代码生成流程总结

**分析日期**: 2025-01-XX  
**工具**: IDLize (CBG团队)  
**目标**: 从DTS/ETS定义生成多语言Peer代码

---

## 📋 完整流程概览

CBG团队的代码生成分为**两个主要部分**，共**7个关键命令**：

### 第一部分：SDK准备阶段（4个命令）

```bash
# 1. 准备ArkTS工具链
npm run libarkts:reinstall:regenerate -C etsgen

# 2. 下载和处理SDK
npm run download:sdk

# 3. 转换为绝对路径导入
npm run absolute:sdk

# 4. 生成IDL（ETS → IDL）
npm run run:sdk -C etsgen
```

### 第二部分：Peer代码生成阶段（3个命令）

```bash
# 5. 依赖分析和配置生成
npm run go -C scraper

# 6. 切换工作目录
cd scraper/out

# 7. 执行代码生成（IDL → Peer代码）
./go-main.sh
```

---

## 第一部分：SDK准备阶段详细流程

### 命令1: libarkts:reinstall:regenerate

**目标**: 准备ArkTS类型系统和编译工具链

**执行内容**:
1. 重新安装Panda SDK（ArkTS运行时）
2. 使用`arktscgen`生成ArkTS类型绑定代码
3. 编译C++ Native模块（`.node`文件）
4. 编译TypeScript代码和插件

**输出**:
- `external/ui2abc/libarkts/lib/` - 编译后的JavaScript代码
- `external/ui2abc/libarkts/native/build/` - Native模块
- `external/ui2abc/libarkts/src/generated/` - 生成的ArkTS类型定义

**为什么需要**: `etsgen`依赖`@koalaui/libarkts`来解析ArkTS类型系统

---

### 命令2: download:sdk

**目标**: 获取并处理官方SDK

**子步骤2.1: 下载原始SDK**
- 克隆`interface_sdk-js`仓库
- 切换到指定commit
- 创建符号链接

**子步骤2.2: 准备SDK (prepare:sdk)**
```typescript
// runner/src/commands/sdk.ts
1. 复制SDK到临时目录
2. 应用补丁（修复已知问题）
3. 运行handleApiFiles.js生成两个版本:
   - sdk-patched-arkts (ArkTS API 12)
   - sdk-patched (TypeScript API 11)
4. 运行arkui_transformer转换组件定义
```

**输出**:
- `interface_sdk-js/` - 原始SDK
- `sdk-patched-arkts/` - ArkTS版本SDK
- `sdk-patched/` - TypeScript版本SDK

**补丁作用**: 修复SDK中的类型定义错误、缺失导出、不兼容语法

---

### 命令3: absolute:sdk

**目标**: 转换为绝对路径导入

**执行逻辑** (`runner/src/commands/absoluteSdk.ts`):
```typescript
1. 复制API目录（排除@internal）
2. 转换所有相对导入为包名导入
   from './common' → from '@ohos.app.ability.common'
3. 生成arktsconfig.json包含完整路径映射
```

**转换示例**:
```typescript
// 转换前
import common from './common';
import Want from '../@ohos.app.ability.Want';

// 转换后
import common from '@ohos.app.ability.common';
import Want from '@ohos.app.ability.Want';
```

**为什么需要**:
- 解决模块循环依赖问题
- 简化类型解析
- 使IDL生成更准确
- 提高编译性能

**输出**: `absolute-sdk-patched-arkts/` - 使用绝对导入的SDK

---

### 命令4: run:sdk (etsgen)

**目标**: 生成语言无关的IDL定义

**执行流程**:
```bash
node etsgen \
    --ets2idl \
    --output-dir ./out/idl \
    --base-dir ../sdk-patched-arkts/api \
    --input-dir ../sdk-patched-arkts/api
```

**核心逻辑** (`etsgen/src/generate.ts`):
```typescript
1. 扫描所有.d.ets文件
2. 使用libarkts解析ArkTS类型
3. 转换为WebIDL兼容的IDL格式
4. 生成etsgen/out/idl/**/*.idl
```

**类型转换规则**:

| ArkTS类型 | IDL类型 | 说明 |
|-----------|---------|------|
| `number` | `i32` / `f64` | 根据上下文（ETS基元类型） |
| `string` | `String` | 字符串 |
| `boolean` | `boolean` | 布尔值 |
| `T[]` | `sequence<T>` | 数组 |
| `Record<K, V>` | `record<K, V>` | 字典 |
| `T \| U` | `(T or U)` | 联合类型 |
| `T?` | `[Optional] T` | 可选属性 |
| `class C<T>` | `[TypeParameters="T"] interface C` | 泛型类 |

**关键点**: 
- ETS原生基元类型（int/double）直接映射为精确IDL类型（i32/f64）
- TypeScript的`number`保持为`IDLNumberType`（不自动细化）

**输出**: `etsgen/out/idl/**/*.idl` - 完整的IDL定义

---

## 第二部分：Peer代码生成阶段详细流程

### 命令5: npm run go -C scraper

**目标**: 依赖分析和配置生成

**执行流程**:
```typescript
// scraper/src/main.ts
1. 读取配置 (scraper-config.json)
2. 扫描并解析所有IDL文件
3. 执行依赖分析算法 (solve函数)
4. 生成配置文件
5. 过滤并输出IDL文件
6. 生成go-main.sh脚本
```

**核心算法: solve()** (`scraper/src/alporithm.ts`):

#### 任务1: 依赖图分析（拓扑排序）
```typescript
// 使用BFS遍历依赖图
const marked = new Set<string>()      // 已访问的类型
const fileNames = new Set<string>()   // 需要的文件
const queue: IDLEntry[] = [...roots]

while (queue.length) {
    const entry = queue.shift()!
    marked.add(entryFQ)
    
    // 遍历所有子节点，查找类型引用
    forEachChild(entry, (node) => {
        if (isReferenceType(node)) {
            const resolved = resolver.resolveTypeReference(node, true)
            if (resolved) {
                queue.push(resolved)  // 将引用的类型加入队列
            }
        }
    })
}
```

**依赖分析示例**:
```
arkui.component.button
  → 引用 arkui.component.common.ButtonOptions
    → 引用 ohos.base.ResourceStr
      → 引用 global.resource.Resource
  → 引用 arkui.component.enums.ButtonType
```

#### 任务2: 文件分类
- **module**: 主模块文件（目标包）
- **external**: 外部依赖文件
- **others**: 其他文件（被排除的）

#### 任务3: 生成配置文件
- `main-config.json` - arkgen主配置
- `configs/*.json` - 外部模块配置
- `ui2abcconfig.json` - ArkTS编译配置
- `go-additional.build.ninja` - Ninja构建文件

#### 任务4: 过滤并输出IDL文件
- 去除未使用的类型定义
- 减小IDL文件体积（约70-80%）

#### 任务5: 生成go-main.sh脚本
```bash
node ../../arkgen \
  --idl2peer \
  --arkts-extension .ets \
  --use-memo-m3 \
  --api-version 137 \
  --language arkts \
  --no-type-checker \
  --reference-names ../../arkgen/generation-config/references/ets-sdk.refs.json \
  --options-file main-config.json \
  --output-dir scraper/out/generated \
  --input-files $(find scraper/out/idl -type f | tr '\n' ' ')
```

**输出**: `scraper/out/` - 包含所有配置和脚本

---

### 命令6: cd scraper/out

**作用**: 切换到输出目录，为执行`go-main.sh`做准备

---

### 命令7: ./go-main.sh

**目标**: 执行代码生成（IDL → Peer代码）

**执行流程**:

#### 步骤7.1: arkgen代码生成

**主入口**: `arkgen/src/app.ts`
```typescript
export function arkgen(argv: string[]) {
    if (options.idl2peer) {
        // 1. 加载配置
        const config = loadPeerConfiguration(options.optionsFile)
        
        // 2. 解析所有IDL文件
        const library = new PeerLibrary(Language.ARKTS, ...)
        for (const file of options.inputFiles) {
            const idlAst = parseIDLFile(file)
            library.files.push(idlAst)
        }
        
        // 3. 类型推导和验证
        library.validateTypes()
        
        // 4. 生成Peer代码
        const generator = new ArkoalaPeerGenerator(library, options, config)
        generator.generate()
    }
}
```

**ArkoalaPeerGenerator生成流程**:
```typescript
class ArkoalaPeerGenerator {
    generate() {
        // 1. 分析模块结构
        this.analyzeModules()
        
        // 2. 为每个IDL接口生成Peer类
        for (const file of this.library.files) {
            for (const entry of file.entries) {
                if (isInterface(entry)) {
                    this.generatePeerClass(entry)
                } else if (isCallback(entry)) {
                    this.generateCallbackWrapper(entry)
                } else if (isEnum(entry)) {
                    this.generateEnum(entry)
                }
            }
        }
        
        // 3. 生成框架代码
        this.generateFramework()
        
        // 4. 生成C++桥接代码
        this.generateNativeBridge()
        
        // 5. 生成模块导出
        this.generateModuleExports()
    }
}
```

**生成的代码结构**:
```
scraper/out/generated/
├── sig/arkoala-arkts/arkui/generated/
│   ├── component/                    # 组件Peer类
│   │   ├── button.ets
│   │   ├── image.ets
│   │   └── ...
│   ├── framework/                    # 框架代码
│   │   ├── arkts/                    # ArkTS框架层
│   │   └── cpp/                      # C++框架层
│   └── annotations/                  # 注解和装饰器
├── libace/generated/                 # C++桥接代码
│   ├── interface/
│   │   └── arkoala_api_generated.h
│   ├── modifiers/                    # 组件Modifier
│   └── discovery/                    # API发现代码
└── modules/                          # 外部模块代码
```

**生成代码示例**:

输入IDL:
```idl
interface ButtonAttribute {
    [MethodFunc]
    ButtonAttribute fontSize(i32 value);
    [MethodFunc]
    ButtonAttribute fontColor(ResourceColor value);
};
```

输出ArkTS:
```typescript
export class ButtonAttribute extends ComponentAttribute {
    fontSize(value: number): this {
        this.modifier.setFontSize(value)
        return this
    }
    
    fontColor(value: ResourceColor): this {
        this.modifier.setFontColor(value)
        return this
    }
}
```

输出C++:
```cpp
void ButtonModifier::SetFontSize(int32_t value) {
    auto* frameNode = GetFrameNode();
    ButtonModelNG::SetFontSize(frameNode, Dimension(value, DimensionUnit::VP));
}
```

#### 步骤7.2: 后处理（aftergen.js）

**功能**: 删除需要手写的文件的自动生成版本

**删除的文件**:
- `AttributeUpdater.ets` - 核心框架类
- `PeerNode.ets` - 与ACE引擎的底层交互
- `customDialogController.ets` - 对话框控制器
- `extendableComponent.ets` - 可扩展组件基类
- `nodeContainer.ets` - 节点容器

**原因**: 这些文件需要手动优化，自动生成无法处理复杂场景

---

## 完整数据流图

```
┌─────────────────────────────────────────────────────────────┐
│ 第一部分：SDK准备阶段                                        │
├─────────────────────────────────────────────────────────────┤
│ 命令1: libarkts:reinstall:regenerate                        │
│   Panda SDK → libarkts编译产物                               │
│                                                             │
│ 命令2: download:sdk                                          │
│   Git仓库 → sdk-patched-arkts + sdk-patched                 │
│                                                             │
│ 命令3: absolute:sdk                                          │
│   sdk-patched-arkts → absolute-sdk-patched-arkts            │
│   (相对导入 → 绝对导入)                                      │
│                                                             │
│ 命令4: run:sdk (etsgen)                                      │
│   .d.ets文件 → IDL文件                                       │
│   ⭐ 类型转换发生在这里 (ETS基元 → i32/f64)                  │
└───────────────────┬─────────────────────────────────────────┘
                    │
                    ▼
              ┌──────────┐
              │ IDL 文件 │
              └────┬─────┘
                   │
                   ▼
┌─────────────────────────────────────────────────────────────┐
│ 第二部分：Peer代码生成阶段                                    │
├─────────────────────────────────────────────────────────────┤
│ 命令5: npm run go -C scraper                                 │
│   IDL文件 → 依赖分析 → 配置文件 + go-main.sh                │
│                                                             │
│ 命令6: cd scraper/out                                        │
│   切换工作目录                                               │
│                                                             │
│ 命令7: ./go-main.sh                                          │
│   IDL文件 → ArkTS Peer代码 + C++桥接代码                    │
│   ⭐ 直接使用IDL类型，不再转换                               │
└─────────────────────────────────────────────────────────────┘
```

---

## 关键特性

### 1. 类型转换时机

**CBG团队**: 在**etsgen阶段**（ETS→IDL）完成类型转换
- ETS原生基元类型（int/double）→ 精确IDL类型（i32/f64）
- TypeScript的`number`保持为`IDLNumberType`（不自动细化）

**优势**:
- IDL作为单一真相来源
- 所有语言共享类型信息
- 类型转换逻辑集中

### 2. 依赖分析系统

**scraper工具**提供强大的依赖分析能力：
- BFS遍历依赖图
- 自动识别需要的文件和类型
- 减少生成代码体积（约70-80%）
- 生成优化的配置文件

### 3. 多语言支持

**支持的语言**:
- ArkTS (`.ets`)
- TypeScript (`.ts`)
- Kotlin (`.kt`)
- Cangjie (`.cj`)

**实现方式**: 通过Language枚举和Writer模式
```typescript
switch (language) {
    case Language.ARKTS: return new ArkTSWriter(...)
    case Language.CJ: return new CJLanguageWriter(...)
    case Language.KOTLIN: return new KotlinWriter(...)
}
```

### 4. 配置驱动生成

**配置文件系统**:
- `scraper-config.json` - scraper配置
- `main-config.json` - arkgen主配置
- `generation-config/config-arkui.json` - 组件配置
- `references/ets-sdk.refs.json` - 引用映射

---

## 与Our团队的对比

| 维度 | CBG团队 | Our团队 |
|------|---------|---------|
| **输入格式** | `.d.ets` (ArkTS定义) | `.d.ts` (TypeScript定义) |
| **类型转换时机** | etsgen阶段（ETS→IDL） | arkgen阶段（IDL→Cangjie） |
| **类型细化** | 依赖ETS基元类型 | 基于参数名语义分析 |
| **依赖分析** | scraper工具（BFS遍历） | 无独立依赖分析工具 |
| **目标语言** | 多语言（ArkTS/TS/Kotlin/Cangjie） | 单一语言（Cangjie） |
| **配置系统** | 完整的配置文件系统 | 相对简单 |
| **代码生成** | 通用框架 + 语言特定Writer | 专门针对Cangjie优化 |

---

## 可借鉴的设计

### 1. ✅ 依赖分析系统

**CBG的scraper工具**提供了强大的依赖分析能力：
- 拓扑排序依赖图
- 自动识别需要的文件和类型
- 减少生成代码体积

**建议**: 可以考虑引入类似的依赖分析工具

### 2. ✅ 类型转换前置

**CBG在etsgen阶段完成类型转换**，使得IDL成为所有语言的共同基础：
- 类型信息一致性
- 减少重复转换逻辑
- 便于多语言支持

**建议**: 评估是否将部分类型转换前移到IDL生成阶段

### 3. ✅ 配置驱动生成

**CBG使用配置文件控制生成行为**：
- 灵活的配置系统
- 支持多模块配置
- 便于维护和扩展

**建议**: 可以增强配置系统，支持更灵活的生成选项

### 4. ✅ 多阶段流水线

**CBG的完整流程**：
- SDK准备 → IDL生成 → 依赖分析 → 代码生成
- 每个阶段职责清晰
- 便于调试和维护

**建议**: 可以考虑引入类似的阶段划分

---

## 总结

CBG团队的IDLize工具链是一个**功能完整、架构清晰、扩展性强**的系统：

### 核心优势

1. **完整的工具链**: 从SDK到多语言代码全自动生成
2. **类型转换前置**: 在IDL阶段完成类型细化，保证一致性
3. **依赖分析系统**: scraper提供强大的依赖分析和配置生成
4. **多语言支持**: 统一的框架支持多种目标语言
5. **配置驱动**: 灵活的配置文件系统

### 关键流程

1. **SDK准备**: 下载、打补丁、转换格式、生成IDL
2. **依赖分析**: 扫描、分析、过滤、配置生成
3. **代码生成**: 从IDL生成多语言Peer代码和C++桥接代码

### 适用场景

- 需要支持多种目标语言
- 需要完整的依赖分析
- 需要灵活的配置系统
- 需要从官方SDK生成代码

---

*文档生成日期: 2025-01-XX*  
*IDLize 版本: 2.1.7 (CBG)*

