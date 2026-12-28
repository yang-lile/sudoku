// 推理草稿：玩家自己在候选数之间画强链、弱链，标记假设，程序检查每条链是否成立，
// 再从这些链推出结论。
//
// 推导只用两条规则，与讲解里的链推理一致：
//   · 某候选数为真 → 它看得见的候选数（同格、或同区域同数字）都为假（弱关系，规则自带）
//   · 某候选数为假 → 与它有强链的另一端为真（强关系，只用玩家画的、且确实成立的链）
// 从"Z 为真"推出矛盾，Z 就可以删去；从"X 为假"推出矛盾，X 就必须填入。
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../core/sudoku_core.dart';
import 'explain.dart';

/// 候选数编号：格 × 9 + 数字 − 1
int candId(int cell, int digit) => cell * 9 + digit - 1;
int candCell(int id) => id ~/ 9;
int candDigit(int id) => id % 9 + 1;
String candTag(int id) => '${cellTag(candCell(id))} 的 ${candDigit(id)}';
String _lit(int id, bool on) =>
    '${cellTag(candCell(id))}${on ? '=' : '≠'}${candDigit(id)}';

enum LinkKind { strong, weak }

class DraftLink {
  DraftLink(int x, int y, this.kind) : a = x < y ? x : y, b = x < y ? y : x;
  final int a, b;
  final LinkKind kind;

  bool touches(int id) => a == id || b == id;
  int other(int id) => a == id ? b : a;
  bool same(int x, int y) => (a == x && b == y) || (a == y && b == x);
}

/// 一条链是否成立，以及理由
class LinkCheck {
  const LinkCheck(this.ok, this.reason);
  final bool ok;
  final String reason;
}

/// 草稿所在的局面
class DraftBoard {
  DraftBoard(this.rules, this.grid, this.cand) {
    peers = List.generate(81, (_) => <int>{});
    for (final h in rules.houses) {
      for (final a in h) {
        for (final b in h) {
          if (a != b) peers[a].add(b);
        }
      }
    }
    if (rules.isKiller) {
      for (var a = 0; a < 81; a++) {
        for (var b = a + 1; b < 81; b++) {
          if (rules.cageOf(a) == rules.cageOf(b)) {
            peers[a].add(b);
            peers[b].add(a);
          }
        }
      }
    }
  }

  final Rules rules;
  final Uint8List grid;

  /// 每格的候选数（位图，第 d 位表示数字 d）
  final Uint16List cand;
  late final List<Set<int>> peers;

  bool has(int id) {
    final c = candCell(id);
    return grid[c] == 0 && cand[c] & (1 << candDigit(id)) != 0;
  }

  /// 包含这两格、且有 9 格的区域（数字在里面必须出现一次）
  int? _sharedHouse(int c1, int c2) {
    for (var h = 0; h < rules.houses.length; h++) {
      final cells = rules.houses[h];
      if (cells.length == 9 && cells.contains(c1) && cells.contains(c2)) {
        return h;
      }
    }
    return null;
  }

  /// 两个候选数之间的弱关系的理由；互不影响时为 null
  String? seeReason(int x, int y) {
    if (x == y) return null;
    final cx = candCell(x), cy = candCell(y);
    if (cx == cy) return '同一格只能填一个数';
    if (candDigit(x) != candDigit(y) || !peers[cx].contains(cy)) return null;
    final h = _sharedHouse(cx, cy);
    if (h != null) return '同在${houseName(rules, h)}，${candDigit(x)} 只能出现一次';
    return '同在一个笼子里，数字不能重复';
  }

  /// x 为真时被排除的候选数
  Iterable<int> seen(int x) sync* {
    final cell = candCell(x), d = candDigit(x);
    for (var e = 1; e <= 9; e++) {
      if (e != d && cand[cell] & (1 << e) != 0) yield candId(cell, e);
    }
    for (final p in peers[cell]) {
      if (grid[p] == 0 && cand[p] & (1 << d) != 0) yield candId(p, d);
    }
  }

  LinkCheck check(DraftLink l) {
    for (final id in [l.a, l.b]) {
      if (!has(id)) {
        return LinkCheck(
          false,
          '${cellTag(candCell(id))} 已经没有候选数 ${candDigit(id)}',
        );
      }
    }
    final ca = candCell(l.a), cb = candCell(l.b);
    final da = candDigit(l.a), db = candDigit(l.b);
    if (l.kind == LinkKind.weak) {
      final r = seeReason(l.a, l.b);
      return r == null
          ? const LinkCheck(false, '这两个候选数互不影响：一个为真推不出另一个为假')
          : LinkCheck(true, r);
    }
    if (ca == cb) {
      final left = [
        for (var d = 1; d <= 9; d++)
          if (cand[ca] & (1 << d) != 0) d,
      ];
      return left.length == 2
          ? LinkCheck(true, '${cellTag(ca)} 只剩 $da、$db 两个候选数')
          : LinkCheck(
              false,
              '${cellTag(ca)} 还有 ${left.join('、')} 共 ${left.length} 个候选数，不只这两个',
            );
    }
    if (da != db) {
      return const LinkCheck(false, '强链只能连同一格的两个数，或同一区域里的同一个数');
    }
    String? why;
    for (var h = 0; h < rules.houses.length; h++) {
      final cells = rules.houses[h];
      if (cells.length != 9 || !cells.contains(ca) || !cells.contains(cb)) {
        continue;
      }
      final spots = [
        for (final c in cells)
          if (grid[c] == 0 && cand[c] & (1 << da) != 0) c,
      ];
      if (spots.length == 2) {
        return LinkCheck(true, '$da 在${houseName(rules, h)}只剩这两个位置');
      }
      why ??= '$da 在${houseName(rules, h)}还有 ${spots.length} 个位置，不只这两个';
    }
    return LinkCheck(false, why ?? '这两格不在同一个区域');
  }
}

/// 一条推出的结论
class Derivation {
  Derivation({
    required this.cand,
    required this.place,
    required this.paths,
    required this.text,
  });

  final int cand;

  /// true：必须填入；false：可以删去
  final bool place;
  final List<List<ChainNode>> paths;
  final String text;

  int get cell => candCell(cand);
  int get digit => candDigit(cand);
  String get title =>
      place ? '${cellTag(cell)} = $digit' : '${cellTag(cell)} ≠ $digit';

  ExplainStep get step => ExplainStep(
    text,
    paths: paths,
    focus: {cell},
    elims: place ? const {} : {cell: 1 << digit},
    place: place ? cell : -1,
    placeDigit: place ? digit : 0,
    conclusion: true,
  );
}

/// 从标记的假设出发推出的全部结果
class Consequences {
  Consequences({
    required this.on,
    required this.off,
    required this.contradiction,
    required this.text,
  });

  /// 推出为真 / 为假的候选数（不含假设本身）
  final Set<int> on, off;

  /// 推出矛盾时的两条路径
  final List<List<ChainNode>>? contradiction;
  final String text;

  ExplainStep step(Map<int, bool> marks) {
    final placed = <int, int>{};
    for (final id in on) {
      placed[candCell(id)] = candDigit(id);
    }
    final struck = <int, int>{};
    for (final id in off) {
      struck.update(
        candCell(id),
        (m) => m | 1 << candDigit(id),
        ifAbsent: () => 1 << candDigit(id),
      );
    }
    return ExplainStep(
      text,
      placed: placed,
      struck: struck,
      paths: contradiction ?? const [],
      bad: {
        if (contradiction != null)
          for (final p in contradiction!) p.last.cell,
      },
    );
  }
}

/// 推导结果
class DraftResult {
  DraftResult(this.conclusions, this.consequences, this.invalid);
  final List<Derivation> conclusions;
  final Consequences? consequences;

  /// 不成立、被忽略的链
  final List<(DraftLink, LinkCheck)> invalid;
}

const int _unseen = -2, _root = -1;

/// 边的种类：强链（玩家画的）/ 弱关系
const int _viaStrong = 0, _viaWeak = 1;

class _Search {
  _Search(this.board, this.strong);
  final DraftBoard board;

  /// 每个候选数参与的成立的强链：候选数 → 另一端
  final Map<int, List<int>> strong;

  final parent = Int32List(729 * 2);
  final via = Int8List(729 * 2);

  /// 从这些文字出发广度搜索；遇到 L 与 ¬L 都被推出时返回 L，否则返回 null
  int? run(Iterable<int> roots, {bool collect = false}) {
    parent.fillRange(0, parent.length, _unseen);
    final queue = Queue<int>();
    int? clash;
    bool visit(int lit, int from, int kind) {
      if (parent[lit] != _unseen) return false;
      parent[lit] = from;
      via[lit] = kind;
      queue.add(lit);
      if (parent[lit ^ 1] != _unseen) {
        clash = lit;
        return true;
      }
      return false;
    }

    for (final r in roots) {
      if (visit(r, _root, _viaWeak)) return clash;
    }
    while (queue.isNotEmpty) {
      final lit = queue.removeFirst(), id = lit >> 1;
      if (lit & 1 == 1) {
        for (final y in board.seen(id)) {
          if (visit(y * 2, lit, _viaWeak)) return clash;
        }
      } else {
        for (final y in strong[id] ?? const <int>[]) {
          if (visit(y * 2 + 1, lit, _viaStrong)) return clash;
        }
      }
    }
    return null;
  }

  bool reached(int lit) => parent[lit] != _unseen;

  /// 从根到 lit 的路径（文字编号）
  List<int> path(int lit) {
    final out = <int>[];
    for (var l = lit; l != _root; l = parent[l]) {
      out.add(l);
    }
    return out.reversed.toList();
  }
}

List<ChainNode> _nodes(List<int> lits) => [
  for (final l in lits)
    ChainNode(candCell(l >> 1), candDigit(l >> 1), l & 1 == 1),
];

/// 推导：检查所有链，找出能删的候选数、能填的数，并展开标记的假设
DraftResult deriveDraft(
  DraftBoard board,
  List<DraftLink> links,
  Map<int, bool> marks, {
  int limit = 40,
}) {
  final invalid = <(DraftLink, LinkCheck)>[];
  final strong = <int, List<int>>{};
  final reasons = <(int, int), String>{};
  for (final l in links) {
    final chk = board.check(l);
    if (!chk.ok) {
      invalid.add((l, chk));
      continue;
    }
    if (l.kind == LinkKind.strong) {
      strong.putIfAbsent(l.a, () => []).add(l.b);
      strong.putIfAbsent(l.b, () => []).add(l.a);
      reasons[(l.a, l.b)] = reasons[(l.b, l.a)] = chk.reason;
    }
  }
  final search = _Search(board, strong);

  String step(int from, int to) {
    final a = from >> 1, b = to >> 1;
    final why = search.via[to] == _viaStrong
        ? '你画的强链：${reasons[(a, b)]}'
        : board.seeReason(a, b) ?? '';
    return '${_lit(a, from & 1 == 1)} → ${_lit(b, to & 1 == 1)}（$why）';
  }

  String explain(List<int> lits) => [
    for (var i = 0; i + 1 < lits.length; i++) '· ${step(lits[i], lits[i + 1])}',
  ].join('\n');

  /// 找到矛盾后，整理成文字和路径
  (String, List<List<ChainNode>>) describe(int clash) {
    final a = search.path(clash), b = search.path(clash ^ 1);
    final id = clash >> 1;
    final parts = <String>[];
    if (a.length > 1) parts.add(explain(a));
    if (b.length > 1) parts.add(explain(b));
    final paths = [if (a.length > 1) _nodes(a), if (b.length > 1) _nodes(b)];
    return (
      '${parts.join('\n另一条：\n')}\n'
          '同时推出 ${_lit(id, true)} 和 ${_lit(id, false)}，矛盾。',
      paths,
    );
  }

  final conclusions = <Derivation>[];
  if (strong.isNotEmpty) {
    // 必须填入：假设它为假会推出矛盾（只有强链的端点才可能）
    for (final x in strong.keys) {
      final clash = search.run([x * 2]);
      if (clash == null) continue;
      final (text, paths) = describe(clash);
      conclusions.add(
        Derivation(
          cand: x,
          place: true,
          paths: paths,
          text:
              '假设 ${_lit(x, false)}：\n$text\n'
              '所以 ${cellTag(candCell(x))} 必须填 ${candDigit(x)}。',
        ),
      );
    }
    // 可以删去：假设它为真会推出矛盾
    for (var id = 0; id < 729 && conclusions.length < limit; id++) {
      if (!board.has(id)) continue;
      final clash = search.run([id * 2 + 1]);
      if (clash == null) continue;
      final (text, paths) = describe(clash);
      conclusions.add(
        Derivation(
          cand: id,
          place: false,
          paths: paths,
          text:
              '假设 ${_lit(id, true)}：\n$text\n'
              '所以 ${cellTag(candCell(id))} 不能是 ${candDigit(id)}。',
        ),
      );
    }
  }

  Consequences? consequences;
  final roots = [
    for (final e in marks.entries)
      if (board.has(e.key)) e.key * 2 + (e.value ? 1 : 0),
  ];
  if (roots.isNotEmpty) {
    final clash = search.run(roots);
    final on = <int>{}, off = <int>{};
    for (var l = 0; l < 729 * 2; l++) {
      if (!search.reached(l) || search.parent[l] == _root) continue;
      (l & 1 == 1 ? on : off).add(l >> 1);
    }
    final what = [for (final r in roots) _lit(r >> 1, r & 1 == 1)].join('、');
    if (clash != null) {
      final (text, paths) = describe(clash);
      final tail = roots.length == 1
          ? '所以假设不成立：${_lit(roots.first >> 1, roots.first & 1 == 0)}。'
          : '这几个假设不能同时成立。';
      consequences = Consequences(
        on: on,
        off: off,
        contradiction: paths,
        text: '假设 $what：\n$text\n$tail',
      );
      if (roots.length == 1) {
        final id = roots.first >> 1, wasOn = roots.first & 1 == 1;
        if (!conclusions.any((d) => d.cand == id)) {
          conclusions.insert(
            0,
            Derivation(
              cand: id,
              place: !wasOn,
              paths: paths,
              text: consequences.text,
            ),
          );
        }
      }
    } else {
      consequences = Consequences(
        on: on,
        off: off,
        contradiction: null,
        text: on.isEmpty && off.isEmpty
            ? '假设 $what：推不出别的结果。'
            : '假设 $what，可以推出 ${on.length} 个数为真'
                  '（盘面上的浅色数字）、${off.length} 个候选数为假（划掉的）。'
                  '${strong.isEmpty ? '' : '再画几条强链，能推得更远。'}',
      );
    }
  }
  conclusions.sort((a, b) {
    if (a.place != b.place) return a.place ? -1 : 1;
    return a.cand.compareTo(b.cand);
  });
  return DraftResult(conclusions, consequences, invalid);
}

/// 画草稿时用的工具
enum DraftTool { strong, weak, mark }

/// 草稿的编辑状态
class DraftController extends ChangeNotifier {
  DraftController(this.board);

  DraftBoard board;
  final List<DraftLink> links = [];

  /// 标记的假设：候选数 → 为真 / 为假
  final Map<int, bool> marks = {};
  DraftTool tool = DraftTool.strong;

  /// 连线的起点；-1 表示没有
  int anchor = -1;

  DraftResult? result;

  /// 正在查看的结论（-1 表示看假设的展开）
  int shown = 0;

  final List<(List<DraftLink>, Map<int, bool>)> _history = [];

  bool get isEmpty => links.isEmpty && marks.isEmpty;
  bool get canUndo => _history.isNotEmpty;

  LinkCheck checkOf(DraftLink l) => board.check(l);

  /// 当前查看的讲解步骤
  ExplainStep? get step {
    final r = result;
    if (r == null) return null;
    if (shown >= 0 && shown < r.conclusions.length) {
      return r.conclusions[shown].step;
    }
    return r.consequences?.step(marks);
  }

  String get status {
    if (tool == DraftTool.mark) {
      return '点候选数：假设为真 → 假设为假 → 取消';
    }
    final kind = tool == DraftTool.strong ? '强链' : '弱链';
    if (anchor < 0) return '点一个候选数作为起点，再点另一个连成$kind';
    return '起点 ${candTag(anchor)}，再点一个候选数连成$kind';
  }

  void _save() {
    _history.add((List.of(links), Map.of(marks)));
    if (_history.length > 200) _history.removeAt(0);
    result = null;
  }

  void setTool(DraftTool t) {
    tool = t;
    if (t == DraftTool.mark) anchor = -1;
    notifyListeners();
  }

  /// 点到了某个候选数（-1 表示点在空处）
  void tap(int id) {
    if (id < 0 || !board.has(id)) {
      anchor = -1;
      notifyListeners();
      return;
    }
    if (tool == DraftTool.mark) {
      _save();
      switch (marks[id]) {
        case null:
          marks[id] = true;
        case true:
          marks[id] = false;
        case false:
          marks.remove(id);
      }
      notifyListeners();
      return;
    }
    if (anchor < 0 || anchor == id) {
      anchor = anchor == id ? -1 : id;
      notifyListeners();
      return;
    }
    _save();
    final existing = links.indexWhere((l) => l.same(anchor, id));
    if (existing >= 0) {
      // 再连一次同一对：删掉这条
      links.removeAt(existing);
    } else {
      final kind = tool == DraftTool.strong ? LinkKind.strong : LinkKind.weak;
      links.add(DraftLink(anchor, id, kind));
      // 强弱交替，方便连续画一条链
      tool = tool == DraftTool.strong ? DraftTool.weak : DraftTool.strong;
    }
    anchor = id;
    notifyListeners();
  }

  void undo() {
    if (_history.isEmpty) return;
    final (l, m) = _history.removeLast();
    links
      ..clear()
      ..addAll(l);
    marks
      ..clear()
      ..addAll(m);
    anchor = -1;
    result = null;
    notifyListeners();
  }

  void clear() {
    if (isEmpty) return;
    _save();
    links.clear();
    marks.clear();
    anchor = -1;
    notifyListeners();
  }

  void derive() {
    anchor = -1;
    result = deriveDraft(board, links, marks);
    shown = result!.conclusions.isNotEmpty ? 0 : -1;
    notifyListeners();
  }

  void show(int i) {
    shown = i;
    notifyListeners();
  }

  void closeResult() {
    result = null;
    notifyListeners();
  }

  /// 局面变了（应用了结论）：换新局面，去掉已不存在的标记，结果作废
  void rebase(DraftBoard b) {
    board = b;
    marks.removeWhere((id, _) => !b.has(id));
    if (anchor >= 0 && !b.has(anchor)) anchor = -1;
    result = null;
    notifyListeners();
  }
}
