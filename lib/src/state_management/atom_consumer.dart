import 'package:flutter/material.dart';
import '../core/core_components.dart';
import 'event_listener.dart';
import 'step_builder.dart';
import 'step_listener.dart';

/// Единый компоновщик для прослушивания событий, отслеживания смены шагов и построения UI.
///
/// Объединяет функциональность [StepListener], [EventListener] и [StepBuilder] в одном виджете.
class AtomConsumer<T extends AtomContext> extends StatelessWidget {
  /// Опциональный слушатель одноразовых событий [AtomEvent].
  final void Function(BuildContext context, AtomEvent event)? eventListener;

  /// Опциональный слушатель изменений текущего шага [AtomStep] и состояния загрузки.
  final void Function(BuildContext context, AtomStep step, bool isLoading)? stepListener;

  /// Функция построения UI на основе текущего шага и состояния загрузки.
  final Widget Function(BuildContext context, AtomStep step, bool isLoading) builder;

  /// Создает виджет [AtomConsumer].
  const AtomConsumer({
    super.key,
    this.eventListener,
    this.stepListener,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) => StepListener<T>(
        listener: stepListener,
        child: EventListener<T>(
          listener: eventListener,
          child: StepBuilder<T>(builder: builder),
        ),
      );
}
