# 代码生成流程详细分析（第一部分：SDK 准备阶段）

## 概述

生成目标代码主要分为两个部分：
1. 第一部分：下载并抽象 SDK
2. 第二部分：从 IDL 生成 Peer 代码

以下内容分析第一部分的四个关键命令。

## 快速总览：从 SDK 准备到代码生成的所有命令

### 第一部分（SDK 准备）
```bash
npm run libarkts:reinstall:regenerate -C etsgen
npm run download:sdk
npm run absolute:sdk
npm run run:sdk -C etsgen
```

### 第二部分（生成 Peer 代码）
```bash
npm run go -C scraper
cd scraper/out
./go-main.sh
```

### 串联执行示例
```bash
npm run libarkts:reinstall:regenerate -C etsgen \
&& npm run download:sdk \
&& npm run absolute:sdk \
&& npm run run:sdk -C etsgen \
&& npm run go -C scraper \
&& cd scraper/out \
&& ./go-main.sh
```

---

## 命令执行顺序

```bash
# 命令 1: 重新安装和重新生成 libarkts
npm run libarkts:reinstall:regenerate -C etsgen

# 命令 2: 下载 SDK
npm run download:sdk

# 命令 3: 转换为绝对路径 SDK
npm run absolute:sdk

# 命令 4: 生成 IDL
npm run run:sdk -C etsgen
```

---

## 命令 1: libarkts:reinstall:regenerate

### 执行命令
```bash
npm run libarkts:reinstall:regenerate -C etsgen
```

### 定义位置
`etsgen/package.json`:
```json
"libarkts:reinstall:regenerate": "cd ../external/ui2abc/libarkts && npm run reinstall:regenerate && npm run compile && npm run compile:plugins"
```

### 实际执行内容

#### 步骤 1: 重新安装 Panda SDK
```bash
cd external/ui2abc/libarkts
npm run panda:sdk:reinstall
```
- 清理旧的 Panda SDK: `rimraf node_modules`
- 安装新版本: `PANDA_SDK_VERSION=next npm run panda:sdk:install`
- Panda SDK 路径: `../../incremental/tools/panda/node_modules/@panda/sdk`

#### 步骤 2: 重新生成 libarkts 代码
```bash
npm run regenerate
```
执行:
```bash
rimraf -rf src/generated
arktscgen --panda-sdk-path ${PANDA_SDK_PATH} \
  --output-dir ../ \
  --options-file ./generator/options.json5 \
  --no-initialize
```

**作用**: 使用 `arktscgen` 从 Panda SDK 生成 ArkTS 类型绑定代码

#### 步骤 3: 检查差异
```bash
git diff --shortstat
```
显示生成代码与之前版本的差异

#### 步骤 4: 编译 libarkts
```bash
npm run compile
```
包含两部分：
- **Native 编译**: 使用 Meson + 编译 C++ 代码生成 `.node` 模块
- **JavaScript 编译**: 使用 Rollup 打包 TypeScript 代码

#### 步骤 5: 编译插件
```bash
npm run compile:plugins
```
编译 ArkTS 编译器插件（printer plugin）

### 目标和成果

**目标**:
- 准备最新版本的 ArkTS 类型系统
- 生成 ETS 到 ABC (ArkTS Bytecode) 的编译工具链

**成果**:
- `external/ui2abc/libarkts/lib/` - 编译后的 JavaScript 代码
- `external/ui2abc/libarkts/native/build/` - 编译后的 Native 模块
- `external/ui2abc/libarkts/src/generated/` - 自动生成的 ArkTS 类型定义

**为什么需要这一步**:
`etsgen` 依赖 `@koalaui/libarkts` 来解析 ArkTS 类型系统，这是后续将 `.d.ets` 转换为 IDL 的基础。

---

## 命令 2: download:sdk

### 执行命令
```bash
npm run download:sdk
```

### 定义位置
`package.json` (根目录):
```json
"download:sdk": "node ./tools/download-sdk.mjs && npm run prepare:sdk"
```

### 分解为两个子步骤

#### 子步骤 2.1: 下载原始 SDK

**脚本**: `tools/download-sdk.mjs`

**配置文件**: `tools/download-sdk.json`
```json
{
    "url": "https://gitcode.com/guozejun/interface_sdk-js.git",
    "ref": "0d1f7ad86619c0e06236c6109ae70d1afc656dc3"
}
```

**执行流程**:

1. **检查本地仓库**
   ```bash
   # 目标位置: idlize/interface_sdk-js
   if (!exists(interface_sdk-js/.git)) {
       git clone ${url} interface_sdk-js
   }
   ```

2. **处理浅克隆**
   ```bash
   if (is_shallow_repository) {
       git fetch --prune --unshallow
   }
   ```

3. **清理工作区**
   ```bash
   git checkout -f
   git clean -xfd
   ```

4. **拉取更新**
   ```bash
   git fetch --prune
   ```

5. **切换到指定版本**
   ```bash
   git checkout ${ref}  # 切换到特定 commit
   ```

6. **创建符号链接**
   ```bash
   # 链接: arkgen/sdk/component -> interface_sdk-js/api/@internal/component/ets
   ln -s ../interface_sdk-js/api/@internal/component/ets arkgen/sdk/component
   # 或在不支持符号链接的系统上复制
   ```

**成果**:
- `interface_sdk-js/` - 克隆的鸿蒙官方 SDK 仓库
- `arkgen/sdk/component/` - 指向组件定义的链接

#### 子步骤 2.2: 准备 SDK (prepare:sdk)

**定义**:
```json
"prepare:sdk": "npm run prepare:sdk -C runner"
```

**实际执行** (`runner/package.json`):
```json
"prepare:sdk": "rimraf ../sdk-patched-arkts ../sdk-patched && npm run compile && node . sdk ../interface_sdk-js ../sdk-patched-arkts ../sdk-patched"
```

**执行的命令**:
```bash
node runner sdk interface_sdk-js sdk-patched-arkts sdk-patched
```

对应代码 (`runner/src/commands/sdk.ts`):

```typescript
export function prepareSdk({
    sdkPath,  // interface_sdk-js
    installArktsConfig,
}): PrepareSdkResult {
    // 1. 创建输出目录
    mkdirSync(sdk-patched-arkts, { recursive: true })
    mkdirSync(sdk-patched, { recursive: true })
    
    // 2. 复制 SDK 到临时目录
    cpSync(interface_sdk-js, CLONED_SDK_DIR, { recursive: true })
    
    // 3. 应用补丁
    cd CLONED_SDK_DIR
    const commit = git rev-parse HEAD  // 获取当前 commit hash
    
    // 优先使用特定版本的补丁，否则使用默认补丁
    let patchFile = patches/_default.patch
    if (exists(`patches/${commit}.patch`)) {
        patchFile = `patches/${commit}.patch`
    }
    git apply ${patchFile}
    
    // 4. 运行 SDK 官方处理脚本
    cd CLONED_SDK_DIR/build-tools
    npm i
    
    // 生成 ArkTS API (ets2)
    node build-tools/handleApiFiles.js \
        --path CLONED_SDK_DIR \
        --type ets2 \
        --output sdk-patched-arkts
    
    // 生成 TypeScript API (ets)
    node build-tools/handleApiFiles.js \
        --path CLONED_SDK_DIR \
        --type ets \
        --output sdk-patched
    
    // 5. 运行 ArkUI Transformer
    cd CLONED_SDK_DIR/build-tools/arkui_transformer
    npm ci
    npm run compile:arkui
    
    // 转换内部组件定义
    node . \
        --input-dir sdk-patched-arkts/api/@internal \
        --target-dir sdk-patched-arkts/api/arkui/component
    
    return {
        sdkPath12: sdk-patched-arkts,  // API 12 (ArkTS)
        sdkPath11: sdk-patched,        // API 11 (TypeScript)
    }
}
```

**补丁内容** (`runner/patches/*.patch`):
- 修复 SDK 中的类型定义错误
- 添加缺失的导出
- 调整不兼容的语法
- 针对不同 SDK 版本有不同的补丁文件

**SDK 处理过程**:

```
interface_sdk-js (原始 SDK)
    ↓ [复制]
runner/out/cloned-sdk (临时副本)
    ↓ [应用补丁]
runner/out/cloned-sdk (打补丁后)
    ↓ [handleApiFiles.js --type ets2]
sdk-patched-arkts (ArkTS API 12)
    ↓ [handleApiFiles.js --type ets]
sdk-patched (TypeScript API 11)
    ↓ [arkui_transformer]
sdk-patched-arkts/api/arkui/component (转换后的组件定义)
```

### 目标和成果

**目标**:
1. 获取鸿蒙官方 SDK 源代码
2. 应用必要的补丁修复已知问题
3. 生成两个版本的 SDK:
   - ArkTS 版本 (API 12+)
   - TypeScript 版本 (API 11)
4. 转换组件定义为标准格式

**成果**:
- `interface_sdk-js/` - 原始 SDK (特定版本)
- `sdk-patched-arkts/` - 打补丁并处理后的 ArkTS SDK
  ```
  sdk-patched-arkts/
  ├── api/
  │   ├── @ohos.*.d.ets           # OHOS API
  │   ├── arkui/
  │   │   ├── component/          # 组件定义
  │   │   └── runtime-api/        # 运行时 API
  │   └── @internal/              # 内部 API
  ```
- `sdk-patched/` - 打补丁并处理后的 TypeScript SDK

**为什么需要这一步**:
- 官方 SDK 可能有错误或不完整
- 需要标准化格式以便后续处理
- 分离 ArkTS 和 TypeScript 版本

---

## 命令 3: absolute:sdk

### 执行命令
```bash
npm run absolute:sdk
```

### 定义位置
`package.json` (根目录):
```json
"absolute:sdk": "npm run absolute:sdk -C runner"
```

### 实际执行
`runner/package.json`:
```json
"absolute:sdk": "rimraf ../absolute-sdk-patched-arkts && npm run compile && node . absolute-sdk ../sdk-patched-arkts ../absolute-sdk-patched-arkts"
```

### 执行逻辑

**脚本**: `runner/src/commands/absoluteSdk.ts`

```typescript
export function absoluteSdk({
    preparedSdk12,           // sdk-patched-arkts
    absolutePreparedSdk12,   // absolute-sdk-patched-arkts
}): void {
    // 1. 复制 API 目录（排除 @internal）
    fs.cpSync(
        sdk-patched-arkts/api,
        absolute-sdk-patched-arkts/api,
        { recursive: true }
    )
    fs.rmSync(absolute-sdk-patched-arkts/api/@internal)
    
    // 2. 转换所有相对导入为包名导入
    for (const file of allFiles(absolute-sdk-patched-arkts/api/**/*.d.ets)) {
        const content = readFile(file).replaceAll(
            /^(import|export) .* from ['"](.*)['"];?$/gm,
            (all, type, from) => {
                if (!from.startsWith('.'))  // 跳过非相对导入
                    return all
                    
                // 将相对路径转换为包名
                // 例如: from '../module' -> from 'api.module'
                const absolutePath = resolve(file, '..', from)
                const relativePath = relative(apiPath, absolutePath)
                return all.replace(from, pathToPackage(relativePath))
            }
        )
        writeFile(file, content)
    }
    
    // 3. 生成 arktsconfig.json
    const arktsconfig = {
        "compilerOptions": {
            "package": "api",
            "baseUrl": "./api",
            "outDir": "./build",
            "paths": {
                // 为每个文件生成路径映射
                // 例如: "@ohos.app.ability.common" -> "./api/@ohos.app.ability.common"
            }
        },
        "include": ["./api/**/*.ets"]
    }
    
    // 4. 填充 paths 映射
    for (const file of allFiles(api/**/*.d.ets)) {
        const packageName = pathToPackage(file)
        arktsconfig.compilerOptions.paths[packageName] = [filePath]
    }
    
    writeFile('absolute-sdk-patched-arkts/arktsconfig.json', arktsconfig)
}

function pathToPackage(path: string): string {
    if (basename(path).startsWith("@"))
        return basename(path)  // @ohos.xxx -> @ohos.xxx
    return path.replaceAll("/", ".")  // arkui/component/button -> arkui.component.button
}
```

### 转换示例

#### 转换前 (sdk-patched-arkts)

`@ohos.app.ability.UIAbility.d.ets`:
```typescript
import common from './common';
import Want from '../@ohos.app.ability.Want';
import AbilityConstant from '../@ohos.app.ability.AbilityConstant';

export default class UIAbility {
    context: common.UIAbilityContext;
    onCreate(want: Want, param: AbilityConstant.LaunchParam): void;
}
```

#### 转换后 (absolute-sdk-patched-arkts)

`@ohos.app.ability.UIAbility.d.ets`:
```typescript
import common from '@ohos.app.ability.common';
import Want from '@ohos.app.ability.Want';
import AbilityConstant from '@ohos.app.ability.AbilityConstant';

export default class UIAbility {
    context: common.UIAbilityContext;
    onCreate(want: Want, param: AbilityConstant.LaunchParam): void;
}
```

`arktsconfig.json`:
```json
{
    "compilerOptions": {
        "package": "api",
        "baseUrl": "./api",
        "outDir": "./build",
        "paths": {
            "@ohos.app.ability.UIAbility": ["./api/@ohos.app.ability.UIAbility"],
            "@ohos.app.ability.common": ["./api/@ohos.app.ability.common"],
            "@ohos.app.ability.Want": ["./api/@ohos.app.ability.Want"],
            "arkui.component.button": ["./api/arkui/component/button"]
        }
    },
    "include": ["./api/**/*.ets"]
}
```

### 目标和成果

**目标**:
1. **消除相对路径依赖**: 所有导入使用包名而非相对路径
2. **简化模块解析**: 通过 `arktsconfig.json` 统一管理路径映射
3. **便于 IDL 生成**: 绝对路径使得类型引用更清晰

**成果**:
- `absolute-sdk-patched-arkts/` - 使用绝对导入的 SDK
  - 所有 `import from './xxx'` 变为 `import from 'package.name'`
  - 包含完整的 `arktsconfig.json` 路径映射
  - 移除了 `@internal` 目录（内部 API）

**为什么需要这一步**:
- **解决循环依赖**: 相对路径容易造成循环引用
- **提高可读性**: 包名导入更清晰易懂
- **类型解析优化**: TypeScript 编译器能更快解析绝对路径
- **IDL 生成准备**: 后续 etsgen 需要明确的模块引用关系

---

## 命令 4: run:sdk (生成 IDL)

### 执行命令
```bash
npm run run:sdk -C etsgen
```

### 定义位置
`etsgen/package.json`:
```json
"run:sdk": "rimraf ./out && npm run compile && node . --ets2idl --output-dir ./out/idl --base-dir ../sdk-patched-arkts/api --input-dir ../sdk-patched-arkts/api"
```

### 执行流程

#### 步骤 1: 清理输出目录
```bash
rimraf ./out
```

#### 步骤 2: 编译 etsgen
```bash
npm run compile
# 实际执行:
# npm run -C ../core compile
# npm run -C ../libohos compile
# tsc -b . && rollup -c
```

编译顺序:
1. `core` - 核心类型系统和 IDL 库
2. `libohos` - OHOS 特定工具
3. `etsgen` 本身

#### 步骤 3: 执行 ETS → IDL 转换
```bash
node etsgen \
    --ets2idl \
    --output-dir ./out/idl \
    --base-dir ../sdk-patched-arkts/api \
    --input-dir ../sdk-patched-arkts/api
```

**核心逻辑** (`etsgen/src/app.ts`):

```typescript
export function etsgen(argv: string[]) {
    const options = parseArgs(argv)
    
    if (options.ets2idl) {
        // 1. 扫描输入文件
        const detsInputFiles = scanInputDirs(
            inputDirs,
            (it) => it.endsWith("d.ets"),
            true
        ).concat(inputFiles)
        
        // 2. 执行转换
        generateFromSts({
            inputFiles: detsInputFiles,
            baseDir: options.baseDir,
            outDir: options.outputDir,
            etsConfigPath: options.etsConfig,
            traceStatus: options.traceStatus,
            config: readConfig(options.optionsFile)
        })
        
        // 3. 复制组件桩代码（可选）
        if (options.useComponentStubs) {
            cpSync('components_stubs', options.outputDir, { recursive: true })
        }
    }
}
```

**转换过程** (`etsgen/src/generate.ts`):

```typescript
export function generateFromSts({
    inputFiles,    // 所有 .d.ets 文件
    baseDir,       // sdk-patched-arkts/api
    outDir,        // etsgen/out/idl
    etsConfigPath, // etsgen/config.json
    traceStatus,
    config
}) {
    // 1. 使用 libarkts 解析 ArkTS 类型
    for (const file of inputFiles) {
        const sourceFile = parseArkTSFile(file)
        
        // 2. 提取类型信息
        const types = extractTypes(sourceFile)
        
        // 3. 转换为 IDL AST
        const idlAst = transformToIDL(types, config)
        
        // 4. 生成 IDL 文件
        const idlContent = printIDL(idlAst)
        
        // 5. 确定输出路径
        const relativePath = relative(baseDir, file)
        const outputPath = join(outDir, relativePath.replace('.d.ets', '.idl'))
        
        // 6. 写入文件
        writeFile(outputPath, idlContent)
        
        // 7. 记录跟踪信息（可选）
        if (traceStatus) {
            recordTrace(file, outputPath, types)
        }
    }
}
```

### 转换示例

#### 输入: sdk-patched-arkts/api/@ohos.base.d.ets

```typescript
declare namespace ohos.base {
    type Callback<T> = (data: T) => void;
    type ErrorCallback<T> = (err: T) => void;
    type AsyncCallback<T, E> = (err: BusinessError | null, data: T | undefined) => void;
    
    class BusinessError<T> extends Error {
        constructor();
        constructor(code: number, error: Error);
        constructor(code: number, data: T, error: Error);
        code: number;
        data?: T;
    }
    
    type RecordData = undefined | null | Object | Record<string, RecordData> | RecordData[];
}
```

#### 输出: etsgen/out/idl/@ohos.base.idl

```idl
package ohos.base;

[TypeParameters="T"]
callback Callback = void (T data);

[TypeParameters="T"]
callback ErrorCallback = void (T err);

[TypeParameters="T"]
callback AsyncCallback = void ((BusinessError or idlize.stdlib.Null) err, (T or undefined) data);

[Entity=Class, TypeParameters="T"]
interface BusinessError: [Extends] Error {
    constructor();
    constructor(i32 code, Error error);
    constructor(i32 code, T data, Error error);
    attribute i32 code;
    [Optional]
    attribute (T or undefined) data;
};

typedef (undefined or idlize.stdlib.Null or Object or record<String, RecordData> or sequence<RecordData>) RecordData;
```

### 类型转换规则

| ArkTS 类型 | IDL 类型 | 说明 |
|-----------|---------|------|
| `number` | `i32` / `f64` | 根据上下文 |
| `string` | `String` | 字符串 |
| `boolean` | `boolean` | 布尔值 |
| `void` | `void` | 空类型 |
| `T[]` | `sequence<T>` | 数组 |
| `Record<K, V>` | `record<K, V>` | 字典 |
| `T \| U` | `(T or U)` | 联合类型 |
| `T?` | `[Optional] T` | 可选属性 |
| `class C<T>` | `[TypeParameters="T"] interface C` | 泛型类 |
| `(args) => ret` | `callback = ret (args)` | 函数类型 |

### 目标和成果

**目标**:
1. 将 ArkTS 类型定义转换为语言无关的 IDL
2. 保留完整的类型信息
3. 标准化接口定义

**成果**:
- `etsgen/out/idl/` - 完整的 IDL 定义
  ```
  out/idl/
  ├── @ohos.base.idl
  ├── @ohos.app.ability.*.idl
  ├── arkui/
  │   ├── component/
  │   │   ├── button.idl
  │   │   ├── image.idl
  │   │   ├── text.idl
  │   │   └── ...
  │   └── AttributeUpdater.idl
  └── ...
  ```

**为什么需要这一步**:
- **语言无关**: IDL 不依赖任何特定编程语言
- **多语言生成基础**: 后续可从 IDL 生成 TypeScript、Kotlin、Cangjie 等
- **类型安全**: 保留完整的泛型和类型约束信息
- **文档化**: IDL 格式清晰，易于理解和维护

---

## 整体流程图

```
┌─────────────────────────────────────────────────────────────┐
│ 命令 1: libarkts:reinstall:regenerate                        │
│ 目标: 准备 ArkTS 类型系统和编译工具                          │
├─────────────────────────────────────────────────────────────┤
│ - 重新安装 Panda SDK (ArkTS 运行时)                          │
│ - 使用 arktscgen 生成 ArkTS 类型绑定                          │
│ - 编译 C++ Native 模块                                        │
│ - 编译 TypeScript 代码和插件                                  │
└────────────────────┬────────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────────────────────┐
│ 命令 2: download:sdk                                         │
│ 目标: 获取和准备官方 SDK                                     │
├─────────────────────────────────────────────────────────────┤
│ 子步骤 2.1: 下载原始 SDK                                     │
│   - 克隆 interface_sdk-js 仓库                                │
│   - 切换到指定 commit                                         │
│   - 创建符号链接                                              │
│                                                              │
│ 子步骤 2.2: 准备和处理 SDK (prepare:sdk)                    │
│   - 应用补丁修复已知问题                                      │
│   - 运行 handleApiFiles.js 生成两个版本:                     │
│     - sdk-patched-arkts (ArkTS API 12)                       │
│     - sdk-patched (TypeScript API 11)                        │
│   - 运行 arkui_transformer 转换组件定义                      │
└────────────────────┬────────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────────────────────┐
│ 命令 3: absolute:sdk                                         │
│ 目标: 转换为绝对路径导入                                     │
├─────────────────────────────────────────────────────────────┤
│ - 复制 SDK (排除 @internal)                                  │
│ - 将所有相对导入转换为包名导入                                │
│   例: from './common' → from '@ohos.app.ability.common'      │
│ - 生成 arktsconfig.json 包含完整路径映射                     │
└────────────────────┬────────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────────────────────┐
│ 命令 4: run:sdk (etsgen)                                     │
│ 目标: 生成语言无关的 IDL 定义                                │
├─────────────────────────────────────────────────────────────┤
│ - 扫描所有 .d.ets 文件                                        │
│ - 使用 libarkts 解析 ArkTS 类型                              │
│ - 转换为 WebIDL 兼容的 IDL 格式                              │
│ - 生成 etsgen/out/idl/**/*.idl                               │
└─────────────────────────────────────────────────────────────┘
                     │
                     ▼
              ┌──────────┐
              │ IDL 文件 │ ← 第一部分完成
              └──────────┘
                     │
                     ▼
              ┌──────────────────┐
              │ 第二部分:         │
              │ Peer 代码生成     │
              │ (arkgen + scraper)│
              └──────────────────┘
```

### Mermaid 流程图（按命令分大步骤）

```mermaid
flowchart TD
    %% 顶层起点
    START[开始] --> L1

    %% 命令 1: libarkts:reinstall:regenerate
    subgraph S1[命令 1: libarkts:reinstall:regenerate -C etsgen<br/>准备 ArkTS 工具链（libarkts）]
        L1[进入 etsgen 子包] --> L2[cd ../external/ui2abc/libarkts]
        L2 --> L3[重新安装 Panda SDK<br/>npm run panda:sdk:reinstall]
        L3 --> L4[重新生成 libarkts 代码<br/>npm run regenerate<br/>调用 arktscgen 生成类型绑定]
        L4 --> L5[编译 libarkts<br/>npm run compile<br/>（C++ Native + JS 打包）]
        L5 --> L6[编译编译器插件<br/>npm run compile:plugins]
        L6 --> S1_OUT[产物: libarkts 工具链就绪<br/>供 etsgen 解析 ArkTS 类型]
    end

    S1_OUT --> S2_IN

    %% 命令 2: download:sdk
    subgraph S2[命令 2: download:sdk<br/>下载并准备原始 SDK]
        S2_IN[回到 idlize 根目录] --> D1[运行 tools/download-sdk.mjs]
        D1 --> D2[克隆 interface_sdk-js 仓库<br/>checkout 到指定 commit]
        D2 --> D3[创建符号链接<br/>arkgen/sdk/component → interface_sdk-js/api/@internal/component/ets]

        D3 --> D4[prepare:sdk（在 runner 子包中）]
        subgraph S2a[prepare:sdk -C runner]
            D4 --> R1[清理旧输出: 删除 sdk-patched-arkts / sdk-patched]
            R1 --> R2[复制 interface_sdk-js → runner/out/cloned-sdk]
            R2 --> R3[应用补丁 patches/*.patch<br/>git apply 修复 SDK 定义问题]
            R3 --> R4[进入 cloned-sdk/build-tools<br/>npm i]
            R4 --> R5[生成 ArkTS 版 SDK<br/>handleApiFiles.js --type ets2 --output sdk-patched-arkts]
            R5 --> R6[生成 TS 版 SDK<br/>handleApiFiles.js --type ets  --output sdk-patched]
            R6 --> R7[运行 arkui_transformer<br/>@internal ArkUI 组件 → sdk-patched-arkts/api/arkui/component]
            R7 --> S2_OUT[产物: sdk-patched-arkts / sdk-patched]
        end
    end

    S2_OUT --> S3_IN

    %% 命令 3: absolute:sdk
    subgraph S3[命令 3: absolute:sdk<br/>生成绝对导入版本 SDK]
        S3_IN[在 runner 子包执行] --> A1[删除旧 absolute-sdk-patched-arkts]
        A1 --> A2[复制 sdk-patched-arkts/api → absolute-sdk-patched-arkts/api<br/>（排除 @internal）]
        A2 --> A3[遍历所有 .d.ets 文件<br/>将相对导入改为包名导入]
        A3 --> A4[生成 arktsconfig.json<br/>配置 baseUrl / outDir / paths 映射]
        A4 --> S3_OUT[产物: absolute-sdk-patched-arkts<br/>（绝对导入 + 配置完整）]
    end

    S3_OUT --> S4_IN

    %% 命令 4: run:sdk -C etsgen
    subgraph S4[命令 4: run:sdk -C etsgen<br/>ETS → IDL]
        S4_IN[进入 etsgen 子包] --> E1[清理 etsgen/out 目录]
        E1 --> E2[编译 core / libohos / etsgen<br/>npm run compile]
        E2 --> E3[执行 etsgen 主程序<br/>node etsgen --ets2idl]
        E3 --> E4[扫描 sdk-patched-arkts/api 下所有 .d.ets 文件]
        E4 --> E5[使用 libarkts 解析 ArkTS 类型<br/>提取接口/类型信息]
        E5 --> E6[转换为 WebIDL 兼容的 IDL AST<br/>应用类型规则（number → i32/f64 等）]
        E6 --> E7[根据 base-dir 计算相对路径<br/>将 .d.ets → .idl 写入 etsgen/out/idl]
        E7 --> S4_OUT[产物: etsgen/out/idl/**/*.idl<br/>语言无关 IDL 定义]
    end

    S4_OUT --> END[第一部分：SDK 准备阶段完成<br/>下一步交给 scraper + arkgen]
```

---

## 关键目录结构变化

### 执行前
```
idlize/
├── external/ui2abc/libarkts/  (未编译)
├── interface_sdk-js/          (不存在或旧版本)
└── etsgen/out/                (不存在)
```

### 执行命令 1 后
```
idlize/
└── external/ui2abc/libarkts/
    ├── lib/                   (编译后的代码)
    ├── native/build/          (Native 模块)
    └── src/generated/         (生成的 ArkTS 类型)
```

### 执行命令 2 后
```
idlize/
├── interface_sdk-js/          (克隆的官方 SDK)
├── sdk-patched-arkts/         (ArkTS 版本 SDK)
│   └── api/
│       ├── @ohos.*.d.ets
│       └── arkui/component/
└── sdk-patched/               (TypeScript 版本 SDK)
    └── api/
```

### 执行命令 3 后
```
idlize/
└── absolute-sdk-patched-arkts/  (绝对导入版本)
    ├── api/
    │   ├── @ohos.*.d.ets      (所有 import 使用包名)
    │   └── arkui/
    └── arktsconfig.json        (路径映射配置)
```

### 执行命令 4 后
```
idlize/
└── etsgen/out/idl/            (生成的 IDL 文件)
    ├── @ohos.base.idl
    ├── @ohos.app.ability.*.idl
    └── arkui/component/
        ├── button.idl
        ├── image.idl
        └── ...
```

---

## 常见问题

### Q1: 为什么需要 libarkts?
**A**: libarkts 提供了 ArkTS 语言的类型系统和编译器 API，是解析 `.d.ets` 文件的基础工具。

### Q2: 为什么要应用补丁?
**A**: 官方 SDK 可能包含:
- 类型定义错误
- 缺失的导出
- 不兼容的语法
- 文档错误

补丁文件修复这些问题以确保后续处理能正确进行。

### Q3: 为什么需要两个版本的 SDK (ArkTS 和 TypeScript)?
**A**: 
- **ArkTS 版本** (API 12+): 支持新特性，用于生成现代化的 Peer 代码
- **TypeScript 版本** (API 11): 保持向后兼容，支持旧项目

### Q4: absolute:sdk 的作用是什么?
**A**: 
1. 解决模块循环依赖问题
2. 简化类型解析
3. 使 IDL 生成更准确
4. 提高编译性能

### Q5: IDL 生成后的用途?
**A**: IDL 是语言无关的中间表示，后续可以从 IDL 生成:
- ArkTS Peer 类
- TypeScript Peer 类
- Kotlin 绑定
- Cangjie 绑定
- C++ 桥接代码

---

## 总结

第一部分（SDK 准备阶段）的四个命令协同工作，完成了从原始 SDK 到标准化 IDL 的转换：

| 命令 | 输入 | 输出 | 核心作用 |
|------|------|------|----------|
| **1. libarkts:reinstall:regenerate** | Panda SDK | libarkts 编译产物 | 准备 ArkTS 工具链 |
| **2. download:sdk** | Git 仓库 URL | sdk-patched-arkts + sdk-patched | 获取并处理官方 SDK |
| **3. absolute:sdk** | sdk-patched-arkts | absolute-sdk-patched-arkts | 转换为绝对导入 |
| **4. run:sdk** | absolute-sdk-patched-arkts | etsgen/out/idl/*.idl | 生成 IDL 定义 |

这四步为后续的 Peer 代码生成奠定了坚实的基础，确保了类型安全和多语言支持。

---

*文档生成日期: 2025-10-21*
*IDLize 版本: 2.1.7*

