import 'package:material_ui/material_ui.dart';

import '../data/station.dart';
import '../data/store.dart';
import 'ask_text.dart';
import 'theme_preview.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget section(String s) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(s, style: text.titleSmall?.copyWith(color: scheme.primary)),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                children: [
                  section('外观'),
                  const ThemePreview(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text('明暗', style: text.titleSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text('跟随系统'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('浅色'),
                        ),
                        ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                      ],
                      selected: {store.themeMode},
                      onSelectionChanged: (s) =>
                          store.update(() => store.themeMode = s.first),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                    child: Text('主题色', style: text.titleSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final cols = box.maxWidth >= 600
                            ? 7
                            : box.maxWidth >= 300
                            ? 4
                            : 3;
                        final w = (box.maxWidth - 8 * (cols - 1)) / cols;
                        final b = Theme.of(context).brightness;
                        ColorScheme preview(Color seed) => AppStore.schemeFor(
                          seed,
                          b,
                          store.schemeStyle,
                          store.contrast,
                        );
                        final sys = store.systemSeed;
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            SizedBox(
                              width: w,
                              child: SeedChoice(
                                name: '系统取色',
                                subtitle: sys == null ? '此系统不支持' : '随壁纸变化',
                                preview: sys == null ? null : preview(sys),
                                selected: store.seedIndex == kSeedSystem,
                                onTap: sys == null
                                    ? null
                                    : () => store.update(
                                        () => store.seedIndex = kSeedSystem,
                                      ),
                              ),
                            ),
                            for (var i = 0; i < kSeedColors.length; i++)
                              SizedBox(
                                width: w,
                                child: SeedChoice(
                                  name: kSeedNames[i],
                                  preview: preview(kSeedColors[i]),
                                  selected: store.seedIndex == i,
                                  onTap: () =>
                                      store.update(() => store.seedIndex = i),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                    child: Text('色彩风格', style: text.titleSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SegmentedButton<int>(
                      segments: [
                        for (var i = 0; i < kSchemeStyles.length; i++)
                          ButtonSegment(
                            value: i,
                            label: Text(kSchemeStyles[i].$1),
                          ),
                      ],
                      selected: {store.schemeStyle},
                      onSelectionChanged: (s) =>
                          store.update(() => store.schemeStyle = s.first),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: Text(
                      '柔和：同一色系，安静；鲜明：饱和度更高；多彩：提示与链换成反差更大的颜色，最容易分辨。',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                    child: Text('对比度', style: text.titleSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SegmentedButton<int>(
                      segments: [
                        for (var i = 0; i < kContrastLevels.length; i++)
                          ButtonSegment(
                            value: i,
                            label: Text(kContrastLevels[i].$1),
                          ),
                      ],
                      selected: {store.contrast},
                      onSelectionChanged: (s) =>
                          store.update(() => store.contrast = s.first),
                    ),
                  ),
                  section('盘面'),
                  SwitchListTile(
                    title: const Text('高亮相同数字'),
                    subtitle: const Text('选中一个数字时，标出盘面上所有相同的数字和候选数'),
                    value: store.highlightSame,
                    onChanged: (v) =>
                        store.update(() => store.highlightSame = v),
                  ),
                  SwitchListTile(
                    title: const Text('高亮所在区域'),
                    subtitle: const Text('标出与选中格同行、同列、同宫的格子'),
                    value: store.highlightPeers,
                    onChanged: (v) =>
                        store.update(() => store.highlightPeers = v),
                  ),
                  SwitchListTile(
                    title: const Text('显示计时'),
                    value: store.showTimer,
                    onChanged: (v) => store.update(() => store.showTimer = v),
                  ),
                  section('辅助'),
                  SwitchListTile(
                    title: const Text('填数后自动清理笔记'),
                    subtitle: const Text('填入数字后，删掉同区域其他格里的这个候选数'),
                    value: store.autoRemoveNotes,
                    onChanged: (v) =>
                        store.update(() => store.autoRemoveNotes = v),
                  ),
                  SwitchListTile(
                    title: const Text('标出填错的数字'),
                    subtitle: const Text('与答案不符的数字会立即标红，并计入错误次数'),
                    value: store.checkMistakes,
                    onChanged: (v) =>
                        store.update(() => store.checkMistakes = v),
                  ),
                  section('种子站'),
                  ListTile(
                    title: const Text('服务器地址'),
                    subtitle: Text(
                      store.serverUrl.isEmpty ? '未设置' : store.serverUrl,
                    ),
                    onTap: () async {
                      final v = await askText(
                        context,
                        title: '服务器地址',
                        initial: store.serverUrl,
                        hint: 'https://example.com',
                        validate: (s) => s.isEmpty || Station.parse(s) != null
                            ? null
                            : '请输入以 http:// 或 https:// 开头的地址',
                      );
                      if (v != null) store.update(() => store.serverUrl = v);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
