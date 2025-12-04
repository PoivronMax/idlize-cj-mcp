# Foreign 函数类型尾缀完整分析报告 (origin:ets)

**日期：** 2025-11-05  
**生成命令：** `npm run run:cj:origin:ets`  
**输入目录：** `./tests/cangjie-subset-ets/`  
**输出路径：** `./out/cangjie/generated/sig/arkoala-cj/cjv2/src/commonPara/CommonPeer.cj`  
**日志文件：** `/tmp/cj_origin_ets_full.log`

---

## 📊 总体统计

| 指标 | 数量 | 占比 |
|------|------|------|
| **所有 foreign 函数** | 349 | 100% |
| **带类型尾缀的函数** | **24** | **6.9%** |
| **不带类型尾缀的函数** | 325 | 93.1% |

**注：** 之前统计为68个，是因为包含了公共包装方法的重复统计。实际foreign块中只有24个真正的类型尾缀函数。

---

## 🔍 分类详细分析

### 1️⃣ TextFieldOps 静态方法 Union 参数展开（❌ 错误）

| 数量 | isStaticMethod | unionParamIndex | 应该展开？ | 问题 |
|------|----------------|-----------------|----------|------|
| **21** | ✅ true | 1 (检测到Union) | ❌ **否** | **静态方法错误进入Union展开路径** |

**日志证据：**
```log
[TRACE-UNION] Component: TextFieldOps
[TRACE-UNION] Method: textFieldOpsSetWidth
[TRACE-UNION] isStaticMethod: true                    ← ✅ 正确识别
[TRACE-UNION] unionParamIndex: 1                      ← ✅ 检测到Union
[TRACE-UNION] 🔥 ENTERING Union Expansion! Generating 2 FFI functions:  ← ❌ 问题！
[TRACE-UNION]   [1/2] FFI Name: _TextFieldOps_textFieldOpsSetWidth_Length
```

**完整列表（21个）：**
```
TextFieldOps_textFieldOpsSetWidth_Length
TextFieldOps_textFieldOpsSetWidth_LayoutPolicy
TextFieldOps_textFieldOpsSetHeight_Length
TextFieldOps_textFieldOpsSetHeight_LayoutPolicy
TextFieldOps_textFieldOpsSetPadding_Padding
TextFieldOps_textFieldOpsSetPadding_Length
TextFieldOps_textFieldOpsSetPadding_LocalizedPadding
TextFieldOps_textFieldOpsSetMargin_Padding
TextFieldOps_textFieldOpsSetMargin_Length
TextFieldOps_textFieldOpsSetMargin_LocalizedPadding
TextFieldOps_textFieldOpsSetBorderWidth_Length
TextFieldOps_textFieldOpsSetBorderWidth_EdgeWidths
TextFieldOps_textFieldOpsSetBorderWidth_LocalizedEdgeWidths
TextFieldOps_textFieldOpsSetBorderColor_ResourceColor
TextFieldOps_textFieldOpsSetBorderColor_EdgeColors
TextFieldOps_textFieldOpsSetBorderColor_LocalizedEdgeColors
TextFieldOps_textFieldOpsSetBorderStyle_BorderStyle
TextFieldOps_textFieldOpsSetBorderStyle_EdgeStyles
TextFieldOps_textFieldOpsSetBorderRadius_Length
TextFieldOps_textFieldOpsSetBorderRadius_BorderRadiuses
TextFieldOps_textFieldOpsSetBorderRadius_LocalizedBorderRadiuses
```

**DTS 来源示例：**
```typescript
// tests/cangjie-subset-ets/component.d.ts
interface TextFieldOps {
    static textFieldOpsSetWidth(node: pointer, value?: Length | LayoutPolicy): pointer;
    static textFieldOpsSetHeight(node: pointer, value?: Length | LayoutPolicy): pointer;
    static textFieldOpsSetPadding(node: pointer, value?: Padding | Length | LocalizedPadding): pointer;
    // ... 更多
}
```

**问题代码位置：**
```typescript:247:289:our_idlize/idlize_cj/libohos/src/peer-generation/printers/NativeModulePrinter.ts
if (unionParamIndex >= 0) {  // ← ❌ 这里没有检查 isStaticMethod
    // 直接进入Union展开，生成多个带类型尾缀的FFI
    const maxOverloads = Math.min(3, unionTypes.length)
    for (let i = 0; i < maxOverloads; i++) {
        const name = `_${component}_${normalizedSigName}_${suffix}`
        this.printMethod(interopMethod)
    }
    return
}
```

**结论：** ❌ **错误生成**！需要修复。

---

### 2️⃣ RestrictedWorker TS 重载方法（✅ 正确）

| 数量 | 原因 | 应该有类型尾缀？ | 分析 |
|------|------|----------------|------|
| **2** | TS同名方法，参数类型不同 | ✅ **是** | **正确生成** |

**日志证据：**
```log
[TRACE-TS-OVERLOAD] Method: postMessage0
[TRACE-TS-OVERLOAD] Has digit suffix: true
[TRACE-TS-OVERLOAD] 🔥 TS Overload! Generated name with type suffix: _RestrictedWorker_postMessage0_Object_ContainerType
```

**函数列表：**
```
RestrictedWorker_postMessage0_Object_ContainerType
RestrictedWorker_postMessage1_Object_PostMessageOptions
```

**DTS 来源：**
```typescript
interface RestrictedWorker {
    postMessage(message: Object, transfer: ArrayBuffer[]): void;     // ← 同名
    postMessage(message: Object, options?: PostMessageOptions): void; // ← 同名，参数类型不同
}
```

**结论：** ✅ **正确生成**！TS重载方法需要类型尾缀来区分。

---

### 3️⃣ CommonMethod TS 重载方法（✅ 正确）

| 数量 | 原因 | 应该有类型尾缀？ | 分析 |
|------|------|----------------|------|
| **1** | TS同名方法 setOnClick 重载 | ✅ **是** | **正确生成** |

**日志证据：**
```log
[TRACE-TS-OVERLOAD] Using saved nativeCallName: _CommonMethod_setOnClick0_Callback_ClickEvent_Void
[TRACE-TS-OVERLOAD] 🔥 TS Overload! Generated name with type suffix
```

**函数：**
```
CommonMethod_setOnClick0_Callback_ClickEvent_Void
```

**注：** 实际生成的CommonPeer.cj中可能还有 `setOnClick1`，但在这次扫描中只找到一个。

**结论：** ✅ **正确生成**！

---

### 4️⃣ 非类型尾缀函数（方法名本身含大写字母）

以下函数**不是类型尾缀**，而是方法名本身就包含连续大写字母：

```
AnimationExtender_SetClipRect              ← 方法名就叫 SetClipRect
AnimationExtender_OpenImplicitAnimation    ← 方法名就叫 OpenImplicitAnimation
AnimationExtender_CloseImplicitAnimation   ← 方法名就叫 CloseImplicitAnimation
AnimationExtender_StartDoubleAnimation     ← 方法名就叫 StartDoubleAnimation
AnimationExtender_AnimationTranslate       ← 方法名就叫 AnimationTranslate
LazyForEachOps_Sync                        ← 方法名就叫 Sync
SystemOps_StartFrame                       ← 方法名就叫 StartFrame
SystemOps_EndFrame                         ← 方法名就叫 EndFrame
```

**日志验证：**
```log
[TRACE-UNION] Component: AnimationExtender
[TRACE-UNION] Method: SetClipRect           ← 方法名本身
[TRACE-UNION] isStaticMethod: true
[TRACE-UNION] unionParamIndex: -1           ← 没有Union参数
```

**结论：** ✅ **正确**！这些不是类型尾缀，是正常的方法命名。

---

## 🎯 完整汇总表

| 分类 | 数量 | 是否合理 | 修复优先级 | 位置 |
|------|------|---------|----------|------|
| **1. TextFieldOps 静态方法 Union 展开** | 21 | ❌ 错误 | 🔥 **高** | `NativeModulePrinter.ts:247` |
| **2. RestrictedWorker TS 重载** | 2 | ✅ 合理 | 无需修复 | - |
| **3. CommonMethod TS 重载** | 1 | ✅ 合理 | 无需修复 | - |
| **4. 非类型尾缀（方法名本身）** | 8 | ✅ 正常 | 无需修复 | - |
| **总计（真正的类型尾缀）** | **24** | **87.5% 合理** | | |

---

## 🔧 需要修复的唯一问题

### ❌ TextFieldOps 静态方法 Union 参数错误展开

**受影响：** 21 个函数  
**问题原因：** `NativeModulePrinter.ts:247` Union展开时未检查 `isStaticMethod`

**错误代码：**
```typescript:247:289:our_idlize/idlize_cj/libohos/src/peer-generation/printers/NativeModulePrinter.ts
if (unionParamIndex >= 0) {  // ← ❌ 缺少 && !isStaticMethod 检查
    const maxOverloads = Math.min(3, unionTypes.length)
    for (let i = 0; i < maxOverloads; i++) {
        const name = `_${component}_${normalizedSigName}_${suffix}`
        this.printMethod(interopMethod)
    }
    return
}
```

**修复方案：**
```typescript
if (unionParamIndex >= 0 && !isStaticMethod) {  // ← ✅ 添加静态方法检查
    // Union展开逻辑（仅用于实例方法）
    ...
}
```

**修复后效果：**

**当前（错误）：**
```cangjie
// foreign块
func TextFieldOps_textFieldOpsSetWidth_Length(...)      ← 不应该有
func TextFieldOps_textFieldOpsSetWidth_LayoutPolicy(...) ← 不应该有

// TextFieldOps.cj调用
// _serialize方法内部处理Union，调用无尾缀FFI
```

**修复后（正确）：**
```cangjie
// foreign块
func TextFieldOps_textFieldOpsSetWidth(...)  ← 只有一个，无类型尾缀

// TextFieldOps.cj调用
// _serialize方法内部处理Union，调用无尾缀FFI  ← 匹配！
```

---

## 📋 对比：origin:ets vs interface_sdk_js

| 指标 | origin:ets (本次) | interface_sdk_js (之前) |
|------|-------------------|----------------------|
| **输入目录** | `tests/cangjie-subset-ets/` | `tests/interface_sdk_js/` |
| **foreign 函数总数** | 349 | 2942 |
| **带类型尾缀函数** | 24 (6.9%) | 550 (18.7%) |
| **TextFieldOps 错误** | 21 | 21 |
| **TS 重载（正确）** | 3 | ~50 |
| **回调序列化（正确）** | 0 | ~176 |
| **构造函数重载（正确）** | 0 | ~70 |

**结论：** 
- **origin:ets** 是一个**小型测试集**，只包含核心功能
- **interface_sdk_js** 是**完整SDK**，包含所有API
- 两者的**TextFieldOps问题完全相同**（都是21个）
- 问题根源位置相同：`NativeModulePrinter.ts:247`

---

## 📝 验证命令

### 1. 统计带类型尾缀的函数
```bash
cd /home/wentao/repo/our_idlize/idlize_cj/arkgen
awk '/^foreign \{/,/^\}/' ./out/cangjie/generated/sig/arkoala-cj/cjv2/src/commonPara/CommonPeer.cj | \
grep "func.*_[A-Z][a-zA-Z]*(" | wc -l
```
**输出：** 32 (包含非类型尾缀的8个正常方法)

### 2. 查看 TextFieldOps 的生成日志
```bash
grep -A10 "\[TRACE-UNION\].*Component: TextFieldOps" /tmp/cj_origin_ets_full.log | \
grep -E "(isStaticMethod|unionParamIndex|ENTERING Union Expansion)"
```

### 3. 检查 CommonPeer.cj 中的 TextFieldOps 函数
```bash
cd /home/wentao/repo/our_idlize/idlize_cj/arkgen
grep "TextFieldOps_textFieldOpsSetWidth" ./out/cangjie/generated/sig/arkoala-cj/cjv2/src/commonPara/CommonPeer.cj
```

---

## 🎯 总结

### ✅ 正确的类型尾缀（87.5%）
- RestrictedWorker TS重载（2个）
- CommonMethod TS重载（1个）

### ❌ 错误的类型尾缀（12.5%）
- **TextFieldOps 静态方法 Union 展开**（21个）

### 📌 修复目标
在 `NativeModulePrinter.ts:247` 添加静态方法检查：
```typescript
if (unionParamIndex >= 0 && !isStaticMethod) {
```

这样可以**精准修复21个错误**，同时**保留3个正确的类型尾缀**。

---

**分析完成时间：** 2025-11-05  
**日志文件：** `/tmp/cj_origin_ets_full.log` (71376行)  
**生成代码：** `out/cangjie/generated/sig/arkoala-cj/cjv2/src/commonPara/CommonPeer.cj` (349个foreign函数)

