# Detailed Analysis of the Code Generation Flow (Part One: SDK Preparation)

## Overview

According to the official documentation, generating the target code is divided into two major parts:
1. First part: Download and abstract the SDK (focus of this document)
2. Second part: Generate Peer code from IDL

The following covers four key commands in part one.

## Quick overview: from SDK preparation to code generation

### Part One (SDK preparation)
```bash
npm run libarkts:reinstall:regenerate -C etsgen
npm run download:sdk
npm run absolute:sdk
npm run run:sdk -C etsgen
```

### Part Two (generate Peer code)
```bash
npm run go -C scraper
cd scraper/out
./go-main.sh
```

### Chained execution example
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

## Command Execution Order

```bash
# Command 1: Reinstall and regenerate libarkts
npm run libarkts:reinstall:regenerate -C etsgen

# Command 2: Download the SDK
npm run download:sdk

# Command 3: Convert to absolute-path SDK
npm run absolute:sdk

# Command 4: Generate IDL
npm run run:sdk -C etsgen
```

---

## Command 1: libarkts:reinstall:regenerate

### How to run
```bash
npm run libarkts:reinstall:regenerate -C etsgen
```

### Where it is defined
`etsgen/package.json`:
```json
"libarkts:reinstall:regenerate": "cd ../external/ui2abc/libarkts && npm run reinstall:regenerate && npm run compile && npm run compile:plugins"
```

### What it actually does

#### Step 1: Reinstall the Panda SDK
```bash
cd external/ui2abc/libarkts
npm run panda:sdk:reinstall
```
- Clean old Panda SDK: `rimraf node_modules`
- Install a new version: `PANDA_SDK_VERSION=next npm run panda:sdk:install`
- Panda SDK path: `../../incremental/tools/panda/node_modules/@panda/sdk`

#### Step 2: Regenerate libarkts code
```bash
npm run regenerate
```
Runs:
```bash
rimraf -rf src/generated
arktscgen --panda-sdk-path ${PANDA_SDK_PATH} \
  --output-dir ../ \
  --options-file ./generator/options.json5 \
  --no-initialize
```

Purpose: Use `arktscgen` to generate ArkTS type bindings from the Panda SDK

#### Step 3: Check diffs
```bash
git diff --shortstat
```
Shows diffs between the newly generated code and the previous version

#### Step 4: Build libarkts
```bash
npm run compile
```
Includes two parts:
- Native build: Use Meson + C++ to build the `.node` module
- JavaScript build: Use Rollup to bundle TypeScript

#### Step 5: Build plugins
```bash
npm run compile:plugins
```
Build the ArkTS compiler plugin (printer plugin)

### Goals and deliverables

Goals:
- Prepare the latest ArkTS type system
- Generate the ETS-to-ABC (ArkTS Bytecode) toolchain

Deliverables:
- `external/ui2abc/libarkts/lib/` - built JavaScript code
- `external/ui2abc/libarkts/native/build/` - built native module
- `external/ui2abc/libarkts/src/generated/` - auto-generated ArkTS type definitions

Why this is needed:
`etsgen` depends on `@koalaui/libarkts` to parse the ArkTS type system, which is the foundation for converting `.d.ets` to IDL later.

---

## Command 2: download:sdk

### How to run
```bash
npm run download:sdk
```

### Where it is defined
`package.json` (repo root):
```json
"download:sdk": "node ./tools/download-sdk.mjs && npm run prepare:sdk"
```

### Split into two sub-steps

#### Sub-step 2.1: Download the raw SDK

Script: `tools/download-sdk.mjs`

Config file: `tools/download-sdk.json`
```json
{
    "url": "https://gitcode.com/guozejun/interface_sdk-js.git",
    "ref": "0d1f7ad86619c0e06236c6109ae70d1afc656dc3"
}
```

Execution flow:

1. Check local repository
   ```bash
   # Target location: idlize/interface_sdk-js
   if (!exists(interface_sdk-js/.git)) {
       git clone ${url} interface_sdk-js
   }
   ```

2. Handle shallow clones
   ```bash
   if (is_shallow_repository) {
       git fetch --prune --unshallow
   }
   ```

3. Clean the working directory
   ```bash
   git checkout -f
   git clean -xfd
   ```

4. Fetch updates
   ```bash
   git fetch --prune
   ```

5. Check out the specified revision
```bash
git checkout ${ref}  # check out the specified commit
```

6. Create a symlink
   ```bash
   # Link: arkgen/sdk/component -> interface_sdk-js/api/@internal/component/ets
   ln -s ../interface_sdk-js/api/@internal/component/ets arkgen/sdk/component
   # or copy on systems without symlink support
   ```

Deliverables:
- `interface_sdk-js/` - Cloned HarmonyOS official SDK repo
- `arkgen/sdk/component/` - Link to component definitions

#### Sub-step 2.2: Prepare the SDK (prepare:sdk)

Definition:
```json
"prepare:sdk": "npm run prepare:sdk -C runner"
```

What actually runs (`runner/package.json`):
```json
"prepare:sdk": "rimraf ../sdk-patched-arkts ../sdk-patched && npm run compile && node . sdk ../interface_sdk-js ../sdk-patched-arkts ../sdk-patched"
```

Executed command:
```bash
node runner sdk interface_sdk-js sdk-patched-arkts sdk-patched
```

Corresponding code (`runner/src/commands/sdk.ts`):

```typescript
export function prepareSdk({
    sdkPath,  // interface_sdk-js
    installArktsConfig,
}): PrepareSdkResult {
    // 1. Create output directories
    mkdirSync(sdk-patched-arkts, { recursive: true })
    mkdirSync(sdk-patched, { recursive: true })
    
    // 2. Copy SDK into a temp directory
    cpSync(interface_sdk-js, CLONED_SDK_DIR, { recursive: true })
    
    // 3. Apply patches
    cd CLONED_SDK_DIR
    const commit = git rev-parse HEAD  // get the current commit hash
    
    // Prefer a commit-specific patch; otherwise, use the default
    let patchFile = patches/_default.patch
    if (exists(`patches/${commit}.patch`)) {
        patchFile = `patches/${commit}.patch`
    }
    git apply ${patchFile}
    
    // 4. Run the SDK's official processing scripts
    cd CLONED_SDK_DIR/build-tools
    npm i
    
    // Generate ArkTS API (ets2)
    node build-tools/handleApiFiles.js \
        --path CLONED_SDK_DIR \
        --type ets2 \
        --output sdk-patched-arkts
    
    // Generate TypeScript API (ets)
    node build-tools/handleApiFiles.js \
        --path CLONED_SDK_DIR \
        --type ets \
        --output sdk-patched
    
    // 5. Run ArkUI Transformer
    cd CLONED_SDK_DIR/build-tools/arkui_transformer
    npm ci
    npm run compile:arkui
    
    // Transform internal component definitions
    node . \
        --input-dir sdk-patched-arkts/api/@internal \
        --target-dir sdk-patched-arkts/api/arkui/component
    
    return {
        sdkPath12: sdk-patched-arkts,  // API 12 (ArkTS)
        sdkPath11: sdk-patched,        // API 11 (TypeScript)
    }
}
```

Patch contents (`runner/patches/*.patch`):
- Fix type definition errors in the SDK
- Add missing exports
- Adjust incompatible syntax
- Different SDK versions have different patch files

SDK processing flow:

```
interface_sdk-js (raw SDK)
    ↓ [copy]
runner/out/cloned-sdk (temporary copy)
    ↓ [apply patches]
runner/out/cloned-sdk (patched)
    ↓ [handleApiFiles.js --type ets2]
sdk-patched-arkts (ArkTS API 12)
    ↓ [handleApiFiles.js --type ets]
sdk-patched (TypeScript API 11)
    ↓ [arkui_transformer]
sdk-patched-arkts/api/arkui/component (transformed component definitions)
```

### Goals and deliverables

Goals:
1. Obtain the official SDK source code for HarmonyOS
2. Apply necessary patches to fix known issues
3. Produce two variants of the SDK:
   - ArkTS version (API 12+)
   - TypeScript version (API 11)
4. Convert component definitions into a normalized format

Deliverables:
- `interface_sdk-js/` - raw SDK (pinned revision)
- `sdk-patched-arkts/` - patched and processed ArkTS SDK
  ```
  sdk-patched-arkts/
  ├── api/
  │   ├── @ohos.*.d.ets           # OHOS API
  │   ├── arkui/
  │   │   ├── component/          # component definitions
  │   │   └── runtime-api/        # runtime APIs
  │   └── @internal/              # internal APIs
  ```
- `sdk-patched/` - patched and processed TypeScript SDK

Why this is needed:
- The official SDK may contain errors or be incomplete
- We need a normalized format for downstream processing
- Separate ArkTS and TypeScript variants

---

## Command 3: absolute:sdk

### How to run
```bash
npm run absolute:sdk
```

### Where it is defined
`package.json` (repo root):
```json
"absolute:sdk": "npm run absolute:sdk -C runner"
```

### What actually runs
`runner/package.json`:
```json
"absolute:sdk": "rimraf ../absolute-sdk-patched-arkts && npm run compile && node . absolute-sdk ../sdk-patched-arkts ../absolute-sdk-patched-arkts"
```

### Execution logic

Script: `runner/src/commands/absoluteSdk.ts`

```typescript
export function absoluteSdk({
    preparedSdk12,           // sdk-patched-arkts
    absolutePreparedSdk12,   // absolute-sdk-patched-arkts
}): void {
    // 1. Copy the API directory (exclude @internal)
    fs.cpSync(
        sdk-patched-arkts/api,
        absolute-sdk-patched-arkts/api,
        { recursive: true }
    )
    fs.rmSync(absolute-sdk-patched-arkts/api/@internal)
    
    // 2. Rewrite all relative imports to package-name imports
    for (const file of allFiles(absolute-sdk-patched-arkts/api/**/*.d.ets)) {
        const content = readFile(file).replaceAll(
            /^(import|export) .* from ['\"](.*)['\"];?$/gm,
            (all, type, from) => {
                if (!from.startsWith('.'))  // skip non-relative imports
                    return all
                    
                // Convert relative path to package name
                // e.g. from '../module' -> from 'api.module'
                const absolutePath = resolve(file, '..', from)
                const relativePath = relative(apiPath, absolutePath)
                return all.replace(from, pathToPackage(relativePath))
            }
        )
        writeFile(file, content)
    }
    
    // 3. Generate arktsconfig.json
    const arktsconfig = {
        "compilerOptions": {
            "package": "api",
            "baseUrl": "./api",
            "outDir": "./build",
            "paths": {
                // Generate a path mapping for every file
                // e.g. "@ohos.app.ability.common" -> "./api/@ohos.app.ability.common"
            }
        },
        "include": ["./api/**/*.ets"]
    }
    
    // 4. Fill in the path mappings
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

### Conversion example

#### Before (sdk-patched-arkts)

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

#### After (absolute-sdk-patched-arkts)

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

### Goals and deliverables

Goals:
1. Eliminate relative path dependencies: all imports use package names instead of relative paths
2. Simplify module resolution: unified `arktsconfig.json` path mappings
3. Facilitate IDL generation: absolute imports clarify type references

Deliverables:
- `absolute-sdk-patched-arkts/` - SDK with absolute imports
  - Every `import from './xxx'` becomes `import from 'package.name'`
  - Includes a complete `arktsconfig.json` path mapping
  - `@internal` directory removed (internal APIs)

Why this is needed:
- Resolve circular dependencies: relative imports are prone to cycles
- Improve readability: package-name imports are clearer
- Optimize type resolution: TypeScript compiler resolves absolute paths faster
- Prepare for IDL generation: later `etsgen` needs explicit module references

---

## Command 4: run:sdk (Generate IDL)

### How to run
```bash
npm run run:sdk -C etsgen
```

### Where it is defined
`etsgen/package.json`:
```json
"run:sdk": "rimraf ./out && npm run compile && node . --ets2idl --output-dir ./out/idl --base-dir ../sdk-patched-arkts/api --input-dir ../sdk-patched-arkts/api"
```

### Execution flow

#### Step 1: Clean output directory
```bash
rimraf ./out
```

#### Step 2: Build etsgen
```bash
npm run compile
# Internally runs:
# npm run -C ../core compile
# npm run -C ../libohos compile
# tsc -b . && rollup -c
```

Build order:
1. `core` - core type system and IDL library
2. `libohos` - OHOS-specific tools
3. `etsgen` itself

#### Step 3: Execute ETS → IDL conversion
```bash
node etsgen \
    --ets2idl \
    --output-dir ./out/idl \
    --base-dir ../sdk-patched-arkts/api \
    --input-dir ../sdk-patched-arkts/api
```

Core logic (`etsgen/src/app.ts`):

```typescript
export function etsgen(argv: string[]) {
    const options = parseArgs(argv)
    
    if (options.ets2idl) {
        // 1. Scan input files
        const detsInputFiles = scanInputDirs(
            inputDirs,
            (it) => it.endsWith("d.ets"),
            true
        ).concat(inputFiles)
        
        // 2. Perform conversion
        generateFromSts({
            inputFiles: detsInputFiles,
            baseDir: options.baseDir,
            outDir: options.outputDir,
            etsConfigPath: options.etsConfig,
            traceStatus: options.traceStatus,
            config: readConfig(options.optionsFile)
        })
        
        // 3. Copy component stubs (optional)
        if (options.useComponentStubs) {
            cpSync('components_stubs', options.outputDir, { recursive: true })
        }
    }
}
```

Conversion process (`etsgen/src/generate.ts`):

```typescript
export function generateFromSts({
    inputFiles,    // all .d.ets files
    baseDir,       // sdk-patched-arkts/api
    outDir,        // etsgen/out/idl
    etsConfigPath, // etsgen/config.json
    traceStatus,
    config
}) {
    // 1. Use libarkts to parse ArkTS types
    for (const file of inputFiles) {
        const sourceFile = parseArkTSFile(file)
        
        // 2. Extract type info
        const types = extractTypes(sourceFile)
        
        // 3. Transform to IDL AST
        const idlAst = transformToIDL(types, config)
        
        // 4. Generate IDL text
        const idlContent = printIDL(idlAst)
        
        // 5. Decide output path
        const relativePath = relative(baseDir, file)
        const outputPath = join(outDir, relativePath.replace('.d.ets', '.idl'))
        
        // 6. Write file
        writeFile(outputPath, idlContent)
        
        // 7. Record trace info (optional)
        if (traceStatus) {
            recordTrace(file, outputPath, types)
        }
    }
}
```

### Conversion example

#### Input: sdk-patched-arkts/api/@ohos.base.d.ets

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

#### Output: etsgen/out/idl/@ohos.base.idl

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

### Type conversion rules

| ArkTS Type | IDL Type | Notes |
|-----------|---------|------|
| `number` | `i32` / `f64` | Depends on context |
| `string` | `String` | String |
| `boolean` | `boolean` | Boolean |
| `void` | `void` | Void |
| `T[]` | `sequence<T>` | Array |
| `Record<K, V>` | `record<K, V>` | Dictionary |
| `T | U` | `(T or U)` | Union |
| `T?` | `[Optional] T` | Optional property |
| `class C<T>` | `[TypeParameters="T"] interface C` | Generic class |
| `(args) => ret` | `callback = ret (args)` | Function type |

### Goals and deliverables

Goals:
1. Convert ArkTS type definitions to a language-agnostic IDL
2. Preserve complete type information
3. Standardize interface definitions

Deliverables:
- `etsgen/out/idl/` - the complete IDL definitions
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

Why this is needed:
- Language-agnostic: IDL is independent of any programming language
- Foundation for multi-language codegen: can generate TypeScript, Kotlin, Cangjie, etc. from IDL
- Type safety: preserves full generics and constraints
- Documentation: IDL is clear and easy to read/maintain

---

## Overall flowchart

```
┌─────────────────────────────────────────────────────────────┐
│ Command 1: libarkts:reinstall:regenerate                    │
│ Goal: Prepare ArkTS type system and compiler toolchain      │
├─────────────────────────────────────────────────────────────┤
│ - Reinstall Panda SDK (ArkTS runtime)                       │
│ - Generate ArkTS type bindings with arktscgen               │
│ - Build C++ native module                                   │
│ - Build TypeScript code and plugins                         │
└────────────────────┬────────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────────────────────┐
│ Command 2: download:sdk                                     │
│ Goal: Obtain and prepare the official SDK                   │
├─────────────────────────────────────────────────────────────┤
│ Sub-step 2.1: Download the raw SDK                          │
│   - Clone interface_sdk-js repository                        │
│   - Checkout specified commit                                │
│   - Create symlink                                           │
│                                                              │
│ Sub-step 2.2: Prepare and process SDK (prepare:sdk)         │
│   - Apply patches to fix known issues                        │
│   - Run handleApiFiles.js to produce two variants:           │
│     - sdk-patched-arkts (ArkTS API 12)                       │
│     - sdk-patched (TypeScript API 11)                        │
│   - Run arkui_transformer to transform component definitions │
└────────────────────┬────────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────────────────────┐
│ Command 3: absolute:sdk                                     │
│ Goal: Convert to absolute-path imports                      │
├─────────────────────────────────────────────────────────────┤
│ - Copy the SDK (exclude @internal)                          │
│ - Rewrite all relative imports to package-name imports      │
│   e.g. from './common' → from '@ohos.app.ability.common'    │
│ - Generate arktsconfig.json with full path mappings         │
└────────────────────┬────────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────────────────────┐
│ Command 4: run:sdk (etsgen)                                 │
│ Goal: Generate language-agnostic IDL definitions            │
├─────────────────────────────────────────────────────────────┤
│ - Scan all .d.ets files                                     │
│ - Parse ArkTS types using libarkts                          │
│ - Convert to WebIDL-compatible IDL format                   │
│ - Emit etsgen/out/idl/**/*.idl                              │
└─────────────────────────────────────────────────────────────┘
                     │
                     ▼
              ┌──────────┐
              │ IDL Files│ ← First part completed
              └──────────┘
                     │
                     ▼
              ┌──────────────────┐
              │ Second part:     │
              │ Peer codegen     │
              │ (arkgen + scraper)│
              └──────────────────┘
```

---

## Key directory structure changes

### Before execution
```
idlize/
├── external/ui2abc/libarkts/  (not built)
├── interface_sdk-js/          (missing or outdated)
└── etsgen/out/                (missing)
```

### After Command 1
```
idlize/
└── external/ui2abc/libarkts/
    ├── lib/                   (built code)
    ├── native/build/          (native module)
    └── src/generated/         (generated ArkTS types)
```

### After Command 2
```
idlize/
├── interface_sdk-js/          (cloned official SDK)
├── sdk-patched-arkts/         (ArkTS SDK)
│   └── api/
│       ├── @ohos.*.d.ets
│       └── arkui/component/
└── sdk-patched/               (TypeScript SDK)
    └── api/
```

### After Command 3
```
idlize/
└── absolute-sdk-patched-arkts/  (absolute-import variant)
    ├── api/
    │   ├── @ohos.*.d.ets      (all imports use package names)
    │   └── arkui/
    └── arktsconfig.json        (path mapping config)
```

### After Command 4
```
idlize/
└── etsgen/out/idl/            (generated IDL files)
    ├── @ohos.base.idl
    ├── @ohos.app.ability.*.idl
    └── arkui/component/
        ├── button.idl
        ├── image.idl
        └── ...
```

---

## FAQs

### Q1: Why do we need libarkts?
It provides the type system and compiler APIs for ArkTS. It is the fundamental tool used to parse `.d.ets` files.

### Q2: Why apply patches?
The official SDK may contain:
- Type definition errors
- Missing exports
- Incompatible syntax
- Documentation errors

Patch files fix these issues to ensure downstream processing works correctly.

### Q3: Why two SDK variants (ArkTS and TypeScript)?
- ArkTS version (API 12+): supports newer features and is used to generate modern Peer code
- TypeScript version (API 11): backward compatibility for older projects

### Q4: What does absolute:sdk do?
1. Resolves circular dependencies
2. Simplifies type resolution
3. Makes IDL generation more accurate
4. Improves compilation performance

### Q5: What are the uses of the generated IDL?
IDL is a language-agnostic intermediate representation. From it, we can later generate:
- ArkTS Peer classes
- TypeScript Peer classes
- Kotlin bindings
- Cangjie bindings
- C++ bridge code

---

## Summary

The four commands in the first part (SDK preparation) work together to transform the raw SDK into standardized IDL:

| Command | Input | Output | Core role |
|------|------|------|----------|
| 1. libarkts:reinstall:regenerate | Panda SDK | libarkts build artifacts | Prepare ArkTS toolchain |
| 2. download:sdk | Git repo URL | sdk-patched-arkts + sdk-patched | Fetch and process the official SDK |
| 3. absolute:sdk | sdk-patched-arkts | absolute-sdk-patched-arkts | Convert to absolute imports |
| 4. run:sdk | absolute-sdk-patched-arkts | etsgen/out/idl/*.idl | Generate IDL definitions |

These four steps lay a solid foundation for subsequent Peer code generation, ensuring type safety and multi-language support.

---

Document generation date: 2025-10-21  
IDLize version: 2.1.7


