# Canvas API `number` 参数 FFI 传递机制分析

## 检查文件
- `bridge_generated.cc`：FFI 桥接代码
- `koala-types.h`：Interop 类型定义

---

## 🔍 核心发现：`KInteropNumber` 结构体

### 定义（koala-types.h）
```cpp
struct KInteropNumber {
    int8_t tag;        // 类型标签
    union {
        int32_t i32;   // 整数值
        float f32;     // 浮点值
    };
    
    // 构造函数
    KInteropNumber() {
        this->tag = 0;
        this->i32 = 0;
    }
    
    KInteropNumber(int32_t value) {
        this->tag = INTEROP_TAG_INT32;
        this->i32 = value;
    }
    
    KInteropNumber(float value) {
        this->tag = INTEROP_TAG_FLOAT32;
        this->f32 = value;
    }
    
    KInteropNumber(InteropNumber value) {
        this->tag = value.tag;
        this->i32 = value.i32;
    }
    
    // ⚠️ 关键方法：从 double 转换
    static inline KInteropNumber fromDouble(double value) {
        KInteropNumber result;
        // 判断是否为整数
        if (value == std::floor(value)) {
            result.tag = INTEROP_TAG_INT32;
            result.i32 = static_cast<int>(value);  // 整数 → int32
        } else {
            result.tag = INTEROP_TAG_FLOAT32;
            result.f32 = static_cast<float>(value); // 浮点 → float32
        }
        return result;
    }
};
```

### 关键特性
1. **Tagged Union（带标签的联合体）**：
   - `tag`：标识当前值是 `int32` 还是 `float32`
   - `union`：根据 tag 存储不同类型的值

2. **智能转换**：
   - JavaScript 的 `number` → `KInteropNumber`
   - 自动判断：整数 → `int32`，浮点 → `float32`
   - **与 `writeNumber` 的逻辑一致！**

---

## 📊 Canvas API 的完整调用链

### ArkTS 侧（canvas.ets）
```typescript
// 1. 用户调用
public arc(x: number, y: number, radius: number, startAngle: number, endAngle: number, counterclockwise?: boolean): void {
    const x_casted = x as (number)
    const y_casted = y as (number)
    const radius_casted = radius as (number)
    const startAngle_casted = startAngle as (number)
    const endAngle_casted = endAngle as (number)
    const counterclockwise_casted = counterclockwise as (boolean | undefined)
    
    // 2. 调用序列化方法
    this.arc_serialize(x_casted, y_casted, radius_casted, startAngle_casted, endAngle_casted, counterclockwise_casted)
}

// 3. 序列化方法（仅序列化可选参数）
arc_serialize(x: number, y: number, radius: number, startAngle: number, endAngle: number, counterclockwise?: boolean): void {
    const thisSerializer : SerializerBase = SerializerBase.hold()
    
    // ⚠️ 仅序列化 counterclockwise（可选参数）
    if (counterclockwise !== undefined) {
        thisSerializer.writeInt8(RuntimeType.OBJECT)
        const counterclockwiseTmpValue  = counterclockwise!
        thisSerializer.writeBoolean(counterclockwiseTmpValue)
    } else {
        thisSerializer.writeInt8(RuntimeType.UNDEFINED)
    }
    
    // 4. 调用 Native Module（number 参数直接传递）
    ArkUIGeneratedNativeModule._CanvasPath_arc(
        this.peer!.ptr,        // this 指针
        x, y, radius,          // ⚠️ number 参数直接传递
        startAngle, endAngle,  // ⚠️ number 参数直接传递
        thisSerializer.asBuffer(),  // 仅用于 counterclockwise
        thisSerializer.length()
    )
    thisSerializer.release()
}
```

### C++ 侧（bridge_generated.cc）
```cpp
// 5. FFI 桥接函数
void impl_CanvasPath_arc(
    Ark_NativePointer thisPtr, 
    KInteropNumber x,          // ⚠️ JavaScript number → KInteropNumber
    KInteropNumber y, 
    KInteropNumber radius, 
    KInteropNumber startAngle, 
    KInteropNumber endAngle, 
    KSerializerBuffer thisArray,  // 用于 counterclockwise
    int32_t thisLength
) {
    Ark_CanvasPath self = reinterpret_cast<Ark_CanvasPath>(thisPtr);
    
    // 6. 反序列化 counterclockwise
    DeserializerBase thisDeserializer(thisArray, thisLength);
    const auto counterclockwiseValueTempTmpBuf_runtimeType = static_cast<Ark_RuntimeType>(thisDeserializer.readInt8());
    Opt_Boolean counterclockwiseValueTempTmpBuf = {};
    counterclockwiseValueTempTmpBuf.tag = counterclockwiseValueTempTmpBuf_runtimeType == INTEROP_RUNTIME_UNDEFINED ? INTEROP_TAG_UNDEFINED : INTEROP_TAG_OBJECT;
    if ((counterclockwiseValueTempTmpBuf_runtimeType) != (INTEROP_RUNTIME_UNDEFINED)) {
        counterclockwiseValueTempTmpBuf.value = thisDeserializer.readBoolean();
    }
    Opt_Boolean counterclockwiseValueTemp = counterclockwiseValueTempTmpBuf;
    
    // 7. 调用实际的 accessor（将 KInteropNumber 转为 Ark_Number*）
    GetAccessors()->getCanvasPathAccessor()->arc(
        self, 
        (const Ark_Number*) (&x),          // ⚠️ 转为指针传递
        (const Ark_Number*) (&y), 
        (const Ark_Number*) (&radius), 
        (const Ark_Number*) (&startAngle), 
        (const Ark_Number*) (&endAngle), 
        static_cast<Opt_Boolean*>(&counterclockwiseValueTemp)
    );
}

// 8. 宏定义（注册 FFI 函数）
KOALA_INTEROP_DIRECT_V8(
    CanvasPath_arc,         // 函数名
    Ark_NativePointer,      // thisPtr
    KInteropNumber,         // x
    KInteropNumber,         // y
    KInteropNumber,         // radius
    KInteropNumber,         // startAngle
    KInteropNumber,         // endAngle
    KSerializerBuffer,      // buffer
    int32_t                 // length
)
```

---

## 🎯 关键机制总结

### 1. **`KInteropNumber` 的作用**
- **作用**：在 FFI 边界直接传递 JavaScript `number` 类型
- **优势**：
  - 避免序列化/反序列化开销
  - 性能高效（直接内存传递）
  - 自动处理整数/浮点判断

### 2. **与 `writeNumber` 的对比**

| 特性 | `KInteropNumber`（Canvas API） | `writeNumber`（Configuration） |
|------|------------------------------|-------------------------------|
| **使用场景** | Canvas、Path 等图形 API | Configuration、Options 等状态数据 |
| **传递方式** | **直接 FFI 传参** | 序列化到 buffer |
| **类型判断** | C++ 侧（`fromDouble`） | Cangjie/ArkTS 侧（`isInt()`） |
| **性能** | **高**（无序列化） | 较低（需序列化） |
| **适用场景** | 高频调用 | 低频调用 |
| **整数/浮点** | `int32` / `float32` | `int32` / `float32` |

### 3. **`writeNumber` 的实现逻辑对比**

#### ArkTS `SerializerBase.writeNumber`
```typescript
final writeNumber(value: number | undefined) {
    if (value.isInt() && value >= INT32_MIN && value <= INT32_MAX) {
        this.writeTag(Tags.INT32)
        this.writeInt32(value.toInt())      // 整数 → writeInt32
    } else {
        this.writeInt8(Tags.FLOAT32)
        this.writeFloat32(value.toFloat())  // 浮点 → writeFloat32
    }
}
```

#### C++ `KInteropNumber::fromDouble`
```cpp
static inline KInteropNumber fromDouble(double value) {
    KInteropNumber result;
    if (value == std::floor(value)) {
        result.tag = INTEROP_TAG_INT32;
        result.i32 = static_cast<int>(value);  // 整数 → int32
    } else {
        result.tag = INTEROP_TAG_FLOAT32;
        result.f32 = static_cast<float>(value); // 浮点 → float32
    }
    return result;
}
```

**结论**：**完全一致的逻辑**！都是智能判断整数/浮点，然后选择对应的存储方式。

---

## 📊 数值传递的三种模式

### 模式对比表

| 模式 | 类型定义 | 传递方式 | 判断时机 | 存储格式 | 示例 |
|------|---------|---------|---------|---------|------|
| **精确类型** | `double`/`int32` | 序列化 buffer | 编译期 | `writeFloat64`/`writeInt32` | `Text.fontSize` |
| **通用类型（序列化）** | `number` | 序列化 buffer | 运行时（序列化侧） | `writeNumber` → `int32`/`float32` | `TextTimerConfiguration.count` |
| **通用类型（直接传参）** | `number` | FFI 直接传参 | 运行时（C++ 侧） | `KInteropNumber` → `int32`/`float32` | `Canvas.arc(x, y)` |

---

## 🎯 对我们 Cangjie 方案的影响

### ✅ **已有的设计完全正确**
1. **组件属性（精确类型）**：
   - `double` → `Float64<sourceType:'double'>` → `writeFloat64` ✅
   - `int32` → `Int32<sourceType:'int32'>` → `writeInt32` ✅

2. **Configuration/Options（通用类型）**：
   - `number` → `Float64<sourceType:'number'>` → `writeNumber` ✅
   - `writeNumber` 内部智能判断整数/浮点 ✅

### ⚠️ **Canvas API 的特殊处理**
如果我们要支持 Canvas API，有两种选择：

#### 选择 1：统一使用序列化模式（简单）
```cangjie
// Cangjie 侧
public func arc(x: Float64, y: Float64, radius: Float64, ...): Unit {
    let thisSerializer = SerializerBase.hold()
    thisSerializer.writeNumber(x)       // ⚠️ 使用 writeNumber
    thisSerializer.writeNumber(y)
    thisSerializer.writeNumber(radius)
    // ...
    NativeModule.callCanvas(thisSerializer.asBuffer())
}
```

**优点**：实现简单，与其他 API 一致  
**缺点**：性能稍差（需要序列化/反序列化）

#### 选择 2：实现直接传参模式（性能优化）
```cangjie
// Cangjie 侧
public func arc(x: Float64, y: Float64, radius: Float64, ...): Unit {
    // 直接调用 Native 方法，传递 Float64 参数
    NativeModule.canvasArc(this.peer.ptr, x, y, radius, ...)
}

// C++ 侧需要实现 Cangjie → KInteropNumber 的转换
```

**优点**：性能最优  
**缺点**：需要额外实现 Cangjie FFI 绑定

### 📝 推荐方案
1. **第一阶段**：使用选择 1（统一序列化），快速实现功能
2. **第二阶段**：如果 Canvas 性能成为瓶颈，再实现选择 2（直接传参）

---

## 📋 总结

### 核心发现
1. **Canvas API 不使用序列化**：
   - `number` 参数通过 `KInteropNumber` 结构体直接在 FFI 边界传递
   - `KInteropNumber` 内部实现了智能的整数/浮点判断
   - **与 `writeNumber` 的逻辑完全一致**

2. **三种数值传递模式**：
   - 精确类型（编译期确定） → 精确 writer
   - 通用类型-序列化（运行时判断） → `writeNumber`
   - 通用类型-直接传参（C++ 侧判断） → `KInteropNumber`

3. **我们的方案完全正确**：
   - `double` → `writeFloat64` ✅
   - `int32` → `writeInt32` ✅
   - `number` → `writeNumber` ✅
   - Canvas 可选择统一序列化或直接传参

---

**报告生成时间**: 2025-10-22  
**检查文件**: bridge_generated.cc, koala-types.h  
**核心发现**: `KInteropNumber` 结构体 = `writeNumber` 的 C++ 版实现

