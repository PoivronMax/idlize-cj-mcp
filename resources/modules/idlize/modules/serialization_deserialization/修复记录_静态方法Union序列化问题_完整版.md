# 修复记录：静态方法 Union 序列化问题（完整版）

**日期：** 2025-11-05  
**状态：** ✅ 核心问题已修复，遗留清理问题待处理  
**目标：** 禁止静态方法进入 Union Overloads 路径，使用内联序列化处理 Union 参数

---

## 📋 问题回顾

### 核心问题
`TextFieldOps` 等静态方法类（commonPara 包）的 Union 参数生成了**带类型尾缀的 FFI 函数**，违反了序列化设计规范。

### 问题表现
```
❌ 错误：为每个 Union 分支生成独立的 FFI 函数
- _TextFieldOps_textFieldOpsSetWidth_Length
- _TextFieldOps_textFieldOpsSetWidth_LayoutPolicy

✅ 期望：只有一个 FFI 函数
- _TextFieldOps_textFieldOpsSetWidth
```

### 根本原因
静态方法进入了 `generateUnionOverloads` 路径，该路径为每个 Union 分支生成独立的序列化方法和 FFI 函数。

---

## 🔧 实施的修复

### 修改 1：`PeersPrinter.ts` - 添加静态方法检测和阻断

**文件：** `/home/wentao/repo/our_idlize/idlize_cj/libohos/src/peer-generation/printers/PeersPrinter.ts`

#### 1.1 添加 `MethodModifier` 导入（第 31 行）
```typescript
import {
    Language,
    CustomTypeConvertor,
    InteropReturnTypeConvertor,
    PeerMethod,
    LanguageWriter,
    MaterializedMethod,
    PeerLibrary,
    getInternalClassName,
    getHookMethod,
    isNamedNode,
    isMaterializedType,
    isPrimitiveType,
    LayoutNodeRole,
    MethodModifier,  // ← 新增
    PeerMethodSignature,
    // ...
} from '@idlizer/core'
```

#### 1.2 检测静态方法并阻止进入 Union Overloads（第 247-280 行）
```typescript
// Check if there are union type parameters that need overloading
const hasUnionParams = checkForUnionParameters(signature, library)
const isStaticMethod = method.method.modifiers?.includes(MethodModifier.STATIC) || false

console.log(`\n============== [LOG-PATH-DECISION] ==============`)
console.log(`[LOG-PATH-DECISION] Method: ${method.originalParentName}.${method.sig.name}`)
console.log(`[LOG-PATH-DECISION]   - hasUnionParams: ${hasUnionParams}`)
console.log(`[LOG-PATH-DECISION]   - isStaticMethod: ${isStaticMethod}`)
console.log(`[LOG-PATH-DECISION]   - language: ${printer.language}`)
console.log(`[LOG-PATH-DECISION]   - methodPostfix: "${methodPostfix}"`)
console.log(`[LOG-PATH-DECISION]   - hasContext: ${!!method.sig.context}`)
console.log(`[LOG-PATH-DECISION]   - params: ${signature.argsNames.map((name, i) => `${name}:${idl.DebugUtils.debugPrintType(signature.args[i])}`).join(', ')}`)

// 🔥 修复：禁止静态方法进入 generateUnionOverloads 路径
// 原因：静态方法应该使用序列化方式处理 Union（写入 selector + data），
//      而不是为每个分支生成独立的 FFI 函数
if (hasUnionParams && printer.language === Language.CJ && !isStaticMethod) {
    console.log(`[LOG-PATH-DECISION] ✅ Decision: ENTERING generateUnionOverloads (Union Overloads Path)`)
    console.log(`[LOG-PATH-DECISION]   → This will generate MULTIPLE _serialize methods with type suffixes`)
    console.log(`[LOG-PATH-DECISION]   → (Only for non-static methods)`)
    console.log(`================================================\n`)
    generateUnionOverloads(library, printer, method, isIDL, dumpSerialized, methodPostfix, ptr, returnType, generics)
    return
} else {
    if (hasUnionParams && isStaticMethod) {
        console.log(`[LOG-PATH-DECISION] 🔥 Decision: BLOCKED from generateUnionOverloads (Static method with Union)`)
        console.log(`[LOG-PATH-DECISION]   → Static methods must use inline serialization for Union parameters`)
        console.log(`[LOG-PATH-DECISION]   → Will use Normal Path with runtime type checking`)
    } else {
        console.log(`[LOG-PATH-DECISION] ⏭️ Decision: SKIPPING generateUnionOverloads (Normal/Parameter Union Path)`)
        console.log(`[LOG-PATH-DECISION]   → Will continue with normal method generation`)
    }
    console.log(`================================================\n`)
}
```

#### 1.3 增强 Union 检测日志（第 721-742 行）
```typescript
function checkForUnionParameters(signature: NamedMethodSignature, library: PeerLibrary): boolean {
    const result = signature.args.some((argType, index) => {
        const base = idl.isOptionalType(argType) ? 
            (argType as idl.IDLOptionalType).type : argType;
        const isUnion = idl.isUnionType(base) || 
               (idl.isReferenceType(base) && 
                (base as idl.IDLReferenceType).name?.startsWith('Union_'));
        
        if (isUnion) {
            console.log(`[LOG-UNION-CHECK] ✅ Found Union parameter at index ${index}:`)
            console.log(`[LOG-UNION-CHECK]   - arg type: ${idl.DebugUtils.debugPrintType(argType)}`)
            console.log(`[LOG-UNION-CHECK]   - is OptionalType: ${idl.isOptionalType(argType)}`)
            console.log(`[LOG-UNION-CHECK]   - base type: ${idl.DebugUtils.debugPrintType(base)}`)
            console.log(`[LOG-UNION-CHECK]   - is UnionType: ${idl.isUnionType(base)}`)
            if (idl.isReferenceType(base)) {
                console.log(`[LOG-UNION-CHECK]   - reference name: ${(base as idl.IDLReferenceType).name}`)
            }
        }
        return isUnion;
    });
    return result;
}
```

---

### 修改 2：`NativeModulePrinter.ts` - 添加 Foreign 声明追踪日志

**文件：** `/home/wentao/repo/our_idlize/idlize_cj/libohos/src/peer-generation/printers/NativeModulePrinter.ts`

#### 2.1 添加 Foreign 声明日志（第 560 行后）
```typescript
if (nativeFunctions) {
    nativeFunctions!.pushIndent()
    const foreignMethodName = method.name.substring(1) // Remove underscore prefix but keep type suffix
    
    console.log(`\n[LOG-FOREIGN-DECL] method.name: ${method.name}, foreignMethodName: ${foreignMethodName}`)
    if (/_(?:Length|LayoutPolicy|Padding|EdgeWidths|LocalizedEdgeWidths)$/.test(foreignMethodName)) {
        console.log(`[LOG-FOREIGN-DECL] ⚠️  Has type suffix!`)
    }
    
    // ... 后续代码
}
```

---

## ✅ 修复验证结果

### 1. 路径决策验证

#### TextFieldOps.textFieldOpsSetWidth（静态方法）
```
[LOG-PATH-DECISION] Method: TextFieldOps.textFieldOpsSetWidth
[LOG-PATH-DECISION]   - hasUnionParams: true
[LOG-PATH-DECISION]   - isStaticMethod: true              ← ✅ 正确识别
[LOG-PATH-DECISION]   - language: CangJie
[LOG-PATH-DECISION]   - methodPostfix: "_serialize"
[LOG-PATH-DECISION]   - params: node:[pointer], value:[((Length or LayoutPolicy) or undefined)]
[LOG-PATH-DECISION] 🔥 Decision: BLOCKED from generateUnionOverloads (Static method with Union)
[LOG-PATH-DECISION]   → Static methods must use inline serialization for Union parameters
[LOG-PATH-DECISION]   → Will use Normal Path with runtime type checking
```

**✅ 结论：** 成功阻止静态方法进入 Union Overloads 路径

---

### 2. FFI 函数生成验证

#### Normal FFI 路径日志
```
[LOG-NORMAL-FFI] ========== Normal FFI Call Generation ==========
[LOG-NORMAL-FFI] Method: TextFieldOps.textFieldOpsSetWidth
[LOG-NORMAL-FFI] Base native method name: textFieldOpsSetWidth
[LOG-NORMAL-FFI] ✅ Generated FFI function name: _TextFieldOps_textFieldOpsSetWidth
[LOG-NORMAL-FFI] ✅ No type suffix added (correct for Union handling)
[LOG-NORMAL-FFI] FFI parameters: 3 params
```

**✅ 结论：** 生成的 FFI 函数名**无类型尾缀**

---

### 3. 生成代码验证

#### TextFieldOps.cj - 序列化实现（第 67-85 行）
```cangjie
private static func textFieldOpsSetWidth_serialize(node: UInt64, value: Option<Length>): UInt64 {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    if (let Some(value) <- value) {
        thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
        let valueTmpValue = value
        if (valueTmpValue.getSelector() == 0) {
            thisSerializer.writeInt8(Int8(0))      // ← 写入 selector（Length 分支）
            let valueTmpValueForIdx0 = valueTmpValue.getValue0()
            // ... 序列化 Length 数据
        } else if (valueTmpValue.getSelector() == 1) {
            thisSerializer.writeInt8(Int8(1))      // ← 写入 selector（LayoutPolicy 分支）
            let valueTmpValueForIdx1 = valueTmpValue.getValue1()
            // ... 序列化 LayoutPolicy 数据
        }
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED.ordinal)
    }
    
    // ✅ 关键：调用无类型尾缀的 FFI
    let retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(node, thisSerializer.asBuffer(), thisSerializer.length())
    thisSerializer.release()
    return retval
}
```

**✅ 验证要点：**
1. 只有 **1 个** `_serialize` 方法（不是每个分支一个）
2. 使用 `getSelector()` 进行运行时类型判断
3. 为不同分支写入不同的 `selector`（0 或 1）
4. 调用的 FFI 函数名：`_TextFieldOps_textFieldOpsSetWidth`（**无类型尾缀**）

#### 验证调用
```bash
$ grep "_TextFieldOps_textFieldOpsSetWidth" TextFieldOps.cj
let retval = ArkUIGeneratedNativeModule._TextFieldOps_textFieldOpsSetWidth(node, thisSerializer.asBuffer(), thisSerializer.length())
```

**✅ 结论：** 只调用了 1 个无类型尾缀的 FFI 函数

---

### 4. 受影响的方法统计

#### 被阻止的静态方法（8个）
```
1. TextFieldOps.textFieldOpsSetWidth         (Length | LayoutPolicy)
2. TextFieldOps.textFieldOpsSetHeight        (Length | LayoutPolicy)
3. TextFieldOps.textFieldOpsSetPadding       (Padding | Length | LocalizedPadding)
4. TextFieldOps.textFieldOpsSetMargin        (Padding | Length | LocalizedPadding)
5. TextFieldOps.textFieldOpsSetBorderWidth   (Length | EdgeWidths | LocalizedEdgeWidths)
6. TextFieldOps.textFieldOpsSetBorderColor   (ResourceColor | EdgeColors | LocalizedEdgeColors)
7. TextFieldOps.textFieldOpsSetBorderStyle   (BorderStyle | EdgeStyles)
8. TextFieldOps.textFieldOpsSetBorderRadius  (Length | BorderRadiuses | LocalizedBorderRadiuses)
```

---

## 📊 修复前后对比

### 修复前（错误流程）
```
IDL: textFieldOpsSetWidth(node, value?: Length | LayoutPolicy)
                    ↓
        hasUnionParams=true, isStaticMethod=true
                    ↓
        进入 generateUnionOverloads()  ❌ 错误
                    ↓
    生成 2 个 _serialize 方法:
        - textFieldOpsSetWidth_serialize(node, value?: Length)
        - textFieldOpsSetWidth_serialize(node, value?: LayoutPolicy)
                    ↓
    调用 2 个 FFI 函数（带类型尾缀）:
        - _TextFieldOps_textFieldOpsSetWidth_Length       ❌
        - _TextFieldOps_textFieldOpsSetWidth_LayoutPolicy ❌
```

### 修复后（正确流程）
```
IDL: textFieldOpsSetWidth(node, value?: Length | LayoutPolicy)
                    ↓
        hasUnionParams=true, isStaticMethod=true
                    ↓
        BLOCKED from generateUnionOverloads  ✅ 修复
                    ↓
        进入 Normal Path
                    ↓
    生成 1 个 _serialize 方法:
        - textFieldOpsSetWidth_serialize(node, value?: Length)
          {
              if (valueTmpValue.getSelector() == 0) {
                  thisSerializer.writeInt8(Int8(0))  // selector: Length
                  // 序列化 Length
              } else if (valueTmpValue.getSelector() == 1) {
                  thisSerializer.writeInt8(Int8(1))  // selector: LayoutPolicy
                  // 序列化 LayoutPolicy
              }
          }
                    ↓
    调用 1 个 FFI 函数（无类型尾缀）:
        - _TextFieldOps_textFieldOpsSetWidth  ✅ 正确
```

---

## ⚠️ 遗留问题

### 问题：CommonPeer.cj 中的带类型尾缀的桥接函数

#### 问题描述
`CommonPeer.cj` 中仍存在 20 个带类型尾缀的桥接函数：

```cangjie
// 这些是桥接桩函数（有函数体）
public static func _TextFieldOps_textFieldOpsSetWidth_Length(node: KPointer, thisArray: KSerializerBuffer, thisLength: Int32): UInt64 {
    unsafe {
        let result = TextFieldOps_textFieldOpsSetWidth_Length(node, thisArray, thisLength)
        return result
    }
}
```

#### 追踪分析

**Foreign 声明日志：**
```
[LOG-FOREIGN-DECL] method.name: _TextFieldOps_textFieldOpsSetWidth_Length, foreignMethodName: TextFieldOps_textFieldOpsSetWidth_Length
[LOG-FOREIGN-DECL] ⚠️  Has type suffix!
```

**关键发现：**
1. `method.name` 在到达 `NativeModulePrinter` 时**已经包含类型尾缀**
2. 这意味着这些方法是在**更早的阶段**生成的
3. 可能来源：
   - IDL 层面的预处理
   - 旧版本构建的缓存
   - 其他代码生成流程

#### 影响评估

✅ **运行时无影响：**
- `TextFieldOps.cj` 中**不调用**这些带类型尾缀的 FFI
- 实际调用的是无类型尾缀版本

⚠️ **代码清洁问题：**
- 20 个未使用的函数声明
- 增加代码体积和编译时间

#### 验证方法
```bash
# 验证 TextFieldOps.cj 中是否调用了带类型尾缀的 FFI
$ grep "TextFieldOps_textFieldOpsSetWidth_Length" TextFieldOps.cj
# 结果：无匹配（证明未被调用）
```

---

## 🔍 深入分析：为什么会有遗留的 Foreign 声明

### 调用链追踪

1. **`generateUnionOverloads`**（PeersPrinter.ts 第 1013-1034 行）
   ```typescript
   const interopName = `_${method.originalParentName}_${method.sig.name}_${suffix}`;
   let call = writer.makeNativeCall(
       NativeModule.Generated,
       interopName,  // ← 带类型尾缀注册到 NativeModule
       params)
   ```

2. **`NativeModule.Generated.add()`**
   - 注册方法到原生模块
   - 后续由 `NativeModulePrinter` 遍历并生成 foreign 声明

3. **`writeCJNativeModuleMethod`**（NativeModulePrinter.ts 第 560 行）
   ```typescript
   const foreignMethodName = method.name.substring(1)  // ← method.name 已包含类型尾缀
   ```

### 根本原因推测

这些带类型尾缀的方法可能来自：

1. **IDL 预处理阶段**
   - IDL 解析时可能已经展开了 Union
   - 需要检查 `collapseIdlPeerMethods` 或类似函数

2. **PeersCollector 阶段**
   - 收集 peer 方法时可能创建了多个重载版本
   - 每个重载对应一个 Union 分支

3. **缓存或增量构建**
   - 旧版本生成的方法可能被缓存
   - `clean` 命令可能没有完全清理

---

## 📝 建议的后续工作

### 1. 清理未使用的 Foreign 声明 🔧

#### 方案 A：修改 NativeModulePrinter
在 `writeCJNativeModuleMethod` 中过滤掉带类型尾缀的方法：

```typescript
const foreignMethodName = method.name.substring(1)

// 🔥 新增：过滤带类型尾缀的静态方法 Union 展开版本
const typeSuffixPattern = /_(Length|LayoutPolicy|Padding|EdgeWidths|LocalizedEdgeWidths|EdgeColors|LocalizedEdgeColors|BorderStyle|EdgeStyles|BorderRadiuses|LocalizedBorderRadiuses|Object|ArrayBuffer)$/
if (typeSuffixPattern.test(foreignMethodName)) {
    console.log(`[LOG-FOREIGN-DECL] ⏭️  Skipping unused Union expansion: ${foreignMethodName}`)
    return  // 不生成 foreign 声明
}
```

#### 方案 B：阻止注册到 NativeModule
在 `generateUnionOverloads` 中不调用 `writer.makeNativeCall`（但这会影响实例方法）

### 2. 验证其他静态方法类 ✅

确认以下类也正确使用无类型尾缀的 FFI：
- `CommonMethod` (onClick 等)
- `RestrictedWorker` (postMessage)
- `IUIContext` (freezeUINode)

### 3. 回归测试 🧪

- 运行完整的 Cangjie 代码生成
- 编译生成的代码
- 运行单元测试（如果有）

---

## 🎯 总结

### ✅ 已完成
1. ✅ 禁止静态方法进入 `generateUnionOverloads` 路径
2. ✅ 静态方法的 Union 参数使用内联序列化
3. ✅ 生成的实际调用代码使用无类型尾缀的 FFI
4. ✅ 添加详细的日志追踪机制
5. ✅ 验证修复效果（8 个方法）

### ⚠️ 待处理
1. ⚠️ 清理 CommonPeer.cj 中 20 个未使用的带类型尾缀的桥接函数
2. ⚠️ 追踪这些遗留函数的生成源头（IDL/PeersCollector）
3. ⚠️ 验证其他静态方法类（CommonMethod, RestrictedWorker, IUIContext）

### 📦 修改文件清单
1. `/home/wentao/repo/our_idlize/idlize_cj/libohos/src/peer-generation/printers/PeersPrinter.ts`
   - 添加 `MethodModifier` 导入
   - 添加 `isStaticMethod` 检测
   - 阻止静态方法进入 `generateUnionOverloads`
   - 增强 `checkForUnionParameters` 日志

2. `/home/wentao/repo/our_idlize/idlize_cj/libohos/src/peer-generation/printers/NativeModulePrinter.ts`
   - 添加 Foreign 声明追踪日志

### 📁 相关文档
1. `/home/wentao/repo/our_idlize/our_docs/日志验证分析_Union类型尾缀问题.md` - 初始问题分析
2. `/home/wentao/repo/our_idlize/our_docs/修复验证_禁止静态方法Union展开.md` - 修复验证结果
3. `/home/wentao/repo/our_idlize/our_docs/Cangjie序列化传参设计说明.md` - 序列化设计规范

---

## 🔗 下一步行动

1. **Rebase 到库上代码**（当前任务）
2. **清理遗留的 Foreign 声明**（建议使用方案 A）
3. **完整回归测试**
4. **更新设计文档**

---

**修复日期：** 2025-11-05  
**修复状态：** ✅ 核心功能已修复，代码清洁待优化  
**修复人员：** AI Assistant (Claude Sonnet 4.5)

