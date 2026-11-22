// Gives the widgets the state of the app.
import 'package:flutter/widgets.dart';

import '../state/app_state.dart';

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.app, required super.child});

  final AppState app;

  static AppState of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.app;

  @override
  bool updateShouldNotify(AppScope old) => old.app != app;
}
