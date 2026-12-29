import 'package:material_ui/material_ui.dart';

import '../core/sudoku_core.dart';
import '../data/examples.dart';
import '../data/labels.dart';
import 'cage_calc.dart';
import 'example_page.dart';

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  /// 每个难度新增的技巧（技巧编号见 sudoku_core.h）
  static const List<List<int>> _tiers = [
    [],
    [2, 3, 22],
    [4, 5, 6, 23],
    [7, 8, 11, 14, 9, 10, 24],
    [15, 12, 16, 17, 18, 19, 13, 25],
    [20, 21],
    [26, 27, 28, 29],
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget section(String s) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(s, style: text.titleSmall?.copyWith(color: scheme.primary)),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('玩法与技巧'),
        actions: [
          IconButton(
            tooltip: '组合速算',
            icon: const Icon(Icons.calculate_outlined),
            onPressed: () => showCageCalculator(context),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                section('操作'),
                const ListTile(
                  leading: Icon(Icons.touch_app_outlined),
                  title: Text('先选格、再点数字'),
                  subtitle: Text(
                    '数字下方的小字是这个数字还剩几个没填。盘面会高亮最近用到的数字，选中空格时也不会消失，对应的数字键带一圈描边。',
                  ),
                ),
                const ListTile(
                  leading: Icon(Icons.lock_outline_rounded),
                  title: Text('长按数字可以锁定'),
                  subtitle: Text(
                    '锁定后点哪个格就填哪个格，适合连续填同一个数字；点题面给的数字可以直接换成锁定它。按住后可以滑动换格，松手才填。再点一次数字解除锁定。',
                  ),
                ),
                const ListTile(
                  leading: Icon(Icons.edit_outlined),
                  title: Text('笔记'),
                  subtitle: Text('打开后点数字是记候选数。菜单里可以一键填充全部候选数。'),
                ),
                ListTile(
                  leading: const Icon(Icons.calculate_outlined),
                  title: const Text('组合速算'),
                  subtitle: const Text(
                    '几个不同的数字凑出一个和有哪些组合，可以指定必含、排除的数字。杀手数独里选中一格，棋盘上方会列出所在笼子的组合，划掉的是与已填数字或笔记矛盾的；点它打开速算。',
                  ),
                  onTap: () => showCageCalculator(context),
                ),
                const ListTile(
                  leading: Icon(Icons.lightbulb_outline_rounded),
                  title: Text('提示'),
                  subtitle: Text(
                    '找出当前最简单的一步，并按“条件 → 结论”一步步讲给你看：用左右按钮（或方向键）翻页，盘面上会标出每一步用到的区域、候选数和链。',
                  ),
                ),
                const ListTile(
                  leading: Icon(Icons.keyboard_outlined),
                  title: Text('键盘'),
                  subtitle: Text(
                    '方向键移动，1–9 填数，退格擦除，N 笔记，H 提示，空格暂停，Ctrl/⌘+Z 撤销。',
                  ),
                ),
                section('玩法'),
                for (final v in kPlayableVariants)
                  ListTile(
                    title: Text('${kVariantNames[v]}数独'),
                    subtitle: Text(kVariantRules[v]),
                  ),
                section('难度是怎么定的'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    '每道题都由序列号现场推出，同一个序列号在任何设备上都是同一道题，并且只有一个解。题目由解题引擎像人一样从最简单的技巧开始尝试，'
                    '解完整道题所必须用到的最难技巧决定了难度。',
                    style: text.bodyMedium,
                  ),
                ),
                for (var l = 1; l <= kLevelMax; l++) ...[
                  section('${kLevelNames[l]}：${kLevelHints[l]}'),
                  for (final t in _tiers[l])
                    ExpansionTile(
                      title: Text(kTechniqueNames[t]),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      expandedAlignment: Alignment.centerLeft,
                      children: [
                        Text(kTechniqueHelp[t]),
                        if (kTechniqueExamples.containsKey(t))
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => ExamplePage(technique: t),
                                ),
                              ),
                              icon: const Icon(
                                Icons.play_circle_outline_rounded,
                              ),
                              label: const Text('看例子'),
                            ),
                          ),
                      ],
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
