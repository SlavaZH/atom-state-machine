import 'package:flutter/foundation.dart';
import 'event_controller.dart';
import 'scenario.dart';

/// Базовый контекст State Machine (хранит данные, зависимости и [EventController]).
///
/// Предоставляет доступ к сценариям автомата, контроллеру одноразовых событий [eventController]
/// и централизованной обработке ошибок [onError].
abstract base class AtomContext {
  /// Внутренний контроллер для передачи одноразовых событий в UI.
  final EventController _eventController = EventController();

  /// Контроллер одноразовых событий (UI-эффектов).
  EventController get eventController => _eventController;

  /// Список доступных сценариев State Machine.
  ///
  /// Геттер должен возвращать **одни и те же экземпляры** сценариев (храните список
  /// в `final` / `late final` поле или `const`), а не создавать новые объекты через `=> [...]`
  /// при каждом обращении — движок индексирует сценарии и шаги по ссылке.
  List<AtomScenario> get scenarios;

  /// Начальный сценарий State Machine.
  ///
  /// По умолчанию возвращает первый сценарий из списка [scenarios].
  AtomScenario get initialScenario => scenarios.first;

  /// Колбэк обработки ошибок, возникающих при выполнении шагов State Machine.
  ///
  /// Принимает объект ошибки [e] и необязательный стек вызовов [st].
  void onError(Object e, [StackTrace? st]);

  /// Освобождает ресурсы контекста и завершает работу [eventController].
  @mustCallSuper
  void dispose() {
    _eventController.dispose();
  }
}
