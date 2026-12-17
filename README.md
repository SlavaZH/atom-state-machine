# Atom State Machine

## 🚀 Движок состояний для бизнес-процессов в Flutter / Dart 3

`atom_state_machine` — это архитектурное ядро State Machine (машины состояний), созданное для управления сложно разветвленными и долгоживущими пользовательскими сценариями в Flutter-приложениях.

Пакет позволяет полностью отделить бизнес-логику от Flutter UI, обеспечивает декларирование сценариев и исполнительных шагов, поддерживает безопасную навигацию по истории шагов и обработку одноразовых UI-событий.

---

# 🌟 Ключевые возможности

* **Полное разделение ответственности (Separation of Concerns):**  
  Ядро движка полностью отделено от виджетов Flutter UI. Виджеты Flutter являются декларативной визуализацией текущего шага (`AtomStep`) и статуса загрузки (`isLoading`).
* **Моделирование сценариев (`AtomScenario<T>`):**  
  Поддержка одного или нескольких сценариев (`List<AtomScenario<T>>`) в рамках единого контекста процесса (`AtomContext`).
* **Исполнительные шаги (`AtomStep<T>`)**:  
  Шаги, содержащие асинхронную бизнес-логику через метод `Future<AtomStep?> execute({required T ctx, Object? data, required AtomSession session})`.
* **Изоляция сессии и безопасные поля (`AtomSession`, `AtomField`, `AtomLateField`)**:  
  Защита данных контекста и одноразовых событий от запоздалых записей из отмененных или устаревших запусков шага.
* **Управление состоянием загрузки (`isLoading`)**:  
  Автоматическое переключение состояния `isLoading = true` во время асинхронного выполнения шага `handle()`, без необходимости создания отдельных шагов загрузки.
* **Безопасная навигация и стек истории**:  
  История переходов по шагам с возможностью блокировки возврата (`allowBack = false`), исключения шагов из стека (`exceptFromStack = true`), сброса истории при входе на шаг (`resetStack = true` — «точка невозврата») и сворачивания зацикленной истории (`collapseStack = true`).
* **Одноразовые события UI (`EventController` & `AtomEvent`)**:  
  Асинхронный broadcast-поток событий для сайд-эффектов UI (показ SnackBar, навигация вне автомата, открытие диалогов).
* **Готовые виджеты интеграции с Flutter (`state_management`)**:  
  Виджеты `AtomScope`, `StepBuilder`, `StepListener`, `EventListener` и единый `AtomConsumer`.

---

# 🧩 Архитектурные компоненты

### 1. `AtomStep<T extends AtomContext>` (Базовый шаг)
Абстрактный базовый класс для всех шагов автомата.
* `exceptFromStack` — исключать ли шаг из исторического стека навигации (по умолчанию `false`).
* `allowBack` — разрешен ли переход назад с данного шага (по умолчанию `true`).
* `resetStack` — очищать ли стек истории при переходе на данный шаг (по умолчанию `false`). Используется для «точек невозврата», делая шаг новой стартовой точкой (`isStartPoint == true`). Нельзя комбинировать с `exceptFromStack = true`.
* `Future<AtomStep?> execute({required T ctx, Object? data, required AtomSession session})` — метод выполнения бизнес-логики шага. Возвращает следующий шаг `AtomStep` для перехода или `null` для автоматического перехода к следующему шагу сценария. Параметр `session` позволяет защитить запись в поля контекста и отправку событий после отмены (`cancel()`).

### 2. `AtomContext` (Контекст процесса)
Единый источник правды процесса. Хранит данные, зависимости и предоставляемый функционал:
* `scenarios` — список доступных сценариев (`List<AtomScenario>`). Должен быть закеширован (`final` / `late final` / `const`), чтобы при повторном обращении не создавались новые экземпляры сценариев.
* `initialScenario` — начальный сценарий (по умолчанию `scenarios.first`).
* `eventController` — шина одноразовых событий (`EventController`).
* `onError(Object e, [StackTrace? st])` — централизованный обработчик ошибок, возникающих в процессе работы шагов.
* `dispose()` — освобождение ресурсов контекста.

### 3. `AtomScenario<T extends AtomContext>` (Сценарий)
Последовательность шагов процесса:
* `steps` — список шагов (`List<AtomStep<T>>`), входящих в сценарий. Должен возвращать одни и те же экземпляры шагов (`final` / `late final` / `const`), а не создавать их заново через `=> [...]`.

> ⚠️ **Уникальность экземпляров шагов:** один и тот же экземпляр `AtomStep` не может встречаться дважды (внутри одного сценария или в разных) — иначе невозможно однозначно определить следующий шаг для `return null`. Из-за канонизации Dart два `const ConfirmStep()` в разных сценариях — это один объект, что вызовет `ArgumentError` при инициализации `AtomEngine` (и в debug, и в release).
>
> Чтобы переиспользовать один класс шага (и один кейс `switch (step)` в UI) в нескольких сценариях, создавайте отдельные **не-`const`** экземпляры (без переопределения `==`) и храните ссылки на них:
> ```dart
> class ScenarioA implements AtomScenario<MyContext> {
>   final confirm = ConfirmStep(); // без const
>   @override
>   late final steps = [StepA(), confirm, DoneAStep()];
> }
>
> class ScenarioB implements AtomScenario<MyContext> {
>   final confirm = ConfirmStep(); // отдельный экземпляр
>   @override
>   late final steps = [StepB(), confirm, DoneBStep()];
> }
> ```
> В UI оба экземпляра сматчатся одним кейсом `final ConfirmStep s => ConfirmWidget(step: s)`.

### 4. `AtomEngine<T extends AtomContext>` (Движок состояний)
Движок автомата. Управляет:
* `handle({Object? data})` — выполнение асинхронной логики текущего шага `currentStep.execute()`.
* `goTo(AtomStep step)` — переход на указанный шаг без запуска логики `execute()`.
* `goToAndHandle(AtomStep<T> step, {Object? data})` — переход на шаг без промежуточной отрисовки с немедленным запуском `handle()` (при ошибке или отмене автомат остаётся на этом шаге).
* `prevStackStep()` — переход на предыдущий шаг из истории стека.
* `resetFlow({AtomScenario? scenario})` — сброс автомата к началу текущего или указанного сценария.
* `resetStack()` — очистка стека истории.
* `isStartPoint` — проверка, находится ли автомат в стартовой точке.
* `isLoading` — выполняется ли сейчас асинхронный шаг.
* `canCancel` — можно ли отменить выполняемый сейчас шаг (`isLoading && !_isDisposed`).
* `cancel()` — отмена текущего шага по принципу *abandon* (возвращает `true`, если отмена выполнена).
* `dispose()` — освобождение ресурсов движка.

> ℹ️ **Защита от повторного входа (droppable):** пока `engine.isLoading == true` (и после `dispose()`), вызовы `handle`, `goTo`, `goToAndHandle`, `prevStackStep`, `resetFlow` и `resetStack` тихо игнорируются (вместе с переданными `data`). Это защищает от двойных нажатий; если вызывающему коду важно знать, занят ли движок (например, обработчику сканера), проверяйте `if (engine.isLoading)` до вызова.
>
> ⚠️ **Особенности `cancel()` (abandon):** движок сразу снимает `isLoading` (оставаясь на текущем шаге), помечает текущую `AtomSession` неактивной, а результат и ошибки отмененной операции игнорирует. Сама запущенная `Future` в Dart принудительно не прерывается — используйте `AtomField` / `AtomLateField`, `session.commit(...)` и `eventController.send(..., session: session)`, чтобы отмененный шаг не мог изменить данные контекста или отправить событие в UI. Для неидемпотентных внешних операций (оплата, списание, отправка заказа на сервер) учитывайте, что сетевой запрос мог уже дойти до сервера. При этом `await engine.handle()` / `await engine.goToAndHandle()` завершатся только после завершения самой `Future`.

### 5. `AtomSession`, `AtomField<V>` и `AtomLateField<V>` (Безопасная модификация контекста)
На каждый запуск `handle()` / `goToAndHandle()` движок создает изолированную read-only сессию `AtomSession` (`isActive`, `commit(...)`), которая автоматически становится неактивной после завершения шага, вызова `cancel()` или `dispose()`.

* **`AtomField<V>(initialValue)`** — обертка для изменяемого поля контекста с начальным значением (`value`, `set(v, {session})`, `update(fn, {session})`).
* **`AtomLateField<V>()`** — обертка для моделей без значения по умолчанию (`value`, `valueOrNull`, `isInitialized`, `set(v, {session})`, `update(fn, {session})`, `clear({session})`).
* **`EventController.send(event, {session})`** — игнорирует событие, если передана неактивная сессия.

```dart
final class OrderContext extends AtomContext {
  // Обычные final-поля, без late
  final address = AtomField<String>('');
  final order = AtomLateField<Order>();
  ...
}

final class CreateOrderStep extends AtomStep<OrderContext> {
  const CreateOrderStep();

  @override
  Future<AtomStep?> execute({
    required OrderContext ctx,
    Object? data,
    required AtomSession session,
  }) async {
    final address = data as String;
    final created = await ctx.repo.createOrder(address);

    // Если во время await вызвали engine.cancel() или dispose(),
    // запись в поля и отправка события будут безопасно проигнорированы.
    ctx.order.set(created, session: session);
    ctx.eventController.send(const OrderCreatedEvent(), session: session);

    // Или группой через session.commit(...):
    session.commit(() {
      ctx.address.set(address);
    });

    return null;
  }
}

// В UI (вне execute) session не передается:
onChanged: (value) => ctx.address.set(value),
```

### 6. `AtomObserver` и `AtomObserverScope` (Наблюдение за ошибками)
Для централизованного логирования и отправки ошибок в Crashlytics/Sentry без дублирования в каждом `AtomContext.onError` наследуйте `AtomObserver`:

```dart
final class AppAtomObserver extends AtomObserver {
  const AppAtomObserver();

  @override
  void onError(
    AtomEngine engine,
    AtomStep step,
    Object error,
    StackTrace stackTrace,
  ) {
    logger.e('Step ${step.runtimeType} failed', error: error, stackTrace: stackTrace);
  }
}
```

Подключается один раз в корне дерева через `AtomObserverScope` (все вложенные `AtomScope` подхватят его автоматически) либо локально через `AtomScope(observer: ...)` / `AtomEngine(ctx, observer: ...)`.
`observer.onError` вызывается после снятия `isLoading` и **до** `AtomContext.onError` (исключение внутри самого observer перехватывается и не блокирует `AtomContext.onError`). Если `observer` не задан, движок выводит ошибку через `debugPrint`.

```dart
AtomObserverScope(
  observer: const AppAtomObserver(),
  child: const MyApp(),
)
```

---

# 🎨 Виджеты Flutter (`state_management`)

### `AtomScope<T extends AtomContext>`
Виджет-провайдер, создающий контекст и движок State Machine и предоставляющий доступ к ним через `BuildContext`:
* `AtomScope.contextOf<T>(context)` — получение контекста.
* `AtomScope.engineOf<T>(context)` — получение движка.

Поддерживает опциональные параметры:
* `collapseStack: true` — сворачивание зацикленных переходов в истории.
* `observer` — опциональный локальный `AtomObserver` (переопределяет наблюдателя из `AtomObserverScope`).
* `onCreated: (ctx, engine) { ... }` — колбэк, вызываемый **один раз после первого кадра**, когда контекст и движок уже созданы. Это единственное безопасное место для автозапуска процесса (например, `engine.handle()`). Не вызывается, если виджет был удалён до завершения первого кадра.

> ⚠️ **Строго не вызывайте `engine.handle()`, `goTo()`, `goToAndHandle()`, `resetFlow()` и другие методы, меняющие шаг, из `initState` или `build`.**
> Движок уведомляет слушателей синхронно, и такой вызов приведёт к ошибке `setState() or markNeedsBuild() called during build`. Для запуска процесса при открытии экрана используйте `onCreated`; для реакции на действия пользователя — обработчики событий (`onPressed` и т.п.).

`create` вызывается **один раз и лениво** (в `didChangeDependencies`, до первого `build`), поэтому внутри можно использовать любой доступ к зависимостям, включая `dependOnInheritedWidgetOfExactType` (`Theme.of`, `MediaQuery.of`, `AppLocalizations.of`, собственные `InheritedWidget`-scope). Контекст **не пересоздаётся** при последующем изменении этих зависимостей — он получает их снимок на момент создания. Если значения должны оставаться актуальными (тема, локаль), не храните их в контексте, а читайте в UI.

```dart
AtomScope<MyContext>(
  create: (context) => MyContext(),
  onCreated: (ctx, engine) => engine.handle(), // автозапуск первого шага
  child: const MyScreenBody(),
)
```

### `StepBuilder<T extends AtomContext>`
Виджет для реактивного перестроения UI при смене текущего шага или изменении флага `isLoading`:
```dart
StepBuilder<MyContext>(
  builder: (context, step, isLoading) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    return switch (step) {
      final StepA s => StepAWidget(step: s),
      final StepB s => StepBWidget(step: s),
      _ => const SizedBox.shrink(),
    };
  },
)
```

> 💡 **Альтернативы отображения `isLoading`:**
> Ранний `if (isLoading) return ...` заменяет виджет шага на индикатор (подходит, если состояние формы хранится в `AtomContext` или не требует сохранения при ошибке). Если нужно сохранить локальный `State` виджета, фокус и скролл:
> * **Оверлей через `Stack`:** держите виджет шага смонтированным и рисуйте поверх него полупрозрачный `CircularProgressIndicator` / `ModalBarrier` при `isLoading == true`.
> * **Точечный `StepBuilder` или проброс `isLoading` в кнопку:** оборачивайте в `StepBuilder` только кнопку отправки (`Submit`) либо передавайте `isLoading` внутрь виджета шага, не перестраивая всю форму.
> * **`StepListener`:** показывайте/скрывайте оверлей, диалог или блокируйте аппаратный ввод (например, сканер) через сайд-эффект.
>
> 💡 **Технические шаги и защита от пустого экрана:**
> * Не выносите действие экрана (например, отправку формы) в отдельный шаг без UI — реализуйте его прямо в `execute()` текущего экранного шага. Тогда при ошибке пользователь останется на форме, а не на шаге без виджета.
> * Если шаг всё же технический (например, стартовый `InitStep` с автозапуском в `onCreated`), задайте ему `exceptFromStack: true` и обязательно отрисуйте для него экран с кнопкой «Повторить» на случай ошибки после снятия `isLoading`.
> * В ветке `_ => ...` внутри `switch (step)` лучше возвращать fallback-виджет (с кнопкой «Назад» / «Повторить») и `assert(false, 'Unhandled step: $step')` в debug, чтобы не получить пустой экран `SizedBox.shrink()`.

### `StepListener<T extends AtomContext>`
Виджет-слушатель для выполнения сайд-эффектов UI при изменении шага или статуса `isLoading` без перерисовки дерева:
```dart
StepListener<MyContext>(
  listener: (context, step, isLoading) {
    // Реакция на изменение шага или загрузку
  },
  child: const MyBodyWidget(),
)
```

### `EventListener<T extends AtomContext>`
Виджет-слушатель для одноразовых событий `AtomEvent` (подписывается на асинхронный broadcast-поток `EventController.stream`; размещайте его на уровне `AtomScope`, а не внутри временных виджетов шагов, так как события при отсутствии слушателей не буферизуются):
```dart
EventListener<MyContext>(
  listener: (context, event) {
    if (event is ShowErrorSnackBarEvent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(event.message)),
      );
    }
  },
  child: const MyBodyWidget(),
)
```

### `AtomConsumer<T extends AtomContext>`
Единый компоновщик, объединяющий `StepListener`, `EventListener` и `StepBuilder`:
```dart
AtomConsumer<MyContext>(
  eventListener: (context, event) => switch (event) {
    final ShowToastEvent e => showToast(e.text),
    _ => null,
  },
  stepListener: (context, step, isLoading) {
    // Обработка реакций на шаг
  },
  builder: (context, step, isLoading) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    return switch (step) {
      final StepA s => StepAWidget(step: s),
      final StepB s => StepBWidget(step: s),
      _ => const SizedBox.shrink(),
    };
  },
)
```

---

# 🚦 Жизненный цикл и пример использования

`AtomScope` берет на себя управление жизненным циклом контекста `AtomContext` и движка `AtomEngine`, а также их автоматическое освобождение (`dispose()`). Поэтому экран может быть обычным `StatelessWidget`, а зависимости для контекста можно извлекать напрямую из `BuildContext` в фабричном методе `create`:

```dart
class CourierSortScreen extends StatelessWidget {
  final AccessData accessData;

  const CourierSortScreen({super.key, required this.accessData});

  @override
  Widget build(BuildContext context) {
    return AtomScope<CourierSortContext>(
      create: (context) {
        final coreDependencies = CoreDependenciesScope.of(context);

        return CourierSortContext(
          courierSortRepository: CourierProcessRepository(
            provider: CourierProcessProvider(
              accessData: accessData,
              httpClient: coreDependencies.httpClientWithoutToken,
            ),
          ),
        );
      },
      child: AtomConsumer<CourierSortContext>(
        eventListener: (context, event) {
          // Обработка одноразовых событий AtomEvent
        },
        builder: (context, step, isLoading) {
          final engine = AtomScope.engineOf<CourierSortContext>(context);
          final canExitScreen =
              engine.isStartPoint && step.allowBack && !isLoading;

          return PopScope(
            canPop: canExitScreen,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && !isLoading) {
                engine.prevStackStep();
              }
            },
            child: Scaffold(
              appBar: AppBar(
                title: const Text('Courier Sort'),
                automaticallyImplyLeading: false,
                leading: step.allowBack
                    ? IconButton(
                        icon: const Icon(Icons.arrow_back),
                        onPressed: isLoading
                            ? null
                            : () {
                                if (engine.isStartPoint) {
                                  Navigator.of(context).pop();
                                  return;
                                }
                                engine.prevStackStep();
                              },
                      )
                    : null,
              ),
              body: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : switch (step) {
                      final InitialStep _ => const InitialStepWidget(),
                      final ProcessStep s => ProcessStepWidget(step: s),
                      _ => const SizedBox.shrink(),
                    },
            ),
          );
        },
      ),
    );
  }
}
```

---

# 🧪 Тестирование

Пакет покрыт Unit- и Widget-тестами (`test/atom_engine_test.dart`, `test/state_management_widgets_test.dart`).

Для запуска тестов:
```bash
flutter test
```
