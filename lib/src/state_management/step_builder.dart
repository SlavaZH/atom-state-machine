import 'package:flutter/material.dart';
import '../core/core_components.dart';
import 'atom_scope.dart';

/// Виджет для реактивного построения UI на основе текущего шага [AtomStep] и статуса его загрузки.
///
/// Слушает изменения в [AtomEngine.stepController] движка [AtomEngine] типа [T] и вызывает функцию [builder]
/// при изменении шага или флага загрузки.
class StepBuilder<T extends AtomContext> extends StatelessWidget {
  /// Функция построения UI для текущего шага [step] и состояния загрузки [isLoading].
  final Widget Function(BuildContext context, AtomStep step, bool isLoading) builder;

  /// Создает виджет [StepBuilder].
  const StepBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    final engine = AtomScope.engineOf<T>(context);

    return ListenableBuilder(
      listenable: engine.stepController,
      builder: (context, _) {
        final step = engine.stepController.step;
        final isLoading = engine.stepController.isLoading;
        if (step == null) {
          return const SizedBox.shrink();
        }

        return builder(context, step, isLoading);
      },
    );
  }
}
