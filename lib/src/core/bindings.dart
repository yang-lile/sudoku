// sudoku_core 的 FFI 绑定（对应 src/sudoku_core.h）。
// 动态库由 hook/build.dart 编译，通过 native assets 自动解析符号。
import 'dart:ffi';

import 'package:ffi/ffi.dart';

typedef U8 = Pointer<Uint8>;
typedef U16 = Pointer<Uint16>;
typedef I32 = Pointer<Int32>;

@Native<Int32 Function(Int32, U8, U8)>(symbol: 'sdk_topology', isLeaf: true)
external int sdkTopology(int variant, U8 layout, U8 houses);

@Native<Void Function(Int32, U8, U8, U8)>(symbol: 'sdk_peers', isLeaf: true)
external void sdkPeers(int variant, U8 layout, U8 out, U8 n);

@Native<Int32 Function(Int32, U8)>(symbol: 'sdk_layout_ok', isLeaf: true)
external int sdkLayoutOk(int variant, U8 layout);

@Native<Int32 Function(Int32, U8, U8, Int32, U8)>(
  symbol: 'sdk_count_solutions',
  isLeaf: true,
)
external int sdkCountSolutions(
  int variant,
  U8 layout,
  U8 grid,
  int limit,
  U8 solution,
);

@Native<Int32 Function(Int32, U8, U8, U8)>(
  symbol: 'sdk_conflicts',
  isLeaf: true,
)
external int sdkConflicts(int variant, U8 layout, U8 grid, U8 bad);

@Native<Void Function(Int32, U8, U8, U16)>(
  symbol: 'sdk_auto_candidates',
  isLeaf: true,
)
external void sdkAutoCandidates(int variant, U8 layout, U8 grid, U16 cand);

@Native<Int32 Function(Int32, U8, U8, I32)>(symbol: 'sdk_grade', isLeaf: true)
external int sdkGrade(int variant, U8 layout, U8 grid, I32 info);

// 出题可能耗时较长，不标 isLeaf，避免阻塞其他 isolate 的垃圾回收
@Native<Int32 Function(Int32, Uint64, U8, U8, U8)>(symbol: 'sdk_make')
external int sdkMake(int family, int number, U8 puzzle, U8 solution, U8 layout);

@Native<
  Int32 Function(Int32, Int32, Uint64, Int32, Pointer<Uint64>, U8, U8, U8, I32)
>(symbol: 'sdk_find')
external int sdkFind(
  int family,
  int level,
  int start,
  int maxTries,
  Pointer<Uint64> number,
  U8 puzzle,
  U8 solution,
  U8 layout,
  I32 info,
);

@Native<Int32 Function(Int32, Uint64, Pointer<Utf8>)>(
  symbol: 'sdk_serial_encode',
  isLeaf: true,
)
external int sdkSerialEncode(int family, int number, Pointer<Utf8> out);

@Native<Int32 Function(Pointer<Utf8>, I32, Pointer<Uint64>)>(
  symbol: 'sdk_serial_decode',
  isLeaf: true,
)
external int sdkSerialDecode(
  Pointer<Utf8> text,
  I32 family,
  Pointer<Uint64> number,
);

@Native<Int32 Function(Int32, U8, U8, U16, I32, Int32)>(
  symbol: 'sdk_hint',
  isLeaf: true,
)
external int sdkHint(
  int variant,
  U8 layout,
  U8 grid,
  U16 cand,
  I32 out,
  int cap,
);
