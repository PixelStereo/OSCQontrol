// The tests need pxs-core's library: PXS_C_LIBRARY=/path/to/libpxs_c.dylib flutter test
// (cmake -S ../pxs-core -B /tmp/pxs -DPXS_CORE_BUILD_SHARED_C=ON && cmake --build /tmp/pxs --target pxs_c)
import 'dart:async';
import 'dart:io';

import 'package:pxs_flutter/pxs_flutter.dart' show Pxs;

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final path = Platform.environment['PXS_C_LIBRARY'];
  Pxs.open(path: path);
  await testMain();
}
