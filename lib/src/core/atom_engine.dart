import 'package:flutter/foundation.dart';

import 'core_components.dart';

/// Локация шага, содержащая ссылку на сценарий, сам шаг и его индекс в сценарии.
typedef _StepLocation = ({AtomScenario scenario, AtomStep step, int flowIndex});

/// Снимок активного асинхронного запуска шага для поддержки отмены через abandon.
typedef _PendingRun = ({
  SessionHandle session,
  _StepLocation rollbackLocation,
  List<AtomStep> rollbackStack,
});

/// Движок State Machine, управляющий выполнением сценариев и навигацией по шагам.
class AtomEngine<T extends AtomContext> {
  /// Исторический стек шагов для логики навигации "назад".
  final List<AtomStep> _stack = [];

  /// Контекст автомата, содержащий данные и зависимости.
  final T _context;

  /// Внутренний контроллер состояния текущего шага.
  final StepController _stepController = StepController();

  /// Read-only представление текущего шага и статуса загрузки для подписки UI.
  ///
  /// Изменять состояние извне нельзя: им управляет только движок.
  StepStateListenable get stepController => _stepController.readOnly;

  /// Карта соответствия шагов их локации `_StepLocation` внутри сценариев.
  final Map<AtomStep, _StepLocation> _stepIndex = {};

  /// Текущая локация шага в автомате.
  late _StepLocation _current;

  /// Возвращает текущий активный шаг [AtomStep].
  AtomStep get currentStep => _current.step;

  /// Флаг, указывающий, был ли вызван метод [dispose] StepController.
  bool get _isDisposed => _stepController.isDisposed;

  /// Флаг, включающий сворачивание стека истории при повторном посещении шага.
  final bool _collapseStack;

  /// Опциональный наблюдатель за ошибками выполнения шагов.
  final AtomObserver? _observer;

  /// Максимальный размер стека истории шагов.
  static const _maxStackLength = 500;

  /// Данные текущего активного запуска шага (если идет выполнение).
  _PendingRun? _pendingRun;

  /// Создает экземпляр движка State Machine [AtomEngine].
  ///
  /// Принимает контекст [context], необязательный стартовый сценарий [scenario]
  /// (если не указан, берется [AtomContext.initialScenario]), флаг [collapseStack]
  /// и необязательного наблюдателя [observer].
  AtomEngine(
    T context, {
    AtomScenario? scenario,
    bool collapseStack = false,
    AtomObserver? observer,
  })  : _context = context,
        _collapseStack = collapseStack,
        _observer = observer {
    final scenarios = _context.scenarios;
    if (scenarios.isEmpty) {
      throw ArgumentError('Scenarios list must not be empty');
    }

    final currentScenario = scenario ?? _context.initialScenario;
    if (!scenarios.contains(currentScenario)) {
      throw ArgumentError(
        'Initial scenario $currentScenario does not belong to context scenarios',
      );
    }

    for (final s in scenarios) {
      final steps = s.steps;
      if (steps.isEmpty) {
        throw ArgumentError('Scenario $s has no steps');
      }

      for (var i = 0; i < steps.length; i++) {
        final step = steps[i];
        if (_stepIndex.containsKey(step)) {
          throw ArgumentError('Duplicate step $step found across scenarios');
        }
        _stepIndex[step] = (scenario: s, step: step, flowIndex: i);
      }
    }

    _drawStep(currentScenario.steps.first);
  }

  /// Проверяет, находится ли автомат в стартовой точке (нет возможности вернуться назад).
  bool get isStartPoint => currentStep.exceptFromStack
      ? _stack.isEmpty
      : _stack.length <= 1;

  /// Возвращает `true`, если текущий шаг находится в процессе асинхронного выполнения.
  ///
  /// Пока `isLoading == true`, все мутирующие команды ([handle], [goTo],
  /// [goToAndHandle], [prevStackStep], [resetFlow], [resetStack]), кроме [cancel],
  /// игнорируются без побочных эффектов.
  bool get isLoading => _stepController.isLoading;

  /// Возвращает `true`, если текущий выполняемый шаг можно отменить через [cancel].
  bool get canCancel => _pendingRun != null && !_isDisposed;

  /// Отменяет текущее выполнение шага по принципу *abandon* (если [canCancel] == `true`).
  ///
  /// Возвращает `true`, если отмена выполнена; `false`, если загрузка не идет или движок завершен.
  ///
  /// При отмене движок сразу снимает `isLoading`, откатывает текущий шаг и стек
  /// к состоянию до запуска (актуально для [goToAndHandle]) и игнорирует
  /// последующий результат или ошибку отмененной операции. Сама запущенная
  /// `Future` в Dart при этом продолжает выполняться в фоне.
  bool cancel() {
    if (!canCancel) return false;

    final run = _pendingRun!;
    run.session.invalidate();
    _pendingRun = null;

    _current = run.rollbackLocation;
    _stack
      ..clear()
      ..addAll(run.rollbackStack);

    _stepController.send(_current.step, false);

    return true;
  }

  /// Выполняет переход на указанный шаг [step] без запуска его выполнения.
  ///
  /// Возвращает шаг, на который был осуществлен переход (или [currentStep], если двигатель заблокирован/завершен).
  AtomStep goTo(AtomStep step) {
    if (_stepController.isLoading || _isDisposed) return currentStep;

    return _drawStep(step);
  }

  /// Устанавливает шаг [step] как текущий и обновляет стек истории.
  void _setCurrentStep(AtomStep step) {
    final location = _stepIndex[step];
    if (location == null) {
      throw ArgumentError('Step does not belong to any scenario');
    }

    _current = location;

    if (step.exceptFromStack) return;

    if (_stack.isNotEmpty && step == _stack.last) return;

    if (step.resetStack) {
      _stack.clear();
      _stack.add(step);

      return;
    }

    if (_collapseStack) {
      final existingIndex = _stack.indexOf(step);
      if (existingIndex != -1) {
        _stack.removeRange(existingIndex + 1, _stack.length);

        return;
      }
    }

    if (_stack.length >= _maxStackLength) {
      _stack.removeAt(0);
    }

    _stack.add(step);
  }

  /// Отображает шаг [step], обновляя текущий шаг и уведомляя контроллер [stepController].
  AtomStep _drawStep(AtomStep step) {
    _setCurrentStep(step);
    _stepController.send(step, false);

    return step;
  }

  /// Запускает выполнение логики текущего шага [currentStep.execute].
  ///
  /// Передает необязательные данные [data] в метод [AtomStep.execute].
  /// После успешного выполнения либо переходит на возвращенный шаг, либо на следующий шаг по порядку в сценарии.
  Future<void> handle({Object? data}) async {
    if (_stepController.isLoading || _isDisposed) return;

    await _runStep(
      data: data,
      rollbackLocation: _current,
      rollbackStack: List<AtomStep>.of(_stack),
    );
  }

  /// Переходит на шаг [step] и сразу запускает его выполнение с данными [data].
  Future<void> goToAndHandle(AtomStep step, {Object? data}) async {
    if (_stepController.isLoading || _isDisposed) return;

    final rollbackLocation = _current;
    final rollbackStack = List<AtomStep>.of(_stack);
    _setCurrentStep(step);

    await _runStep(
      data: data,
      rollbackLocation: rollbackLocation,
      rollbackStack: rollbackStack,
    );
  }

  /// Выполняет текущий шаг с поддержкой отмены через abandon и изоляцией сессии [AtomSession].
  Future<void> _runStep({
    Object? data,
    required _StepLocation rollbackLocation,
    required List<AtomStep> rollbackStack,
  }) async {
    final session = SessionHandle();
    _pendingRun = (
      session: session,
      rollbackLocation: rollbackLocation,
      rollbackStack: rollbackStack,
    );

    _stepController.send(currentStep, true);
    if (_isDisposed || !session.isActive) return;

    AtomStep? nextStep;
    try {
      nextStep = await currentStep.execute(
        ctx: _context,
        data: data,
        session: session.view,
      );
    } catch (e, st) {
      if (_isDisposed || !session.isActive) return;

      final failedStep = currentStep;
      session.invalidate();
      _pendingRun = null;
      _stepController.send(failedStep, false);
      _notifyError(failedStep, e, st);
      _context.onError.call(e, st);
      return;
    }

    if (_isDisposed || !session.isActive) return;

    session.invalidate();
    _pendingRun = null;
    try {
      if (nextStep != null) {
        _drawStep(nextStep);
      } else {
        _nextFlowStep();
      }
    } catch (_) {
      _stepController.send(currentStep, false);
      rethrow;
    }
  }

  /// Уведомляет [_observer] об ошибке шага (или пишет в `debugPrint`, если наблюдатель не задан).
  void _notifyError(AtomStep step, Object error, StackTrace stackTrace) {
    final observer = _observer;
    if (observer == null) {
      debugPrint('AtomEngine error: $error\n$stackTrace');
      return;
    }

    try {
      observer.onError(this, step, error, stackTrace);
    } catch (observerError, observerStack) {
      debugPrint('AtomObserver.onError failed: $observerError\n$observerStack');
    }
  }

  /// Выполняет переход к следующему шагу по порядку внутри текущего сценария.
  AtomStep _nextFlowStep() {
    int flowIndex = _current.flowIndex;
    if (flowIndex < _current.scenario.steps.length - 1) {
      flowIndex++;
    }

    return _drawStep(_current.scenario.steps[flowIndex]);
  }

  /// Возвращает автомат на предыдущий шаг из истории стека.
  ///
  /// Возвращает текущий шаг, если переход назад невозможен или запрещен настройками шага [AtomStep.allowBack].
  AtomStep prevStackStep() {
    if (_stepController.isLoading ||
        _isDisposed ||
        !currentStep.allowBack ||
        _stack.isEmpty) return currentStep;

    if (!currentStep.exceptFromStack) {
      if (_stack.length <= 1) return currentStep;

      _stack.removeLast();
    }

    return _drawStep(_stack.last);
  }

  /// Сбрасывает текущий поток и переходит на первый шаг указанного сценария [scenario]
  /// (или текущего сценария, если параметр не задан).
  void resetFlow({AtomScenario? scenario}) {
    if (_stepController.isLoading || _isDisposed) return;

    final scenarios = _context.scenarios;
    late AtomScenario currentScenario;
    if (scenario != null) {
      if (!scenarios.contains(scenario))
        throw ArgumentError('Scenario $scenario does not belong to this engine');

      currentScenario = scenario;
    } else {
      currentScenario = _current.scenario;
    }

    _stack.clear();
    _drawStep(currentScenario.steps.first);
  }

  /// Очищает стек истории шагов.
  ///
  /// Если текущий шаг не исключен из стека ([AtomStep.exceptFromStack] == false), он остается единственным элементом в стеке.
  void resetStack() {
    if (_stepController.isLoading || _isDisposed || _stack.isEmpty) return;

    _stack.clear();
    if (!currentStep.exceptFromStack) {
      _stack.add(currentStep);
    }
  }

  /// Освобождает ресурсы движка и завершает работу [stepController].
  void dispose() {
    _pendingRun?.session.invalidate();
    _pendingRun = null;
    _stepController.dispose();
    _stepIndex.clear();
    _stack.clear();
  }
}

