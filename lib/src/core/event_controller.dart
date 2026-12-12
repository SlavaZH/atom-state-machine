import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'atom_session.dart';
import 'event.dart';

/// Контроллер для последовательной отправки и обработки одноразовых событий [AtomEvent].
///
/// Гарантирует, что события отправляются слушателям в порядке очереди и не теряются,
/// даже если новое событие отправлено во время уведомления слушателей.
class EventController extends ChangeNotifier {
  /// Очередь нераспределенных событий.
  final Queue<AtomEvent> _queue = Queue<AtomEvent>();

  /// Текущее обрабатываемое событие.
  AtomEvent? _event;

  /// Флаг выполнения цикла уведомления слушателей.
  bool _isNotifying = false;

  /// Возвращает текущее активное событие [AtomEvent], о котором уведомляются слушатели.
  AtomEvent? get event => _event;

  /// Флаг, указывающий, были ли освобождены ресурсы.
  bool _isDisposed = false;

  /// Добавляет событие [event] в очередь и запускает рассылку слушателям.
  ///
  /// Если передана неактивная [session] (шаг был отменен или уже завершен),
  /// событие игнорируется и не доставляется слушателям.
  void send(AtomEvent event, {AtomSession? session}) {
    if (_isDisposed) return;
    if (session != null && !session.isActive) return;

    _queue.add(event);
    if (_isNotifying) return;

    _isNotifying = true;
    try {
      while (_queue.isNotEmpty) {
        _event = _queue.removeFirst();
        notifyListeners();
      }
    } finally {
      _event = null;
      _isNotifying = false;
    }
  }

  /// Освобождает ресурсы контроллера и очищает очередь событий.
  @override
  void dispose() {
    if (_isDisposed) return;

    _queue.clear();
    _event = null;
    _isDisposed = true;
    super.dispose();
  }
}
