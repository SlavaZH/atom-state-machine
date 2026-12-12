import 'package:flutter/material.dart';
import '../core/core_components.dart';
import 'atom_scope.dart';

/// Виджет-слушатель для обработки одноразовых событий [AtomEvent] из State Machine.
///
/// Подписывается на [EventController] из контекста [T] и вызывает колбэк [listener]
/// при наступлении события без перестройки UI.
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
  /// Контроллер событий, полученный из контекста [T].
  late final EventController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AtomScope.contextOf<T>(context).eventController;
    _controller.addListener(_onEvent);
  }

  /// Обработчик уведомлений от [EventController].
  void _onEvent() {
    final event = _controller.event;
    if (event != null && mounted) {
      widget.listener?.call(context, event);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onEvent);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
