# Union 序列化修复 - sourceType 传递验证报告

**修复日期**: 2025-11-03  
**修复范围**: `core/src/union/UnionTypeProcessor.ts`, `arkgen/src/declaration/CJTypeMapper.ts`

---

## ✅ 修复成果

### 1. FFI 层修复成功

**文件**: `out_back/cangjie/generated/sig/arkoala-cj/cjv2/src/commonPara/CommonPeer.cj`

```cangjie
// ✅ 修复前：两个 FFI 函数（编译错误）
func ScrollableCommonMethod_setScrollBarWidth(ptr: UInt64, value: Float64): Unit
func ScrollableCommonMethod_setScrollBarWidth(ptr: UInt64, thisArray: KSerializerBuffer, thisLength: Int32): Unit

// ✅ 修复后：只有一个 FFI 函数
func ScrollableCommonMethod_setScrollBarWidth(ptr: UInt64, thisArray: KSerializerBuffer, thisLength: Int32): Unit
```

**验证**: L653，只有一个 FFI 声明 ✅

---

### 2. Peer 层序列化修复成功

**文件**: `out_back/cangjie/generated/sig/arkoala-cj/cjv2/src/peers/ArkScrollableCommonMethodPeer.cj`

```cangjie
// ✅ 修复前：Float64 分支直接传值（错误）
public func scrollBarWidthAttribute(value: Float64): Unit {
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(this.peer.ptr, value)
}

// ✅ 修复后：Float64 分支序列化（正确）
public func scrollBarWidthAttribute(value: Float64): Unit {
    let thisSerializer: SerializerBase = SerializerBase.hold()
    thisSerializer.writeInt8(RuntimeType.OBJECT.ordinal)  // OBJECT 头
    thisSerializer.writeInt8(Int8(0))                      // selector = 0
    thisSerializer.writeNumber(value)                      // 序列化（虽然应该是 writeFloat64）
    ArkUIGeneratedNativeModule._ScrollableCommonMethod_setScrollBarWidth(this.peer.ptr, thisSerializer.asBuffer(), thisSerializer.length())
    thisSerializer.release()
}
```

**验证**: L40-46，Float64 分支正确序列化 ✅

---

## ⚠️ 待优化项

### Writer 方法选择

**当前状态**: L44 使用 `writeNumber(value)` 而不是 `writeFloat64(value)`

**原因**: `sourceType` 已成功传递，但序列化代码生成器（`idlSkoalaLibrary.ts` 中的 `NumericConvertor`）尚未使用 `sourceType` 信息来选择正确的 writer。

**影响**: 
- 功能正常（`writeNumber` 可以处理 Float64）
- 但不符合精确类型序列化的设计目标

**后续修复**: 需要在 `libohos/src/skoala-generation/idl/idlSkoalaLibrary.ts` 中修改 writer 选择逻辑，根据 `sourceType` 调用 `writeFloat64` 等精确方法。

---

## 📊 修复总结

| 问题 | 修复前 | 修复后 | 状态 |
|------|--------|--------|------|
| FFI 函数重复 | 2 个同名函数 | 1 个函数 | ✅ 已修复 |
| Float64 分支未序列化 | 直接传值 | buffer 序列化 | ✅ 已修复 |
| Writer 方法不精确 | N/A | writeNumber 而非 writeFloat64 | ⚠️ 待优化 |

---

## 🔧 技术细节

### 修改 1: UnionTypeProcessor.ts

**接口扩展**:
```typescript
export interface UnionTypeConversionResult {
    overloads?: Array<{ 
        cjType: idl.IDLType | string; 
        defaultValue?: string; 
        useOption?: boolean;
        sourceType?: string  // ✅ 新增
    }>;
}
```

**generateOverloads 方法**:
```typescript
const overloads = nonUndefinedTypes.map(type => {
    const cjType = this.mapToCJType(type);
    const wrappedType = shouldWrapInOption ? this.wrapWithOption(cjType) : cjType;
    const sourceType = this.getSourceTypeForIDLType(type);  // ✅ 获取 sourceType
    
    return {
        cjType: wrappedType,
        defaultValue: shouldWrapInOption ? DEFAULT_VALUES.OPTION_NONE : this.getDefaultValue(cjType),
        sourceType  // ✅ 添加到返回值
    };
});
```

**新增辅助方法**:
```typescript
private getSourceTypeForIDLType(type: idl.IDLType): string | undefined {
    const typeName = (type as any).name || this.getTypeDisplayName(type);
    const sourceTypeMap: Record<string, string> = {
        'F64': 'double',
        'F32': 'float32',
        'I32': 'int32',
        'I64': 'int64',
        // ...
        'Number': 'number'
    };
    return sourceTypeMap[typeName];
}
```

### 修改 2: CJTypeMapper.ts

**类型定义扩展**:
```typescript
export interface TypeConversionResult {
    sourceType?: 'double' | 'float32' | 'int32' | 'int64' | 'int8' | 'int16' | 
                 'uint32' | 'uint64' | 'uint8' | 'uint16' | 'number' | 'boolean' | 'string';
    overloads?: Array<{ 
        cjType: idl.IDLType | string; 
        defaultValue?: string; 
        useOption?: boolean;
        sourceType?: 'double' | 'float32' | ...;  // ✅ 同上
    }>;
}
```

**convertUnionResult 方法**:
```typescript
const overloads = unionResult.overloads.map(overload => {
    const result: any = {
        cjType: overload.cjType,
        defaultValue: overload.defaultValue || '""'
    };
    if (overload.sourceType) {
        result.sourceType = overload.sourceType;  // ✅ 传递 sourceType
    }
    return result;
});
```

---

## 🎯 验证清单

- [x] FFI 函数只有一个
- [x] Float64 分支序列化（写入 OBJECT 头和 selector）
- [x] String 分支序列化（写入 OBJECT 头和 selector）
- [x] TypeScript 编译通过
- [x] 代码生成成功
- [ ] Writer 方法精确化（writeFloat64 vs writeNumber）

---

## 📝 后续工作

1. 修改 `libohos/src/skoala-generation/idl/idlSkoalaLibrary.ts` 中的 `NumericConvertor`
2. 确保根据 `sourceType` 选择正确的 writer 方法
3. 验证所有数值类型（int32, int64, uint32, uint64, float32, float64）
4. 测试 Cangjie 编译 (`cjpm build`)

---

**文档创建者**: AI Assistant  
**文档版本**: v1.0


