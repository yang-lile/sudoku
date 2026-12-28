// 推理草稿面板：选工具（强链 / 弱链 / 标记），推导，查看并应用结论。
import 'package:material_ui/material_ui.dart';

import '../game/draft.dart';
import '../game/game_controller.dart';

class DraftPanel extends StatelessWidget {
  const DraftPanel({super.key, required this.c});

  final GameController c;

  @override
  Widget build(BuildContext context) {
    final d = c.draft!;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final r = d.result;
    final muted = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    final tools = SegmentedButton<DraftTool>(
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: const [
        ButtonSegment(
          value: DraftTool.strong,
          icon: Icon(Icons.horizontal_rule_rounded),
          label: Text('强链'),
          tooltip: '强链：两者至少一个为真',
        ),
        ButtonSegment(
          value: DraftTool.weak,
          icon: Icon(Icons.more_horiz_rounded),
          label: Text('弱链'),
          tooltip: '弱链：两者至多一个为真',
        ),
        ButtonSegment(
          value: DraftTool.mark,
          icon: Icon(Icons.adjust_rounded),
          label: Text('假设'),
          tooltip: '标记假设：为真 / 为假',
        ),
      ],
      selected: {d.tool},
      onSelectionChanged: (s) => d.setTool(s.first),
    );

    final actions = Row(
      children: [
        IconButton(
          tooltip: '撤销草稿',
          visualDensity: VisualDensity.compact,
          onPressed: d.canUndo ? d.undo : null,
          icon: const Icon(Icons.undo_rounded),
        ),
        IconButton(
          tooltip: '清空草稿',
          visualDensity: VisualDensity.compact,
          onPressed: d.isEmpty ? null : d.clear,
          icon: const Icon(Icons.delete_sweep_outlined),
        ),
        const Spacer(),
        TextButton(onPressed: c.toggleDraft, child: const Text('收起')),
        const SizedBox(width: 4),
        FilledButton.icon(
          onPressed: d.isEmpty ? null : d.derive,
          icon: const Icon(Icons.account_tree_outlined, size: 18),
          label: const Text('推导'),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.only(right: 4), child: tools),
          const SizedBox(height: 8),
          if (r == null)
            // 固定两行高：提示文字变长时盘面不跟着缩放，手指下的格子不会跑
            SizedBox(
              height: 2 * (muted?.fontSize ?? 12) * (muted?.height ?? 1.4) + 4,
              child: Text(
                d.status,
                style: muted,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            )
          else
            _Results(c: c, d: d, r: r),
          actions,
        ],
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.c, required this.d, required this.r});

  final GameController c;
  final DraftController d;
  final DraftResult r;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final small = text.bodySmall;
    final children = <Widget>[];

    if (r.invalid.isNotEmpty) {
      final (_, chk) = r.invalid.first;
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            '${r.invalid.length} 条链不成立（红色），推导时没用上。'
            '${r.invalid.length == 1 ? '原因' : '第一条'}：${chk.reason}',
            style: small?.copyWith(color: scheme.error),
          ),
        ),
      );
    }

    final hasCons = r.consequences != null;
    if (r.conclusions.isEmpty && !hasCons) {
      children.add(
        Text(
          '没有推出新结论。试着把强链连成一串，让两端的数都"看得见"同一个候选数。',
          style: small?.copyWith(color: scheme.onSurfaceVariant),
        ),
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }

    children.add(
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (hasCons)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('假设展开'),
                  selected: d.shown < 0,
                  onSelected: (_) => d.show(-1),
                ),
              ),
            for (var i = 0; i < r.conclusions.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(r.conclusions[i].title),
                  selected: d.shown == i,
                  onSelected: (_) => d.show(i),
                ),
              ),
          ],
        ),
      ),
    );

    final shown = d.shown >= 0 && d.shown < r.conclusions.length
        ? r.conclusions[d.shown]
        : null;
    final body = shown?.text ?? r.consequences?.text ?? '';
    children.add(
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 112),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 6, right: 4),
          child: Text(body, style: small),
        ),
      ),
    );
    if (shown != null) {
      children.add(
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () {
              if (!c.applyDerivation(shown)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('这个结论和答案对不上：笔记里可能删掉了不该删的候选数。')),
                );
              }
            },
            icon: const Icon(Icons.check_rounded, size: 18),
            label: Text('应用 ${shown.title}'),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}
