# Union 参数序列化修复 - 执行清单

> 基于完整分析文档的简化版执行指南

## 🎯 目标

让 Union 类型的所有分支（包括原始类型如 `Float64`）都能正确序列化为 buffer。

## ✅ 当前状态

- **仓库**: 已回退到干净基线 (629f43e9c)
- **测试集**: `cangjie-subset-ets/` 已创建（强类型版本）
- **参考**: `cjv2/src/peers/` (CBG 的正确实现)

## 📝 修改清单

### 文件 1: `libohos/src/peer-generation/printers/PeersPrinter.ts`

#### 添加标记函数（文件开头）

```typescript
/**
 * 标记 IDL 类型对象为 Union 分支参数
 */
function markUnionBranchType(type: idl.IDLType | undefined): void {
    if (!type || typeof type !== 'object') {
        return
    }
    ;(type as any).__isUnionBranchParameter = true
    
    // 递归标记 Optional
    if (idl.isOptionalType(type)) {
        markUnionBranchType(type.type)
    }
}
```

#### 修改点 A: "parameter union" 路径（约 L320 附近）

在生成 Union 分支方法时，标记分支类型：

```typescript
for (const unionType of unionTypes) {
    const newParams = [...parameters]
    newParams[paramIdx] = {
        ...parameters[paramIdx],
        type: unionType
    }
    
    // ✅ 添加这一行
    markUnionBranchType(unionType)
    
    // ... 生成方法的代码
}
```

#### 修改点 B: generateUnionOverloads（约 L750 附近）

在生成 Union 重载时，标记分支类型：

```typescript
unionBranches.forEach((branchType, branchIndex) => {
    const newArgs = method.sig.args.map(arg => arg.type)
    newArgs[unionParamIndex] = branchType
    
    // ✅ 添加这一行
    markUnionBranchType(branchType)
    
    // ... 生成重载的代码
})
```

---

### 文件 2: `core/src/peer-generation/PeerLibrary.ts`

#### 修改 typeConvertor 函数（约 L50-100）

在函数开头添加标记检查：

```typescript
export function typeConvertor(
    idlType: idl.IDLType,
    language: Language,
    // ... 其他参数
): ArgTypeConvertor {
    // ✅ 添加这段检查（在所有其他判断之前）
    const isUnionBranch = !!(idlType as any).__isUnionBranchParameter
    if (isUnionBranch && language === Language.CJ) {
        // Union 分支参数强制序列化
        return {
            useArray: true,
            idlType,
            param: '',  // 根据实际参数名填充
            isOut: false,
            // ... 其他必要字段
        }
    }
    
    // 原有的类型判断逻辑保持不变
    if (idl.isPrimitiveType(idlType)) {
        return {
            useArray: false,
            // ...
        }
    }
    // ...
}
```

---

## 🧪 验证步骤

### 1. 编译并生成代码

```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen

# 编译修改
cd ../libohos && npm run compile
cd ../core && npm run compile  
cd ../arkgen

# 生成 Cangjie 代码
npm run run:cj:origin:ets
```

### 2. 检查关键文件

#### A. 检查 scrollBarWidth 的 Float64 分支

```bash
cat out/cangjie/generated/sig/arkoala-cj/cjv2/src/peers/ArkScrollableCommonMethodPeer.cj | grep -A 10 "scrollBarWidthAttribute(value: Float64)"
```

**预期看到**:
```cangjie
let thisSerializer: SerializerBase = SerializerBase.hold()
thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)
thisSerializer.writeInt8(Int8(0))
thisSerializer.writeFloat64(value)  // ✅ 关键！
```

#### B. 检查 FFI 签名

```bash
grep "_ScrollableCommonMethod_setScrollBarWidth" out/cangjie/generated/sig/arkoala-cj/cjv2/src/nativeModule/ArkUIGeneratedNativeModule.cj
```

**预期看到**:
```cangjie
func _ScrollableCommonMethod_setScrollBarWidth(
    ptr: KPointer, 
    thisArray: KSerializerBuffer, 
    thisLength: Int32
)
```

#### C. 对比正确实现

```bash
diff -u \
    /home/wentao/repo/cjv2/src/peers/ArkScrollableCommonMethodPeer.cj \
    out/cangjie/generated/sig/arkoala-cj/cjv2/src/peers/ArkScrollableCommonMethodPeer.cj
```

**预期**: 序列化逻辑应该一致（可能有细微的变量命名差异）

### 3. 编译测试

```bash
cd out/cangjie/generated
cjc build
```

**预期**: 无编译错误

---

## 🔍 调试技巧

### 如果 Float64 仍然不序列化

1. **检查标记是否生效**:
   ```typescript
   // 在 markUnionBranchType 中添加日志
   console.log('[markUnionBranchType] Marking type:', idlType)
   ```

2. **检查 typeConvertor 是否识别**:
   ```typescript
   // 在 typeConvertor 中添加日志
   console.log('[typeConvertor] isUnionBranch:', isUnionBranch, 'type:', idlType)
   ```

3. **检查参数转换器**:
   ```typescript
   // 在 writePeerMethod 中添加日志
   argConvertors.forEach((c, i) => {
       console.log(`[Param ${i}] useArray=${c.useArray}, type=${c.idlType}`)
   })
   ```

### 如果 TextFieldOps 缺少 node 参数

检查是否意外强制序列化了所有参数：
```bash
grep "textFieldOpsSetWidth" out/cangjie/generated/sig/arkoala-cj/cjv2/src/commonPara/TextFieldOps.cj
```

**预期**: `node` 参数应该直接传递，不在 buffer 中。

---

## ⚠️ 注意事项

### ✅ 应该做的

- 只标记 Union 分支的类型对象
- 在 `typeConvertor` 中检查标记
- 保持其他参数的默认行为

### ❌ 不应该做的

- ~~在 method 或 peerMethod 上添加标记~~
- ~~强制所有非指针参数序列化~~
- ~~检查 `idl.isUnionType()`（展开后不再是 UnionType）~~
- ~~修改 NativeModule 层的序列化逻辑~~

---

## 📊 成功标准

- ✅ `scrollBarWidth(Float64)` 使用 `writeFloat64`
- ✅ `scrollBarWidth(String)` 使用 `writeString`
- ✅ 两个分支都写入 `OBJECT` 头和 `selector`
- ✅ FFI 签名统一为 `(ptr, buffer, length)`
- ✅ `TextFieldOps` 的 `node` 参数正常传递
- ✅ 编译无错误
- ✅ 与 `cjv2` 的实现一致

---

## 📚 相关文档

- **完整分析**: [Union参数序列化问题完整分析.md](./Union参数序列化问题完整分析.md)
- **修复方案**: [修复方案_Union参数序列化一致性.md](./修复方案_Union参数序列化一致性.md)
- **序列化设计**: [Cangjie序列化传参设计说明.md](../idlize/Cangjie序列化传参设计说明.md)

---

*执行清单版本: v1.0*  
*更新日期: 2025-10-29*



