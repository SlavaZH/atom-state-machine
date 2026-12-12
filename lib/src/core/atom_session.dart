/// Read-only представление активной сессии одного запуска [AtomStep.execute].
///
/// Передается движком [AtomEngine] в метод [AtomStep.execute] и автоматически
/// становится неактивной после завершения шага, вызова [AtomEngine.cancel]
/// или [AtomEngine.dispose].
///
/// Используется для защиты мутаций контекста ([AtomField], [AtomLateField]),
/// групповых обновлений ([commit]) и отправки одноразовых событий
/// ([EventController.send]) от запоздалых действий отмененного шага.
abstract interface class AtomSession {
  /// Возвращает `true`, пока текущий запуск шага актуален.
  bool get isActive;

  /// Выполняет [action] только если сессия все еще активна.
  ///
  /// Возвращает `true`, если [action] был выполнен, и `false`, если сессия
  /// уже завершена или отменена.
  bool commit(void Function() action);
}

/// Внутренний владелец состояния сессии выполнения шага.
///
/// Не экспортируется из пакета: наружу в [AtomStep.execute] передается только
/// read-only представление [view] типа [AtomSession].
final class SessionHandle {
  bool _isActive = true;

  /// Публичное read-only представление сессии для передачи в [AtomStep.execute].
  late final AtomSession view = _AtomSessionView(this);

  /// Возвращает `true`, пока сессия активна.
  bool get isActive => _isActive;

  /// Делает сессию неактивной (вызывается движком при завершении, отмене или dispose).
  void invalidate() {
    _isActive = false;
  }
}

/// Делегирующая read-only обертка над [SessionHandle].
final class _AtomSessionView implements AtomSession {
  final SessionHandle _handle;

  _AtomSessionView(this._handle);

  @override
  bool get isActive => _handle.isActive;

  @override
  bool commit(void Function() action) {
    if (!_handle.isActive) return false;
    action();
    return true;
  }
}
