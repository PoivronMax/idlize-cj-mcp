# Union 参数序列化修复方案

## 一、背景与问题

### 1.1 工作目标

统一 Cangjie 生成的 **Peer 层**和 **Native 层**在处理 Union 参数时的序列化策略，确保每个 Union 分支都按 buffer `(ptr?, buffer, length)` 调用 FFI，实现与 NativeModule 侧的参数格式一致。

### 1.2 问题现象

#### 现象 1：Union 分支序列化不一致

在 `scrollBarWidth(Float64|String)` 方法中：
- **Float64 分支**：直接传参，不序列化
- **String 分支**：写入 buffer 序列化

这导致 FFI 层参数数量不匹配，运行时出错。

**期望行为**：两个分支都应该序列化到 buffer 中，格式为 `RuntimeType.OBJECT + selector + payload`。

#### 现象 2：静态方法缺少必要参数

`TextFieldOps.textFieldOpsSetWidth(pointer node, optional Length|LayoutPolicy value)` 的生成代码中：
- FFI 调用缺少 `node` 参数
- 导致参数传递错误

**期望行为**：`node` 等直传参数应保持在参数列表开头，不应被强制序列化。

### 1.3 根本原因分析

经过代码追踪和日志分析，定位到以下根因：

1. **标记丢失问题**
   - Peer 层的 `typeConvertor` 默认按类型判断是否需要序列化
   - Union 展开后，分支变成普通原始类型（如 `Float64`）
   - 原始的 Union 上下文标记丢失 → `useArray=false`

2. **分支处理逻辑不统一**
   - NativeModule 侧 FFI 已统一成 `(ptr?, buffer, length)` 签名
   - Peer 层仍按类型分支处理，导致不一致

3. **直传参数处理错误**
   - `node`/`pointer` 类型参数应保持直传
   - 当前逻辑在某些场景下被错误序列化或遗漏

## 二、影响范围

### 2.1 受影响的组件

所有使用了 **Union 类型参数**的 ArkUI 组件方法，包括但不限于：

- `Scrollable.scrollBarWidth(Float64|String)`
- `TextField.width(Length|LayoutPolicy)`
- 其他包含 Union 参数的组件属性方法

### 2.2 影响的代码层次

| 层次 | 影响 |
|------|------|
| **Peer 层** | 参数序列化逻辑、方法重载生成 |
| **Native FFI 层** | 函数签名、参数解析 |
| **运行时** | 参数传递错误、类型不匹配崩溃 |

### 2.3 错误表现

- 运行时参数数量不匹配错误
- FFI 调用失败
- 类型检查错误
- 潜在的内存访问问题

## 三、修复收益

### 3.1 功能完整性

✅ 确保所有 Union 类型参数都能正确传递到 Native 层  
✅ 支持 Union 类型的所有分支组合  
✅ 与 ArkTS 的行为保持一致

### 3.2 代码质量

✅ 统一序列化策略，消除特殊分支处理  
✅ 类型安全：编译期就能发现参数不匹配问题  
✅ 代码生成逻辑更清晰、可维护

### 3.3 长期维护

✅ 降低后续 Union 类型支持的开发成本  
✅ 减少因参数传递导致的运行时错误  
✅ 为其他复杂类型的序列化提供参考模式

## 四、设计目标

### 4.1 核心原则

**Union 分支强制 buffer 原则**：
- 所有 Union 分支必须写入 buffer：`RuntimeType.OBJECT + selector + payload`
- 无论分支是 `Float64`、`String` 还是复杂类型

**非 Union 参数保持原规则**：
- `node`、`ptr` 等参数继续直接传递
- 不受 Union 序列化影响

### 4.2 标记传播策略

标记应落在 **IDL 类型对象**上，在 TypeConvertor 构建时识别：

```typescript
// Union 展开阶段
clonedParam.type.__isUnionBranchParameter = true;

// TypeConvertor 识别
if (type.__isUnionBranchParameter) {
    convertor.useArray = true;  // 强制 buffer
}
```

### 4.3 参数装配规则

Peer 层中参数装配逻辑：
1. 保留直传参数（如 `node`）在参数列表开头
2. Buffer 参数紧随其后
3. 只在 buffer 之后附加其他序列化参数

## 五、技术实现方案

### 5.1 涉及核心代码区

| 模块 | 文件 | 关注点 |
|------|------|--------|
| **Peer 生成** | `libohos/src/peer-generation/printers/PeersPrinter.ts` | `generateUnionOverloads`、`writePeerMethod` 中的序列化与参数拼装逻辑 |
| **Native FFI** | `libohos/src/peer-generation/printers/NativeModulePrinter.ts` | FFI 函数名去重、参数顺序拼装 |
| **类型转换** | `core/src/peer-generation/PeerLibrary.ts` | `typeConvertor` 内的 `useArray` 判定 |
| **Union 展开** | `libohos/src/peer-generation/PeersCollector.ts`<br>`arkgen/src/printers/PeersPrinter.ts` | Union 参数的分支生成与标记继承 |

### 5.2 实现步骤

#### 步骤 1：在 Union 展开时添加标记

**文件**：`PeersCollector.ts` 或 Union 展开逻辑所在文件

```typescript
function expandUnionParameter(param: Parameter, unionType: UnionType): Parameter[] {
    return unionType.branches.map(branchType => {
        const clonedParam = cloneParameter(param);
        clonedParam.type = branchType;
        
        // 🔥 关键：标记这是 Union 分支参数
        clonedParam.type.__isUnionBranchParameter = true;
        
        return clonedParam;
    });
}
```

#### 步骤 2：TypeConvertor 识别标记

**文件**：`core/src/peer-generation/PeerLibrary.ts`

```typescript
export function typeConvertor(type: IDLType, ...): TypeConvertor {
    const convertor = new TypeConvertor();
    
    // 🔥 优先检查 Union 分支标记
    if (type.__isUnionBranchParameter) {
        convertor.useArray = true;
        convertor.type = '...';  // 设置合适的 buffer 类型
        return convertor;
    }
    
    // 原有的类型判断逻辑...
    if (isComplexType(type)) {
        convertor.useArray = true;
    }
    
    return convertor;
}
```

#### 步骤 3：Peer 层参数装配

**文件**：`libohos/src/peer-generation/printers/PeersPrinter.ts`

```typescript
private writePeerMethod(method: PeerMethod) {
    const directPassParams = [];  // node, ptr 等
    const bufferParams = [];      // 需要序列化的
    
    for (const param of method.params) {
        const state = this.getParameterState(param);
        
        if (state.useArray) {
            // 序列化到 buffer
            bufferParams.push(param);
        } else {
            // 直接传递
            directPassParams.push(param);
        }
    }
    
    // 生成 FFI 调用：directPassParams + buffer + length
    const ffiArgs = [
        ...directPassParams.map(p => p.name),
        'buffer.buffer',
        'buffer.size'
    ];
}
```

#### 步骤 4：Native FFI 函数去重

**文件**：`libohos/src/peer-generation/printers/NativeModulePrinter.ts`

确保同一个 Union 方法的多个分支不会生成重复的 FFI 函数：

```typescript
private generateFFIFunction(method: PeerMethod) {
    const baseName = method.originalName;  // 使用原始名称
    
    // 检查是否已生成
    if (this.generatedFFIFunctions.has(baseName)) {
        return;
    }
    
    // 统一生成 (ptr?, buffer, length) 签名
    this.writeln(`@_foreign("C")`);
    this.writeln(`func ${baseName}(buffer: UnsafeMutablePointer<UInt8>, length: Int64) { }`);
    
    this.generatedFFIFunctions.add(baseName);
}
```

### 5.3 关键约束

1. **类型标记必须持久化**：从 Union 展开到 TypeConvertor 构建全程保持
2. **参数顺序固定**：`directParams → buffer → length`
3. **FFI 函数名唯一**：避免重复生成
4. **直传参数不序列化**：`node`、`pointer` 等不受影响

## 六、验证方法

### 6.1 验证文件

在 `cjv2` 目录下检查生成的 Cangjie 代码：

#### 验证点 1：`ArkScrollableCommonMethodPeer.cj`

```cj
// ✅ 正确：两个分支都序列化
public func scrollBarWidth(scrollBarWidth: Float64) {
    let buffer = writeBuffer((writer) => {
        writer.writeObject((innerWriter) => {
            innerWriter.writeNumber(0)  // selector 0
            innerWriter.writeNumber(scrollBarWidth)
        })
    })
    NativeModule.scrollableScrollBarWidth(this.nodePtr, buffer.buffer, buffer.size)
}

public func scrollBarWidth(scrollBarWidth: String) {
    let buffer = writeBuffer((writer) => {
        writer.writeObject((innerWriter) => {
            innerWriter.writeNumber(1)  // selector 1
            innerWriter.writeString(scrollBarWidth)
        })
    })
    NativeModule.scrollableScrollBarWidth(this.nodePtr, buffer.buffer, buffer.size)
}
```

**检查项**：
- ✅ Float64 分支使用 `writeBuffer`
- ✅ String 分支使用 `writeBuffer`
- ✅ 两个分支都调用同一个 FFI：`NativeModule.scrollableScrollBarWidth`
- ✅ FFI 参数：`nodePtr, buffer, size`

#### 验证点 2：`TextFieldOps.cj`

```cj
// ✅ 正确：静态方法包含 node 参数
public static func textFieldOpsSetWidth(node: UnsafeMutablePointer<CjOpaqueNode>, value: Length) {
    let buffer = writeBuffer((writer) => {
        writer.writeObject((innerWriter) => {
            innerWriter.writeNumber(0)
            innerWriter.writeLength(value)
        })
    })
    NativeModule.textFieldOpsSetWidth(node, buffer.buffer, buffer.size)
}
```

**检查项**：
- ✅ FFI 调用包含 `node` 参数
- ✅ 参数顺序：`node, buffer, size`
- ✅ Union 分支正确序列化

### 6.2 自动化验证

编写测试脚本检查生成代码：

```bash
#!/bin/bash
# verify_union_serialization.sh

echo "检查 scrollBarWidth Float64 分支..."
if grep -A 5 "scrollBarWidth(scrollBarWidth: Float64)" cjv2/src/peers/ArkScrollableCommonMethodPeer.cj | grep -q "writeBuffer"; then
    echo "✅ Float64 分支正确序列化"
else
    echo "❌ Float64 分支未序列化"
    exit 1
fi

echo "检查 TextFieldOps 包含 node 参数..."
if grep "textFieldOpsSetWidth(node," cjv2/src/peers/TextFieldOps.cj | grep -q "buffer.buffer"; then
    echo "✅ node 参数正确传递"
else
    echo "❌ node 参数缺失"
    exit 1
fi

echo "✅ 所有验证通过"
```

### 6.3 对比验证

将生成的代码与 `cjv2` 仓库中的正确版本进行 diff 对比：

```bash
# 对比 scrollBarWidth 方法
diff -u \
  cjv2/src/peers/ArkScrollableCommonMethodPeer.cj \
  <新生成的路径>/ArkScrollableCommonMethodPeer.cj

# 对比 TextFieldOps
diff -u \
  cjv2/src/peers/TextFieldOps.cj \
  <新生成的路径>/TextFieldOps.cj
```

## 七、落地步骤

### Phase 1：代码修改（预计 1-2 天）

- [ ] **Step 1.1**：在 Union 展开逻辑中添加 `__isUnionBranchParameter` 标记
  - 文件：`PeersCollector.ts` 或相关展开逻辑
  - 验证：打印日志确认标记已设置

- [ ] **Step 1.2**：修改 `PeerLibrary.typeConvertor` 识别标记
  - 文件：`core/src/peer-generation/PeerLibrary.ts`
  - 验证：确认 Union 分支的 `useArray=true`

- [ ] **Step 1.3**：调整 `PeersPrinter.writePeerMethod` 参数装配
  - 文件：`libohos/src/peer-generation/printers/PeersPrinter.ts`
  - 验证：直传参数在前，buffer 参数在后

- [ ] **Step 1.4**：确保 NativeModule FFI 函数去重
  - 文件：`libohos/src/peer-generation/printers/NativeModulePrinter.ts`
  - 验证：同名方法只生成一个 FFI

### Phase 2：编译与验证（预计半天）

- [ ] **Step 2.1**：清理并重新编译
  ```bash
  cd /home/wentao/repo/our_idlize/idlize
  pnpm clean
  pnpm build
  ```

- [ ] **Step 2.2**：运行代码生成
  ```bash
  # 生成 Cangjie Peer 代码
  pnpm run generate:cangjie
  ```

- [ ] **Step 2.3**：执行验证脚本
  ```bash
  bash verify_union_serialization.sh
  ```

- [ ] **Step 2.4**：手动检查关键文件
  - `ArkScrollableCommonMethodPeer.cj`
  - `TextFieldOps.cj`

### Phase 3：回归测试（预计 1 天）

- [ ] **Step 3.1**：运行单元测试
  ```bash
  pnpm test
  ```

- [ ] **Step 3.2**：运行集成测试（如果有）
  - 测试 Union 参数的各个分支
  - 测试静态方法参数传递

- [ ] **Step 3.3**：运行时验证
  - 在 Cangjie 环境中运行生成的代码
  - 验证 FFI 调用无崩溃

### Phase 4：文档与提交（预计半天）

- [ ] **Step 4.1**：更新设计文档
  - 记录修改的文件和原因
  - 更新架构图（如果需要）

- [ ] **Step 4.2**：提交代码
  ```bash
  git add .
  git commit -m "fix: 统一 Union 参数序列化策略，确保所有分支都使用 buffer 传递"
  ```

- [ ] **Step 4.3**：Code Review
  - 重点检查类型标记的传播路径
  - 验证参数顺序的正确性

## 八、风险评估

### 8.1 潜在风险

| 风险 | 影响 | 缓解措施 |
|------|------|----------|
| **标记丢失** | Union 分支仍不序列化 | 添加调试日志跟踪标记传播 |
| **参数顺序错误** | FFI 调用崩溃 | 编写参数顺序验证测试 |
| **FFI 函数重复** | 编译错误 | 使用 Set 去重 |
| **影响非 Union 参数** | 现有功能退化 | 充分的回归测试 |

### 8.2 回滚方案

如果修改导致严重问题，可以快速回滚：

```bash
git reset --hard HEAD~1
pnpm build
```

同时保留当前正确版本的 `cjv2` 作为参考基准。

## 九、后续优化

修复完成后，可以考虑以下优化：

1. **抽象 Union 序列化逻辑**
   - 提取公共的 `writeUnionBranch` 函数
   - 减少代码重复

2. **完善类型标记机制**
   - 为其他复杂类型场景（如 Nullable、Optional）提供类似标记
   - 建立统一的类型上下文传播机制

3. **增强 FFI 生成器**
   - 自动推导 FFI 签名
   - 减少手工维护

4. **生成调试信息**
   - 在生成的代码中添加注释说明参数来源
   - 便于排查问题

## 十、附录

### 10.1 当前仓库状态

- **Commit**: `629f43e9c temp for ets`
- **分支**: 主分支（已执行 `git reset --hard HEAD` 和 `git clean -fd`）
- **工作区**: 干净，无未提交的修改

### 10.2 参考文件

- **正确示例**：`/home/wentao/repo/cjv2/src/peers/`
  - `ArkScrollableCommonMethodPeer.cj`
  - `TextFieldOps.cj`
  
- **关键源码**：`/home/wentao/repo/our_idlize/idlize/libohos/src/`
  - `peer-generation/printers/PeersPrinter.ts`
  - `peer-generation/printers/NativeModulePrinter.ts`
  - `../core/src/peer-generation/PeerLibrary.ts`

### 10.3 相关文档

- `arkts序列化机制分析.md`
- `Cangjie_vs_ArkTS_序列化能力对比分析.md`
- `Union类型展开问题分析与修复.md`

---

**文档版本**: v1.0  
**创建日期**: 2025-10-29  
**负责人**: 开发团队  
**状态**: 待实施

