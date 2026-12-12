import 'package:flutter/widgets.dart';
import '../core/core_components.dart';

/// Виджет-провайдер для внедрения [AtomObserver] в дерево виджетов.
///
/// Размещается один раз в корне приложения (например, рядом с DI-скоупом или над `MaterialApp`).
/// Все вложенные [AtomScope] автоматически подхватывают этого наблюдателя один раз
/// при создании движка, если им не передан собственный локальный `observer`.
/// Последующая смена `observer` на уже созданные движки не влияет.
class AtomObserverScope extends InheritedWidget {
  /// Наблюдатель за ошибками для всех вложенных [AtomScope].
  final AtomObserver observer;

  /// Создает область видимости [AtomObserverScope].
  const AtomObserverScope({
    super.key,
    required this.observer,
    required super.child,
  });

  /// Возвращает [AtomObserver] из ближайшего предка [AtomObserverScope],
  /// либо `null`, если [AtomObserverScope] отсутствует в дереве.
  static AtomObserver? maybeOf(BuildContext context) {
    final scope =
        context.getInheritedWidgetOfExactType<AtomObserverScope>();
    return scope?.observer;
  }

  @override
  bool updateShouldNotify(AtomObserverScope oldWidget) => false;
}
