import 'package:flutter/material.dart';
import '../core/core_components.dart';
import 'atom_scope.dart';

/// Виджет-слушатель для реактивного ответа на смену шагов [AtomStep] и изменение статуса загрузки.
///
/// Подписывается на [AtomEngine.stepController] движка [AtomEngine] типа [T] и вызывает колбэк [listener]
/// при смене шага без обязательной перестройки дочернего UI.
class StepListener<T extends AtomContext> extends StatefulWidget {
  /// Дочерний виджет.
  final Widget child;

  /// Колбэк обработки смены шага и состояния загрузки.
  final void Function(BuildContext context, AtomStep step, bool isLoading)? listener;

  /// Создает виджет [StepListener].
  const StepListener({super.key, required this.listener, required this.child});

  @override
  State<StepListener<T>> createState() => _StepListenerState<T>();
}

/// Состояние виджета [StepListener].
class _StepListenerState<T extends AtomContext> extends State<StepListener<T>> {
  /// Контроллер текущего шага, полученный из движка [AtomEngine].
  late final StepStateListenable _controller;

  /// Флаг, предотвращающий повторный вызов слушателя на первом кадре.
  bool _hasNotified = false;

  @override
  void initState() {
    super.initState();
    _controller = AtomScope.engineOf<T>(context).stepController;
    _controller.addListener(_onStep);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_hasNotified) _onStep();
    });
  }

  /// Обработчик смены шага и статуса загрузки.
  void _onStep() {
    final step = _controller.step;
    final isLoading = _controller.isLoading;
    if (step != null && mounted) {
      _hasNotified = true;
      widget.listener?.call(context, step, isLoading);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onStep);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
