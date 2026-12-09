import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:pxs_flutter/pxs_flutter.dart' show Pxs;

import 'debug.dart';
import 'net/web_server.dart';
import 'state/app_state.dart';
import 'state/oscqontrol_device.dart';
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
  final pro = ProState(platformProStore());
  await pro.load();
  final app = AppState(pro: pro);
  await app.load();
  final self = OSCQontrolDevice(app);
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
  // the page of controls, for any browser of the network (a computer: a phone has no use of serving one)
  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    final web = WebServer(app);
    var syncing = false, again = false;
    String? servedPin;
    Future<List<String>> where() async {
      final hosts = <String>[];
      for (final i in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        for (final a in i.addresses) {
          if (!a.isLoopback) hosts.add('http://${a.address}:${web.port}/');
        }
      }
      return hosts.isEmpty ? ['http://localhost:${web.port}/'] : hosts;
    }

    Future<void> syncWeb() async {
      if (syncing) {
        again = true;
        return;
      }
      syncing = true;
      do {
        again = false;
        final wanted = app.prefs.webOn;
        final pin = app.prefs.webPin;
        if (wanted && (!web.running || servedPin != pin)) {
          final ok = await web.start(pin: pin);
          servedPin = pin;
          if (ok) {
            app.setWebStatus(web.status, urls: await where());
          } else {
            app.setWebStatus(web.status);
          }
        } else if (!wanted && web.running) {
          await web.stop();
          app.setWebStatus('Off');
        } else if (!wanted) {
          app.setWebStatus('Off');
        }
      } while (again);
      syncing = false;
    }

    app.setWebStatus('Starting…');
    app.addListener(() => unawaited(syncWeb()));
    unawaited(syncWeb());
  }
  unawaited(app.devices.startSearch());
  runApp(OSCQontrolApp(app: app));
  unawaited(debugSetup(app));
}

class OSCQontrolApp extends StatelessWidget {
  const OSCQontrolApp({super.key, required this.app});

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
