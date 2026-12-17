import 'package:flutter/foundation.dart';
import './step.dart';

/// Публичное read-only представление текущего шага и статуса загрузки движка.
///
/// Позволяет только читать [step] / [isLoading] и подписываться на изменения.
/// Изменять состояние (отправлять шаг или флаг загрузки) может исключительно
/// [AtomEngine], что исключает рассинхронизацию UI и движка (например,
/// «залипание» `isLoading` и блокировку всех команд движка).
abstract interface class StepStateListenable implements Listenable {
  /// Текущий активный шаг (`null`, если ресурсы освобождены).
  AtomStep? get step;

  /// `true`, если шаг находится в процессе выполнения.
  bool get isLoading;

  /// `true`, если ресурсы были освобождены.
  bool get isDisposed;
}

/// Внутренний контроллер для отслеживания изменения текущего шага и статуса загрузки [AtomStep].
///
/// Не экспортируется из пакета: наружу движок отдает только [StepStateListenable].
class StepController extends ChangeNotifier implements StepStateListenable {
  /// Read-only обертка для публичного доступа: не раскрывает [send] и [dispose],
  /// поэтому их нельзя вызвать даже через приведение типа или `dynamic`.
  late final StepStateListenable readOnly = _StepStateView(this);

  /// Текущий активный шаг.
  AtomStep? _step;

  /// Флаг процесса выполнения текущего шага (индикатор загрузки).
  bool _isLoading = false;

  /// Возвращает текущий активный шаг [AtomStep].
  @override
  AtomStep? get step => _step;

  /// Возвращает `true`, если шаг находится в процессе выполнения.
  @override
  bool get isLoading => _isLoading;

  /// Внутренний флаг очистки
  bool _isDisposed = false;

  /// Геттер очистки
  @override
  bool get isDisposed => _isDisposed;

  /// Обновляет текущий шаг [step] и статус загрузки [isLoading], затем уведомляет слушателей.
  ///
  /// Если [force] == `true`, уведомление отправляется даже если [step] и [isLoading] не изменились.
  void send(AtomStep step, bool isLoading, {bool force = false}) {
    if (_isDisposed) return;

    if (!force && _step == step && _isLoading == isLoading) return;

    _step = step;
    _isLoading = isLoading;
    notifyListeners();
  }

  /// Освобождает ресурсы контроллера и сбрасывает текущий шаг.
  @override
  void dispose() {
    if (_isDisposed) return;

    _isDisposed = true;
    _step = null;
    _isLoading = false;
    super.dispose();
  }
}

/// Делегирующее read-only представление [StepController].
final class _StepStateView implements StepStateListenable {
  final StepController _source;

  _StepStateView(this._source);

  @override
  AtomStep? get step => _source.step;

  @override
  bool get isLoading => _source.isLoading;

  @override
  bool get isDisposed => _source.isDisposed;

  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _source.removeListener(listener);
}
