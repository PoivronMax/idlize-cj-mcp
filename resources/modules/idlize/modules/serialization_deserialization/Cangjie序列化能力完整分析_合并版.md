# Cangjie vs ArkTS 序列化能力完整分析与修复指南

**文档版本**: 2.0  
**创建日期**: 2025-10-22  
**文档状态**: 最终版  
**适用范围**: CBG Cangjie 端序列化能力补齐与修复

---

## 📑 文档导航

本文档共分为以下章节：

1. **背景与目的** - 项目背景、问题来源、文档目标
2. **架构对比** - 文件结构、核心组件、数据流向
3. **SerializerBase 详细对比** - 序列化器逐方法对比
4. **DeserializerBase 详细对比** - 反序列化器逐方法对比
5. **数值类型序列化深度分析** - 最关键的差异点
6. **其他核心组件对比** - 资源管理、原生接口等
7. **缺失能力优先级分析** - 按严重程度分级
8. **修复方案与代码示例** - 具体修复代码
9. **工作量估算与里程碑** - 修复计划
10. **测试验收标准** - 成功标准

---

## 第1章：背景与目的

### 1.1 项目背景

#### 1.1.1 CBG 项目架构

CBG (Component-Based Generation) 是一个跨语言的 UI 组件系统：

```
┌─────────────────────────────────────────────────────┐
│                   声明文件层                          │
│  .d.ets (精确类型) ← CBG 处理 ← .d.ts (原始)         │
└────────────────────┬────────────────────────────────┘
                     ↓
┌─────────────────────────────────────────────────────┐
│                   生成代码层                          │
│  ArkTS ←─────→ Cangjie ←─────→ Kotlin              │
│  (参考实现)      (目标平台)      (参考实现)           │
└────────────────────┬────────────────────────────────┘
                     ↓
┌─────────────────────────────────────────────────────┐
│                 序列化/反序列化层                      │
│  SerializerBase ←→ 二进制数据 ←→ DeserializerBase   │
└────────────────────┬────────────────────────────────┘
                     ↓
┌─────────────────────────────────────────────────────┐
│                   原生渲染层                          │
│              C++ / Native Modules                   │
└─────────────────────────────────────────────────────┘
```

#### 1.1.2 问题发现过程

1. **初始状态**: Cangjie 端基于 ArkTS 端代码翻译实现了 SerializerBase
2. **首次发现**: 数值类型序列化存在严重问题
3. **深度分析**: 发现数值类型只是冰山一角，存在系统性缺失
4. **全面对比**: 与 ArkTS/C++/Kotlin 三端对比，确认 Cangjie 端缺失范围

#### 1.1.3 影响范围

**直接影响**:
- 所有涉及数值的组件属性无法正常工作（fontSize、opacity、width、height等）
- Date 等自定义类型无法跨端传输
- 可选字段（undefined）处理错误
- 资源生命周期管理有风险

**间接影响**:
- CBG Cangjie 端整体不可用
- 无法进行端到端测试
- 阻塞 Cangjie 生态建设

### 1.2 文档目的

#### 1.2.1 核心目标

1. **全面梳理差异**: 逐文件、逐方法对比 Cangjie 和 ArkTS 端的序列化能力
2. **明确修复方向**: 按优先级列出所有需要修复的问题
3. **提供修复方案**: 给出具体的代码修复示例
4. **估算工作量**: 为修复工作提供时间估算和里程碑规划

#### 1.2.2 目标读者

- **Cangjie 开发工程师**: 负责修复序列化能力
- **测试工程师**: 负责验证修复结果
- **项目管理者**: 需要了解修复工作量和风险

#### 1.2.3 使用方式

本文档可以作为：
- **修复任务清单**: 按章节逐项修复
- **代码审查参考**: 确保修复质量
- **测试用例设计**: 基于差异点设计测试
- **技术债务记录**: 跟踪修复进度

### 1.3 关键发现概述

在深入分析后，我们发现 Cangjie 端序列化能力存在**三大类、15个关键问题**：

| 类别 | 问题数量 | 严重程度 | 修复优先级 |
|------|----------|----------|-----------|
| **数值类型体系缺陷** | 4个 | 🔴 极高 | P0（阻断性） |
| **扩展机制缺失** | 3个 | 🔴 高 | P1（功能性） |
| **协议兼容性问题** | 3个 | 🔴 高 | P1（功能性） |
| **ArrayBuffer支持** | 2个 | 🟡 中 | P2（增强性） |
| **Promise封装** | 1个 | 🟡 中 | P2（增强性） |
| **工具方法/优化** | 2个 | 🟢 低 | P3（优化性） |

**核心结论**: 数值类型序列化体系的缺陷是最严重的问题，不修复则整个系统不可用。

### 1.4 文档结构说明

本文档采用**对比式分析结构**：

1. **先展示 ArkTS 端的正确实现** - 作为参考标准
2. **再展示 Cangjie 端的实现** - 标注问题
3. **分析差异和影响** - 说明为什么有问题
4. **给出修复方案** - 提供具体代码

每个差异点都包含：
- **代码对比**: 具体的代码片段
- **问题描述**: 为什么有问题
- **影响范围**: 影响哪些功能
- **修复建议**: 如何修复

### 1.5 符号约定

本文档使用以下符号标注：

- ✅ **正确实现** - 功能完整且正确
- ❌ **错误实现** - 存在bug或逻辑错误
- ⚠️ **不完整实现** - 功能存在但不完整
- 🔴 **极高优先级** - P0级，阻断性问题
- 🟡 **中优先级** - P1/P2级，功能性问题
- 🟢 **低优先级** - P3级，优化性问题

---

## 第2章：架构对比

### 2.1 文件结构对比

#### 2.1.1 ArkTS 端文件清单

```
arkts/
├── SerializerBase.ts      (425行) - 核心序列化器
├── DeserializerBase.ts    (259行) - 核心反序列化器  
├── InteropNativeModule.ts (82行)  - 原生接口声明
├── InteropTypes.ts        (37行)  - 类型定义
├── ResourceManager.ts     (107行) - 资源生命周期管理
├── MaterializedBase.ts    (27行)  - 物化对象基类
├── Finalizable.ts         (110行) - GC终结器管理
├── NativeBuffer.ts        (82行)  - 原生缓冲区封装
├── callback.ts            (93行)  - 回调注册/调用
├── events.ts              (79行)  - 事件循环处理
├── index.ts               (27行)  - 模块导出
└── loadLibraries.ts       (32行)  - 动态库加载

总计: 12个文件，1360行代码
```

#### 2.1.2 Cangjie 端文件清单

```
cangjie/
├── SerializerBase.cj      (370行) - 核心序列化器
├── DeserializerBase.cj    (163行) - 核心反序列化器
├── InteropNativeModule.cj (260行) - 原生接口封装
├── InteropTypes.cj        (39行)  - 类型定义
├── ResourceManager.cj     (79行)  - 资源生命周期管理
├── MaterializedBase.cj    (47行)  - 物化对象基类
├── Tag.cj                 (30行)  - 序列化标签枚举
├── InteropOps.cj          (94行)  - 回调操作(类似callback.ts)
├── events.cj              (80行)  - 事件循环处理
└── cjpm.toml              (26行)  - 包管理配置

总计: 10个文件，1188行代码
```

#### 2.1.3 文件级差异

| 功能模块 | ArkTS | Cangjie | 状态 | 说明 |
|---------|-------|---------|------|------|
| **核心序列化** | SerializerBase.ts | SerializerBase.cj | ⚠️ 不完整 | 缺少关键方法 |
| **核心反序列化** | DeserializerBase.ts | DeserializerBase.cj | ⚠️ 不完整 | 扩展机制缺失 |
| **原生接口** | InteropNativeModule.ts | InteropNativeModule.cj | ⚠️ 不完整 | 缺少9个方法 |
| **类型定义** | InteropTypes.ts | InteropTypes.cj | ✅ 基本一致 | 类型别名完整 |
| **资源管理** | ResourceManager.ts | ResourceManager.cj | ❌ 有错误 | 计数逻辑错误 |
| **物化对象** | MaterializedBase.ts | MaterializedBase.cj | ⚠️ 简化 | 缺少Finalizable |
| **GC终结器** | Finalizable.ts | - | ❌ 缺失 | 完全没有 |
| **原生缓冲** | NativeBuffer.ts | - | ❌ 缺失 | 完全没有 |
| **回调管理** | callback.ts | InteropOps.cj | ✅ 基本一致 | 错误处理略有差异 |
| **事件循环** | events.ts | events.cj | ⚠️ 简化 | 缓冲区较小 |
| **模块导出** | index.ts | - | ❌ 缺失 | 无统一导出 |
| **动态库加载** | loadLibraries.ts | - | ❌ 缺失 | 无动态加载机制 |
| **标签定义** | (在SerializerBase.ts中) | Tag.cj | ✅ 单独文件 | 组织方式不同 |

**关键差异**:
1. Cangjie 缺少 Finalizable.ts 和 NativeBuffer.ts
2. Cangjie 无统一的模块导出机制
3. Cangjie 无动态库加载支持

### 2.2 核心组件职责对比

#### 2.2.1 SerializerBase 职责对比

| 职责 | ArkTS | Cangjie | 完整度 |
|------|-------|---------|--------|
| **基础类型序列化** | ✅ 完整 | ⚠️ 部分缺失 | 60% |
| **数值类型序列化** | ✅ 完整 | ❌ 严重缺陷 | 30% |
| **自定义序列化扩展** | ✅ 完整 | ❌ 未实现 | 0% |
| **ArrayBuffer序列化** | ✅ 完整 | ❌ 未实现 | 0% |
| **Promise回调封装** | ✅ 完整 | ❌ 占位 | 0% |
| **内存管理** | ✅ 自动扩容 | ✅ 基本完整 | 80% |
| **池化管理** | ✅ 8实例池 | ✅ 8实例池 | 100% |

#### 2.2.2 DeserializerBase 职责对比

| 职责 | ArkTS | Cangjie | 完整度 |
|------|-------|---------|--------|
| **基础类型反序列化** | ✅ 完整 | ✅ 完整 | 100% |
| **数值类型反序列化** | ✅ 支持undefined | ❌ 不支持 | 50% |
| **自定义反序列化扩展** | ✅ 完整 | ❌ 未实现 | 0% |
| **ArrayBuffer反序列化** | ✅ 完整 | ❌ 未实现 | 0% |
| **内存安全** | ✅ 边界检查 | ✅ 边界检查 | 100% |

### 2.3 数据流向对比

#### 2.3.1 ArkTS 端数据流

```
组件属性设置
    ↓
SerializerBase.hold()           ← 从池中获取
    ↓
writeXxx() 方法链               ← 精确类型方法
    ↓
内存Buffer (自动扩容)
    ↓
asBuffer() + length()
    ↓
原生方法调用
    ↓
C++/原生层反序列化
```

#### 2.3.2 Cangjie 端数据流（当前状态）

```
组件属性设置
    ↓
SerializerBase.hold()           ← 从池中获取
    ↓
writeXxx() 方法链               ❌ 数值方法有缺陷
    ↓
内存Buffer (手动扩容)           ⚠️ 扩容策略简单
    ↓
asBuffer() + length()
    ↓
原生方法调用                     ❌ 缺少部分原生方法
    ↓
??? (理论上应到原生层)           ❌ 实际无法正常工作
```

### 2.4 技术选型差异

| 技术点 | ArkTS | Cangjie | 评价 |
|--------|-------|---------|------|
| **内存访问** | unsafeMemory直接读写 | 逐字节数组操作 | Cangjie更安全但性能略低 |
| **字节序** | 小端 | 小端 | ✅ 一致 |
| **内存对齐** | 直接访问(需对齐) | 逐字节读取 | Cangjie天然避免对齐问题 |
| **类型系统** | TypeScript类型 | Cangjie强类型 | Cangjie类型更严格 |
| **可选类型** | T \| undefined | ?T (Option) | 语法不同但语义相同 |
| **异常处理** | throw Error | throw Exception | 机制相同 |

**关键观察**:
- Cangjie 的逐字节操作方式虽然性能略低，但更加安全可靠
- 字节序和对齐处理都是正确的
- 主要问题在于**逻辑实现的缺失或错误**，而非技术选型问题

---

**第1章和第2章完成。接下来继续生成后续章节...**

# 第3章：数值类型序列化深度分析

> **⚠️ 这是最关键的一章** - 数值类型序列化缺陷是 Cangjie 端最严重的问题

## 3.1 问题严重性评估

### 3.1.1 影响范围统计

基于对 CBG 生成代码的分析，数值类型在组件 API 中的使用频率：

| 数值类型 | 使用场景示例 | 估计使用频率 | 影响组件数 |
|----------|--------------|--------------|-----------|
| **double** | fontSize, opacity, width, height, x, y | 极高 | 几乎所有组件 |
| **int32** | maxLines, zIndex, count, 枚举值 | 高 | 80%+ 组件 |
| **number** | 工具类型字段、Canvas API | 中 | 40% 组件 |
| **int64** | resourceId, timestamp | 中 | 30% 组件 |
| **float32** | 特定图形计算 | 低 | <10% 组件 |

**结论**: 数值类型序列化问题影响 **80%以上的组件属性**，是最严重的阻塞问题。

### 3.1.2 典型失败场景

```typescript
// 场景1: Text组件的fontSize属性
Text("Hello")
  .fontSize(16)  // ❌ Cangjie端序列化失败，double类型无writeFloat64方法

// 场景2: Common的opacity属性  
Column()
  .opacity(0.8)  // ❌ Cangjie端writeFloat32仅移动位置，数据丢失

// 场景3: List的maxLines属性
Text("...")
  .maxLines(3)   // ✅ int32类型正常，但如果是可选的number则失败

// 场景4: 坐标位置
Circle()
  .position({x: 100.5, y: 200.5})  // ❌ 坐标是double，序列化失败
```

## 3.2 ArkTS 的完整数值类型体系

### 3.2.1 精确类型映射表

ArkTS 建立了一套完整的**精确数值类型序列化体系**：

| 声明类型 | 语义场景 | 序列化方法 | Tag值 | 内存占用 | 使用频率 |
|----------|----------|------------|-------|----------|----------|
| **int8** | 类型标记、联合索引 | `writeInt8()` | - | 1 byte | 极高 |
| **int32** | 计数、索引、枚举 | `writeInt32()` | 102 | 4 bytes | 高 |
| **int64** | ID、时间戳、指针 | `writeInt64()` | - | 8 bytes | 中 |
| **float32** | 单精度计算 | `writeFloat32()` | 103 | 4 bytes | 低 |
| **double** | 尺寸、坐标、比例 | `writeFloat64()` | - | 8 bytes | 高 |
| **number** | 泛型数值 | `writeNumber()` | 可变 | 可变 | 中 |

### 3.2.2 ArkTS 序列化方法完整实现

#### writeInt8 (类型标记专用)

```typescript
final writeInt8(value: int32) {
    let pos = this._position
    let newPos = pos + 1
    if (newPos > this._last) {
        this.updateCapacity(1)
        pos = this._position
        newPos = pos + 1
    }
    unsafeMemory.writeInt8(pos, value.toByte())
    this._position = newPos
}

// 使用场景
thisSerializer.writeInt8(RuntimeType.OBJECT)        // 写入对象标记
thisSerializer.writeInt8((0).toChar())              // 写入联合类型索引
thisSerializer.writeInt8(Tags.UNDEFINED.valueOf())  // 写入undefined标记
```

#### writeInt32 (整数和枚举)

```typescript
final writeInt32(value: int32) {
    let pos = this._position
    let newPos = pos + 4
    if (newPos > this._last) {
        this.updateCapacity(4)
        pos = this._position
        newPos = pos + 4
    }
    unsafeMemory.writeInt32(pos, value)  // ✅ 直接写入内存
    this._position = newPos
}

// 使用场景
thisSerializer.writeInt32(maxLines)                    // 直接写int32值
thisSerializer.writeInt32(enumValue.valueOf())         // 写枚举值
thisSerializer.writeInt32((array.length).toInt())      // 写数组长度
```

#### writeInt64 (长整数和指针)

```typescript
final writeInt64(value: int64) {
    let pos = this._position
    let newPos = pos + 8
    if (newPos > this._last) {
        this.updateCapacity(8)
        pos = this._position
        newPos = pos + 8
    }
    unsafeMemory.writeInt64(pos, value)  // ✅ 直接写入内存
    this._position = newPos
}

// 使用场景
thisSerializer.writeInt64(resourceId)     // 写资源ID
thisSerializer.writeInt64(timestamp)      // 写时间戳
thisSerializer.writePointer(ptr)          // 写指针(内部调用writeInt64)
```

#### writeFloat32 (单精度浮点)

```typescript
final writeFloat32(value: float32) {
    let pos = this._position
    let newPos = pos + 4
    if (newPos > this._last) {
        this.updateCapacity(4)
        pos = this._position
        newPos = pos + 4
    }
    unsafeMemory.writeFloat32(pos, value)  // ✅ 直接写入浮点值
    this._position = newPos
}

// 使用场景（相对较少）
thisSerializer.writeFloat32(graphicsParam)  // 特定图形计算
```

#### writeFloat64 (双精度浮点 - 最常用)

```typescript
final writeFloat64(value: double) {
    let pos = this._position
    let newPos = pos + 8
    if (newPos > this._last) {
        this.updateCapacity(8)
        pos = this._position
        newPos = pos + 8
    }
    unsafeMemory.writeFloat64(pos, value)  // ✅ 直接写入双精度值
    this._position = newPos
}

// 使用场景（极高频率）
thisSerializer.writeFloat64(fontSize)      // 字体大小
thisSerializer.writeFloat64(opacity)       // 透明度
thisSerializer.writeFloat64(x)             // X坐标
thisSerializer.writeFloat64(y)             // Y坐标
thisSerializer.writeFloat64(width)         // 宽度
thisSerializer.writeFloat64(height)        // 高度
```

#### writeNumber (智能分发 - 兼容性)

```typescript
final writeNumber(value: number | undefined) {
    if (value == undefined) {
        this.writeTag(Tags.UNDEFINED)
        return
    }
    
    // 运行时智能判断
    if (Number.isInteger(value) && value >= INT32_MIN && value <= INT32_MAX) {
        this.writeTag(Tags.INT32)       // Tag: 102
        this.writeInt32(value.toInt())  // 写入int32
    } else {
        this.writeTag(Tags.FLOAT32)     // Tag: 103
        this.writeFloat32(value.toFloat())  // 写入float32
    }
}

// 使用场景
// DirectionalEdgesT { start: number, end: number, top: number, bottom: number }
valueSerializer.writeNumber(value.start)   // 兼容number类型
valueSerializer.writeNumber(value.end)
```

### 3.2.3 ArkTS 双重策略详解

ArkTS 采用**双重策略**处理数值类型：

**策略1: 组件属性 → 精确类型**

```typescript
// text.d.ets - 声明文件使用精确类型
export declare interface TextAttribute extends CommonMethod {
    default fontSize(value: double | string | Resource | undefined): this;  // ← double
    default maxLines(value: int32 | undefined): this;                       // ← int32
}

// text.ets - 生成的序列化代码
setFontSizeAttribute(value: double | string | Resource | undefined): void {
    const thisSerializer = SerializerBase.hold()
    if (valueTmpValue instanceof double) {
        thisSerializer.writeInt8((0).toChar())     // 联合类型索引
        thisSerializer.writeFloat64(valueTmpValue) // ← 精确方法
    }
    // ...
}
```

**策略2: 工具类型 → 智能分发**

```typescript
// DirectionalEdgesT.ets - 工具类型保留number
export interface DirectionalEdgesT {
    start: number
    end: number
    top: number
    bottom: number
}

export class DirectionalEdgesT_serializer {
    public static write(buffer: SerializerBase, value: DirectionalEdgesT): void {
        valueSerializer.writeNumber(value.start)   // ← 智能分发
        valueSerializer.writeNumber(value.end)     // ← 智能分发
        valueSerializer.writeNumber(value.top)
        valueSerializer.writeNumber(value.bottom)
    }
}
```

**设计原理**:
- 组件属性：类型明确，语义清晰 → 使用精确类型 + 精确序列化
- 工具类型：兼容性优先，灵活性高 → 使用number + 智能分发

## 3.3 Cangjie 的不完整数值体系

### 3.3.1 已实现的方法

```cangjie
// ✅ writeInt8 - 正常
public func writeInt8(value: Int32): Unit {
    this.checkCapacity(1)
    SerializerBase.writeu8(this._buffer, this.position, this._length, Int32(value))
    this.position += 1
}

// ✅ writeInt32 - 正常
public func writeInt32(value: Int32): Unit {
    this.checkCapacity(4)
    let arr = Array<UInt8>(4, repeat: 0)
    value.writeLittleEndian(arr)
    for (idx in 0..4) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), this._length, Int32(arr[idx]))
    }
    this.position += 4
}

// ✅ writeInt64 - 正常
public func writeInt64(value: Int64): Unit {
    this.checkCapacity(8)
    let arr = Array<UInt8>(8, repeat: 0)
    value.writeLittleEndian(arr)
    for (idx in 0..8) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), this._length, Int32(arr[idx]))
    }
    this.position += 8
}
```

### 3.3.2 严重错误的方法

#### ❌ writeFloat32 - 仅移动位置，未写入数据

```cangjie
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    this.position += 4  // ❌ 严重错误：仅移动位置，数据丢失！
}

// 问题分析：
// 1. 没有调用 value.toBits().writeLittleEndian()
// 2. 没有写入任何数据到buffer
// 3. 导致4字节全是垃圾数据或未初始化内存
```

**正确实现应该是：**

```cangjie
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    let arr = Array<UInt8>(4, repeat: 0)
    value.toBits().writeLittleEndian(arr)  // ← 必须写入位模式
    for (idx in 0..4) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), this._length, Int32(arr[idx]))
    }
    this.position += 4
}
```

#### ❌ writeNumber - 多重逻辑错误

```cangjie
// 错误1: Float32分支 - 使用位模式写入整数
public func writeNumber(value: ?Float32): Unit {
    if (let Some(value) <- value) {
        if(value == Float32(Int32(value))) {
            this.writeNumber(Int32(value))  // 递归调用
        } else {
            this.writeTag(Tag.FLOAT32.value)
            this.writeInt32(Int64(value.toBits()))  // ❌ 错误：将位模式当整数写
        }
    }
    else {
        this.writeTag(Tag.UNDEFINED.value)
    }
}

// 错误2: Float64分支 - 降级为Float32且使用位模式
public func writeNumber(value: ?Float64): Unit {
    if (let Some(value) <- value) {
        if(value == Float64(Int32(value))) {
            this.writeNumber(Int32(value))
        } else {
            this.writeTag(Tag.FLOAT32.value)  // ❌ 错误：Float64用FLOAT32标签
            this.writeInt32(Int64(Float32(value).toBits()))  // ❌ 精度损失+位模式错误
        }
    }
    else {
        this.writeTag(Tag.UNDEFINED.value)
    }
}
```

**问题分析：**

1. **位模式错误**: 将`value.toBits()`（浮点数的内存表示）当作整数写入
   ```cangjie
   // 错误示例：3.14的位模式 ≠ 整数3
   Float32(3.14).toBits()  // 返回 0x4048F5C3 (位表示)
   this.writeInt32(0x4048F5C3)  // ❌ 当作整数写入，反序列化后是整数，不是3.14
   ```

2. **精度损失**: Float64强制转换为Float32
   ```cangjie
   Float64(3.141592653589793)  // 双精度
   Float32(3.141592653589793)  // ❌ 损失精度 → 3.1415927
   ```

3. **标签混乱**: Float64数据使用FLOAT32标签
   ```cangjie
   this.writeTag(Tag.FLOAT32.value)  // 标签说是FLOAT32
   // 但实际数据...根本就是错的
   ```

### 3.3.3 完全缺失的方法

```cangjie
// ❌ 缺失：writeFloat64 方法
// 这是最常用的浮点数序列化方法
// 导致所有 double 类型属性无法序列化
```

**应该实现为：**

```cangjie
public func writeFloat64(value: Float64): Unit {
    this.checkCapacity(8)
    let arr = Array<UInt8>(8, repeat: 0)
    value.toBits().writeLittleEndian(arr)
    for (idx in 0..8) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), this._length, Int32(arr[idx]))
    }
    this.position += 8
}
```

## 3.4 数值序列化协议不兼容分析

### 3.4.1 数据格式对比

| 数据类型 | ArkTS 格式 | Cangjie 格式 | 兼容性 |
|----------|------------|--------------|--------|
| **Float32 值** | `[FLOAT32:103][4字节浮点值]` | `[FLOAT32:103][位置移动,无数据]` | ❌ 完全不兼容 |
| **Float64 值** | `[8字节双精度值]`（无tag，直接写） | 缺失方法 | ❌ 无法序列化 |
| **Number-Float64** | `[FLOAT32:103][4字节float32值]` | `[FLOAT32:103][4字节位模式]` | ❌ 格式错误 |
| **Int32 值** | `[INT32:102][4字节整数]` | `[INT32:102][4字节整数]` | ✅ 兼容 |
| **Int64 值** | `[8字节长整数]` | `[8字节长整数]` | ✅ 兼容 |

### 3.4.2 跨端反序列化失败场景

**场景1: Float32 序列化/反序列化**

```typescript
// ArkTS端序列化
serializer.writeFloat32(3.14)
// 格式: [4字节: 0x40 0x48 0xF5 0xC3]（3.14的IEEE754表示）

// Cangjie端序列化（错误）
serializer.writeFloat32(3.14)
// 格式: [4字节: 垃圾数据]（未写入，内存未初始化）

// 跨端反序列化
deserializer.readFloat32()
// ArkTS → C++: ✅ 3.14
// Cangjie → C++: ❌ 随机值或0
```

**场景2: Number → Float64**

```typescript
// ArkTS端序列化
serializer.writeNumber(3.141592653589793)  // double精度
// 格式: [Tag:103][4字节float32值]（降精度但格式正确）

// Cangjie端序列化（错误）
serializer.writeNumber(3.141592653589793)
// 格式: [Tag:103][4字节位模式]（完全错误的数据）
// 假设toBits()返回0x400921FB4D12D84A
// 写入: [103][0xD1][0x2D][0x4F][0xB2]（位模式的低4字节）

// C++端反序列化
deserializer.readNumber()
// 读取: tag=103 → 调用readFloat32()
// ArkTS数据: ✅ 3.1415927（精度损失但值正确）
// Cangjie数据: ❌ 完全错误的浮点值
```

**场景3: Double 直接序列化**

```typescript
// ArkTS端
setFontSizeAttribute(value: double) {
    serializer.writeFloat64(16.0)
    // 格式: [8字节双精度值: 0x4030000000000000]
}

// Cangjie端（无法编译）
setFontSizeAttribute(value: Float64) {
    serializer.writeFloat64(16.0)  // ❌ 编译错误：方法不存在
}
```

## 3.5 反序列化端的问题

### 3.5.1 readNumber 不支持 undefined

**ArkTS (正确):**

```typescript
final readNumber(): number | undefined {
    const tag = this.readInt8().toInt()
    switch (tag) {
        case Tags.UNDEFINED.valueOf():
            return undefined;  // ✅ 支持undefined
        case Tags.INT32.valueOf():
            return this.readInt32()
        case Tags.FLOAT32.valueOf():
            return this.readFloat32()
        default:
            throw new Error(`Unknown number tag: ${tag}`)
    }
}
```

**Cangjie (错误):**

```cangjie
public func readNumber(): Float64 {  // ❌ 固定返回Float64
    let tag = this.readInt8()
    if (tag == Tag.UNDEFINED.value) {
        throw Exception("Read number can't return undefined.")  // ❌ 直接抛异常
    } else if (tag == Tag.INT32.value) {
        return Float64(this.readInt32())  // 强制转换，可能丢失精度
    } else if (tag == Tag.FLOAT32.value) {
        return Float64(this.readFloat32())
    } else {
        throw Exception("Unknown number tag: ${tag}")
    }
}
```

**问题影响:**

```typescript
// 组件定义
export interface TextOptions {
    maxLines?: number  // 可选数值
}

// ArkTS序列化（maxLines为undefined）
serializer.writeInt8(RuntimeType.UNDEFINED)

// Cangjie反序列化
let maxLines = deserializer.readNumber()  // ❌ 抛异常，程序崩溃
```

### 3.5.2 类型转换精度问题

```cangjie
return Float64(this.readInt32())  // Int32 → Float64

// 问题示例
let value: Int32 = 2147483647  // Int32最大值
let converted = Float64(value)  // ✅ 值正确
// 但如果反向：
let back = Int32(converted)  // 可能丢失精度
```

## 3.6 修复方案汇总

### 3.6.1 P0级修复（立即执行）

**1. 添加 writeFloat64 方法**

```cangjie
public func writeFloat64(value: Float64): Unit {
    this.checkCapacity(8)
    let arr = Array<UInt8>(8, repeat: 0)
    value.toBits().writeLittleEndian(arr)
    for (idx in 0..8) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), this._length, Int32(arr[idx]))
    }
    this.position += 8
}
```

**2. 修复 writeFloat32 实现**

```cangjie
public func writeFloat32(value: Float32): Unit {
    this.checkCapacity(4)
    let arr = Array<UInt8>(4, repeat: 0)
    value.toBits().writeLittleEndian(arr)  // ← 添加实际写入逻辑
    for (idx in 0..4) {
        SerializerBase.writeu8(this._buffer, this.position + Int32(idx), this._length, Int32(arr[idx]))
    }
    this.position += 4
}
```

**3. 修复 writeNumber 逻辑**

```cangjie
// 统一使用Float64处理number类型
public func writeNumber(value: ?Float64): Unit {
    if (let Some(value) <- value) {
        // 检查是否为整数且在Int32范围内
        if (value == Float64(Int32(value)) && 
            value >= Float64(Int32.MIN_VALUE) && 
            value <= Float64(Int32.MAX_VALUE)) {
            this.writeTag(Tag.INT32.value)
            this.writeInt32(Int32(value))
        } else {
            // 添加FLOAT64标签支持
            this.writeTag(Tag.FLOAT64.value)  // 需要在Tag.cj中添加
            this.writeFloat64(value)
        }
    } else {
        this.writeTag(Tag.UNDEFINED.value)
    }
}
```

**4. 修复 readNumber 支持 undefined**

```cangjie
// 方案A: 返回可选类型
public func readNumber(): ?Float64 {
    let tag = this.readInt8()
    if (tag == Tag.UNDEFINED.value) {
        return Option.None  // ✅ 返回undefined
    } else if (tag == Tag.INT32.value) {
        return Option.Some(Float64(this.readInt32()))
    } else if (tag == Tag.FLOAT32.value) {
        return Option.Some(Float64(this.readFloat32()))
    } else if (tag == Tag.FLOAT64.value) {
        return Option.Some(this.readFloat64())
    } else {
        throw Exception("Unknown number tag: ${tag}")
    }
}
```

**5. 添加缺失的标签**

```cangjie
// Tag.cj
public open class Tag {
    public static var UNDEFINED: Tag = Tag(101)
    public static var INT32: Tag = Tag(102)
    public static var FLOAT32: Tag = Tag(103)
    public static var STRING: Tag = Tag(104)
    public static var LENGTH: Tag = Tag(105)
    public static var RESOURCE: Tag = Tag(106)
    public static var OBJECT: Tag = Tag(107)
    public static var FLOAT64: Tag = Tag(108)  // ← 新增
    public static var INT64: Tag = Tag(109)    // ← 新增（预留）
}
```

### 3.6.2 测试验证方案

```cangjie
// 单元测试示例
public func testWriteFloat64() {
    let serializer = SerializerBase.hold()
    
    // 测试正常值
    serializer.writeFloat64(3.14159265358979)
    assert(serializer.length() == 8)
    
    // 测试特殊值
    serializer.writeFloat64(0.0)
    serializer.writeFloat64(-1.0)
    serializer.writeFloat64(Float64.MAX_VALUE)
    serializer.writeFloat64(Float64.MIN_VALUE)
    
    serializer.release()
}

public func testWriteNumberWithUndefined() {
    let serializer = SerializerBase.hold()
    
    // 测试undefined
    serializer.writeNumber(Option.None)
    assert(serializer.toArray()[0] == Tag.UNDEFINED.value)
    
    // 测试整数
    serializer.writeNumber(Option.Some(42.0))
    // 应该写入 [INT32][42]
    
    // 测试浮点数
    serializer.writeNumber(Option.Some(3.14))
    // 应该写入 [FLOAT64][3.14的8字节]
    
    serializer.release()
}
```

### 3.6.3 修复优先级与依赖关系

```
P0-1: writeFloat64      ← 最高优先级，无依赖
   ↓
P0-2: writeFloat32修复  ← 依赖writeFloat64
   ↓
P0-3: Tag.FLOAT64新增   ← 无依赖
   ↓
P0-4: writeNumber修复   ← 依赖writeFloat64和Tag.FLOAT64
   ↓
P0-5: readNumber修复    ← 依赖Tag.FLOAT64
```

**建议顺序**: 严格按 P0-1 → P0-2 → P0-3 → P0-4 → P0-5 执行。

---

**第3章完成。这是最关键的一章，详细分析了数值类型序列化的所有问题。**

# 第4章：其他核心差异分析

## 4.1 自定义序列化扩展机制

### 4.1.1 ArkTS 完整实现

**序列化端扩展:**

```typescript
// 抽象基类
export abstract class CustomSerializer {
    protected supported: Array<string>
    constructor(supported: Array<string>) {
        this.supported = supported
    }
    supports(kind: string): boolean { 
        return this.supported.includes(kind) 
    }
    abstract serialize(serializer: SerializerBase, value: object, kind: string): void
    next: CustomSerializer | undefined = undefined  // 链式结构
}

// 内置Date序列化器
class DateSerializer extends CustomSerializer {
    constructor() {
        super(new Array<string>("Date"))
    }
    serialize(serializer: SerializerBase, value: object, kind: string): void {
        serializer.writeString((value as Date).toISOString())
    }
}

// 注册机制
private static customSerializers: CustomSerializer | undefined = new DateSerializer()
static registerCustomSerializer(serializer: CustomSerializer) {
    if (SerializerBase.customSerializers == undefined) {
        SerializerBase.customSerializers = serializer
    } else {
        let current = SerializerBase.customSerializers
        while (current!.next != undefined) {
            current = current!.next
        }
        current!.next = serializer  // 链接到链尾
    }
}

// 分发调用
final writeCustomObject(kind: string, value: object) {
    let current = SerializerBase.customSerializers
    while (current) {
        if (current!.supports(kind)) {
            current!.serialize(this, value, kind)
            return
        }
        current = current!.next
    }
    this.writeInt8(Tags.UNDEFINED.valueOf())  // 不支持则写undefined
}
```

**反序列化端扩展:**

```typescript
export abstract class CustomDeserializer {
    protected supported: string
    protected constructor(supported_: string) {
        this.supported = supported_
    }
    supports(kind: string): boolean {
        return this.supported.includes(kind)
    }
    abstract deserialize(serializer: DeserializerBase, kind: string): object
    next: CustomDeserializer | undefined = undefined
}

class DateDeserializer extends CustomDeserializer {
    constructor() {
        super("Date")
    }
    deserialize(serializer: DeserializerBase, kind: string): Date {
        return new Date(serializer.readString())
    }
}

// 分发读取
final readCustomObject(kind: string): object {
    let current = DeserializerBase.customDeserializers
    while (current) {
        if (current!.supports(kind)) {
            return current!.deserialize(this, kind)
        }
        current = current!.next
    }
    const tag = this.readInt8()
    throw Error(`${kind} is not supported`)
}
```

### 4.1.2 Cangjie 缺失情况

**序列化端:**

```cangjie
// ✅ 抽象类定义存在
public abstract class CustomSerializer {
    public var supported: Array<String>
    init(supported: Array<String>) {
        this.supported = supported
    }
    public func supports(kind: String): Bool { 
        return this.supported.contains(kind) 
    }
    public func serialize(serializer: SerializerBase, value: Object, kind: String): Unit {}
    var next: ?CustomSerializer = Option.None
}

// ❌ 注册方法未实现
static func registerCustomSerializer(serializer: CustomSerializer) {
    // Improve:  ← 仅有注释，无实现
}

// ❌ 分发方法不可用
public func writeCustomObject(kind: String, value: Any): Unit {
    var current = SerializerBase.customSerializers
    // Improve:  ← 仅有注释
    println("Unsupported custom serialization for ${kind}, write undefined")
    this.writeInt8(Tag.UNDEFINED.value)  // 总是写undefined
}
```

**反序列化端:**

```cangjie
// ❌ 完全缺失CustomDeserializer抽象类

// ❌ readCustomObject直接抛异常
public func readCustomObject(kind: String): Object {
    throw Exception("readCustomObject")
}
```

### 4.1.3 修复方案

```cangjie
// 1. 实现序列化注册
static func registerCustomSerializer(serializer: CustomSerializer) {
    if (let Some(current) <- SerializerBase.customSerializers) {
        var node = current
        while (let Some(next) <- node.next) {
            node = next
        }
        node.next = Option.Some(serializer)
    } else {
        SerializerBase.customSerializers = Option.Some(serializer)
    }
}

// 2. 实现序列化分发
public func writeCustomObject(kind: String, value: Any): Unit {
    var current = SerializerBase.customSerializers
    while (let Some(ser) <- current) {
        if (ser.supports(kind)) {
            ser.serialize(this, value, kind)
            return
        }
        current = ser.next
    }
    this.writeInt8(Tag.UNDEFINED.value)
}

// 3. 添加CustomDeserializer抽象类
public abstract class CustomDeserializer {
    protected var supported: String
    protected init(supported_: String) {
        this.supported = supported_
    }
    public func supports(kind: String): Bool {
        return this.supported.contains(kind)
    }
    public abstract func deserialize(deserializer: DeserializerBase, kind: String): Object
    var next: ?CustomDeserializer = Option.None
}

// 4. 实现反序列化分发
public func readCustomObject(kind: String): Object {
    var current = DeserializerBase.customDeserializers
    while (let Some(deser) <- current) {
        if (deser.supports(kind)) {
            return deser.deserialize(this, kind)
        }
        current = deser.next
    }
    throw Exception("${kind} is not supported")
}

// 5. 内置Date支持
public class DateDeserializer <: CustomDeserializer {
    public DateDeserializer() {
        super("Date")
    }
    public func deserialize(deserializer: DeserializerBase, kind: String): Object {
        let isoString = deserializer.readString()
        // 假设Cangjie有Date构造函数
        return Date.parse(isoString)
    }
}
```

## 4.2 ArrayBuffer 序列化支持

### 4.2.1 ArkTS 完整实现

```typescript
// 序列化
final writeBuffer(value: ArrayBuffer) {
    this.holdAndWriteObject(value)  // 持有资源
    const ptr = InteropNativeModule._GetNativeBufferPointer(value)
    this.writePointer(ptr)  // 写入指针
    this.writeInt64(value.byteLength)  // 写入长度
}

// 反序列化
final readBuffer(): ArrayBuffer {
    const resource = this.readCallbackResource()
    const data = this.readPointer()
    const length = this.readInt64()
    InteropNativeModule._CallCallbackResourceHolder(resource.hold, resource.resourceId)
    return InteropNativeModule._MaterializeBuffer(
        data, length, resource.resourceId, resource.hold, resource.release
    )
}

// 依赖的原生方法
native static _GetNativeBufferPointer(data: ArrayBuffer): KPointer
native static _MaterializeBuffer(
    data: KPointer, 
    length: int64, 
    resourceId: int32, 
    hold: KPointer, 
    release: KPointer
): ArrayBuffer
```

### 4.2.2 Cangjie 缺失情况

```cangjie
// ❌ writeBuffer方法体被注释
public func writeBuffer(_buffer: Array<UInt8>) {
    // let resourceId = ResourceHolder.instance().registerAndHold(_buffer)
    // this.writeCallbackResource(CallbackResource(resourceId, 0, 0))
    // unsafe {
    //     let ptr = acquireArrayRawData(_buffer).pointer
    //     this.writePointer(UInt64(ptr.toUIntNative()))
    //     this.writeInt64(_buffer.size)
    // }
}

// ❌ readBuffer返回空数组
public func readBuffer(): Array<UInt8> {
    return Array<UInt8>()
}

// ❌ 缺失原生方法
// 无 _GetNativeBufferPointer
// 无 _MaterializeBuffer
```

### 4.2.3 修复方案

```cangjie
// 1. 实现writeBuffer（需要原生方法支持）
public func writeBuffer(_buffer: Array<UInt8>) {
    let resourceId = ResourceHolder.instance().registerAndHold(_buffer)
    this.writeInt32(resourceId)
    this.writePointer(0)  // hold指针（暂时为0）
    this.writePointer(0)  // release指针（暂时为0）
    
    unsafe {
        let handle = acquireArrayRawData(_buffer)
        this.writePointer(UInt64(handle.pointer.toUIntNative()))
        this.writeInt64(Int64(_buffer.size))
        releaseArrayRawData(handle)
    }
}

// 2. 实现readBuffer
public func readBuffer(): Array<UInt8> {
    let resource = this.readCallbackResource()
    let data = this.readPointer()
    let length = this.readInt64()
    
    // 创建数组并复制数据
    let result = Array<UInt8>(Int64(length), repeat: 0)
    unsafe {
        let handle = acquireArrayRawData(result)
        // 需要原生方法复制数据
        LibC.memcpy(handle.pointer, CPointer(data), UIntNative(length))
        releaseArrayRawData(handle)
    }
    
    return result
}
```

## 4.3 资源管理问题

### 4.3.1 registerAndHold 计数错误

**ArkTS (正确):**

```typescript
public registerAndHold(resource: object): ResourceId {
    const resourceId = ResourceHolder.nextResourceId++
    this.resources.set(resourceId, {
        resource: resource,
        holdersCount: 1,  // ✅ 正确初始化为1
    })
    return resourceId
}
```

**Cangjie (错误):**

```cangjie
public func registerAndHold(resource: Any): ResourceId {
    ResourceHolder.nextResourceId += 1
    let resourceId = ResourceHolder.nextResourceId
    this.resources.add(resourceId, ResourceInfo(resource, resourceId))  
    // ❌ 错误：第二个参数应该是holdersCount=1，但传入了resourceId
    return resourceId
}
```

**修复:**

```cangjie
public func registerAndHold(resource: Any): ResourceId {
    ResourceHolder.nextResourceId += 1
    let resourceId = ResourceHolder.nextResourceId
    this.resources.add(resourceId, ResourceInfo(resource, 1))  // ← 修复为1
    return resourceId
}
```

### 4.3.2 Disposable 接口缺失

**ArkTS:**

```typescript
export interface Disposable {
    dispose(): void;
}

export class ResourceHolder {
    private static disposables = new Array<Disposable>();
    private static disposablesSize = 0

    static register(resource: Disposable) { /* ... */ }
    static unregister(resource: Disposable) { /* ... */ }
    static disposeAll() { /* ... */ }
    static compactDisposables() { /* ... */ }
}
```

**Cangjie:** 完全缺失这套机制

**修复建议:** P2优先级，当前可暂不实现

## 4.4 协议兼容性问题

### 4.4.1 布尔值 undefined 标签

**ArkTS:**

```typescript
final writeBoolean(value: boolean | undefined) {
    if (value == undefined)
        unsafeMemory.writeInt8(pos, Tags.UNDEFINED);  // 101
    else if (value == true)
        unsafeMemory.writeInt8(pos, VALUE_TRUE.toByte());  // 1
    else if (value == false)
        unsafeMemory.writeInt8(pos, VALUE_FALSE.toByte());  // 0
}
```

**Cangjie (错误):**

```cangjie
public func writeBoolean(value: ?Bool): Unit {
    if(let Some(value) <- value) {
        SerializerBase.writeu8(..., if (value) {1} else {0})
    }
    else {
        SerializerBase.writeu8(..., RuntimeType.UNDEFINED.ordinal)  // -1 ❌
    }
}
```

**修复:**

```cangjie
public func writeBoolean(value: ?Bool): Unit {
    this.checkCapacity(1)
    if(let Some(value) <- value) {
        SerializerBase.writeu8(this._buffer, this.position, this._length, if (value) {1} else {0})
    }
    else {
        SerializerBase.writeu8(this._buffer, this.position, this._length, Tag.UNDEFINED.value)  // 101
    }
    this.position++
}
```

### 4.4.2 字符串终止符

**ArkTS:**

```typescript
final writeString(value: string) {
    const encodedLength = unsafeMemory.getStringSizeInBytes(value)
    // ...
    if (encodedLength > 0)
        unsafeMemory.writeString(pos + 4, value)
    unsafeMemory.writeInt8(pos + encodedLength + 4, 0)  // ← 添加\0
    unsafeMemory.writeInt32(pos, encodedLength + 1)  // ← 长度包含\0
    this._position = pos + encodedLength + 4 + 1
}
```

**Cangjie (缺失\0):**

```cangjie
public func writeString(value: String): Unit {
    this.checkCapacity(Int32(4 + value.size * 4 + 1))
    let encodedLength = InteropNativeModule._ManagedStringWrite(...)
    this.writeInt32(encodedLength)  // 长度不包含\0
    this.position += encodedLength  // 未添加\0
}
```

**修复:**

```cangjie
public func writeString(value: String): Unit {
    this.checkCapacity(Int32(4 + value.size * 4 + 1))
    let encodedLength = InteropNativeModule._ManagedStringWrite(
        value, this.asBuffer(), this._length, this.position + 4
    )
    // 添加终止符
    SerializerBase.writeu8(this._buffer, this.position + 4 + encodedLength, this._length, 0)
    this.writeInt32(encodedLength + 1)  // 长度包含终止符
    this.position += encodedLength + 1
}
```

---

# 第5章：修复计划与工作量估算

## 5.1 完整问题清单

| 序号 | 问题 | 类别 | 优先级 | 位置 | 预计工时 |
|------|------|------|--------|------|----------|
| 1 | writeFloat64缺失 | 数值序列化 | P0 | SerializerBase.cj | 0.5h |
| 2 | writeFloat32错误 | 数值序列化 | P0 | SerializerBase.cj:297-300 | 0.25h |
| 3 | writeNumber逻辑错误 | 数值序列化 | P0 | SerializerBase.cj:215-259 | 0.75h |
| 4 | readNumber不支持undefined | 数值反序列化 | P0 | DeserializerBase.cj:146-156 | 0.5h |
| 5 | Tag.FLOAT64缺失 | 协议定义 | P0 | Tag.cj | 0.1h |
| 6 | CustomSerializer注册 | 扩展机制 | P1 | SerializerBase.cj:80-82 | 1h |
| 7 | CustomDeserializer实现 | 扩展机制 | P1 | DeserializerBase.cj | 1.5h |
| 8 | registerAndHold错误 | 资源管理 | P1 | ResourceManager.cj:65-70 | 0.17h |
| 9 | writeBoolean协议 | 协议兼容 | P1 | SerializerBase.cj:310-319 | 0.17h |
| 10 | writeString终止符 | 协议兼容 | P1 | SerializerBase.cj:328-333 | 0.17h |
| 11 | writeBuffer实现 | ArrayBuffer | P2 | SerializerBase.cj:334-342 | 2h |
| 12 | readBuffer实现 | ArrayBuffer | P2 | DeserializerBase.cj:138-140 | 1.5h |
| 13 | Promise封装 | 异步支持 | P2 | SerializerBase.cj:186-201 | 0.5h |
| 14 | Disposable接口 | 资源管理 | P3 | ResourceManager.cj | 1h |
| 15 | 工具方法 | 易用性 | P3 | SerializerBase.cj | 0.5h |

## 5.2 按优先级分组

### P0级（阻断性） - 4小时

| 任务 | 工时 | 测试工时 | 总计 |
|------|------|----------|------|
| 数值类型修复（1-5） | 2h | 2h | 4h |

**里程碑**: 基础数值类型可用

### P1级（功能性） - 6小时

| 任务 | 工时 | 测试工时 | 总计 |
|------|------|----------|------|
| 扩展机制+协议兼容（6-10） | 3.5h | 2.5h | 6h |

**里程碑**: Date等自定义类型可用，协议完全兼容

### P2级（增强性） - 7小时

| 任务 | 工时 | 测试工时 | 总计 |
|------|------|----------|------|
| ArrayBuffer+Promise（11-13） | 4h | 3h | 7h |

**里程碑**: 二进制数据和异步API可用

### P3级（优化性） - 5小时

| 任务 | 工时 | 测试工时 | 总计 |
|------|------|----------|------|
| Disposable+工具（14-15） | 1.5h | 0.5h | 2h |

**里程碑**: 资源管理优化，开发体验提升

## 5.3 分阶段执行计划

### 阶段1: 核心修复（2天）

**目标**: 基础序列化能力可用

**任务**:
- Day 1 上午: P0-1,2,3,5（数值序列化）
- Day 1 下午: P0-4 + 单元测试
- Day 2: 集成测试 + Bug修复

**验收标准**:
- ✅ 所有数值类型属性可序列化
- ✅ 可选数值字段正确处理
- ✅ 与ArkTS端二进制格式兼容

### 阶段2: 功能补全（3天）

**目标**: 完整功能可用

**任务**:
- Day 3: P1-6,7（自定义序列化）
- Day 4: P1-8,9,10（协议兼容）
- Day 5: 端到端测试

**验收标准**:
- ✅ Date等自定义类型可跨端传输
- ✅ 所有基础类型协议完全兼容
- ✅ 资源管理逻辑正确

### 阶段3: 能力增强（4天）

**目标**: 高级特性可用

**任务**:
- Day 6-7: P2-11,12（ArrayBuffer）
- Day 8: P2-13（Promise）
- Day 9: P3-14,15 + 性能优化

**验收标准**:
- ✅ 二进制数据传输可用
- ✅ 异步API可用
- ✅ 性能达到ArkTS 80%

## 5.4 风险与对策

| 风险 | 概率 | 影响 | 对策 |
|------|------|------|------|
| Cangjie标准库API差异 | 高 | 中 | 提前验证API可用性 |
| 原生方法缺失 | 中 | 高 | 与原生团队协同开发 |
| 测试覆盖不足 | 中 | 中 | 建立完整测试矩阵 |
| 性能不达标 | 低 | 中 | 性能基准测试+优化 |

## 5.5 成功标准

### 功能性标准

- [ ] 所有组件属性可正常序列化/反序列化
- [ ] 与ArkTS端二进制格式100%兼容
- [ ] Date等自定义类型可跨端传输
- [ ] 可选字段（undefined）正确处理
- [ ] ArrayBuffer可传输
- [ ] 异步API可用

### 质量标准

- [ ] 单元测试覆盖率 > 80%
- [ ] 集成测试通过率 100%
- [ ] 无内存泄漏
- [ ] 无资源竞争
- [ ] 性能达到ArkTS 80%以上

### 文档标准

- [ ] API文档完整
- [ ] 使用示例齐全
- [ ] 迁移指南清晰
- [ ] 问题排查手册

---

**全部文档生成完毕。接下来将合并所有章节到一个完整文档。**

