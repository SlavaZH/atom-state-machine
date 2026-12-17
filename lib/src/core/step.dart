import 'atom_session.dart';
import 'context.dart';

/// Базовый контракт шага внутри State Machine.
///
/// Каждый шаг представляет собой состояние автомата и содержит бизнес-логику в методе [execute].
abstract base class AtomStep<T extends AtomContext> {
  /// Указывает, нужно ли исключать шаг из исторического стека навигации.
  ///
  /// По умолчанию `false` (шаг сохраняется в стеке истории).
  final bool exceptFromStack;

  /// Указывает, разрешен ли переход на предыдущий шаг из данного состояния.
  ///
  /// По умолчанию `true`.
  final bool allowBack;

  /// Указывает, нужно ли сбрасывать стек истории шагов при переходе на данный шаг.
  ///
  /// По умолчанию `false`. При `true` стек истории очищается, и данный шаг
  /// становится единственным (стартовым) элементом в стеке (если [exceptFromStack] == `false`).
  final bool resetStack;

  /// Создает экземпляр шага [AtomStep].
  const AtomStep({
    this.exceptFromStack = false,
    this.allowBack = true,
    this.resetStack = false,
  }) : assert(
          !(exceptFromStack && resetStack),
          'AtomStep cannot have both exceptFromStack and resetStack set to true',
        );

  /// Выполняет бизнес-логику шага.
  ///
  /// Принимает контекст автомата [ctx], необязательные входящие данные [data]
  /// и активную сессию запуска [session] для безопасной записи в [AtomField],
  /// [AtomLateField], вызова [AtomSession.commit] и отправки событий через [EventController.send].
  /// Возвращает следующий шаг [AtomStep], на который должен перейти автомат,
  /// либо `null` для автоматического перехода к следующему шагу сценария по порядку.
  Future<AtomStep?> execute({
    required T ctx,
    Object? data,
    required AtomSession session,
  }) =>
      Future.value(null);
}
