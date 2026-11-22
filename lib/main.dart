import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'debug.dart';
import 'state/app_state.dart';
import 'ui/scope.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarBrightness: Brightness.dark,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: K.bg,
  ));
  await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  final app = AppState();
  await app.load();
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
        title: 'Kadran',
        debugShowCheckedModeBanner: false,
        theme: K.theme(),
        darkTheme: K.theme(),
        themeMode: ThemeMode.dark,
        home: const HomeShell(),
      ),
    );
  }
}
