// sudoku_core 的 FFI 绑定（对应 src/sudoku_core.h）。
// 动态库由 hook/build.dart 编译，通过 native assets 自动解析符号。
import 'dart:ffi';

@Native<Int32 Function(Int32, Pointer<Uint8>)>(
  symbol: 'sdk_topology',
  isLeaf: true,
)
external int sdkTopology(int variant, Pointer<Uint8> houses);

@Native<Int32 Function(Int32, Pointer<Uint8>, Int32, Pointer<Uint8>)>(
  symbol: 'sdk_count_solutions',
  isLeaf: true,
)
external int sdkCountSolutions(
  int variant,
  Pointer<Uint8> grid,
  int limit,
  Pointer<Uint8> solution,
);

@Native<Int32 Function(Int32, Pointer<Uint8>, Pointer<Uint8>)>(
  symbol: 'sdk_conflicts',
  isLeaf: true,
)
external int sdkConflicts(int variant, Pointer<Uint8> grid, Pointer<Uint8> bad);

@Native<Void Function(Int32, Pointer<Uint8>, Pointer<Uint16>)>(
  symbol: 'sdk_auto_candidates',
  isLeaf: true,
)
external void sdkAutoCandidates(
  int variant,
  Pointer<Uint8> grid,
  Pointer<Uint16> cand,
);

@Native<Int32 Function(Int32, Pointer<Uint8>, Pointer<Int32>)>(
  symbol: 'sdk_grade',
  isLeaf: true,
)
external int sdkGrade(int variant, Pointer<Uint8> grid, Pointer<Int32> info);

@Native<
  Int32 Function(
    Int32,
    Int32,
    Uint64,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Int32>,
  )
>(symbol: 'sdk_generate', isLeaf: true)
external int sdkGenerate(
  int variant,
  int level,
  int seed,
  Pointer<Uint8> puzzle,
  Pointer<Uint8> solution,
  Pointer<Int32> info,
);

@Native<
  Int32 Function(Int32, Pointer<Uint8>, Pointer<Uint16>, Pointer<Int32>, Int32)
>(symbol: 'sdk_hint', isLeaf: true)
external int sdkHint(
  int variant,
  Pointer<Uint8> grid,
  Pointer<Uint16> cand,
  Pointer<Int32> out,
  int cap,
);
