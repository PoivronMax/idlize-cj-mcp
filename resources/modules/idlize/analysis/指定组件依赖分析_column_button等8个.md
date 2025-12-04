# 8个指定组件的依赖分析

## 指定组件列表

1. **column** - 列布局
2. **button** - 按钮
3. **stack** - 堆叠布局
4. **scroll** - 滚动容器
5. **grid** - 网格布局
6. **gridItem** - 网格项
7. **image** - 图片
8. **text** - 文本

---

## 依赖统计总览

| 类别 | 数量 | 说明 |
|------|------|------|
| **总依赖数** | **77** | 所有唯一依赖的总数 |
| 核心基础（必须） | 51 | common, enums, units 中的类型 |
| 包内依赖 | 15 | 其他 arkui.component 子包 |
| arkui 其他包 | 4 | stateManagement.runtime |
| global 包 | 1 | resource.Resource |
| ohos 包 | 5 | multimedia, graphics, base 等 |

---

## 详细依赖分类

### 1. 🎯 核心基础依赖（必须包含）

这些是**所有组件都需要**的基础文件，必须复制：

#### 1.1 `arkui/component/common.idl` (19个类型)

```
✓ AttributeModifier       # 属性修改器
✓ Bindable               # 可绑定接口
✓ Callback               # 通用回调
✓ CommonConfiguration    # 通用配置
✓ CommonMethod           # 通用方法（基类）
✓ ContentModifier        # 内容修改器
✓ EdgeEffectOptions      # 边缘效果选项
✓ ICurve                 # 曲线接口
✓ ItemDragInfo           # 拖拽信息
✓ NestedScrollOptions    # 嵌套滚动选项
✓ OnItemDragStartCallback # 拖拽开始回调
✓ OnScrollCallback       # 滚动回调
✓ OnWillScrollCallback   # 即将滚动回调
✓ Optional               # 可选类型
✓ PixelMap               # 像素图
✓ PointLightStyle        # 点光源样式
✓ RectResult             # 矩形结果
✓ ScrollableCommonMethod # 可滚动通用方法
✓ ShadowOptions          # 阴影选项
```

**被引用次数**：
- `CommonMethod`: 8次（所有组件）
- `AttributeModifier`: 8次（所有组件）

#### 1.2 `arkui/component/enums.idl` (21个枚举)

```
✓ Alignment                    # 对齐方式
✓ BarState                     # 滚动条状态
✓ Color                        # 颜色枚举
✓ CopyOptions                  # 复制选项
✓ Curve                        # 曲线类型
✓ Edge                         # 边缘
✓ EdgeEffect                   # 边缘效果
✓ EllipsisMode                 # 省略号模式
✓ FlexAlign                    # Flex 对齐
✓ FontStyle                    # 字体样式
✓ FontWeight                   # 字体粗细
✓ HorizontalAlign              # 水平对齐
✓ ImageFit                     # 图片适配
✓ ImageRepeat                  # 图片重复
✓ LineBreakStrategy            # 换行策略
✓ ScrollSource                 # 滚动源
✓ TextAlign                    # 文本对齐
✓ TextCase                     # 文本大小写
✓ TextHeightAdaptivePolicy     # 文本高度自适应
✓ TextOverflow                 # 文本溢出
✓ TextSelectableMode           # 文本选择模式
✓ WordBreak                    # 单词换行
```

#### 1.3 `arkui/component/units.idl` (11个类型)

```
✓ ColorFilter        # 颜色滤镜
✓ ColorMetrics       # 颜色度量
✓ Dimension          # 尺寸
✓ EdgeWidths         # 边缘宽度
✓ Font               # 字体
✓ Length             # 🔥 长度类型（关键！）
✓ LengthMetrics      # 长度度量
✓ Resource           # 资源
✓ ResourceColor      # 资源颜色
✓ ResourceStr        # 资源字符串
✓ VoidCallback       # 空回调
```

**关键类型**：
```idl
// units.idl 中的定义
typedef (String or f64 or Resource) Length;  // 🔥 double → f64
```

---

### 2. 📦 包内依赖（15个额外文件）

这些是 `arkui.component` 包内的其他组件文件，需要额外复制：

#### 2.1 builder 相关（1个）
- `builder.idl` → `CustomBuilder`

#### 2.2 list 相关（2个）
- `list.idl` → `ScrollSnapAlign`, `ScrollState`

#### 2.3 scroll 相关（2个）
- `scroll.idl` → `OnScrollFrameBeginCallback`, `Scroller`

#### 2.4 image 相关（2个）
- `imageCommon.idl` → `ImageAIOptions`, `ImageAnalyzerConfig`

#### 2.5 text 相关（5个）
- `textCommon.idl` → 5个类型
  - `EditMenuOptions`
  - `FontSettingOptions`
  - `LayoutManager`
  - `SelectDataDetectorConfig`
  - `TextDataDetectorConfig`

#### 2.6 richEditor 相关（1个）
- `richEditor.idl` → `SelectionMenuOptions`

#### 2.7 styledString 相关（2个）
- `styledString.idl` → `DecorationStyleInterface`, `StyledString`

**依赖关系**：

```
text.idl
├─ textCommon.idl       (5个类型)
├─ styledString.idl     (2个类型)
└─ richEditor.idl       (1个类型)

scroll.idl
└─ scroll.idl 内部类型  (2个类型)

grid.idl
└─ scroll.idl           (2个类型)

image.idl
└─ imageCommon.idl      (2个类型)
```

---

### 3. 🔧 arkui 其他包（4个类型）

#### 3.1 `arkui/stateManagement/runtime.idl`

```
✓ ComponentBuilder          # 组件构建器
✓ __memo_context_type      # Memo 上下文类型
✓ __memo_id_type           # Memo ID 类型
✓ memo                     # Memo 函数
```

**被引用次数**：
- `ComponentBuilder`: 8次（所有组件）
- `memo`: 8次（所有组件）

---

### 4. 🌐 global 包（1个）

#### 4.1 `global/resource.idl`

```
✓ Resource                 # 资源类型
```

**被引用次数**：7次

---

### 5. 📚 ohos 包（5个）

#### 5.1 `ohos/base.idl`
```
✓ BusinessError            # 业务错误
```

#### 5.2 `ohos/multimedia/image.idl`
```
✓ image.default            # 图片处理
```

#### 5.3 `ohos/graphics/drawing.idl`
```
✓ drawing.default          # 绘图 API
```

#### 5.4 `ohos/matrix4.idl`
```
✓ matrix4.default          # 矩阵变换
```

#### 5.5 `ohos/arkui/drawableDescriptor.idl`
```
✓ DrawableDescriptor       # 可绘制描述符
```

**说明**：这些主要被 `image.idl` 使用

---

## 按组件的依赖详情

### Column（最简单）

**依赖文件数**：7

```
✓ arkui/component/common.idl       (2个类型)
✓ arkui/component/enums.idl        (2个类型)
✓ global/resource.idl              (1个类型)
✓ arkui/stateManagement/runtime.idl (2个类型)
```

### Button

**依赖文件数**：7 + 1个 Configuration

```
✓ 基础依赖（同 Column）
✓ arkui/component/units.idl        (4个类型：Length, Font, ResourceStr, ResourceColor)
✓ 额外 enums                       (4个文本相关枚举)
```

### Stack（最简单之一）

**依赖文件数**：5

```
✓ arkui/component/common.idl       (2个类型)
✓ arkui/component/enums.idl        (1个类型：Alignment)
✓ arkui/stateManagement/runtime.idl (2个类型)
```

### Scroll（复杂）

**依赖文件数**：7 + scroll.idl 内部类型

```
✓ 基础依赖
✓ arkui/component/units.idl        (5个类型)
✓ arkui/component/list.idl         (2个类型：ScrollSnapAlign, ScrollState)
✓ 额外 enums                       (6个滚动相关枚举)
✓ 额外 common 类型                 (7个滚动相关类型)
```

### Grid（较复杂）

**依赖文件数**：8

```
✓ 基础依赖
✓ arkui/component/scroll.idl       (2个类型)
✓ 额外 common 类型                 (8个网格/滚动相关)
```

### GridItem（简单）

**依赖文件数**：4

```
✓ arkui/component/common.idl       (2个类型)
✓ arkui/stateManagement/runtime.idl (2个类型)
```

### Image（最复杂之一）

**依赖文件数**：11

```
✓ 基础依赖
✓ arkui/component/imageCommon.idl  (2个类型)
✓ arkui/component/units.idl        (4个类型)
✓ ohos/* 包                        (5个文件)
```

### Text（最复杂）

**依赖文件数**：12

```
✓ 基础依赖
✓ arkui/component/textCommon.idl   (5个类型)
✓ arkui/component/styledString.idl (2个类型)
✓ arkui/component/richEditor.idl   (1个类型)
✓ arkui/component/builder.idl      (1个类型)
✓ arkui/component/units.idl        (4个类型)
✓ 额外 enums                       (10个文本相关枚举)
```

---

## 最小文件清单

要支持这 8 个组件，需要复制以下文件：

### 必须的基础文件（10个）

```bash
@ohos.base.idl                          # ← 关键！ErrorCallback
arkui/Graphics.idl                      # LengthMetrics 等
arkui/stateManagement/runtime.idl       # ComponentBuilder, memo
arkui/component/common.idl              # 🔥 基础类型（19个）
arkui/component/enums.idl               # 🔥 枚举（21个）
arkui/component/units.idl               # 🔥 Length 等（11个）
global/resource.idl                     # Resource
```

### 指定的 8 个组件

```bash
arkui/component/column.idl
arkui/component/button.idl
arkui/component/stack.idl
arkui/component/scroll.idl
arkui/component/grid.idl
arkui/component/gridItem.idl
arkui/component/image.idl
arkui/component/text.idl
```

### 额外依赖文件（8个）

```bash
arkui/component/builder.idl             # text 需要
arkui/component/list.idl                # scroll 需要
arkui/component/imageCommon.idl         # image 需要
arkui/component/textCommon.idl          # text 需要
arkui/component/styledString.idl        # text 需要
arkui/component/richEditor.idl          # text 需要
```

### ohos 包（5个，image 需要）

```bash
ohos/base.idl                           # 已在必须基础文件中
ohos/multimedia/image.idl
ohos/graphics/drawing.idl
ohos/matrix4.idl
ohos/arkui/drawableDescriptor.idl
```

---

## 总文件数统计

| 类别 | 数量 |
|------|------|
| 必须基础文件 | 7 |
| 指定的组件 | 8 |
| 额外依赖（arkui.component） | 6 |
| ohos 包 | 4 |
| **总计** | **~25 个文件** |

---

## 使用脚本构建

### 方法 1：自动构建

```bash
cd /home/wentao/repo/our_idlize/idlize/arkgen

# 运行脚本，指定 8 个组件
./tools/build-idl-subset.sh column button stack scroll grid gridItem image text
```

**脚本会自动**：
1. ✅ 复制所有必须的基础文件（7个）
2. ✅ 复制指定的 8 个组件
3. ✅ 分析并复制额外依赖（textCommon, imageCommon 等）
4. ✅ 检查并复制 ohos 包依赖
5. ✅ 生成 README.md 说明文档

### 方法 2：手动验证

```bash
# 1. 查看 text.idl 的所有依赖
grep "^import" /path/to/cbg/idl/arkui/component/text.idl

# 2. 查看 image.idl 的 ohos 依赖
grep "^import ohos" /path/to/cbg/idl/arkui/component/image.idl

# 3. 验证 Length 类型定义
grep "typedef.*Length" /path/to/cbg/idl/arkui/component/units.idl
```

---

## 预期输出

### 脚本执行后

```
========================================
构建 IDL 最小子集
========================================

指定的组件: column button stack scroll grid gridItem image text

步骤 1: 复制基础依赖文件...
  ✓ @ohos.base.idl
  ✓ arkui/Graphics.idl
  ✓ arkui/stateManagement/runtime.idl
  ✓ arkui/component/common.idl
  ✓ arkui/component/enums.idl
  ✓ arkui/component/units.idl
  ✓ global/resource.idl

步骤 2: 复制指定的组件...
  ✓ column.idl
  ✓ button.idl
  ✓ stack.idl
  ✓ scroll.idl
  ✓ grid.idl
  ✓ gridItem.idl
  ✓ image.idl
  ✓ text.idl

步骤 3: 分析并复制额外依赖...
  发现额外依赖：
    ✓ builder.idl
    ✓ list.idl
    ✓ imageCommon.idl
    ✓ textCommon.idl
    ✓ styledString.idl
    ✓ richEditor.idl

步骤 4: 检查可选依赖...
  ✓ ohos/graphics/drawing.idl (被引用)
  ✓ ohos/multimedia/image.idl (被引用)
  ✓ ohos/matrix4.idl (被引用)
  ✓ ohos/arkui/drawableDescriptor.idl (被引用)

========================================
构建完成！
========================================

📊 统计信息：
  - 总文件数: 25
  - 组件文件: 14 (8个指定 + 6个额外依赖)
  - 基础依赖: 11

✅ 成功复制的组件 (8):
  - column.idl
  - button.idl
  - stack.idl
  - scroll.idl
  - grid.idl
  - gridItem.idl
  - image.idl
  - text.idl

🔍 验证 Length 类型定义：
typedef (String or f64 or Resource) Length;

📁 输出目录: ./tests/idl-subset
```

---

## 验证关键点

### 1. Length 类型定义

```bash
$ grep "typedef.*Length" tests/idl-subset/arkui/component/units.idl
typedef (String or f64 or Resource) Length;  # ✅ 正确！
```

### 2. 依赖完整性

```bash
# 运行代码生成，不应有 "Can not resolve" 错误
$ npm run run:cj:idl:subset

# 如果成功，说明依赖完整
```

### 3. 序列化代码

```bash
# 生成后检查
$ grep -r "writeFloat64" out/cangjie/generated-from-idl-subset/

# 预期：在 CommonMethodPeer.cj 等文件中看到
# thisSerializer.writeFloat64(valueForIdx1)  ← Length 的 f64 分支
```

---

## 复杂度对比

| 组件 | 复杂度 | 主要依赖 |
|------|--------|---------|
| stack | ⭐ 最简单 | 只需基础 |
| column | ⭐ 简单 | 只需基础 |
| gridItem | ⭐ 简单 | 只需基础 |
| button | ⭐⭐ 中等 | + units |
| scroll | ⭐⭐⭐ 复杂 | + list + units |
| grid | ⭐⭐⭐ 复杂 | + scroll + units |
| image | ⭐⭐⭐⭐ 很复杂 | + imageCommon + ohos包 |
| text | ⭐⭐⭐⭐⭐ 最复杂 | + textCommon + richEditor + builder |

---

## 总结

### 关键发现

1. **基础依赖最重要**：`common.idl`, `enums.idl`, `units.idl` 包含 51 个基础类型
2. **text 和 image 最复杂**：需要额外的 8 个依赖文件
3. **总文件数可控**：25 个文件，生成时间约 30-60 秒
4. **Length 类型已正确转换**：`double` → `f64`

### 下一步

```bash
# 1. 构建子集
./tools/build-idl-subset.sh column button stack scroll grid gridItem image text

# 2. 运行生成
npm run run:cj:idl:subset

# 3. 验证
grep "writeFloat64" out/cangjie/generated-from-idl-subset/sig/arkoala-cj/cjv2/src/peers/*Common*.cj
```

