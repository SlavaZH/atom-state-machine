import 'dart:async';
import 'atom_session.dart';
import 'event.dart';

/// Контроллер для последовательной асинхронной отправки одноразовых событий [AtomEvent].
///
/// Основан на асинхронном broadcast-потоке [StreamController.broadcast]:
/// события доставляются всем активным слушателям в порядке FIFO после завершения
/// текущего синхронного шага/микротаска и не буферизуются при отсутствии слушателей.
class EventController {
  final _controller = StreamController<AtomEvent>.broadcast();

  /// Поток одноразовых событий [AtomEvent] для подписки из UI.
  Stream<AtomEvent> get stream => _controller.stream;

  /// Возвращает `true`, если ресурсы контроллера освобождены.
  bool get isDisposed => _controller.isClosed;

  /// Отправляет событие [event] всем активным слушателям.
  ///
  /// Если контроллер завершен ([isDisposed] == `true`) или передана неактивная
  /// [session] (шаг был отменен или уже завершен), событие игнорируется.
  void send(AtomEvent event, {AtomSession? session}) {
    if (_controller.isClosed) return;
    if (session != null && !session.isActive) return;

    scheduleMicrotask(() {
      if (_controller.isClosed) return;

      _controller.add(event);
    });
  }

  /// Освобождает ресурсы контроллера и закрывает поток событий.
  void dispose() {
    if (_controller.isClosed) return;

    unawaited(_controller.close());
  }
}
