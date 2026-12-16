/// Библиотека Atom State Machine для работы с конечными автоматами в Flutter.
///
/// Предоставляет основные компоненты ядра (`AtomContext`, `AtomScenario`, `AtomStep`, `AtomSession`, `AtomField`, `AtomLateField`, `AtomEngine`, `AtomObserver`, `AtomEvent`)
/// и Flutter-виджеты для интеграции с UI (`AtomScope`, `AtomObserverScope`, `StepBuilder`, `AtomConsumer`, `StepListener`, `EventListener`).
library atom_state_machine;

export 'src/core/core_components.dart' hide StepController, SessionHandle;
export 'src/state_management/state_management.dart';
