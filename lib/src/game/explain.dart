// 把一步提示拆成"条件 → 条件 → 结论"的若干小步，每一步都有自己的盘面标注。
// 只依赖引擎给出的依据（区域、依据格、链、网的分支），不重新做推理。
import 'dart:typed_data';

import '../core/sudoku_core.dart';
import '../data/labels.dart';

/// 讲解中的一步：一段文字，加上盘面上要标出的东西
class ExplainStep {
  const ExplainStep(
    this.text, {
    this.houses = const [],
    this.marks = const {},
    this.elims = const {},
    this.paths = const [],
    this.placed = const {},
    this.struck = const {},
    this.focus = const {},
    this.blocked = const {},
    this.bad = const {},
    this.place = -1,
    this.placeDigit = 0,
    this.conclusion = false,
  });

  final String text;

  /// 高亮的区域（区域编号）
  final List<int> houses;

  /// 作为条件的候选数：格 → 位图
  final Map<int, int> marks;

  /// 结论要删去的候选数
  final Map<int, int> elims;

  /// 链（已经走过的部分）
  final List<List<ChainNode>> paths;

  /// 网的分支里假设或推出的数字：格 → 数字（不是真的填进盘面）
  final Map<int, int> placed;

  /// 网的分支里被排除的候选数
  final Map<int, int> struck;

  /// 描边强调的格
  final Set<int> focus;

  /// 不能填所讨论数字的格（画斜线）
  final Set<int> blocked;

  /// 出现矛盾的格
  final Set<int> bad;

  /// 结论填数
  final int place;
  final int placeDigit;
  final bool conclusion;
}

/// 格的简写：R3C5 表示第 3 行第 5 列
String cellTag(int cell) => 'R${cell ~/ 9 + 1}C${cell % 9 + 1}';

String _lit(int cell, int d, bool on) => '${cellTag(cell)}${on ? '=' : '≠'}$d';

List<int> _digits(int mask) => [
  for (var d = 1; d <= 9; d++)
    if (mask & (1 << d) != 0) d,
];

String _join(Iterable<int> ds) => ds.join('、');

/// 区域名称
String houseName(Rules rules, int h) {
  if (h < 9) return '第 ${h + 1} 行';
  if (h < 18) return '第 ${h - 8} 列';
  if (h < 27) {
    return rules.variant == kJigsaw ? '第 ${h - 17} 块' : '第 ${h - 17} 宫';
  }
  if (rules.variant == 1) return h == 27 ? '主对角线' : '副对角线';
  return '着色区域';
}

class _Ctx {
  _Ctx(this.h, this.rules, this.grid, this.cand);
  final SudokuHint h;
  final Rules rules;
  final Uint8List grid;
  final Uint16List cand;

  late final List<Set<int>> peers = rules.peers;

  List<int> housesOf(int cell) => [
    for (var i = 0; i < rules.houses.length; i++)
      if (rules.houses[i].contains(cell)) i,
  ];

  String house(int i) => houseName(rules, i);

  /// 结论那一步
  ExplainStep conclusion(String text) => ExplainStep(
    text,
    houses: h.houses,
    marks: h.causes,
    elims: h.eliminations,
    paths: h.chains,
    place: h.cell,
    placeDigit: h.digit,
    conclusion: true,
  );

  /// 结论的文字：填哪一格，或删哪些候选数
  String result() {
    if (h.isPlacement) return '${cellTag(h.cell)} 填 ${h.digit}';
    final parts = <String>[];
    h.eliminations.forEach(
      (c, m) => parts.add('${cellTag(c)} 的 ${_join(_digits(m))}'),
    );
    if (parts.length > 6) {
      return '删去 ${parts.take(6).join('，')} 等 ${parts.length} 格的候选数';
    }
    return '删去 ${parts.join('，')}';
  }

  /// 同一个数字所在的、同时包含 a、b 的区域；strong 时要求该数字在区域里只有这两个位置
  int sharedHouse(int a, int b, int d, bool strong) {
    for (var i = 0; i < rules.houses.length; i++) {
      final hs = rules.houses[i];
      if (!hs.contains(a) || !hs.contains(b)) continue;
      if (!strong) return i;
      var n = 0;
      for (final c in hs) {
        if (grid[c] == 0 && cand[c] & (1 << d) != 0) n++;
      }
      if (n == 2) return i;
    }
    return -1;
  }

  /// 链上一环的理由
  String linkReason(ChainNode a, ChainNode b) {
    final strong = !a.on && b.on;
    if (a.cell == b.cell) {
      return strong
          ? '这一格只剩 ${a.digit} 和 ${b.digit} 两个候选数，不是这个就是那个'
          : '一格只能填一个数';
    }
    final hs = sharedHouse(a.cell, b.cell, a.digit, strong);
    final name = hs >= 0 ? house(hs) : '同一区域';
    return strong
        ? '数字 ${a.digit} 在$name里只剩这两个位置'
        : '同在$name里，${a.digit} 不能出现两次';
  }

  /// 把一条链拆成若干步：每一步走到下一个"为真"的节点
  List<ExplainStep> chainSteps(
    List<ChainNode> chain, {
    List<List<ChainNode>> before = const [],
  }) {
    final steps = <ExplainStep>[];
    final lines = <String>[];
    for (var i = 1; i < chain.length; i++) {
      final a = chain[i - 1], b = chain[i];
      lines.add(
        '${_lit(a.cell, a.digit, a.on)} ⇒ ${_lit(b.cell, b.digit, b.on)}：${linkReason(a, b)}',
      );
      if (b.on || i == chain.length - 1) {
        steps.add(
          ExplainStep(
            lines.join('\n'),
            paths: [...before, chain.sublist(0, i + 1)],
            focus: {b.cell},
          ),
        );
        lines.clear();
      }
    }
    return steps;
  }
}

/// 生成讲解。最后一步总是结论。
List<ExplainStep> explainHint(
  SudokuHint h,
  Rules rules,
  Uint8List grid,
  Uint16List cand,
) {
  final x = _Ctx(h, rules, grid, cand);
  final t = h.technique;
  final causeCells = h.causes.keys.toList();
  final causeDigits = _digits(h.causes.values.fold(0, (a, b) => a | b));
  final elimDigits = _digits(h.eliminations.values.fold(0, (a, b) => a | b));
  switch (t) {
    case 0:
      return [x.conclusion('现有技巧都推不下去了，直接揭示这一格：${x.result()}。')];

    case 1: // 多余候选数
      final blockers = <int>{};
      h.eliminations.forEach((c, m) {
        for (final d in _digits(m)) {
          for (final p in x.peers[c]) {
            if (grid[p] == d) blockers.add(p);
          }
        }
      });
      return [
        ExplainStep('标出的数字已经填在盘面上了。和它们同行、同列或同区域的格不能再填同样的数。', focus: blockers),
        x.conclusion('所以笔记里重复的候选数可以删掉：${x.result()}。'),
      ];

    case 2: // 排除法
      final hs = h.houses.first, d = h.digit;
      final others = {
        for (final c in rules.houses[hs])
          if (grid[c] == 0 && c != h.cell) c,
      };
      final blockers = {
        for (final c in others)
          for (final p in x.peers[c])
            if (grid[p] == d) p,
      };
      final byDigits = others.every((c) => x.peers[c].any((p) => grid[p] == d));
      return [
        ExplainStep('看${x.house(hs)}：这里还缺数字 $d。', houses: [hs]),
        ExplainStep(
          byDigits
              ? '${x.house(hs)}里其他空格都不能填 $d：它们所在的行、列或宫已经有 $d（描边的格）。'
              : '${x.house(hs)}里其他空格都不能填 $d：有的所在的行、列或宫已经有 $d（描边的格），其余的已被前面的推理排除。',
          houses: [hs],
          focus: blockers,
          blocked: others,
        ),
        x.conclusion('$d 在${x.house(hs)}里只剩一个位置：${x.result()}。'),
      ];

    case 3: // 唯一余数
      final c = h.cell;
      final seen = {
        for (final p in x.peers[c])
          if (grid[p] != 0) grid[p],
      };
      final filled = {
        for (final p in x.peers[c])
          if (grid[p] != 0) p,
      };
      final missing = [
        for (var d = 1; d <= 9; d++)
          if (!seen.contains(d)) d,
      ];
      return [
        ExplainStep(
          '看 ${cellTag(c)}：它所在的行、列和区域里已经出现了 ${_join(seen.toList()..sort())}。',
          houses: x.housesOf(c),
          focus: filled,
        ),
        x.conclusion(
          missing.length == 1
              ? '1–9 里只剩 ${missing.first} 没出现，所以 ${x.result()}。'
              : '再加上前面推理排除的候选数，这一格只剩 ${h.digit}：${x.result()}。',
        ),
      ];

    case 4: // 区块排除
      final ha = h.houses[0],
          hb = h.houses.length > 1 ? h.houses[1] : h.houses[0];
      final d = causeDigits.first;
      return [
        ExplainStep(
          '在${x.house(ha)}里，数字 $d 只能出现在标出的 ${causeCells.length} 格。',
          houses: [ha],
          marks: h.causes,
        ),
        ExplainStep(
          '这几格同时都在${x.house(hb)}里。不管 $d 最后落在哪一格，${x.house(hb)}的 $d 都已经被它占用了。',
          houses: [ha, hb],
          marks: h.causes,
        ),
        x.conclusion('所以${x.house(hb)}的其他格不能是 $d：${x.result()}。'),
      ];

    case 5 || 7 || 9: // 显性数组
      final hs = h.houses.first, n = causeCells.length;
      return [
        ExplainStep(
          '${x.house(hs)}里这 $n 格的候选数合起来只有 ${_join(causeDigits)}。',
          houses: [hs],
          marks: h.causes,
        ),
        ExplainStep(
          '$n 个格要填 $n 个不同的数字，所以 ${_join(causeDigits)} 一定全部填在这 $n 格里。',
          houses: [hs],
          marks: h.causes,
        ),
        x.conclusion('${x.house(hs)}的其他格不能再填这些数：${x.result()}。'),
      ];

    case 6 || 8 || 10: // 隐性数组
      final hs = h.houses.first, n = causeCells.length;
      return [
        ExplainStep(
          '在${x.house(hs)}里，数字 ${_join(causeDigits)} 只能出现在这 $n 格。',
          houses: [hs],
          marks: h.causes,
        ),
        ExplainStep(
          '$n 个数字正好占满这 $n 格，这些格没有位置留给别的数了。',
          houses: [hs],
          marks: h.causes,
        ),
        x.conclusion('所以这几格的其他候选数可以删去：${x.result()}。'),
      ];

    case 11 || 12 || 13: // 鱼
      final d = causeDigits.first;
      final rows = h.houses.isNotEmpty && h.houses.first < 9;
      final cover = {
        for (final c in causeCells) rows ? 9 + c % 9 : c ~/ 9,
      }.toList()..sort();
      final n = h.houses.length;
      final base = h.houses.map(x.house).join('、');
      final covers = cover.map(x.house).join('、');
      return [
        ExplainStep(
          '看数字 $d：在$base里，它都只能出现在标出的位置。',
          houses: h.houses,
          marks: h.causes,
        ),
        ExplainStep(
          '这些位置只分布在$covers。这 $n ${rows ? '行' : '列'}每一${rows ? '行' : '列'}都要放一个 $d，一共 $n 个，正好占满这 $n ${rows ? '列' : '行'}的 $d。',
          houses: [...h.houses, ...cover],
          marks: h.causes,
        ),
        x.conclusion('所以$covers的其他格不能是 $d：${x.result()}。'),
      ];

    case 14 || 15: // XY-Wing / XYZ-Wing
      final p = causeCells[0];
      final cp = h.causes[p]!;
      final z = elimDigits.isEmpty ? 0 : elimDigits.first;
      final wings = causeCells.skip(1).toList();
      final lines = [
        for (final w in wings)
          '如果枢纽是 ${_join(_digits(h.causes[w]! & cp & ~(1 << z)))}，${cellTag(w)} 就只能是 $z',
      ];
      if (t == 15) lines.add('如果枢纽自己是 $z，那 $z 就在枢纽上');
      return [
        ExplainStep(
          '枢纽 ${cellTag(p)} 只能是 ${_join(_digits(cp))}。',
          marks: {p: cp},
          focus: {p},
        ),
        ExplainStep(
          '${lines.join('；')}。',
          marks: h.causes,
          focus: {p, ...wings},
        ),
        x.conclusion('无论哪种情况，$z 都在标出的格之一。能同时看到它们的格不能是 $z：${x.result()}。'),
      ];

    case 16: // 唯一矩形
      final q = h.eliminations.keys.first;
      return [
        ExplainStep(
          '这四格构成跨两个宫的矩形，其中三格都只剩 ${_join(causeDigits)}。',
          marks: h.causes,
          focus: {...causeCells, q},
        ),
        ExplainStep(
          '如果 ${cellTag(q)} 也只填 ${_join(causeDigits)} 之一，四格里的这两个数可以整体互换，题目就会有两个解。',
          marks: h.causes,
          focus: {...causeCells, q},
        ),
        x.conclusion(
          '题目只有一个解，所以 ${cellTag(q)} 不能是 ${_join(causeDigits)}：${x.result()}。',
        ),
      ];

    case 17: // BUG+1
      final c = h.cell;
      return [
        ExplainStep(
          '除了 ${cellTag(c)}，所有空格都只剩两个候选数。',
          marks: h.causes,
          focus: {c},
        ),
        ExplainStep(
          '如果这一格也只剩两个候选数，整个盘面一定能找到两种填法。为了只有一个解，这一格必须填在它的行、列或宫里出现三次的那个候选数。',
          marks: h.causes,
          focus: {c},
        ),
        x.conclusion('${x.result()}。'),
      ];

    case 18 || 19 || 20: // 链
      if (h.chains.isEmpty) break;
      final chain = h.chains.first;
      final a = chain.first, b = chain.last;
      return [
        ExplainStep(
          '先假设 ${_lit(a.cell, a.digit, true)} 不成立，看会推出什么。实线表示"不是这个就是那个"的强关系，细线表示"这个是了那个就不是"的弱关系。',
          paths: [chain.sublist(0, 1)],
          focus: {a.cell},
        ),
        ...x.chainSteps(chain),
        ExplainStep(
          '所以 ${_lit(a.cell, a.digit, true)} 和 ${_lit(b.cell, b.digit, true)} 至少有一个成立：要么起点本身成立，要么沿链推出终点成立。',
          paths: [chain],
          focus: {a.cell, b.cell},
        ),
        x.conclusion('被两端同时排斥的候选数都不可能成立：${x.result()}。'),
      ];

    case 21: // 强制链
      if (h.chains.length < 2) break;
      final s1 = h.chains[0], s2 = h.chains[1];
      final a = s1.first, z = s1.last;
      return [
        ExplainStep(
          '假设 ${_lit(a.cell, a.digit, true)}，沿两条路线分别推下去。',
          paths: [s1.sublist(0, 1)],
          focus: {a.cell},
        ),
        ...x.chainSteps(s1),
        ...x.chainSteps(s2, before: [s1]),
        ExplainStep(
          '同一个候选数 ${z.cell >= 0 ? '${cellTag(z.cell)} 的 ${z.digit}' : ''} 既要成立又要不成立，矛盾。',
          paths: [s1, s2],
          bad: {z.cell},
        ),
        x.conclusion('所以假设错了：${x.result()}。'),
      ];

    case kNetContradiction || kCellNet || kUnitNet || kDeepNet:
      return _netSteps(x);

    case kRuleTechnique:
      final items = rules.items;
      if (h.digit < 0 || h.digit >= items.length) break;
      final it = items[h.digit];
      final cells = it.cells.isEmpty ? causeCells : it.cells;
      return [
        ExplainStep(
          '看这条规则：${ruleItemText(it)}。',
          marks: h.causes,
          focus: cells.toSet(),
        ),
        x.conclusion('把这条规则涉及的格逐一试填：被删去的候选数，无论其余格怎么填都无法满足规则。${x.result()}。'),
      ];
  }
  // 其余技巧（笼子相关等）：说明 + 依据 + 结论
  return [
    ExplainStep(kTechniqueHelp[t], houses: h.houses, marks: h.causes),
    x.conclusion('${x.result()}。'),
  ];
}

List<ExplainStep> _netSteps(_Ctx x) {
  final h = x.h;
  final steps = <ExplainStep>[];
  final n = h.branches.length;
  if (n == 0) return [x.conclusion('${x.result()}。')];
  final first = h.branches.first;
  if (h.technique == kNetContradiction || n == 1) {
    steps.add(
      ExplainStep(
        '试着假设 ${_lit(first.cell, first.digit, true)}，看它会推出什么。',
        focus: {first.cell},
      ),
    );
  } else if (h.houses.isEmpty) {
    steps.add(
      ExplainStep(
        '${cellTag(first.cell)} 只能是 ${_join(h.branches.map((b) => b.digit))} 之一。把每种情况分别推下去，看它们有没有共同的结论。',
        focus: {first.cell},
        marks: h.causes,
      ),
    );
  } else {
    steps.add(
      ExplainStep(
        '数字 ${first.digit} 在${x.house(h.houses.first)}里只能放在标出的 $n 格之一。把每种情况分别推下去，看它们有没有共同的结论。',
        houses: h.houses,
        marks: h.causes,
      ),
    );
  }
  for (var i = 0; i < n; i++) {
    steps.addAll(
      _branchSteps(x, h.branches[i], n > 1 ? '情况 ${i + 1}/$n：' : ''),
    );
  }
  final String end;
  if (h.technique == kNetContradiction || (n == 1 && first.dead)) {
    end = '假设推出了矛盾，所以它不成立：${x.result()}。';
  } else {
    end = '能发生的情况都推出了同一个结论（推出矛盾的情况不可能发生），所以它一定成立：${x.result()}。';
  }
  steps.add(x.conclusion(end));
  return steps;
}

/// 一个分支：从假设开始逐步推进。盘面上显示这个分支里"假想"填上的数字和被排除的候选数。
List<ExplainStep> _branchSteps(_Ctx x, NetBranch b, String prefix) {
  final grid = x.grid, cand = x.cand;
  final placed = <int, int>{};
  final struck = <int, int>{};
  void put(int cell, int d) {
    placed[cell] = d;
    for (final p in x.peers[cell]) {
      if (grid[p] == 0 && !placed.containsKey(p) && cand[p] & (1 << d) != 0) {
        struck[p] = (struck[p] ?? 0) | (1 << d);
      }
    }
  }

  ExplainStep snap(
    String text, {
    Set<int> focus = const {},
    List<int> houses = const [],
    Set<int> bad = const {},
    Map<int, int> elims = const {},
  }) => ExplainStep(
    prefix + text,
    placed: Map.of(placed),
    struck: Map.of(struck),
    focus: focus,
    houses: houses,
    bad: bad,
    elims: elims,
  );

  final steps = <ExplainStep>[];
  put(b.cell, b.digit);
  steps.add(
    snap(
      '假设 ${_lit(b.cell, b.digit, true)}。同行、同列、同区域的格因此不能再是 ${b.digit}（划掉）。',
      focus: {b.cell},
    ),
  );
  for (final e in b.events) {
    switch (e.kind) {
      case NetEventKind.assume:
        continue;
      case NetEventKind.naked:
        put(e.cell, e.digit);
        steps.add(
          snap(
            '${cellTag(e.cell)} 的其他候选数都被划掉了，只剩 ${e.digit}。',
            focus: {e.cell},
          ),
        );
      case NetEventKind.hidden:
        put(e.cell, e.digit);
        steps.add(
          snap(
            '在${x.house(e.house)}里，${e.digit} 只剩 ${cellTag(e.cell)} 这一个位置。',
            focus: {e.cell},
            houses: [e.house],
          ),
        );
      case NetEventKind.sub:
        struck[e.cell] = (struck[e.cell] ?? 0) | (1 << e.digit);
        steps.add(
          snap(
            '在这个基础上再假设 ${_lit(e.cell, e.digit, true)}，会推出矛盾（再往下一层的推理），所以 ${_lit(e.cell, e.digit, false)}。',
            focus: {e.cell},
          ),
        );
      case NetEventKind.empty:
        steps.add(
          snap('${cellTag(e.cell)} 的候选数全被划掉了，没有数可填——矛盾！', bad: {e.cell}),
        );
      case NetEventKind.noPlace:
        steps.add(
          snap(
            '${x.house(e.house)}里已经没有位置能放 ${e.digit} 了——矛盾！',
            houses: [e.house],
            bad: {...x.rules.houses[e.house]},
          ),
        );
    }
  }
  if (!b.dead) {
    final h = x.h;
    final String got = h.isPlacement
        ? _lit(h.cell, h.digit, true)
        : [
            for (final e in h.eliminations.entries)
              for (final d in _digits(e.value)) _lit(e.key, d, false),
          ].join('、');
    steps.add(
      snap(
        '这种情况推出了 $got。',
        elims: h.eliminations,
        focus: {if (h.isPlacement) h.cell},
      ),
    );
  }
  return steps;
}
