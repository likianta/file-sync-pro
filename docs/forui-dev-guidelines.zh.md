# Forui 界面开发指南

本文档面向本项目的桌面 GUI 开发. 移动端 Android 界面暂不适用, 它仍然使用 Material.

## 1. 基本约定

1. 桌面端优先使用 Forui 组件. 当 Forui 没有对应组件时, 用基础 widgets (Container, Row, ListView 等) 加上 Forui 的设计令牌自行组合.
2. 允许 `material_ui` 作为底层依赖存在, 但不直接使用 Material 组件编写新界面. 理由:
   - Forui 本身依赖 `material_ui` 与 `cupertino_ui`.
   - `hugeicons` 在缺少 IconTheme 时会回退到 `Theme.of(context)`.
   - 仍需保留少量 Material 基础能力, 例如 `Scrollbar`, `SelectableText`, 文本选择手柄.
3. 应用外壳仍是 `MaterialApp`, 但 Forui 主题通过 `MaterialApp.builder` 注入. 见 `lib/app/app.dart`.
4. 尺寸一律使用逻辑像素 (DIP).
5. 需要被 agent 操作的自定义控件必须加 `ValueKey`.

## 2. 主题与设计令牌

### 2.1 主题文件

主题由 Forui CLI 生成, 位于 `lib/theme/`:

- `theme.dart`: 组装 `FThemeData`, 并缓存 `lightTheme` / `darkTheme`.
- `colors.dart`: 颜色令牌.
- `typography.dart`: 字体令牌.
- `style.dart`: 圆角, 边框, 阴影, 尺寸等.
- `icons.dart`: Forui 内部使用的 Hugeicons 映射.

如需重新生成:

```shell
dart run forui theme create --preset fcbbad
```

注意: 不要运行 `forui init`, 它会覆盖 `lib/main.dart`.

### 2.2 颜色

- 亮色主题主色: `#0969DA`.
- 暗色主题主色: `#388BFD`.
- 桌面端 `touch = false`, 使用紧凑尺寸.

读取方式:

```dart
final theme = FTheme.of(context);
theme.colors.background;
theme.colors.foreground;
theme.colors.primary;
theme.colors.primaryForeground;
theme.colors.muted;
theme.colors.mutedForeground;
theme.colors.border;
theme.colors.error;
```

不要写死颜色. 需要半透明时使用语义色的 `withValues(alpha: ...)`.

### 2.3 圆角与边框

```dart
theme.style.borderRadius.xs;   // 8
theme.style.borderRadius.sm;   // 11
theme.style.borderRadius.md;   // 14
theme.style.borderRadius.pill; // 100
theme.style.borderWidth;       // 1
```

`borderRadius` 的字段已经是 `BorderRadius` 对象, 直接传给 `BoxDecoration`, 不要再次 `BorderRadius.circular(...)`.

### 2.4 字体

- UI 字体与代码字体由 `lib/app/gui_config.dart` 的 `AppFonts` 提供.
- 用户可编辑 `tool/gui.config.json`:

```json
{
  "fontFamily": "HarmonyOS Sans SC Medium",
  "codeFontFamily": "Fira Code Retina"
}
```

- Windows 首次启动会自动写入上述默认值; 其他平台默认使用系统字体.
- 字体回退列表已包含中文兜底字体, 避免出现豆腐块.
- 正文使用 `theme.typography.body.*`, 标题使用 `body.md/lg` 加 `FontWeight.w600`.
- 路径, 日志, diff, id 等等宽文本使用 `appMonoStyle(context, size: 12)`.
- 不要引用 Inter, 它不包含中文字形.

### 2.5 图标

- 统一使用 Hugeicons.
- 业务图标通过 `AppIcon` 包装:

```dart
AppIcon(HugeIcons.strokeRoundedFolder01, size: 16, color: theme.colors.primary)
```

- Forui 组件内部的图标 (chevron, check, x 等) 使用主题中的 `theme.icons.*`.
- 选择图标前先确认常量存在, 例如 `HugeIcons.strokeRoundedRefresh`, `strokeRoundedFolderOpen`, `strokeRoundedServerStack01`.

## 3. 组件对照表

| 旧写法 (Material) | 本项目写法 (Forui) |
| --- | --- |
| `Card` | `FCard` |
| `FilledButton` | `FButton(variant: FButtonVariant.primary)` |
| `OutlinedButton` | `FButton(variant: FButtonVariant.outline)` |
| `TextButton` | `FButton(variant: FButtonVariant.ghost)` |
| 危险操作按钮 | `FButton(variant: FButtonVariant.destructive)` |
| `IconButton` | `FButton.icon` |
| `TextField` | `FTextField` (通过 `control` 管理文本) |
| `DropdownButton` | `FSelect` |
| `Switch` | `FSwitch` |
| `AlertDialog` / `Dialog` | `showFDialog` + `FDialog` |
| `showModalBottomSheet` | `showFSheet` |
| `SnackBar` | `showFToast` |
| `Tooltip` | `FTooltip` (应用已在根部提供 `FTooltipGroup`) |
| `ListTile` | `FTile` / `FItem` |
| `Chip` / 标签 | `FBadge` |
| `Divider` | `Container(height: 1, color: theme.colors.border)` |
| `InkWell` / `Material` | `FTappable` |
| `CircularProgressIndicator` | `FCircularProgress.loader(size: FCircularProgressSizeVariant.xs)` |
| `LinearProgressIndicator` | `FProgress` / `FDeterminateProgress` |

### 3.1 按钮

- 统一使用 `AppButton` / `AppIconButton` (定义在 `lib/app/ui.dart`), 不要直接写 `FButton`.
- 全局按钮高度为 32pt, 水平内边距为 16pt, 图标按钮固定 32x32.
- Forui 按钮使用 `onPress`, 不是 `onPressed`.
- `onPress == null` 即为禁用状态.
- 图标 + 文本使用 `prefix:` + `child:`.
- 纯图标按钮使用 `AppIconButton`, 通过 `tooltip` 提供说明.
- 需要提示时由 `AppButton` / `AppIconButton` 的 `tooltip` 参数自动包裹 `FTooltip`.

### 3.2 文本输入

`FTextField` 没有 `controller` 与 `onChange` 参数, 必须使用 control:

```dart
FTextField(
  control: FTextFieldControl.managed(
    controller: _name,
    onChange: (_) => setState(() {}),
  ),
  label: const Text('Device name'),
  hint: 'host:port',
  error: _error == null ? null : Text(_error!),
)
```

- 需要把外部状态作为唯一数据源时用 `FTextFieldControl.lifted`.
- 失焦提交仍然通过 `FocusNode` 监听实现, 不要依赖 onChanged 立即写盘.
- 多行输入使用 `minLines` / `maxLines`, 或 `expands: true` 且两者都为 null.
- 所有输入框和选择器统一使用 `size: appFieldSize` (即 sm), 默认高度为 32pt.
- 需要等宽字体的输入区域 (例如忽略规则, 冲突编辑) 使用 `style: appMonoFieldStyle(context)`, 不要使用 Material `TextField`.

### 3.3 下拉选择

```dart
FSelect<String>(
  control: FSelectControl<String>.lifted(
    value: selected,
    onChange: (value) { ... },
  ),
  items: {for (final item in items) item.name: item.id},
  label: const Text('Peer device'),
)
```

- `items` 的 key 是展示文本, value 是实际值.
- 需要显示名称与 id 不同时, 用 key 放名称, value 放 id.
- 菜单开关由 `FPopoverMenu` 的 `builder` 中的 `controller.toggle()` 控制.

### 3.4 对话框, 浮层与提示

```dart
final result = await showFDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (context, style, animation) => FDialog(
    builder: (context, style) => Padding(
      padding: const EdgeInsets.all(22),
      child: ...,
    ),
  ),
);
```

- `FDialog` 只提供背景与圆角, 内边距需要自己加.
- 关闭统一使用 `Navigator.of(context).pop(value)`.
- 轻量提示使用 `showFToast(context: context, title: Text(message))`.
- 注意事项: 不要在 `showFDialog` 的 builder 里再次调用 `showFDialog` 以外的弹窗, 嵌套确认框直接复用同一个 helper.

## 4. 自定义组件规范

Forui 没有 Tree 组件, 本项目的树形面板位于 `lib/features/sync/presentation/tree_panel.dart`, 它可以作为自定义组件的参考.

保持一致性的要点:

1. 容器使用 `FCard`, 分隔线颜色使用 `theme.colors.border`.
2. 行高使用固定 `itemExtent` (当前 32), 保证滚动性能与视觉节奏.
3. 行交互使用 `FTappable` 的 `builder`, 从 `Set<FTappableVariant>` 读取 `hovered` / `pressed` / `selected`:

```dart
FTappable(
  selected: selected,
  onPress: ...,
  builder: (context, variants, _) {
    final hovered = variants.contains(FTappableVariant.hovered);
    return ColoredBox(color: ...);
  },
)
```

4. 展开箭头使用 `AnimatedRotation` (约 160ms, `Curves.easeOutCubic`), 与 Forui 的展开动画节奏一致.
5. 目录 / 文件图标颜色分别使用 `primary` 与 `mutedForeground`.
6. 行内按钮的点击区域与行点击分开, 例如展开箭头用 `GestureDetector` 包住小区域, 避免整行点击与展开互相干扰.

## 5. 布局规范

1. 应用外壳使用 `FScaffold(childPad: false)`, 侧边栏使用 `FSidebar`, 宽度 232.
2. 页面自行绘制标题栏, 统一使用 `AppPageHeader`.
3. 卡片分组统一使用 `AppSection` (标题 + 副标题 + 操作区 + 内容).
4. 页面外边距: 20; 卡片内边距: 16 到 18; 元素间距: 8 / 12 / 16.
5. 双栏对比界面使用 `FResizable`, 两个 `FResizableRegion.flex(minFlex: 1)`.
6. 桌面优先保证信息密度, 但交互控件统一为 32pt 高; 标签/徽章那一行可以更低.
7. 响应式断点写在 `LayoutBuilder` 中, 例如同步工具栏在宽度小于 1060 时折成两行.
8. 设备卡片使用 `LongPressDraggable` + `DragTarget` 实现长按拖拽排序, 拖拽手柄放在 "Add pair" 同一行右侧; 不要引入 Material 的 `ReorderableListView`.

## 6. 状态与刷新

- 列表数据源变化时通过 `ListenableBuilder` / `AnimatedBuilder` 重建, 不手动持有快照.
- 对话框内部自行管理临时状态, 保存时一次性写回 store / controller.
- 异步操作期间禁用相关按钮, 并使用 `FCircularProgress.loader` 作为前缀图标.
- 错误使用 `AppErrorBanner` 展示, 不要使用 Material SnackBar.

## 7. 反模式

1. 在桌面新代码中使用 `Theme.of(context).textTheme` 或 `colorScheme`.
2. 使用 `Card`, `InkWell`, `Material`, `ListTile`, `TextField`, `DropdownButton`, `IconButton` 等 Material 组件.
3. 硬编码颜色值, 除非是业务语义色 (例如 diff 的红绿).
4. 直接使用 `FButton` / `FButton.icon` 绕过全局 32pt 与 16pt 内边距规范.
5. 给 `FButton` 传 `onPressed`.
6. 给 `FTextField` 传 `controller` 或 `onChange`.
6. 使用 `BorderRadius.circular(theme.style.borderRadius.x)`.
7. 在 `FTappable` 外层再套一层 `InkWell`.
8. 全量格式化整个 `lib/` 目录, 只格式化本轮修改过的文件.

## 8. 验证流程

1. 对本轮修改的文件执行 `dart format`.
2. 执行 `dart analyze lib`.
3. 启动 Windows 应用检查实际布局:

```shell
flutter run -d windows
```

4. 需要自动化验证时, 使用 Dart MCP / Marionette MCP 连接运行中的进程, 按 `ValueKey` 操作控件.
5. 不要随意运行全量测试; 只在与改动相关的测试文件上执行.
