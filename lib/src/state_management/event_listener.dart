import 'dart:async';
import 'package:flutter/widgets.dart';
import '../core/core_components.dart';
import 'atom_scope.dart';

/// Виджет-слушатель для обработки одноразовых событий [AtomEvent] из State Machine.
///
/// Подписывается на поток [EventController.stream] из контекста [T] и вызывает колбэк [listener]
/// при поступлении события без перестройки UI.
class EventListener<T extends AtomContext> extends StatefulWidget {
  /// Дочерний виджет.
  final Widget child;

  /// Колбэк обработки события, вызываемый при поступлении нового [AtomEvent].
  final void Function(BuildContext context, AtomEvent event)? listener;

  /// Создает виджет [EventListener].
  const EventListener({super.key, required this.listener, required this.child});

  @override
  State<EventListener<T>> createState() => _EventListenerState<T>();
}

/// Состояние для виджета [EventListener].
class _EventListenerState<T extends AtomContext> extends State<EventListener<T>> {
  /// Подписка на поток одноразовых событий из контекста [T].
  late final StreamSubscription<AtomEvent> _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = AtomScope.contextOf<T>(context)
        .eventController
        .stream
        .listen(_onEvent);
  }

  /// Обработчик входящего события из [EventController.stream].
  void _onEvent(AtomEvent event) {
    if (mounted) {
      widget.listener?.call(context, event);
    }
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
