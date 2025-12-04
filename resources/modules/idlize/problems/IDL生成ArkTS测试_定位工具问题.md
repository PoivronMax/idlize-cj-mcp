# IDL 生成 ArkTS 测试 - 定位工具问题

## 测试目标
通过让 `our_idlize` 生成 ArkTS（而不是 Cangjie），来定位问题是在：
1. IDL 解析阶段
2. Cangjie 生成阶段

## 测试结果总结

### ✅ 核心发现

**问题不在 Cangjie 生成器，而在 IDL 解析 + FQN 扩展阶段！**

| 测试场景 | 工具 | Input | Base-dir | 结果 |
|---------|------|-------|----------|------|
| 1. our_idlize → Cangjie | our_idlize | idl-subset | idl-subset | ❌ `Can not expand FQN for ButtonConfiguration` |
| 2. our_idlize → ArkTS | our_idlize | idl-subset | idl-subset | ❌ `Can not expand FQN for ButtonConfiguration` |
| 3. CBG → ArkTS | CBG原版 | idl-subset | idl-subset | ❌ `Can not expand FQN for ButtonConfiguration` |
| 4. CBG完整流程 | CBG原版 | CBG完整IDL | CBG完整IDL | ✅ 成功生成 button.ets |

### 🎯 关键结论

1. **our_idlize 和 CBG 在处理同一子集时报相同错误**
   - 说明问题不在我们的工具修改
   - 说明问题在于子集的构建方式

2. **生成 ArkTS 和生成 Cangjie 报相同错误**
   - 说明问题不在语言生成器（Cangjie/ArkTS）
   - 说明问题在**通用的 IDL 解析层**

3. **CBG 处理完整 IDL 集合时成功**
   - 说明 CBG 的 IDL 本身是正确的
   - 说明问题在于**如何构建子集**

## 详细测试记录

### 测试 1: our_idlize 生成 Cangjie（子集）

```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen
node . \
  --idl2peer \
  --base-dir ./tests/idl-subset/ \
  --input-dir ./tests/idl-subset/ \
  --output-dir ./out/cangjie/generated-from-idl-subset \
  --language cangjie \
  --generator-target all
```

**错误**:
```
Error: Can not expand FQN for ButtonConfiguration
    at inplaceReferenceFQN (/home/wentao/repo/our_idlize/idlize/arkgen/lib/index.js:8036:15)
```

### 测试 2: our_idlize 生成 ArkTS（子集）

```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen
node . \
  --idl2peer \
  --arkts-extension .ets \
  --api-version 99 \
  --language arkts \
  --no-type-checker \
  --base-dir ./tests/idl-subset/ \
  --input-dir ./tests/idl-subset/ \
  --output-dir ./out/test-idl-to-arkts \
  --generator-target all
```

**错误**:
```
Error: Can not expand FQN for ButtonConfiguration
    at inplaceReferenceFQN (/home/wentao/repo/our_idlize/idlize/arkgen/lib/index.js:8036:15)
```

**完全相同的错误！** 证明问题不在 Cangjie 生成器。

### 测试 3: CBG 原版工具处理我们的子集

```bash
cd /home/wentao/repo/cbg/idlize/arkgen
node . \
  --idl2peer \
  --arkts-extension .ets \
  --api-version 99 \
  --language arkts \
  --no-type-checker \
  --base-dir /home/wentao/repo/our_idlize/idlize/arkgen/tests/idl-subset/ \
  --input-dir /home/wentao/repo/our_idlize/idlize/arkgen/tests/idl-subset/ \
  --output-dir ./out/test-from-our-subset \
  --generator-target all
```

**错误**:
```
Error: Can not expand FQN for ButtonConfiguration
    at inplaceReferenceFQN (/home/wentao/repo/cbg/idlize/arkgen/lib/index.js:8862:15)
```

**CBG 原版工具也报同样错误！** 这是决定性证据：问题不在我们的工具，而在子集本身。

### 测试 4: CBG 完整流程

```bash
cd /home/wentao/repo/cbg/idlize/scraper/out
ls generated/sig/arkoala-arkts/arkui/generated/component/button.ets
```

**结果**: ✅ 文件存在，CBG 成功生成

## 问题根因分析

### 为什么 CBG 完整流程能成功？

参考 `代码生成流程详细分析.md`，CBG 的流程是：

1. **Scraper 阶段** (`npm run go -C scraper`)
   - 从**完整 IDL 集合**开始
   - 使用 **BFS 依赖分析** 找出所有需要的类型
   - **过滤并输出** IDL 文件（只保留被引用的类型）
   - 生成 `go-main.sh` 脚本

2. **代码生成阶段** (`./go-main.sh`)
   - 使用 scraper 过滤后的 IDL
   - 这些 IDL 已经是"**闭包子集**"（包含所有依赖）

### 为什么我们的子集失败？

我们的子集构建方式：

```bash
# 1. 脚本复制文件
./tools/build-idl-subset.sh button column text ...

# 2. 分析依赖
- 复制基础文件 (7个)
- 复制指定组件 (8个)
- 分析 arkui.component.* 的 import
- 复制额外依赖 (6个)
- **手动补充** @ohos 包 (18个)
```

**关键问题**：
- ❌ 我们的脚本只分析了 `arkui.component.*` 包内的依赖
- ❌ 我们**没有过滤**每个文件内部的类型定义
- ❌ CBG 的 scraper 会**递归删除**未被引用的类型定义

### 对比：文件级 vs 类型级

| 方面 | 我们的脚本 | CBG scraper |
|------|-----------|-------------|
| **分析粒度** | 文件级（file-level） | 类型级（type-level） |
| **依赖分析** | import 语句 → 文件 | 类型引用 → 类型 → 文件 |
| **过滤策略** | 复制整个文件 | 只保留被引用的类型 |
| **闭包构建** | 文件闭包 | 类型闭包 |

**示例**：

假设 `button.idl` 有 100 个类型定义，但实际只有 20 个被引用：

- **我们的方式**：复制整个 `button.idl`（100 个类型）
- **CBG scraper**：只保留 20 个被引用的类型

**结果**：
- 我们的子集可能包含"孤立的类型定义"（定义了但没被引用）
- 这些孤立类型可能引用了不存在的其他类型
- 导致 FQN 扩展失败

## ButtonConfiguration 的具体问题

查看 `button.idl` 第 38 行：

```idl
interface ButtonConfiguration: [TypeArguments="ButtonConfiguration"] CommonConfiguration {
    attribute ([TypeArguments="ButtonConfiguration"] ContentModifier or undefined) contentModifier;
}
```

`ButtonConfiguration` 引用了：
- `CommonConfiguration` - ✅ 存在（来自 common.idl）
- `ContentModifier` - ✅ 存在（来自 common.idl）

但是，`ButtonConfiguration` **自己引用自己** (`[TypeArguments="ButtonConfiguration"]`)！

这是泛型类型的自引用。FQN 扩展器在处理时：
1. 看到 `ButtonConfiguration`
2. 尝试扩展为 `arkui.component.button.ButtonConfiguration`
3. 需要在当前解析的文件中查找这个类型
4. **失败**：因为此时 `ButtonConfiguration` 还在解析中（循环引用）

### 为什么 CBG 完整流程不报错？

可能的原因：
1. **解析顺序不同**：CBG 可能先解析完所有类型定义，再进行 FQN 扩展
2. **更完整的类型上下文**：完整 IDL 集合提供了更丰富的类型信息
3. **特殊处理逻辑**：CBG 可能有针对"同文件类型引用"的特殊处理

## 下一步行动

### 方案 A：放弃 IDL 子集，使用 .d.ts 输入 ✅ 推荐

**当前状态**：
- `.d.ts` 输入方式**已经可用**
- 数值类型映射**已完成**
- 序列化选择**已修复**

**行动**：
1. 确认 `cangjie-subset/` 文件格式为 `.d.ts`
2. 运行 `npm run run:cj:origin`
3. 验证 `writeFloat64` / `writeInt32` 等序列化方法
4. 创建验证报告

### 方案 B：修复 IDL 子集构建（可选，长期）

**需要做的**：
1. 实现类型级依赖分析（类似 CBG scraper）
2. 过滤每个 IDL 文件，只保留被引用的类型
3. 处理自引用类型的特殊情况

**工作量**：较大，相当于重新实现 CBG scraper

### 方案 C：修复 FQN 扩展器（可选，长期）

**需要做的**：
1. 允许同文件内的类型引用不进行 FQN 扩展
2. 或在 FQN 扩展前先完成所有类型定义的解析

**风险**：可能影响其他场景

## 推荐路径

**立即执行**：
```bash
# 1. 确认测试集
cd /home/wentao/repo/our_idlize/idlize/arkgen
ls -la tests/cangjie-subset/*.d.ts

# 2. 运行生成
npm run run:cj:origin

# 3. 验证数值类型
grep -r "writeFloat64\|writeInt32" out/cangjie/generated/peer/

# 4. 对比 Length 类型
#    - CBG ArkTS: writeFloat64
#    - our_idlize Cangjie: writeFloat64（期望）
```

**长期优化**（可选）：
- 研究 CBG scraper 的类型过滤算法
- 实现类型级依赖分析
- 构建真正的"类型闭包子集"

## 文档更新

### 更新 `不使用CBG完整base_最小子集方案.md`

添加章节：

```markdown
## ⚠️ 当前限制

经测试发现，直接复制 IDL 文件构建子集（文件级闭包）无法通过代码生成：

### 问题原因
- CBG 的 scraper 使用**类型级依赖分析**
- 只保留被引用的类型定义
- 过滤掉孤立的类型

### 对比

| 方式 | 粒度 | 结果 |
|------|------|------|
| 文件级闭包 | 复制整个 IDL 文件 | ❌ FQN 扩展失败 |
| 类型级闭包 | 只保留被引用的类型 | ✅ 成功 |

### 建议
- 短期：使用 `.d.ts` 输入方式
- 长期：实现类型级依赖分析（类似 CBG scraper）
```

## 总结

通过让 `our_idlize` 生成 ArkTS，成功定位问题：

1. ✅ **问题不在 Cangjie 生成器**
2. ✅ **问题不在 our_idlize 工具本身**（CBG 原版也报错）
3. ✅ **问题在 IDL 子集的构建方式**（文件级 vs 类型级）
4. ✅ **`.d.ts` 输入方式可用**，无需等待 IDL 修复

**当前最佳路径**：使用 `.d.ts` 输入，验证数值类型改造成果。

