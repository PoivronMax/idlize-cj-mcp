# 问题分析：为什么修改后还是生成 writeNumber？

## 问题现象

修改了 `idlSkoalaLibrary.ts` 添加 `NumericConvertor` 后，重新生成代码，但 `Length` 类型中的 `double` 仍然使用 `writeNumber` 而不是 `writeFloat64`。

---

## 🔍 代码流程分析

### 完整的类型转换流程

```
1. TypeScript/ArkTS 解析（libohos/IDLVisitor.ts）
   .d.ts: double → IDL: IDLF64Type ✅
   
2. IDL → ArgConvertor 创建（libohos/idlSkoalaLibrary.ts）
   IDLF64Type → NumericConvertor ✅（我们刚修改的）
   
3. ArgConvertor → 序列化代码生成（core/ArgConvertors.ts）
   NumericConvertor.convertorSerialize() → writeFloat64 ✅
   
4. 但是！Union 类型的处理...
   UnionConvertor 为每个成员创建 ArgConvertor
   问题：可能在某个地方还是用了 NumberConvertor？
```

---

## 🔍 调试日志分析

从日志中发现：

```
[cj-log][CJLanguageWriter] makeUnionVariantCast value=width type=Float64 index=1 conv=NumberConvertor
```

**关键**：`conv=NumberConvertor` 表明在 Union 类型的某个成员处理时，使用的是 `NumberConvertor` 而不是 `NumericConvertor`！

---

## 🎯 问题根源猜测

### 可能性1：Union 类型成员解析问题

```typescript
// Length = string | double | Resource

// UnionConvertor 构造函数
constructor(private library: LibraryInterface, param: string, private type: idl.IDLUnionType) {
    // 🔍 关键：为每个成员调用 library.typeConvertor
    this.memberConvertors = type.types.map(member => library.typeConvertor(param, member))
}
```

**问题**：`type.types` 中的 `double` 成员是什么类型？
- 如果是 `IDLF64Type` → 应该匹配我们的 case → 返回 `NumericConvertor` ✅
- 如果是 `IDLNumberType` → 匹配 number case → 返回 `NumberConvertor` ❌

### 可能性2：类型别名展开

```typescript
// units.d.ts
type double = number;  // 我们刚加的
type Length = string | double | Resource;
```

**问题**：如果 TypeScript 编译器把 `double` 类型别名展开成 `number`：
```
Length = string | double | Resource
       ↓ 类型别名展开
Length = string | number | Resource
```

那么到了 IDL 阶段：
```
double (别名) → number → IDLNumberType → NumberConvertor ❌
```

---

## 🧪 验证方法

### 方法1：检查 IDL 类型

在 `idlSkoalaLibrary.ts` 的 `typeConvertor` 中添加更详细的日志：

```typescript
typeConvertor(param: string, type: idl.IDLType, ...): ArgConvertor {
    // 🔍 添加详细日志
    console.log(`[typeConvertor] param=${param}, type.kind=${type.kind}, type.name=${type.name}, isPrimitive=${idl.isPrimitiveType(type)}`)
    
    if (idl.isPrimitiveType(type)) {
        console.log(`[typeConvertor] Primitive type check: type === IDLF64Type? ${type === idl.IDLF64Type}, type === IDLNumberType? ${type === idl.IDLNumberType}`)
        // ...
    }
}
```

### 方法2：检查 Union 成员类型

在 `UnionConvertor` 构造函数中添加日志：

```typescript
constructor(private library: LibraryInterface, param: string, private type: idl.IDLUnionType) {
    super(idl.IDLObjectType, [], false, true, param)
    
    // 🔍 打印每个成员的类型
    console.log(`[UnionConvertor] param=${param}, union members:`)
    type.types.forEach((member, i) => {
        console.log(`  [${i}] kind=${member.kind}, name=${member.name}, isPrimitive=${idl.isPrimitiveType(member)}`)
    })
    
    this.memberConvertors = type.types.map(member => library.typeConvertor(param, member))
    
    // 🔍 打印创建的 Convertor 类型
    this.memberConvertors.forEach((conv, i) => {
        console.log(`  [${i}] convertor=${conv.constructor.name}`)
    })
}
```

---

## 💡 可能的解决方案

### 方案A：不要添加 `type double = number`

**问题**：我们之前添加的类型定义导致 TypeScript 把 `double` 展开成 `number`

**解决**：
```bash
# 撤销刚才的修改
cd /home/wentao/repo/our_idlize/idlize/arkgen/tests/cangjie-subset-ets
git checkout *.d.ts
```

### 方案B：IDLVisitor 正确解析 double

**验证**：IDLVisitor.ts 中确实有：
```typescript
["double", () => idl.IDLF64Type],
```

**问题**：为什么没有生效？

可能原因：
1. 类型别名展开在 IDLVisitor 之前发生
2. `.d.ts` 文件解析时，`double` 被当作未定义类型

### 方案C：强制不展开类型别名

在 TypeScript 编译选项中：
```json
{
  "compilerOptions": {
    "preserveValueImports": true,
    // 但 TypeScript 没有 "preserveTypeAliases" 选项
  }
}
```

---

## 🎯 下一步行动

1. **撤销类型定义**：删除刚才添加的 `type double = number`
2. **添加详细日志**：在 `typeConvertor` 和 `UnionConvertor` 中添加日志
3. **重新生成**：查看 Union 成员的实际类型
4. **根据日志结果**：确定真正的问题所在

---

## 📝 假设验证

### 假设1：double 被正确解析为 IDLF64Type

**如果成立**：
- Union 成员应该是 `IDLF64Type`
- 应该匹配 `case idl.IDLF64Type` 
- 应该返回 `NumericConvertor`

**如果不成立**：
- 需要检查 IDLVisitor 的类型映射逻辑
- 可能需要修改解析器

### 假设2：类型别名导致展开

**如果成立**：
- `.d.ts` 文件不能有 `type double = number`
- 需要保持原始的 `.d.ets` 格式
- 可能需要修改工具以支持 `.d.ets` 输入

**如果不成立**：
- 问题在其他地方

---

**文档版本**: v1.0  
**创建日期**: 2025-01-27  
**状态**: 问题分析中

