import 'package:material_ui/material_ui.dart';

import '../data/station.dart';
import '../data/store.dart';
import 'ask_text.dart';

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
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Wrap(
                      spacing: 12,
                      children: [
                        for (var i = 0; i < kSeedColors.length; i++)
                          Semantics(
                            button: true,
                            selected: i == store.seedIndex,
                            label: '主题色 ${i + 1}',
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () =>
                                  store.update(() => store.seedIndex = i),
                              child: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: kSeedColors[i],
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: i == store.seedIndex
                                        ? scheme.onSurface
                                        : Colors.transparent,
                                    width: 3,
                                  ),
                                ),
                                child: i == store.seedIndex
                                    ? const Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                      ],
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
