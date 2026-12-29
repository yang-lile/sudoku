// 杀手数独速算：n 个互不相同的 1..9 凑出和 s 的所有组合。
// 组合用位图表示，bit d 表示含数字 d（与候选数的位图一致）。

/// 全部 511 个非空数字组合，按（格数, 和）归类；只算一次
final List<List<List<int>>> _byCountSum = () {
  final t = [
    for (var n = 0; n <= 9; n++) [for (var s = 0; s <= 45; s++) <int>[]],
  ];
  for (var m = 1; m < 512; m++) {
    var n = 0, s = 0;
    for (var d = 1; d <= 9; d++) {
      if (m & (1 << (d - 1)) != 0) {
        n++;
        s += d;
      }
    }
    t[n][s].add(m << 1);
  }
  return t;
}();

/// n 格能凑出的最小、最大和
int minSum(int n) => n * (n + 1) ~/ 2;
int maxSum(int n) => n * (19 - n) ~/ 2;

/// n 格和为 sum、含 include 中全部数字、不含 exclude 中任何数字的组合（按数字从小到大排序）
List<int> cageCombos(int n, int sum, {int include = 0, int exclude = 0}) {
  if (n < 1 || n > 9 || sum < 0 || sum > 45) return const [];
  final out = [
    for (final m in _byCountSum[n][sum])
      if (m & include == include && m & exclude == 0) m,
  ];
  out.sort(_compareCombo);
  return out;
}

int _compareCombo(int a, int b) {
  for (var d = 1; d <= 9; d++) {
    final x = a & (1 << d), y = b & (1 << d);
    if (x != y) return x != 0 ? -1 : 1;
  }
  return 0;
}

/// 一组组合的汇总：任一组合含有的数字（可能），每个组合都含的数字（必含）
({int any, int all}) comboSummary(Iterable<int> combos) {
  var any = 0, all = 0x3FE;
  var empty = true;
  for (final m in combos) {
    any |= m;
    all &= m;
    empty = false;
  }
  return (any: any, all: empty ? 0 : all);
}

/// 组合写成数字串，如 0b10110 → "124"
String comboText(int m) => [
  for (var d = 1; d <= 9; d++)
    if (m & (1 << d) != 0) d,
].join();

/// 位图里的数字个数
int digitCount(int m) {
  var n = 0;
  for (var d = 1; d <= 9; d++) {
    if (m & (1 << d) != 0) n++;
  }
  return n;
}

/// 对局中的一个笼子：已填数字、各空格的候选数决定哪些组合还可能。
///
/// 一个组合"还可能"，要求：含有笼内已填的全部数字，且剩下的数字能一一分给空格
/// （每个空格分到的数字在它的候选数里；空格没有候选数时视为 1..9 都可以）。
class CageState {
  CageState({
    required this.cells,
    required this.sum,
    required List<int> grid,
    required List<int> cand,
  }) {
    var fixed = 0;
    final free = <int>[];
    for (final c in cells) {
      if (grid[c] != 0) {
        fixed |= 1 << grid[c];
      } else {
        free.add(cand[c] == 0 ? 0x3FE : cand[c]);
      }
    }
    placed = fixed;
    combos = cageCombos(cells.length, sum);
    possible = {
      for (final m in combos)
        if (m & fixed == fixed && _assignable(m & ~fixed, free)) m,
    };
  }

  final List<int> cells;
  final int sum;

  /// 笼内已填数字
  late final int placed;

  /// 不看盘面时的全部组合
  late final List<int> combos;

  /// 结合已填数字与候选数后仍可能的组合
  late final Set<int> possible;

  /// 剩下的数字 rest 能否一一分给各空格（二分图完美匹配，规模很小，直接回溯）
  static bool _assignable(int rest, List<int> free) {
    if (digitCount(rest) != free.length) return false;
    bool go(int i, int left) {
      if (i == free.length) return true;
      final can = free[i] & left;
      for (var d = 1; d <= 9; d++) {
        if (can & (1 << d) != 0 && go(i + 1, left & ~(1 << d))) return true;
      }
      return false;
    }

    return go(0, rest);
  }
}
