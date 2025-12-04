# 方案 B: 直接解析 .d.ets 文件中的精确数值类型

## 📅 日期
2025-10-27

---

## 🎯 核心思路

**不使用 IDL，直接从 `.d.ets` 文件中提取精确的数值类型信息！**

### 关键发现

`.d.ets` 文件中已经包含精确的数值类型：

```typescript
// 文件：ui_subset_ets/units.d.ets
export type Length = string | double | Resource;

// 文件：ui_subset_ets/button.d.ets
default fontSize(value: Length | undefined): this;
default fontWeight(value: int | FontWeight | string | undefined): this;
```

**对比 `.d.ts` 文件**：
```typescript
// 原始 .d.ts 只有 number
export type Length = string | number | Resource;
default fontSize(value: Length | undefined): this;
```

---

## 💡 方案设计

### 方案 B.1: TypeScript 解析器扩展

#### 实现思路
修改现有的 TypeScript 解析器，识别 ArkTS 扩展类型（`double`, `int32`, `int64`, `float32`）

#### 技术方案

**1. 扩展 TypeScript 词法分析器**

```typescript
// 在 TypeScript parser 中添加 ArkTS 类型支持
const ARKTS_NUMERIC_TYPES = [
  'double',    // 64位浮点
  'float32',   // 32位浮点  
  'int32',     // 32位整数
  'int64',     // 64位整数
  'uint32',    // 32位无符号整数
  'uint64',    // 64位无符号整数
  'int',       // 整数（可能是int32）
];

function parseTypeNode(node: ts.TypeNode): IDLType {
  if (ts.isTypeReferenceNode(node)) {
    const typeName = node.typeName.getText();
    
    // 识别 ArkTS 数值类型
    if (ARKTS_NUMERIC_TYPES.includes(typeName)) {
      return {
        kind: 'PrimitiveType',
        name: mapArkTSToIDL(typeName),  // double → f64
      };
    }
  }
  // ... 原有逻辑
}
```

**2. 类型映射表**

```typescript
function mapArkTSToIDL(arktsType: string): string {
  const mapping = {
    'double':   'f64',
    'float32':  'f32',
    'int32':    'i32', 
    'int64':    'i64',
    'uint32':   'u32',
    'uint64':   'u64',
    'int':      'i32',  // 默认映射
  };
  return mapping[arktsType] || arktsType;
}
```

**3. Union 类型处理**

```typescript
// 处理: string | double | Resource
function parseUnionType(node: ts.UnionTypeNode): IDLType {
  const types = node.types.map(parseTypeNode);
  
  // 提取精确的数值类型
  const numericType = types.find(t => 
    ['f64', 'f32', 'i32', 'i64'].includes(t.name)
  );
  
  if (numericType) {
    return numericType;  // 优先使用精确类型
  }
  
  return { kind: 'UnionType', types };
}
```

#### 优点
- ✅ 直接使用现有 `.d.ets` 文件
- ✅ 不需要依赖 CBG 的 IDL
- ✅ 修改范围小，只需扩展 parser
- ✅ 可以逐步迁移（与现有 `.d.ts` 兼容）

#### 缺点
- ⚠️ 需要修改 TypeScript parser
- ⚠️ 需要处理 ArkTS 特有语法

---

### 方案 B.2: 预处理器方案

#### 实现思路
创建一个预处理工具，在 TypeScript parser 之前将 `.d.ets` 转换为带类型注解的 `.d.ts`

#### 技术方案

**1. 类型注解方案**

```typescript
// 输入：.d.ets
default fontSize(value: Length | undefined): this;  // Length = string | double | Resource

// 输出：带注解的 .d.ts
/**
 * @param {Length} value
 * @arkts-type-hint double
 */
default fontSize(value: Length | undefined): this;
```

**2. 预处理脚本**

```typescript
function preprocessDETS(content: string): string {
  // 1. 收集类型定义
  const typeAliases = extractTypeAliases(content);
  // { 'Length': 'string | double | Resource' }
  
  // 2. 为每个参数添加类型提示
  return content.replace(
    /(\w+)\(value: (\w+)/g,
    (match, funcName, typeName) => {
      const typeHint = extractNumericType(typeAliases[typeName]);
      if (typeHint) {
        return `/** @arkts-type-hint ${typeHint} */\n${match}`;
      }
      return match;
    }
  );
}

function extractNumericType(typeExpr: string): string | null {
  if (typeExpr.includes('double')) return 'double';
  if (typeExpr.includes('int32')) return 'int32';
  if (typeExpr.includes('int64')) return 'int64';
  return null;
}
```

**3. Parser 读取注解**

```typescript
function parseParameter(param: ts.ParameterDeclaration): IDLParameter {
  // 读取 JSDoc 注解
  const typeHint = getJSDocTag(param, 'arkts-type-hint');
  
  if (typeHint) {
    return {
      name: param.name.getText(),
      type: mapArkTSToIDL(typeHint),  // 'double' → 'f64'
    };
  }
  
  // 回退到原有逻辑
  return parseParameterType(param);
}
```

#### 优点
- ✅ 不修改核心 parser
- ✅ 易于调试（可以查看预处理后的文件）
- ✅ 可以处理复杂的 ArkTS 语法

#### 缺点
- ⚠️ 增加了处理步骤
- ⚠️ 需要维护预处理逻辑

---

### 方案 B.3: 类型定义表方案（推荐）⭐

#### 实现思路
构建一个**类型定义数据库**，记录每个类型别名的精确定义

#### 技术方案

**1. 第一阶段：构建类型定义表**

```typescript
interface TypeDatabase {
  [typeName: string]: {
    definition: string;           // 原始定义
    primitiveTypes: string[];     // 包含的原始类型
    preferredType?: string;       // 优选类型
  };
}

function buildTypeDatabase(files: string[]): TypeDatabase {
  const db: TypeDatabase = {};
  
  for (const file of files) {
    const sourceFile = ts.createSourceFile(file, ...);
    
    ts.forEachChild(sourceFile, node => {
      if (ts.isTypeAliasDeclaration(node)) {
        // export type Length = string | double | Resource;
        const name = node.name.text;  // 'Length'
        const definition = node.type.getText();  // 'string | double | Resource'
        
        db[name] = {
          definition,
          primitiveTypes: extractPrimitiveTypes(node.type),  // ['string', 'double']
          preferredType: selectPreferredType(node.type),     // 'double'
        };
      }
    });
  }
  
  return db;
}

function selectPreferredType(typeNode: ts.TypeNode): string | undefined {
  if (ts.isUnionTypeNode(typeNode)) {
    // 优先级：double > int64 > int32 > float32 > string
    const priorities = ['double', 'int64', 'int32', 'float32', 'int'];
    
    for (const prio of priorities) {
      const found = typeNode.types.find(t => t.getText() === prio);
      if (found) return prio;
    }
  }
  return typeNode.getText();
}
```

**2. 第二阶段：使用类型数据库**

```typescript
class TypeResolver {
  constructor(private db: TypeDatabase) {}
  
  resolveParameterType(param: ts.ParameterDeclaration): string {
    const typeName = param.type?.getText();
    
    if (!typeName) return 'any';
    
    // 查询类型数据库
    const typeInfo = this.db[typeName];
    
    if (typeInfo?.preferredType) {
      return mapArkTSToIDL(typeInfo.preferredType);  // 'double' → 'f64'
    }
    
    // 回退到原有逻辑
    return mapTypeScriptToIDL(typeName);
  }
}

// 使用
const db = buildTypeDatabase(['units.d.ets', 'button.d.ets', ...]);
const resolver = new TypeResolver(db);

// 解析参数
function parseMethod(method: ts.MethodDeclaration) {
  for (const param of method.parameters) {
    const idlType = resolver.resolveParameterType(param);
    // fontSize: Length → fontSize: f64
  }
}
```

**3. 处理嵌套类型**

```typescript
// 类型定义：
// export type Length = string | double | Resource;
// export type PaddingOptions = Length | EdgeWidths;
// export interface EdgeWidths { top?: Length; }

function resolveNestedType(typeName: string, db: TypeDatabase, visited = new Set()): string {
  if (visited.has(typeName)) {
    throw new Error(`Circular type reference: ${typeName}`);
  }
  visited.add(typeName);
  
  const typeInfo = db[typeName];
  if (!typeInfo) return typeName;
  
  // 如果有直接的原始类型，返回
  if (typeInfo.preferredType && isPrimitiveType(typeInfo.preferredType)) {
    return typeInfo.preferredType;
  }
  
  // 递归解析
  for (const subType of typeInfo.primitiveTypes) {
    const resolved = resolveNestedType(subType, db, visited);
    if (isPrimitiveType(resolved)) {
      return resolved;
    }
  }
  
  return typeName;
}
```

#### 优点
- ✅ **最小侵入性**：不修改核心 parser
- ✅ **精确**：直接从源码提取类型信息
- ✅ **可扩展**：易于支持新的 ArkTS 类型
- ✅ **可调试**：可以导出类型数据库查看
- ✅ **高性能**：类型数据库可以缓存

#### 缺点
- ⚠️ 需要处理循环依赖
- ⚠️ 需要加载所有类型定义文件

---

## 🔧 实施计划

### 阶段 1: 原型验证（1天）

**目标**：验证方案可行性

**任务**：
1. 解析 `units.d.ets`，提取所有类型定义
2. 构建简单的类型数据库
3. 测试解析 `button.d.ets` 的 `fontSize` 参数

**验证点**：
```typescript
// 输入
default fontSize(value: Length | undefined): this;

// 期望输出
{
  name: 'fontSize',
  parameters: [{
    name: 'value',
    type: { kind: 'PrimitiveType', name: 'f64' }  // ✅ 识别为 f64
  }]
}
```

### 阶段 2: 完整实现（2-3天）

**任务**：
1. 实现完整的类型数据库构建器
2. 支持嵌套类型解析
3. 处理循环依赖
4. 集成到现有 parser

**文件修改**：
- 新增：`src/parsers/TypeDatabase.ts`
- 新增：`src/parsers/DETSTypeResolver.ts`
- 修改：`src/parsers/typescript-idl.ts`（集成类型解析器）

### 阶段 3: 测试验证（1天）

**测试用例**：
```typescript
// 测试 1: 基础类型
export type Length = string | double | Resource;
default fontSize(value: Length): this;
// 期望：fontSize: f64

// 测试 2: 嵌套类型
export type PaddingValue = Length | EdgeWidths;
default padding(value: PaddingValue): this;
// 期望：padding: f64

// 测试 3: 直接数值类型
default opacity(value: double): this;
// 期望：opacity: f64

// 测试 4: int 类型
default zIndex(value: int32): this;
// 期望：zIndex: i32
```

---

## 📊 与其他方案对比

| 方案 | 输入源 | 类型精度 | 实现难度 | 维护成本 |
|------|--------|---------|---------|---------|
| **原方案**（推断） | `.d.ts` | ❌ 低（全是 number） | 低 | 中 |
| **方案A**（直接映射） | `.d.ts` + 手动标注 | ⚠️ 中（依赖标注） | 中 | 高 |
| **CBG IDL** | CBG 生成的 IDL | ✅ 高 | ❌ 极高（不可行） | 极高 |
| **方案B.1**（扩展parser） | `.d.ets` | ✅ 高 | 高 | 高 |
| **方案B.2**（预处理） | `.d.ets` | ✅ 高 | 中 | 中 |
| **方案B.3**（类型表）⭐ | `.d.ets` | ✅ 高 | 中 | 低 |

---

## 🎯 推荐实施路径

### 短期（本周）：方案 B.3 原型

**理由**：
1. 实现难度适中
2. 不修改核心架构
3. 可以快速验证效果

**步骤**：
1. 创建 `TypeDatabase.ts`
2. 解析 `units.d.ets` 等基础类型文件
3. 测试 Button 组件的类型解析

### 中期（下周）：完整集成

**目标**：
- 支持所有 ArkTS 数值类型
- 处理复杂的类型嵌套
- 生成正确的 Cangjie 代码

### 长期：优化和扩展

**可能的扩展**：
- 支持泛型类型
- 支持条件类型
- 自动生成类型映射表

---

## 💡 关键优势

### vs. CBG IDL 方案

| 对比项 | CBG IDL | 方案 B.3 |
|--------|---------|----------|
| 可行性 | ❌ 包冲突、栈溢出 | ✅ 无阻塞问题 |
| 输入源 | 216 个 IDL 文件 | 直接用 `.d.ets` |
| 依赖 | 依赖 CBG 工具链 | 独立实现 |
| 工作量 | 1-2 周修复 | 3-5 天实现 |
| 风险 | 高 | 低 |

### vs. 手动标注方案

| 对比项 | 手动标注 | 方案 B.3 |
|--------|---------|----------|
| 精度 | ⚠️ 依赖人工 | ✅ 自动提取 |
| 维护 | 高（需同步更新） | 低（自动同步） |
| 覆盖率 | 部分 | 完整 |

---

## 📁 代码结构

```
idlize/arkgen/src/parsers/
├── typescript-idl.ts           # 现有 TS parser
├── TypeDatabase.ts             # 新增：类型数据库
├── DETSTypeResolver.ts         # 新增：DETS 类型解析器
└── ArkTSTypeMapper.ts          # 新增：ArkTS → IDL 类型映射

tests/
├── type-database.test.ts       # 类型数据库测试
└── dets-parser.test.ts         # DETS 解析测试
```

---

## 📈 预期效果

### 输入（.d.ets）
```typescript
export type Length = string | double | Resource;

export interface ButtonAttribute {
  fontSize(value: Length): this;
  opacity(value: double): this;
  zIndex(value: int32): this;
}
```

### 输出（Cangjie）
```cangjie
public class ButtonAttribute {
    // ✅ 识别为 f64
    public func fontSize(value: Float64): ButtonAttribute { ... }
    
    // ✅ 识别为 f64  
    public func opacity(value: Float64): ButtonAttribute { ... }
    
    // ✅ 识别为 i32
    public func zIndex(value: Int32): ButtonAttribute { ... }
}
```

### 序列化代码
```cangjie
// ✅ 使用正确的 writer 方法
writer.writeDouble(fontSize)     // 而非 writeNumber
writer.writeDouble(opacity)      // 而非 writeNumber
writer.writeInt32(zIndex)        // 而非 writeNumber
```

---

## 🎓 结论

**方案 B.3（类型定义表）是最佳选择**：
- ✅ 可行性高
- ✅ 实现难度适中
- ✅ 维护成本低
- ✅ 完全避开 CBG IDL 的问题

**下一步行动**：
1. 创建 `TypeDatabase.ts` 原型
2. 测试基础类型解析
3. 验证效果后完整实现

---

**文档版本**：1.0  
**日期**：2025-10-27

