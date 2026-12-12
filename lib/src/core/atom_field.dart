import 'atom_session.dart';

/// Обертка для изменяемого поля в [AtomContext] с поддержкой проверки [AtomSession].
///
/// Позволяет безопасно обновлять данные контекста из [AtomStep.execute]:
/// если передана неактивная [AtomSession] (шаг отменен через `cancel()`,
/// уже завершился или движок освобожден), запись игнорируется и возвращает `false`.
/// Вне `execute()` (например, из UI или `onError`) вызывается без `session`.
final class AtomField<V> {
  V _value;

  /// Создает поле с начальным значением [_value].
  AtomField(this._value);

  /// Текущее значение поля.
  V get value => _value;

  /// Устанавливает новое значение [newValue].
  ///
  /// Если передана [session] и она неактивна, значение не меняется и возвращается `false`.
  bool set(V newValue, {AtomSession? session}) {
    if (session != null && !session.isActive) return false;
    _value = newValue;
    return true;
  }

  /// Вычисляет и записывает новое значение на основе текущего через [updater].
  ///
  /// Если передана [session] и она неактивна, [updater] не вызывается и возвращается `false`.
  bool update(V Function(V current) updater, {AtomSession? session}) {
    if (session != null && !session.isActive) return false;
    _value = updater(_value);
    return true;
  }

  @override
  String toString() => 'AtomField<$V>($_value)';
}

/// Обертка для отложенно инициализируемого поля в [AtomContext] (модели без значения по умолчанию).
///
/// Аналог `late V`, но с поддержкой проверки [AtomSession], безопасной проверки
/// инициализации ([isInitialized], [valueOrNull]) и сброса ([clear]).
final class AtomLateField<V> {
  V? _value;
  bool _isSet = false;

  /// Создает неинициализированное поле типа [V].
  AtomLateField();

  /// Возвращает `true`, если значение уже было установлено и не очищено.
  bool get isInitialized => _isSet;

  /// Возвращает текущее значение или `null`, если поле еще не инициализировано.
  V? get valueOrNull => _isSet ? _value : null;

  /// Возвращает текущее значение поля.
  ///
  /// Выбрасывает [StateError], если поле еще не было инициализировано через [set].
  V get value {
    if (!_isSet) {
      throw StateError('AtomLateField<$V> has not been initialized');
    }
    return _value as V;
  }

  /// Устанавливает значение [newValue] и помечает поле инициализированным.
  ///
  /// Если передана [session] и она неактивна, значение не меняется и возвращается `false`.
  bool set(V newValue, {AtomSession? session}) {
    if (session != null && !session.isActive) return false;
    _value = newValue;
    _isSet = true;
    return true;
  }

  /// Обновляет уже инициализированное значение через [updater].
  ///
  /// Если передана [session] и она неактивна, [updater] не вызывается и возвращается `false`.
  /// Если сессия активна (или не передана), но поле не инициализировано, выбрасывает [StateError].
  bool update(V Function(V current) updater, {AtomSession? session}) {
    if (session != null && !session.isActive) return false;
    if (!_isSet) {
      throw StateError('AtomLateField<$V> has not been initialized');
    }
    _value = updater(_value as V);
    return true;
  }

  /// Сбрасывает поле обратно в неинициализированное состояние.
  ///
  /// Если передана [session] и она неактивна, сброс не выполняется и возвращается `false`.
  bool clear({AtomSession? session}) {
    if (session != null && !session.isActive) return false;
    _value = null;
    _isSet = false;
    return true;
  }

  @override
  String toString() =>
      'AtomLateField<$V>(${_isSet ? _value : 'uninitialized'})';
}
