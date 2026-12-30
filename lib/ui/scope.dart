/// Hands the store and the device services down the widget tree.
library;

import 'package:material_ui/material_ui.dart';

import '../app/services.dart';
import '../app/store.dart';

class AppScope extends InheritedNotifier<BookStore> {
  const AppScope({super.key, required this.services, required BookStore store, required super.child})
    : super(notifier: store);
  final Services services;
}

extension ScopeContext on BuildContext {
  /// Rebuilds the caller when the book changes.
  BookStore get store => dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  Services get services => getInheritedWidgetOfExactType<AppScope>()!.services;
}
