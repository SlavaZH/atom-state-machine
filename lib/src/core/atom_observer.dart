import 'atom_engine.dart';
import 'step.dart';

/// Базовый наблюдатель (observer) за ошибками выполнения шагов [AtomEngine].
///
/// Наследуйте этот класс для централизованного логирования, отправки ошибок
/// в Crashlytics/Sentry или аналитику без дублирования кода в каждом [AtomContext.onError].
///
/// Подключается либо на все приложение через `AtomObserverScope`,
/// либо точечно через параметры `observer` у `AtomScope` и `AtomEngine`.
abstract base class AtomObserver {
  /// Создает экземпляр наблюдателя [AtomObserver].
  const AtomObserver();

  /// Вызывается при ошибке в [AtomStep.execute] (после снятия `isLoading` и до [AtomContext.onError]).
  ///
  /// Получает движок [engine], шаг [step], на котором произошла ошибка,
  /// объект ошибки [error] и стек вызовов [stackTrace].
  void onError(
    AtomEngine engine,
    AtomStep step,
    Object error,
    StackTrace stackTrace,
  ) {}
}
