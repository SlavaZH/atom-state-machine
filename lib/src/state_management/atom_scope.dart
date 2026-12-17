import 'package:flutter/material.dart';
import '../core/core_components.dart';
import 'atom_observer_scope.dart';

/// Виджет-провайдер для внедрения контекста [AtomContext] и движка [AtomEngine] в дерево виджетов.
///
/// Инициализирует контекст и движок автомата типа [T] и предоставляет статические методы
/// [contextOf] и [engineOf] для получения их из контекста Flutter.
class AtomScope<T extends AtomContext> extends StatefulWidget {
  /// Включает сворачивание стека навигации при циклических переходах по шагам.
  ///
  /// Читается один раз при создании движка [AtomEngine]; последующее изменение
  /// параметра без смены [Key] на уже созданный движок не влияет.
  final bool collapseStack;

  /// Фабрика для создания экземпляра контекста [T].
  ///
  /// Вызывается один раз, лениво (в `didChangeDependencies`, до первого `build`),
  /// поэтому внутри можно использовать любой доступ к зависимостям через `context`,
  /// включая `dependOnInheritedWidgetOfExactType`, `Theme.of`, `MediaQuery.of`.
  /// Последующие изменения этих зависимостей контекст не пересоздают.
  final T Function(BuildContext context) create;

  /// Необязательный колбэк, вызываемый один раз после создания контекста и движка.
  ///
  /// Вызывается **после завершения первого кадра** (post-frame), а не внутри `initState`,
  /// поэтому безопасен для запуска процесса: `onCreated: (ctx, engine) => engine.handle()`.
  /// Вызов `engine.handle()` / `goTo()` напрямую из `initState` или `build` запрещен —
  /// движок уведомляет слушателей синхронно, что приведет к ошибке
  /// `setState() or markNeedsBuild() called during build`.
  ///
  /// Колбэк не вызывается, если виджет был удален из дерева до окончания первого кадра.
  final void Function(T ctx, AtomEngine<T> engine)? onCreated;

  /// Необязательный локальный наблюдатель [AtomObserver] для этого движка.
  ///
  /// Если не передан, автоматически используется наблюдатель из ближайшего
  /// предка [AtomObserverScope] (если он присутствует в дереве).
  /// Читается один раз при создании движка [AtomEngine]; последующее изменение
  /// параметра без смены [Key] на уже созданный движок не влияет.
  final AtomObserver? observer;

  /// Дочернее дерево виджетов.
  final Widget child;

  /// Создает область видимости [AtomScope].
  const AtomScope({
    super.key,
    required this.child,
    required this.create,
    this.collapseStack = false,
    this.onCreated,
    this.observer,
  });

  /// Возвращает контекст [T] из ближайшего предка [AtomScope].
  ///
  /// Выбрасывает [StateError], если [AtomScope] соответствующего типа не найден.
  static T contextOf<T extends AtomContext>(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<_AtomInherited<T>>();
    if (scope == null) throw StateError('AtomScope<$T> not found in context');

    return scope.ctx;
  }

  /// Возвращает экземпляр [AtomEngine] типа [T] из ближайшего предка [AtomScope].
  ///
  /// Выбрасывает [StateError], если [AtomScope] соответствующего типа не найден.
  static AtomEngine<T> engineOf<T extends AtomContext>(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<_AtomInherited<T>>();
    if (scope == null) throw StateError('AtomEngine<$T> not found in context');

    return scope.engine;
  }

  @override
  State<AtomScope<T>> createState() => _AtomScopeState<T>();
}

/// Состояние для [AtomScope], управляющее жизненным циклом контекста и движка.
class _AtomScopeState<T extends AtomContext> extends State<AtomScope<T>> {
  /// Экземпляр контекста State Machine (создается лениво в [didChangeDependencies]).
  T? _ctx;

  /// Экземпляр движка State Machine (создается лениво в [didChangeDependencies]).
  AtomEngine<T>? _engine;

  /// Контекст и движок создаются здесь, а не в `initState`, чтобы внутри
  /// [AtomScope.create] был разрешен `dependOnInheritedWidgetOfExactType`
  /// (`Theme.of`, `MediaQuery.of`, `Localizations.of`, пользовательские scope и т.п.).
  ///
  /// Создание выполняется один раз: последующие изменения зависимостей
  /// контекст не пересоздают.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_engine != null) return;

    final ctx = widget.create(context);
    final AtomEngine<T> engine;
    try {
      engine = AtomEngine(
        ctx,
        collapseStack: widget.collapseStack,
        observer: widget.observer ?? AtomObserverScope.maybeOf(context),
      );
    } catch (_) {
      ctx.dispose();
      rethrow;
    }
    _ctx = ctx;
    _engine = engine;

    if (widget.onCreated != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onCreated?.call(ctx, engine);
      });
    }
  }

  @override
  Widget build(BuildContext context) => _AtomInherited<T>(
        ctx: _ctx!,
        engine: _engine!,
        child: widget.child,
      );

  @override
  void dispose() {
    _engine?.dispose();
    _ctx?.dispose();
    super.dispose();
  }
}

/// Внутренний [InheritedWidget] для проброса контекста и движка в дерево виджетов.
class _AtomInherited<T extends AtomContext> extends InheritedWidget {
  /// Экземпляр контекста State Machine.
  final T ctx;

  /// Экземпляр движка State Machine.
  final AtomEngine<T> engine;

  /// Создает виджет [_AtomInherited].
  const _AtomInherited({
    required this.ctx,
    required this.engine,
    required super.child,
  });

  @override
  bool updateShouldNotify(_AtomInherited<T> oldWidget) => false;
}
