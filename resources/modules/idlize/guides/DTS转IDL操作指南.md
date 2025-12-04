# DTS 转 IDL 操作指南

**日期**: 2025-10-21  
**参考文档**: 《SDK准备阶段详细分析.md》

---

## 🎯 两种场景

### 场景 1: 使用 CBG 官方 SDK（推荐）✅

**适用情况**: 
- 需要完整的鸿蒙 SDK
- 与 CBG 团队保持一致
- 生产环境使用

### 场景 2: 转换自定义 dts 文件

**适用情况**:
- 测试和验证
- 自定义类型定义
- 快速原型开发

---

## 📋 场景 1: 使用 CBG 生成的 IDL（推荐）

**我们当前的选择** ✅

### 为什么推荐？

1. **类型准确**: CBG 已经正确处理了 `number` → `f64/i32` 的转换
2. **经过验证**: CBG 的 ArkTS 生成已验证 IDL 正确性
3. **保持一致**: 与 ArkTS 使用完全相同的 IDL
4. **省时省力**: 无需自己运行转换流程

### 直接使用 CBG 的 IDL

```bash
# CBG 生成的 IDL 位置
SOURCE=/home/wentao/repo/cbg/idlize/scraper/out/idl

# 我们已经提取的测试子集
SUBSET=/home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-idl-subset

# 直接使用即可！
cd /home/wentao/repo/our_idlize/idlize/arkgen
node arkgen \
  --idl2peer \
  --language cangjie \
  --input-files $(find $SUBSET -name "*.idl") \
  --output-dir out/cangjie-test
```

### ✅ 已完成工作

- [x] TODO 7: 已从 CBG IDL 提取测试子集（27 个文件）
- [x] 验证类型明确性（f64, i32 等）
- [x] 100% 覆盖美团实际使用组件

**下一步**: 直接使用这些 IDL 文件进行代码生成（TODO 4-8）

---

## 📋 场景 2: 自己转换 dts → idl（备用方案）

### 前提条件

如果你确实需要自己转换 dts 文件，需要先准备环境。

### 完整流程（4个步骤）

#### 步骤 1: 准备 ArkTS 工具链

```bash
cd /home/wentao/repo/cbg/idlize

# 重新安装并生成 libarkts
npm run libarkts:reinstall:regenerate -C etsgen
```

**作用**:
- 安装 Panda SDK（ArkTS 运行时）
- 生成 ArkTS 类型绑定
- 编译 C++ Native 模块
- 编译 TypeScript 代码

**耗时**: 约 5-10 分钟

**输出**:
- `external/ui2abc/libarkts/lib/` - 编译后的 JS 代码
- `external/ui2abc/libarkts/native/build/` - Native 模块

#### 步骤 2: 下载并处理 SDK（可选）

```bash
# 如果需要完整 SDK
npm run download:sdk
```

**作用**:
- 下载官方 interface_sdk-js
- 应用补丁修复已知问题
- 生成 ArkTS 和 TypeScript 两个版本

**耗时**: 约 10-15 分钟（首次）

**可跳过**: 如果只转换自己的 dts 文件

#### 步骤 3: 转换为绝对路径（可选）

```bash
# 只有使用完整 SDK 时需要
npm run absolute:sdk
```

**作用**:
- 将相对导入转换为包名导入
- 生成 arktsconfig.json

**可跳过**: 处理自定义 dts 时

#### 步骤 4: 执行 dts → idl 转换 ⭐

**这是核心步骤！**

##### 4.1 转换完整 SDK

```bash
cd /home/wentao/repo/cbg/idlize

# 转换整个 SDK
npm run run:sdk -C etsgen
```

实际执行:
```bash
node etsgen \
  --ets2idl \
  --output-dir ./out/idl \
  --base-dir ../sdk-patched-arkts/api \
  --input-dir ../sdk-patched-arkts/api
```

##### 4.2 转换自定义 dts 文件

```bash
cd /home/wentao/repo/cbg/idlize/etsgen

# 清理输出
rimraf ./out

# 编译 etsgen（如果未编译）
npm run compile

# 转换指定的 dts 文件
node . \
  --ets2idl \
  --output-dir ./out/custom-idl \
  --base-dir /home/wentao/repo/our_idlize/idlize/arkgen/tests/ui_subset \
  --input-dir /home/wentao/repo/our_idlize/idlize/arkgen/tests/ui_subset
```

**参数说明**:
- `--ets2idl`: 执行 ETS/DTS 到 IDL 的转换
- `--output-dir`: IDL 文件输出目录
- `--base-dir`: 计算相对路径的基准目录
- `--input-dir`: 输入的 dts 文件目录

##### 4.3 转换单个文件

```bash
node etsgen \
  --ets2idl \
  --output-dir ./out/single \
  --input-files /path/to/your/file.d.ts
```

---

## 🔍 转换示例

### 输入: text.d.ts

```typescript
declare interface TextAttribute {
    fontSize(value: number | string | Resource): this;
    selection(selectionStart: number, selectionEnd: number): this;
}
```

### 输出: text.idl

```idl
package arkui.component.text;

interface TextAttribute {
    this fontSize((f64 or String or Resource) value);
    this selection(i32 selectionStart, i32 selectionEnd);
};
```

### 关键转换规则

| TypeScript 类型 | IDL 类型 | 说明 |
|----------------|---------|------|
| `number` | `f64` 或 `i32` | 根据上下文判断 |
| `string` | `String` | 字符串 |
| `boolean` | `boolean` | 布尔值 |
| `void` | `void` | 空类型 |
| `T[]` | `sequence<T>` | 数组 |
| `Record<K,V>` | `record<K,V>` | 字典 |
| `T \| U` | `(T or U)` | 联合类型 |
| `T?` | `[Optional] T` | 可选属性 |

---

## 📊 对比：两种方案

| 方面 | 使用 CBG IDL | 自己转换 |
|------|-------------|----------|
| **准备时间** | ✅ 0（已完成） | ❌ 15-25分钟 |
| **类型准确性** | ✅ 已验证 | ⚠️ 需要验证 |
| **一致性** | ✅ 与 ArkTS 一致 | ⚠️ 可能不同 |
| **维护成本** | ✅ 低（CBG 维护） | ❌ 高（自己维护） |
| **灵活性** | ⚠️ 受限于 CBG | ✅ 完全控制 |
| **适用场景** | ✅ 生产环境 | ⚠️ 测试验证 |

---

## 🚀 推荐方案

### 当前项目：使用 CBG IDL ✅

```bash
# 1. 已完成：提取 IDL 子集
✅ /home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-idl-subset/

# 2. 下一步：TODO 4 - 验证 IDL 类型信息
cd /home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-idl-subset
grep -r "f64\|i32\|f32" arkui/component/text.idl

# 3. 下一步：TODO 5-6 - 修改代码生成器
# 4. 下一步：TODO 8 - 使用 IDL 生成 Cangjie 代码
```

### 为什么不自己转换？

1. **CBG 已经做了**: 他们的 IDL 经过验证，类型映射正确
2. **避免重复工作**: 节省 15-25 分钟的准备时间
3. **保证一致性**: 确保 Cangjie 和 ArkTS 序列化格式完全一致
4. **降低风险**: CBG 的 IDL 已在生产环境验证

---

## 🛠️ 故障排查

### 问题 1: etsgen 编译失败

```bash
# 解决方法：重新编译依赖
cd /home/wentao/repo/cbg/idlize
npm run compile -C core
npm run compile -C libohos
npm run compile -C etsgen
```

### 问题 2: 找不到 libarkts

```bash
# 解决方法：重新安装 libarkts
npm run libarkts:reinstall:regenerate -C etsgen
```

### 问题 3: 转换后类型不对

**原因**: `number` 类型在不同上下文可能被转为 `f64` 或 `i32`

**解决方法**: 
- 方案 1: 使用 CBG 的 IDL（推荐）✅
- 方案 2: 手动调整生成的 IDL 文件

### 问题 4: 缺少依赖类型

**原因**: dts 文件引用了未包含的类型

**解决方法**:
```bash
# 方法 1: 添加缺失的 dts 文件到输入目录
# 方法 2: 使用完整 SDK 转换
npm run run:sdk -C etsgen
```

---

## 📝 总结

### ✅ 推荐做法（当前项目）

```bash
# 使用已提取的 CBG IDL 子集
SOURCE=/home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-idl-subset

# 直接用于代码生成
node arkgen --idl2peer --language cangjie --input-files $(find $SOURCE -name "*.idl")
```

**优势**:
- ✅ 0 准备时间
- ✅ 类型准确
- ✅ 与 ArkTS 一致
- ✅ 已验证可用

### ⚠️ 备用方案（仅在必要时）

如果确实需要自己转换：

```bash
# 1. 准备环境（一次性，15-25分钟）
npm run libarkts:reinstall:regenerate -C etsgen

# 2. 转换 dts → idl
node etsgen \
  --ets2idl \
  --output-dir ./out/idl \
  --input-dir /path/to/your/dts
```

---

## 🎯 下一步行动

根据《Cangjie序列化能力补齐TODO分析.md》：

- [x] **TODO 7**: 提取 IDL 子集 ✅ **已完成**
- [ ] **TODO 4**: 确认 IDL 类型信息 ⏳ **进行中**
- [ ] **TODO 5**: 实现 IDL 类型映射
- [ ] **TODO 6**: 修改 Cangjie ArgConvertor
- [ ] **TODO 8**: 使用 IDL 生成代码

**建议**: 直接使用已提取的 CBG IDL 子集，跳过 dts 转换步骤。

---

**文档创建时间**: 2025-10-21  
**适用版本**: IDLize 2.1.7

