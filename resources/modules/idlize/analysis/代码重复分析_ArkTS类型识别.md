# 代码重复分析 - ArkTS 类型识别

## 🔍 问题发现

在实现方案 B.3.1 时，**ArkTS 类型映射逻辑出现了重复定义**。

---

## 📊 重复代码对比

### 文件 1: `idlize/arkgen/src/ArkTSTypeRecognizer.ts`

```typescript
const ARKTS_TO_IDL_MAPPING: Record<string, string> = {
  'double':   'f64',
  'float32':  'f32',
  'int':      'i32',
  'int32':    'i32',
  'int64':    'i64',
  'uint32':   'u32',
  'uint64':   'u64',
};

export function mapArkTSToIDLTypeName(arktsType: string): string {
  return ARKTS_TO_IDL_MAPPING[arktsType] || arktsType;
}
```

**特点**：
- ✅ 返回 `string` 类型（类型名称）
- ✅ 独立模块，可复用
- ⚠️ 但实际**没有被使用**

---

### 文件 2: `idlize/libohos/src/IDLVisitor.ts`

```typescript
private readonly ARKTS_TO_IDL_TYPE_MAP: Record<string, idl.IDLPrimitiveType> = {
    'double': idl.IDLF64Type,
    'float32': idl.IDLF32Type,
    'int': idl.IDLI32Type,
    'int32': idl.IDLI32Type,
    'int64': idl.IDLI64Type,
    'uint32': idl.IDLU32Type,
    'uint64': idl.IDLU64Type,
}

private mapArkTSTypeToIDL(arktsType: string): idl.IDLPrimitiveType | undefined {
    return this.ARKTS_TO_IDL_TYPE_MAP[arktsType]
}
```

**特点**：
- ✅ 返回 `idl.IDLPrimitiveType`（实际的 IDL 类型对象）
- ✅ 直接在 Parser 中使用
- ✅ **这是实际生效的代码**

---

## 🎯 问题分析

### 1. 重复的映射关系

| ArkTS 类型 | 文件 1 返回 | 文件 2 返回 | 实际使用 |
|-----------|-----------|-----------|---------|
| `double` | `'f64'` (字符串) | `idl.IDLF64Type` (对象) | 文件 2 ✅ |
| `int` | `'i32'` (字符串) | `idl.IDLI32Type` (对象) | 文件 2 ✅ |
| `int64` | `'i64'` (字符串) | `idl.IDLI64Type` (对象) | 文件 2 ✅ |

### 2. 文件 1 的问题

`ArkTSTypeRecognizer.ts` 虽然导出了函数，但：
- ❌ **完全没有被导入和使用**
- ❌ 返回类型是 `string`，不是 `idl.IDLType`
- ❌ 无法直接在 Parser 中使用

### 3. 实际使用情况

在 `IDLVisitor.ts` 中的实际调用：

```typescript
// 第 1305 行
const arktsType = this.mapArkTSTypeToIDL(typeName)
if (arktsType) {
    return arktsType  // 返回 idl.IDLPrimitiveType
}
```

**使用的是文件 2 的 `mapArkTSTypeToIDL`，而不是文件 1 的函数！**

---

## 💡 优化方案

### 方案 A：删除 `ArkTSTypeRecognizer.ts`（推荐）

**理由**：
1. ✅ 该文件完全没有被使用
2. ✅ 映射逻辑已经在 `IDLVisitor.ts` 中完整实现
3. ✅ `IDLVisitor` 需要返回 `idl.IDLPrimitiveType`，不是字符串
4. ✅ 减少维护成本

**修改**：
```bash
# 删除文件
rm idlize/arkgen/src/ArkTSTypeRecognizer.ts

# 提交时只需要：
git add idlize/libohos/src/IDLVisitor.ts
```

---

### 方案 B：重构统一（不推荐）

如果要保留 `ArkTSTypeRecognizer.ts`，需要大量修改：

```typescript
// ArkTSTypeRecognizer.ts
import * as idl from '../../core/src/idl'

const ARKTS_TO_IDL_TYPE_MAP: Record<string, idl.IDLPrimitiveType> = {
    'double': idl.IDLF64Type,
    // ...
}

export function mapArkTSToIDLType(arktsType: string): idl.IDLPrimitiveType | undefined {
    return ARKTS_TO_IDL_TYPE_MAP[arktsType]
}
```

然后在 `IDLVisitor.ts` 中：
```typescript
import { mapArkTSToIDLType } from '../../arkgen/src/ArkTSTypeRecognizer'

// 使用导入的函数
const arktsType = mapArkTSToIDLType(typeName)
```

**问题**：
- ⚠️ 增加模块依赖复杂度
- ⚠️ `libohos` 依赖 `arkgen`，架构不清晰
- ⚠️ 为一个简单的映射表增加不必要的抽象

---

## 🎯 推荐做法

### ✅ 方案 A - 删除 `ArkTSTypeRecognizer.ts`

**原因**：
1. Parser (`IDLVisitor`) 需要直接返回 IDL 类型对象
2. 映射逻辑简单，不需要单独模块
3. 保持代码简洁，避免过度设计

**实施**：
```bash
cd /home/wentao/repo/our_idlize

# 删除未使用的文件
rm idlize/arkgen/src/ArkTSTypeRecognizer.ts

# 只提交实际修改
git add idlize/libohos/src/IDLVisitor.ts
git commit -m "feat(parser): 支持 ArkTS 扩展数值类型

- 在 IDLVisitor 中识别 ArkTS 数值类型
- 支持 double, int, int32, int64, uint32, uint64, float32
- 直接映射到 IDL 原始类型
"
```

---

## 📝 代码审查要点

### 保留的代码（IDLVisitor.ts）

```typescript
// ✅ 保留这部分
private readonly ARKTS_TO_IDL_TYPE_MAP: Record<string, idl.IDLPrimitiveType> = {
    'double': idl.IDLF64Type,
    'float32': idl.IDLF32Type,
    'int': idl.IDLI32Type,
    'int32': idl.IDLI32Type,
    'int64': idl.IDLI64Type,
    'uint32': idl.IDLU32Type,
    'uint64': idl.IDLU64Type,
}

private mapArkTSTypeToIDL(arktsType: string): idl.IDLPrimitiveType | undefined {
    return this.ARKTS_TO_IDL_TYPE_MAP[arktsType]
}

// 使用
if (ts.isTypeReferenceNode(type)) {
    const typeName = type.typeName.getText()
    const arktsType = this.mapArkTSTypeToIDL(typeName)
    if (arktsType) {
        return arktsType
    }
    // ...
}
```

### 删除的代码（ArkTSTypeRecognizer.ts）

```typescript
// ❌ 删除整个文件
// 理由：完全没有被使用，且返回类型不符合需求
```

---

## 🎉 优化效果

### Before
- 2 个文件
- 重复的映射逻辑
- 未使用的模块
- 混淆的职责

### After
- 1 个文件
- 清晰的实现
- 无冗余代码
- 明确的职责（Parser 负责类型识别）

---

## 📊 总结

| 方面 | Before | After | 改进 |
|------|--------|-------|------|
| 文件数量 | 2 个 | 1 个 | -50% |
| 代码行数 | ~110 行 | ~50 行 | -55% |
| 重复逻辑 | 是 | 否 | ✅ |
| 维护成本 | 高 | 低 | ✅ |
| 架构清晰度 | 模糊 | 清晰 | ✅ |

**结论**：删除 `ArkTSTypeRecognizer.ts`，只保留 `IDLVisitor.ts` 中的实现。

