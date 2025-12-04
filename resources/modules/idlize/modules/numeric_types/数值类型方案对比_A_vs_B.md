# 数值类型精确化方案对比：A vs B

## 📅 日期
2025-10-27

---

## 🎯 问题背景

**核心问题**：`.d.ts` 文件只有 `number` 类型，无法区分 `double`、`int32`、`int64` 等精确类型

**目标**：生成的 Cangjie 代码中使用精确的数值类型（`Float64`, `Int32` 等）

---

## 📊 方案对比总览

| 方案 | 输入源 | 类型来源 | 状态 | 推荐度 |
|------|--------|---------|------|--------|
| **方案 A** | `.d.ts` | 手动标注 + 推断 | ✅ 已实施 | ⭐⭐⭐ |
| **方案 B.3** | `.d.ets` | 自动提取 | ⏳ 设计中 | ⭐⭐⭐⭐⭐ |
| ~~CBG IDL~~ | CBG IDL | CBG 生成 | ❌ 不可行 | ❌ |

---

## 方案 A：移除推断逻辑 + 直接映射

### 核心思路
1. 移除 `CJNumberConversion.ts` 的自动推断
2. 假设所有 `number` 都是 `double`
3. 手动标注特殊情况（如 `zIndex: int`）

### 技术实现

**类型映射**：
```typescript
// CJTypeMapper.ts
function mapPrimitiveType(tsType: string): string {
  const mapping = {
    'number': 'f64',      // 默认所有 number → f64
    'string': 'String',
    'boolean': 'Bool',
  };
  return mapping[tsType] || tsType;
}
```

**手动标注**：
```typescript
// 特殊情况需要在代码中标注
interface MyInterface {
  zIndex: number;  // @cj-type i32
  opacity: number; // 默认 f64
}
```

### 优点
- ✅ **已实施完成**
- ✅ 实现简单，修改范围小
- ✅ 立即可用

### 缺点
- ❌ **不精确**：假设所有 number 都是 double
- ❌ **需要手动标注**：特殊类型（int32 等）需要人工维护
- ❌ **维护成本高**：SDK 更新时需要同步更新标注
- ❌ **无法自动验证**：可能遗漏需要标注的地方

### 适用场景
- 快速验证流程
- 大部分参数确实是 double 的情况
- 短期过渡方案

---

## 方案 B.3：构建类型定义数据库（推荐）⭐

### 核心思路
1. 解析 `.d.ets` 文件，提取精确的类型定义
2. 构建类型数据库：`Length → string | double | Resource`
3. 自动选择优选类型：`Length → double → f64`

### 技术实现

**第一步：构建类型数据库**
```typescript
// 解析 units.d.ets
export type Length = string | double | Resource;
export type Padding = Length | EdgeWidths;

// 生成数据库
{
  'Length': {
    definition: 'string | double | Resource',
    primitiveTypes: ['string', 'double'],
    preferredType: 'double'  // 自动选择
  },
  'Padding': {
    definition: 'Length | EdgeWidths',
    primitiveTypes: ['double'],  // 递归解析
    preferredType: 'double'
  }
}
```

**第二步：类型解析**
```typescript
// 输入：button.d.ets
default fontSize(value: Length): this;

// 查询数据库
typeDB['Length'].preferredType  // → 'double'

// 生成 IDL
{
  name: 'fontSize',
  type: 'f64'  // ✅ 精确！
}
```

**第三步：序列化代码**
```cangjie
// 生成的 Cangjie 代码
public func fontSize(value: Float64): ButtonAttribute {
  writer.writeDouble(value)  // ✅ 正确的 writer 方法
}
```

### 优点
- ✅ **100% 精确**：直接从 `.d.ets` 提取类型
- ✅ **自动化**：无需手动标注
- ✅ **可维护**：SDK 更新自动同步
- ✅ **可验证**：类型数据库可导出检查
- ✅ **不依赖 CBG IDL**：避开包冲突问题

### 缺点
- ⚠️ 需要开发类型数据库
- ⚠️ 需要处理复杂类型（泛型、条件类型）
- ⚠️ 需要处理循环依赖

### 适用场景
- **生产环境** ✅
- 需要高精度类型
- 长期维护的项目

---

## 🔍 详细对比

### 1. 类型精度

#### 方案 A
```typescript
// 输入：.d.ts
interface ButtonAttribute {
  fontSize(value: number): this;    // ❓ number 是什么？
  zIndex(value: number): this;      // ❓ number 是什么？
}

// 输出：假设都是 double
fontSize: Float64  // ⚠️ 可能正确
zIndex: Float64    // ❌ 应该是 Int32
```

#### 方案 B.3
```typescript
// 输入：.d.ets
interface ButtonAttribute {
  fontSize(value: Length): this;    // Length = string | double | Resource
  zIndex(value: int32): this;       // ✅ 明确是 int32
}

// 输出：精确类型
fontSize: Float64  // ✅ 从 Length → double → f64
zIndex: Int32      // ✅ 从 int32 → i32
```

---

### 2. 维护成本

#### 方案 A
```typescript
// SDK 更新后
interface NewComponent {
  newProp(value: number): this;  // ❓ 需要检查是 double 还是 int？
}

// 需要人工：
// 1. 查看文档
// 2. 添加标注
// 3. 更新代码
```

#### 方案 B.3
```typescript
// SDK 更新后
// .d.ets 文件
interface NewComponent {
  newProp(value: double): this;  // ✅ 类型已明确
}

// 自动：
// 1. 重新解析 .d.ets
// 2. 更新类型数据库
// 3. 生成正确代码
```

---

### 3. 序列化正确性

#### 方案 A
```cangjie
// fontSize 假设为 double
public func fontSize(value: Float64) {
  writer.writeDouble(value)  // ✅ 正确（碰巧）
}

// zIndex 假设为 double
public func zIndex(value: Float64) {
  writer.writeDouble(value)  // ❌ 错误！应该是 writeInt32
}
```

#### 方案 B.3
```cangjie
// fontSize 从 Length → double 解析
public func fontSize(value: Float64) {
  writer.writeDouble(value)  // ✅ 正确
}

// zIndex 从 int32 解析
public func zIndex(value: Int32) {
  writer.writeInt32(value)  // ✅ 正确
}
```

---

### 4. 实现复杂度

#### 方案 A
```
修改文件：2 个
- CJTypeMapper.ts（移除推断逻辑）
- CJSerializationGenerator.ts（更新 writer 选择）

工作量：1 天 ✅
风险：低
```

#### 方案 B.3
```
新增文件：3 个
- TypeDatabase.ts（类型数据库）
- DETSTypeResolver.ts（类型解析器）
- ArkTSTypeMapper.ts（类型映射）

修改文件：1 个
- typescript-idl.ts（集成类型解析器）

工作量：3-5 天 ⚠️
风险：中（需要处理边界情况）
```

---

### 5. 错误处理

#### 方案 A
```typescript
// 错误 1: 忘记标注
interface MyInterface {
  count: number;  // 应该是 int32，但没标注
}
// 结果：生成错误的 Float64 + writeDouble

// 错误 2: 标注错误
interface MyInterface {
  opacity: number;  // @cj-type i32  ❌ 标注错了
}
// 结果：生成错误的 Int32 + writeInt32
```

#### 方案 B.3
```typescript
// 错误 1: .d.ets 类型定义错误
export type Length = string | int32 | Resource;  // ❌ 应该是 double
// 结果：类型数据库会记录错误
// 优点：可以导出数据库验证

// 错误 2: 循环依赖
export type A = B | string;
export type B = A | number;
// 结果：检测到循环依赖，抛出错误
// 优点：有明确的错误提示
```

---

## 💡 推荐策略

### 短期（本周）：使用方案 A
**理由**：
- ✅ 已经实施完成
- ✅ 可以立即验证流程
- ✅ 覆盖大部分常见情况

**行动**：
1. 运行 `npm run run:cj:origin`
2. 检查生成的代码
3. 验证 `writeDouble` 的使用

### 中期（下周）：实施方案 B.3
**理由**：
- ✅ 提供 100% 精确的类型
- ✅ 自动化，无需人工维护
- ✅ 长期可维护

**行动**：
1. 创建 TypeDatabase 原型
2. 测试基础类型解析
3. 逐步替换方案 A

### 长期：完全迁移到方案 B.3
**目标**：
- 所有类型都从 `.d.ets` 自动提取
- 移除所有手动标注
- 自动化测试覆盖

---

## 📈 迁移路径

### 第 1 阶段：并行运行（1-2 周）
```
┌─────────────┐
│ .d.ts 输入  │
└──────┬──────┘
       │
       ├──→ 方案 A：假设 number = double ──→ 生成代码 A
       │
       └──→ 方案 B.3：解析 .d.ets ──→ 生成代码 B
                                       │
                                       └──→ 对比验证
```

### 第 2 阶段：验证正确性（1 周）
- 对比两个方案生成的代码
- 找出差异（主要是 int 类型）
- 确认方案 B.3 的准确性

### 第 3 阶段：完全切换（1 天）
- 移除方案 A 的假设逻辑
- 启用方案 B.3 作为默认
- 更新文档和测试

---

## 🎯 成功标准

### 方案 A 成功标准
- [ ] 所有 `fontSize`, `width`, `height` 等生成 `Float64`
- [ ] 序列化使用 `writeDouble`
- [ ] 编译通过
- ⚠️ **但无法保证所有类型都正确**

### 方案 B.3 成功标准
- [ ] 类型数据库包含所有类型定义
- [ ] `Length` → `double` → `f64` ✅
- [ ] `zIndex` → `int32` → `i32` ✅
- [ ] 序列化方法 100% 正确
- [ ] 自动化测试覆盖所有类型

---

## 📚 相关文档

- `方案A_完整修复计划.md` - 方案 A 详细文档
- `方案B_直接解析DETS精确类型.md` - 方案 B 详细文档
- `CBG_IDL输入源_完整调研报告.md` - CBG IDL 方案（已否决）

---

## 🎓 最终建议

### 立即行动：验证方案 A
```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen
npm run run:cj:origin
```

检查生成的代码中：
- `fontSize: Float64` ✅
- `writer.writeDouble(fontSize)` ✅

### 本周计划：启动方案 B.3
1. 创建 `TypeDatabase.ts`
2. 解析 `units.d.ets`
3. 测试类型提取

### 下周目标：完整实施方案 B.3
- 支持所有 ArkTS 类型
- 100% 自动化
- 替代方案 A

---

**文档版本**：1.0  
**日期**：2025-10-27  
**结论**：短期用 A，长期用 B.3 ⭐

