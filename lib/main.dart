import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:pxs_flutter/pxs_flutter.dart' show Pxs;

import 'debug.dart';
import 'state/app_state.dart';
import 'state/kadran_device.dart';
import 'state/pro.dart';
import 'ui/scope.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Pxs.open(); // pxs-core, built into the app (iOS: the static library is in the process)
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarBrightness: Brightness.dark,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: K.bg,
    ),
  );
  await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  final pro = ProState(PlatformProStore());
  await pro.load();
  final app = AppState(pro: pro);
  await app.load();
  final self = KadranDevice(app);
  app.devices.isSelf = self.isSelf;
  void syncSelf() {
    if (app.prefs.deviceOn && !self.running) {
      unawaited(self.start());
    } else if (!app.prefs.deviceOn && self.running) {
      unawaited(self.stop());
    }
  }

  app.resumeHooks.add(() async {
    if (self.running) {
      await self.stop();
      await self.start();
    }
  });
  app.addListener(syncSelf);
  syncSelf();
  unawaited(app.devices.startSearch());
  runApp(KadranApp(app: app));
  unawaited(debugSetup(app));
}

class KadranApp extends StatelessWidget {
  const KadranApp({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      app: app,
      child: MaterialApp(
        title: 'OSCQontrol',
        debugShowCheckedModeBanner: false,
        theme: K.theme(),
        darkTheme: K.theme(),
        themeMode: ThemeMode.dark,
        home: const HomeShell(),
      ),
    );
  }
}
