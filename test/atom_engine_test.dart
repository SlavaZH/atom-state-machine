import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import 'package:flutter_test/flutter_test.dart';
import 'package:atom_state_machine/atom_state_machine.dart';

base class PassiveStep extends AtomStep<TestContext, Object?> {
  final String id;

  PassiveStep(
    this.id, {
    super.exceptFromStack = false,
    super.allowBack = true,
    super.resetStack = false,
  });

  @override
  String toString() => 'PassiveStep($id)';
}

base class ActionStep extends AtomStep<TestContext, String> {
  final String id;
  final Future<AtomStep?> Function(TestContext ctx, String? data)? onExecute;
  final Future<AtomStep?> Function(
    TestContext ctx,
    String? data,
    AtomSession session,
  )? onExecuteWithSession;

  ActionStep(
    this.id, {
    this.onExecute,
    this.onExecuteWithSession,
    super.exceptFromStack = false,
    super.allowBack = true,
    super.resetStack = false,
  }) : assert(onExecute != null || onExecuteWithSession != null);

  @override
  Future<AtomStep?> execute({
    required TestContext ctx,
    String? data,
    required AtomSession session,
  }) {
    if (onExecuteWithSession != null) {
      return onExecuteWithSession!(ctx, data, session);
    }
    return onExecute!(ctx, data);
  }

  @override
  String toString() => 'ActionStep($id)';
}

base class UnlistedStep extends AtomStep<TestContext, Object?> {
  UnlistedStep();
}

final class TestScenario implements AtomScenario<TestContext> {
  @override
  final List<AtomStep<TestContext, Object?>> steps;

  TestScenario(this.steps);
}

final class TestEvent implements AtomEvent {
  final String message;
  const TestEvent(this.message);
}

base class TestContext extends AtomContext {
  final List<(Object, StackTrace?)> errors = [];
  final List<String> log = [];
  bool customDisposed = false;

  @override
  final List<AtomScenario<TestContext>> scenarios;

  final AtomScenario<TestContext>? _customInitialScenario;

  TestContext(this.scenarios, {AtomScenario<TestContext>? initialScenario})
      : _customInitialScenario = initialScenario;

  @override
  AtomScenario get initialScenario => _customInitialScenario ?? super.initialScenario;

  @override
  void onError(Object e, [StackTrace? st]) {
    errors.add((e, st));
  }

  @override
  void dispose() {
    customDisposed = true;
    super.dispose();
  }
}

({TestContext ctx, AtomEngine<TestContext> engine}) createMachine(
  List<AtomScenario<TestContext>> scenarios, {
  AtomScenario<TestContext>? initialScenario,
  AtomScenario<TestContext>? engineScenario,
  bool collapseStack = false,
}) {
  final ctx = TestContext(scenarios, initialScenario: initialScenario);
  final engine = AtomEngine<TestContext>(
    ctx,
    scenario: engineScenario,
    collapseStack: collapseStack,
  );
  addTearDown(() {
    engine.dispose();
    ctx.dispose();
  });
  return (ctx: ctx, engine: engine);
}

void main() {
  final s1a = PassiveStep('1A');
  final s1b = PassiveStep('1B');
  final s1c = PassiveStep('1C');
  final s2a = PassiveStep('2A');
  final s2b = PassiveStep('2B');

  group('AtomEngine', () {
    group('Initialization', () {
      test('starts on first step of default initialScenario', () {
        final m = createMachine([
          TestScenario([s1a, s1b, s1c]),
          TestScenario([s2a, s2b]),
        ]);

        expect(m.engine.currentStep, equals(s1a));
        expect(m.engine.stepController.step, equals(s1a));
        expect(m.engine.stepController.isLoading, isFalse);
        expect(m.engine.isStartPoint, isTrue);
        expect(m.ctx.errors, isEmpty);
      });

      test('starts on first step of overridden AtomContext.initialScenario', () {
        final scenario1 = TestScenario([s1a, s1b]);
        final scenario2 = TestScenario([s2a, s2b]);

        final m = createMachine(
          [scenario1, scenario2],
          initialScenario: scenario2,
        );

        expect(m.engine.currentStep, equals(s2a));
        expect(m.engine.isStartPoint, isTrue);
      });

      test('explicit scenario parameter overrides AtomContext.initialScenario', () {
        final scenario1 = TestScenario([s1a, s1b]);
        final scenario2 = TestScenario([s2a, s2b]);

        final m = createMachine(
          [scenario1, scenario2],
          initialScenario: scenario1,
          engineScenario: scenario2,
        );

        expect(m.engine.currentStep, equals(s2a));
        expect(m.engine.isStartPoint, isTrue);
      });

      test('throws ArgumentError on empty scenarios', () {
        final emptyCtx = TestContext([]);
        addTearDown(emptyCtx.dispose);

        expect(() => AtomEngine(emptyCtx), throwsArgumentError);
      });

      test('throws ArgumentError when any scenario has empty steps', () {
        final firstEmptyCtx = TestContext([TestScenario([])]);
        addTearDown(firstEmptyCtx.dispose);
        expect(() => AtomEngine(firstEmptyCtx), throwsArgumentError);

        final secondEmptyCtx = TestContext([
          TestScenario([s1a]),
          TestScenario([]),
        ]);
        addTearDown(secondEmptyCtx.dispose);
        expect(() => AtomEngine(secondEmptyCtx), throwsArgumentError);
      });

      test('throws ArgumentError when initial scenario is not in scenarios', () {
        final externalScenario = TestScenario([s2a]);
        final ctx = TestContext([TestScenario([s1a])]);
        addTearDown(ctx.dispose);

        expect(
          () => AtomEngine(ctx, scenario: externalScenario),
          throwsArgumentError,
        );

        final badDefaultCtx = TestContext(
          [TestScenario([s1a])],
          initialScenario: externalScenario,
        );
        addTearDown(badDefaultCtx.dispose);
        expect(() => AtomEngine(badDefaultCtx), throwsArgumentError);
      });

      test('throws ArgumentError on duplicate steps within or across scenarios', () {
        final dupSameScenarioCtx = TestContext([
          TestScenario([s1a, s1b, s1a]),
        ]);
        addTearDown(dupSameScenarioCtx.dispose);
        expect(() => AtomEngine(dupSameScenarioCtx), throwsArgumentError);

        final dupAcrossScenariosCtx = TestContext([
          TestScenario([s1a, s1b]),
          TestScenario([s2a, s1b]),
        ]);
        addTearDown(dupAcrossScenariosCtx.dispose);
        expect(() => AtomEngine(dupAcrossScenariosCtx), throwsArgumentError);
      });

      test('allows reusing the same AtomStep class via separate instances within and across scenarios', () async {
        final confirm1 = PassiveStep('confirm');
        final confirm2 = PassiveStep('confirm');
        final confirm3 = PassiveStep('confirm');

        final m = createMachine([
          TestScenario([s1a, confirm1, s1b, confirm2, s1c]),
          TestScenario([s2a, confirm3, s2b]),
        ]);

        await m.engine.handle();
        expect(m.engine.currentStep, same(confirm1));
        await m.engine.handle();
        expect(m.engine.currentStep, same(s1b));
        await m.engine.handle();
        expect(m.engine.currentStep, same(confirm2));
        await m.engine.handle();
        expect(m.engine.currentStep, same(s1c));

        m.engine.goTo(confirm3);
        await m.engine.handle();
        expect(m.engine.currentStep, same(s2b));
      });
    });

    group('goTo & flow navigation', () {
      test('goTo navigates within current scenario and updates flow index', () async {
        final m = createMachine([
          TestScenario([s1a, s1b, s1c]),
        ]);

        final result = m.engine.goTo(s1b);
        expect(result, equals(s1b));
        expect(m.engine.currentStep, equals(s1b));
        expect(m.engine.stepController.step, equals(s1b));
        expect(m.engine.stepController.isLoading, isFalse);

        await m.engine.handle();
        expect(m.engine.currentStep, equals(s1c));
      });

      test('goTo switches scenario and updates flow index for subsequent handle', () async {
        final m = createMachine([
          TestScenario([s1a, s1b]),
          TestScenario([s2a, s2b]),
        ]);

        m.engine.goTo(s2a);
        expect(m.engine.currentStep, equals(s2a));

        await m.engine.handle();
        expect(m.engine.currentStep, equals(s2b));
      });

      test('goTo throws ArgumentError on unlisted step without corrupting state', () {
        final m = createMachine([
          TestScenario([s1a, s1b]),
        ]);
        m.engine.goTo(s1b);

        expect(() => m.engine.goTo(UnlistedStep()), throwsArgumentError);
        expect(m.engine.currentStep, equals(s1b));
        expect(m.engine.isStartPoint, isFalse);

        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s1a));
      });

      test('goTo same step does not duplicate in stack and does not emit redundant notification', () {
        final m = createMachine([
          TestScenario([s1a, s1b]),
        ]);

        m.engine.goTo(s1b);
        var notifications = 0;
        m.engine.stepController.addListener(() => notifications++);

        m.engine.goTo(s1b);
        expect(notifications, equals(0));
        expect(m.engine.isStartPoint, isFalse);

        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s1a));
        expect(m.engine.isStartPoint, isTrue);
      });

      test('handle advances along scenario and clamps at last step', () async {
        final m = createMachine([
          TestScenario([s1a, s1b, s1c]),
        ]);

        await m.engine.handle();
        expect(m.engine.currentStep, equals(s1b));

        await m.engine.handle();
        expect(m.engine.currentStep, equals(s1c));

        await m.engine.handle();
        expect(m.engine.currentStep, equals(s1c));
        expect(m.engine.stepController.isLoading, isFalse);
      });
    });

    group('Stack navigation, isStartPoint, resetStack, collapseStack & cap', () {
      test('prevStackStep unwinds history in LIFO order and restores exact scenario flow', () async {
        final m = createMachine([
          TestScenario([s1a, s1b, s1c]),
          TestScenario([s2a, s2b]),
        ]);

        m.engine.goTo(s1b);
        m.engine.goTo(s2a);
        expect(m.engine.isStartPoint, isFalse);

        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s1b));
        expect(m.engine.isStartPoint, isFalse);

        // Next handle advances inside scenario 1 from s1b -> s1c
        await m.engine.handle();
        expect(m.engine.currentStep, equals(s1c));

        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s1b));
        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s1a));
        expect(m.engine.isStartPoint, isTrue);
      });

      test('prevStackStep at start point is a no-op with no notification', () {
        final m = createMachine([
          TestScenario([s1a, s1b]),
        ]);

        var notifications = 0;
        m.engine.stepController.addListener(() => notifications++);

        expect(m.engine.prevStackStep(), equals(s1a));
        expect(m.engine.currentStep, equals(s1a));
        expect(notifications, equals(0));
      });

      test('steps with exceptFromStack=true are omitted from stack', () {
        final skipped = PassiveStep('skipped', exceptFromStack: true);
        final m = createMachine([
          TestScenario([s1a, skipped, s1b]),
        ]);

        m.engine.goTo(skipped);
        expect(m.engine.currentStep, equals(skipped));
        expect(m.engine.isStartPoint, isFalse);

        // Going back from an excluded step returns to s1a without popping it
        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s1a));
        expect(m.engine.isStartPoint, isTrue);

        // Moving through excluded step to s1b, then going back skips excluded
        m.engine.goTo(skipped);
        m.engine.goTo(s1b);
        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s1a));
        expect(m.engine.isStartPoint, isTrue);
      });

      test('isStartPoint is true when initial step has exceptFromStack=true', () {
        final startExcluded = PassiveStep('start', exceptFromStack: true);
        final m = createMachine([
          TestScenario([startExcluded, s1a]),
        ]);

        var notifications = 0;
        m.engine.stepController.addListener(() => notifications++);

        expect(m.engine.isStartPoint, isTrue);
        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(startExcluded));
        expect(notifications, equals(0));
      });

      test('allowBack=false blocks prevStackStep without notifications', () {
        final lockedStep = PassiveStep('locked', exceptFromStack: false, allowBack: false);
        final m = createMachine([
          TestScenario([s1a, lockedStep]),
        ]);

        m.engine.goTo(lockedStep);
        var notifications = 0;
        m.engine.stepController.addListener(() => notifications++);

        expect(m.engine.prevStackStep(), equals(lockedStep));
        expect(m.engine.currentStep, equals(lockedStep));
        expect(notifications, equals(0));
      });

      test('step with resetStack=true automatically clears history on transition', () {
        final resetStep = PassiveStep('reset', resetStack: true);
        final m = createMachine([
          TestScenario([s1a, s1b, resetStep, s1c]),
        ]);

        m.engine.goTo(s1b);
        expect(m.engine.isStartPoint, isFalse);

        m.engine.goTo(resetStep);
        expect(m.engine.currentStep, equals(resetStep));
        expect(m.engine.isStartPoint, isTrue);

        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(resetStep));
      });

      test('AtomStep throws ArgumentError when both exceptFromStack and resetStack are true', () {
        expect(
          () => PassiveStep('invalid', exceptFromStack: true, resetStack: true),
          throwsArgumentError,
        );
      });

      test('step with resetStack=true prevents navigating back past checkpoint after subsequent transitions', () async {
        final checkpoint = PassiveStep('checkpoint', resetStack: true);
        final action = ActionStep(
          'action',
          onExecute: (_, __) async => checkpoint,
        );
        final m = createMachine([
          TestScenario([s1a, action, checkpoint, s1b, s1c]),
        ]);

        m.engine.goTo(action);
        await m.engine.handle();
        expect(m.engine.currentStep, equals(checkpoint));
        expect(m.engine.isStartPoint, isTrue);

        m.engine.goTo(s1b);
        m.engine.goTo(s1c);
        expect(m.engine.isStartPoint, isFalse);

        // Unwinding stops at checkpoint and never returns to action or s1a
        expect(m.engine.prevStackStep(), equals(s1b));
        expect(m.engine.prevStackStep(), equals(checkpoint));
        expect(m.engine.isStartPoint, isTrue);
        expect(m.engine.prevStackStep(), equals(checkpoint));
      });

      test('step with resetStack=true works with collapseStack=true on revisit', () {
        final checkpoint = PassiveStep('checkpoint', resetStack: true);
        final m = createMachine(
          [
            TestScenario([s1a, checkpoint, s1b]),
          ],
          collapseStack: true,
        );

        m.engine.goTo(checkpoint);
        m.engine.goTo(s1b);
        expect(m.engine.isStartPoint, isFalse);

        m.engine.goTo(checkpoint);
        expect(m.engine.currentStep, equals(checkpoint));
        expect(m.engine.isStartPoint, isTrue);
        expect(m.engine.prevStackStep(), equals(checkpoint));
      });

      test('cancel during goToAndHandle to resetStack=true step stays on checkpoint with reset stack', () async {
        final completer = Completer<AtomStep?>();
        final checkpoint = ActionStep(
          'checkpoint-action',
          resetStack: true,
          onExecute: (_, __) => completer.future,
        );
        final m = createMachine([
          TestScenario([s1a, s1b, checkpoint]),
        ]);

        m.engine.goTo(s1b);
        expect(m.engine.isStartPoint, isFalse);

        final future = m.engine.goToAndHandle(checkpoint);
        expect(m.engine.isStartPoint, isTrue);

        expect(m.engine.cancel(), isTrue);
        expect(m.engine.currentStep, equals(checkpoint));
        expect(m.engine.isLoading, isFalse);
        expect(m.engine.isStartPoint, isTrue);
        expect(m.engine.prevStackStep(), equals(checkpoint));

        completer.complete(null);
        await future;
        expect(m.engine.currentStep, equals(checkpoint));
      });

      test('resetStack clears history and keeps currentStep when exceptFromStack=false', () {
        final m = createMachine([
          TestScenario([s1a, s1b, s1c]),
          TestScenario([s2a, s2b]),
        ]);

        m.engine.goTo(s1b);
        m.engine.goTo(s2a);
        expect(m.engine.isStartPoint, isFalse);

        m.engine.resetStack();
        expect(m.engine.currentStep, equals(s2a));
        expect(m.engine.isStartPoint, isTrue);

        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s2a));

        // Subsequent navigation still builds stack on top of s2a
        m.engine.goTo(s2b);
        expect(m.engine.isStartPoint, isFalse);
        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s2a));
        expect(m.engine.isStartPoint, isTrue);
      });

      test('resetStack leaves stack empty when currentStep has exceptFromStack=true', () {
        final excluded = PassiveStep('excluded', exceptFromStack: true);
        final m = createMachine([
          TestScenario([s1a, excluded, s1b]),
        ]);

        m.engine.goTo(excluded);
        expect(m.engine.isStartPoint, isFalse);

        m.engine.resetStack();
        expect(m.engine.currentStep, equals(excluded));
        expect(m.engine.isStartPoint, isTrue);

        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(excluded));

        // Going to s1b then back should NOT land on excluded
        m.engine.goTo(s1b);
        expect(m.engine.isStartPoint, isTrue);
        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s1b));
      });

      test('resetStack notifies stepController listeners only when isStartPoint actually changes', () {
        final m = createMachine([
          TestScenario([s1a, s1b]),
        ]);

        var notifications = 0;
        m.engine.stepController.addListener(() => notifications++);

        // Already at start point -> no-op, no notification
        m.engine.resetStack();
        expect(notifications, equals(0));

        // Navigate forward, then resetStack -> notifies once
        m.engine.goTo(s1b);
        notifications = 0;

        m.engine.resetStack();
        expect(m.engine.isStartPoint, isTrue);
        expect(notifications, equals(1));

        // Calling resetStack again at start point -> no extra notification
        m.engine.resetStack();
        expect(notifications, equals(1));
      });

      test('collapseStack=false keeps full cyclic history up to maxStackLength (500)', () {
        final m = createMachine(
          [TestScenario([s1a, s1b])],
          collapseStack: false,
        );

        // Push 520 alternating transitions (total entries attempted > 500)
        for (var i = 0; i < 260; i++) {
          m.engine.goTo(s1b);
          m.engine.goTo(s1a);
        }

        // Unwind entire stack and verify cap is exactly 500 entries (499 back steps)
        var backSteps = 0;
        while (!m.engine.isStartPoint) {
          m.engine.prevStackStep();
          backSteps++;
          expect(backSteps, lessThanOrEqualTo(500));
        }

        expect(backSteps, equals(499));
      });

      test('collapseStack=true collapses cycles to existing entry', () {
        final m = createMachine(
          [TestScenario([s1a, s1b, s1c])],
          collapseStack: true,
        );

        m.engine.goTo(s1b);
        m.engine.goTo(s1c);
        expect(m.engine.isStartPoint, isFalse);

        // Returning to s1a collapses [s1a, s1b, s1c] -> [s1a]
        m.engine.goTo(s1a);
        expect(m.engine.isStartPoint, isTrue);

        // Repeated loop s1a -> s1b -> s1a -> s1b stays bounded at [s1a, s1b]
        for (var i = 0; i < 20; i++) {
          m.engine.goTo(s1b);
          m.engine.goTo(s1a);
        }
        m.engine.goTo(s1b);
        m.engine.prevStackStep();
        expect(m.engine.currentStep, equals(s1a));
        expect(m.engine.isStartPoint, isTrue);
      });

      test('collapseStack=true at maxStackLength (500) collapses to first entry without evicting it', () {
        final steps = List.generate(500, (i) => PassiveStep('S$i'));
        final m = createMachine(
          [TestScenario(steps)],
          collapseStack: true,
        );

        for (var i = 1; i < 500; i++) {
          m.engine.goTo(steps[i]);
        }
        expect(m.engine.currentStep, equals(steps[499]));

        // Navigating back to S0 should collapse [S0..S499] -> [S0], not evict S0!
        m.engine.goTo(steps[0]);
        expect(m.engine.currentStep, equals(steps[0]));
        expect(m.engine.isStartPoint, isTrue);
      });
    });

    group('handle & goToAndHandle', () {
      test('emits loading=true, executes step, and emits next step once when returning null', () async {
        final emissions = <(AtomStep?, bool)>[];
        final execStep = ActionStep(
          'exec',
          onExecute: (ctx, data) async {
            ctx.log.add('executed:$data');
            return null;
          },
        );

        final m = createMachine([
          TestScenario([execStep, s1b]),
        ]);

        m.engine.stepController.addListener(() {
          emissions.add((m.engine.stepController.step, m.engine.stepController.isLoading));
        });

        await m.engine.handle(data: 'payload');

        expect(m.ctx.log, equals(['executed:payload']));
        expect(m.engine.currentStep, equals(s1b));
        expect(emissions, equals([
          (execStep, true),
          (s1b, false),
        ]));
      });

      test('transitions to explicit step returned by execute across scenarios', () async {
        final execStep = ActionStep(
          'branch',
          onExecute: (ctx, data) async => s2b,
        );
        final m = createMachine([
          TestScenario([execStep, s1a]),
          TestScenario([s2a, s2b]),
        ]);

        await m.engine.handle();

        expect(m.engine.currentStep, equals(s2b));
        expect(m.engine.stepController.isLoading, isFalse);
      });

      test('returning this from execute stays on same step and clears isLoading', () async {
        late final ActionStep selfStep;
        selfStep = ActionStep(
          'self',
          onExecute: (ctx, data) async => selfStep,
        );
        final m = createMachine([
          TestScenario([selfStep, s1b]),
        ]);

        final emissions = <(AtomStep?, bool)>[];
        m.engine.stepController.addListener(() {
          emissions.add((m.engine.stepController.step, m.engine.stepController.isLoading));
        });

        await m.engine.handle();

        expect(m.engine.currentStep, equals(selfStep));
        expect(m.engine.stepController.isLoading, isFalse);
        expect(emissions, equals([
          (selfStep, true),
          (selfStep, false),
        ]));
      });

      test('catches error, clears isLoading BEFORE calling onError(e, st), and keeps current step', () async {
        final error = Exception('boom');
        bool? loadingDuringOnError;
        late final AtomEngine<TestContext> engineRef;

        final failingStep = ActionStep(
          'fail',
          onExecute: (ctx, data) async => throw error,
        );

        final ctx = _CallbackErrorContext(
          [TestScenario([failingStep, s1b])],
          onErrorCallback: (e, st) {
            loadingDuringOnError = engineRef.stepController.isLoading;
          },
        );
        final engine = AtomEngine<TestContext>(ctx);
        engineRef = engine;
        addTearDown(() {
          engine.dispose();
          ctx.dispose();
        });

        final emissions = <(AtomStep?, bool)>[];
        engine.stepController.addListener(() {
          emissions.add((engine.stepController.step, engine.stepController.isLoading));
        });

        await engine.handle();

        expect(loadingDuringOnError, isFalse);
        expect(ctx.errors.length, equals(1));
        expect(ctx.errors.first.$1, equals(error));
        expect(ctx.errors.first.$2, isNotNull);
        expect(engine.currentStep, equals(failingStep));
        expect(engine.stepController.isLoading, isFalse);
        expect(emissions, equals([
          (failingStep, true),
          (failingStep, false),
        ]));
      });

      test('onError can immediately recover by navigating to another step', () async {
        late final AtomEngine<TestContext> engineRef;
        final failingStep = ActionStep(
          'fail',
          onExecute: (ctx, data) async => throw Exception('recover'),
        );

        final ctx = _CallbackErrorContext(
          [TestScenario([failingStep, s1b])],
          onErrorCallback: (e, st) {
            engineRef.goTo(s1b);
          },
        );
        final engine = AtomEngine<TestContext>(ctx);
        engineRef = engine;
        addTearDown(() {
          engine.dispose();
          ctx.dispose();
        });

        await engine.handle();

        expect(engine.currentStep, equals(s1b));
        expect(engine.stepController.isLoading, isFalse);
      });

      test('rethrows ArgumentError when execute returns unlisted step and resets isLoading', () async {
        final badStep = ActionStep(
          'bad',
          onExecute: (ctx, data) async => UnlistedStep(),
        );
        final m = createMachine([
          TestScenario([badStep, s1b]),
        ]);

        await expectLater(m.engine.handle(), throwsArgumentError);

        expect(m.ctx.errors, isEmpty);
        expect(m.engine.currentStep, equals(badStep));
        expect(m.engine.stepController.isLoading, isFalse);
      });

      test('can execute handle() again after a failed execution', () async {
        var shouldFail = true;
        final retryStep = ActionStep(
          'retry',
          onExecute: (ctx, data) async {
            if (shouldFail) throw Exception('temporary');
            return null;
          },
        );
        final m = createMachine([
          TestScenario([retryStep, s1b]),
        ]);

        await m.engine.handle();
        expect(m.engine.currentStep, equals(retryStep));
        expect(m.ctx.errors.length, equals(1));

        shouldFail = false;
        await m.engine.handle();
        expect(m.engine.currentStep, equals(s1b));
      });

      test('ignores all navigation and concurrent handle calls while isLoading is true', () async {
        final completer = Completer<AtomStep?>();
        var executionCount = 0;
        final slowStep = ActionStep(
          'slow',
          onExecute: (ctx, data) {
            executionCount++;
            return completer.future;
          },
        );
        final scenario1 = TestScenario([s1a, slowStep, s1b]);
        final scenario2 = TestScenario([s2a, s2b]);
        final m = createMachine([scenario1, scenario2]);

        m.engine.goTo(slowStep);
        expect(m.engine.isLoading, isFalse);
        final firstCall = m.engine.handle(data: 'first');
        expect(m.engine.isLoading, isTrue);
        expect(m.engine.stepController.isLoading, isTrue);

        // Attempt every public mutation while loading
        await m.engine.handle(data: 'second');
        expect(m.engine.goTo(s2a), equals(slowStep));
        await m.engine.goToAndHandle(s2b, data: 'hijack');
        expect(m.engine.prevStackStep(), equals(slowStep));
        m.engine.resetFlow(scenario: scenario2);
        m.engine.resetStack();

        expect(executionCount, equals(1));
        expect(m.engine.currentStep, equals(slowStep));
        expect(m.engine.isLoading, isTrue);
        expect(m.engine.stepController.isLoading, isTrue);
        expect(m.engine.isStartPoint, isFalse); // resetStack was ignored

        completer.complete(null);
        await firstCall;

        expect(m.engine.currentStep, equals(s1b));
        expect(m.engine.isLoading, isFalse);
        expect(m.engine.stepController.isLoading, isFalse);
      });

      test('goToAndHandle jumps directly to loading without intermediate non-loading emit', () async {
        final emissions = <(AtomStep?, bool)>[];
        final targetStep = ActionStep(
          'target',
          onExecute: (ctx, data) async {
            ctx.log.add('target:$data');
            return null;
          },
        );
        final m = createMachine([
          TestScenario([s1a, s1b]),
          TestScenario([targetStep, s2b]),
        ]);

        m.engine.stepController.addListener(() {
          emissions.add((m.engine.stepController.step, m.engine.stepController.isLoading));
        });

        await m.engine.goToAndHandle(targetStep, data: 'abc');

        expect(m.ctx.log, equals(['target:abc']));
        expect(m.engine.currentStep, equals(s2b));
        expect(emissions, equals([
          (targetStep, true),
          (s2b, false),
        ]));
      });

      test('goToAndHandle throws ArgumentError for unlisted step without sticking isLoading', () async {
        final m = createMachine([
          TestScenario([s1a, s1b]),
        ]);

        await expectLater(
          m.engine.goToAndHandle(UnlistedStep()),
          throwsArgumentError,
        );
        expect(m.engine.currentStep, equals(s1a));
        expect(m.engine.stepController.isLoading, isFalse);
      });

      test('TypeError thrown inside execute body is forwarded to observer and onError', () async {
        final parsingStep = ActionStep(
          'parse',
          onExecute: (ctx, data) async {
            const dynamic raw = 42;
            final _ = raw as String; // simulates JSON parsing TypeError
            return null;
          },
        );
        final observer = _RecordingAtomObserver();
        final ctx = TestContext([TestScenario([parsingStep, s1b])]);
        final engine = AtomEngine<TestContext>(ctx, observer: observer);
        addTearDown(() {
          engine.dispose();
          ctx.dispose();
        });

        await engine.handle(data: 'valid');

        expect(engine.isLoading, isFalse);
        expect(engine.currentStep, equals(parsingStep));
        expect(observer.errors.length, equals(1));
        expect(observer.errors.first.$3, isA<TypeError>());
        expect(ctx.errors.length, equals(1));
        expect(ctx.errors.first.$1, isA<TypeError>());
      });
    });

    group('cancel & abandon', () {
      test('canCancel is false when not loading, true during handle, and false after dispose', () async {
        final completer = Completer<AtomStep?>();
        final slowStep = ActionStep('slow', onExecute: (_, __) => completer.future);
        final m = createMachine([TestScenario([slowStep, s1b])]);

        final emissions = <(AtomStep?, bool)>[];
        m.engine.stepController.addListener(() {
          emissions.add((m.engine.stepController.step, m.engine.stepController.isLoading));
        });

        expect(m.engine.canCancel, isFalse);
        expect(m.engine.cancel(), isFalse);

        final future = m.engine.handle();
        expect(m.engine.canCancel, isTrue);

        expect(m.engine.cancel(), isTrue);
        expect(m.engine.canCancel, isFalse);
        expect(m.engine.cancel(), isFalse);
        expect(m.engine.stepController.isLoading, isFalse);
        expect(emissions, equals([
          (slowStep, true),
          (slowStep, false),
        ]));

        completer.complete(s1b);
        await future;

        // Result ignored, stayed on slowStep, no extra emissions
        expect(m.engine.currentStep, equals(slowStep));
        expect(emissions.length, equals(2));

        // After dispose
        m.engine.dispose();
        expect(m.engine.canCancel, isFalse);
        expect(m.engine.cancel(), isFalse);
      });

      test('cancel during goToAndHandle stays on target step and preserves its flowIndex and stack (including collapseStack)', () async {
        final completer = Completer<AtomStep?>();
        var runCount = 0;
        final targetStep = ActionStep(
          'target',
          onExecute: (_, __) {
            runCount++;
            return runCount == 1 ? completer.future : Future.value(null);
          },
        );
        final m = createMachine([
          TestScenario([s1a, s1b, s1c]),
          TestScenario([targetStep, s2b]),
        ]);

        m.engine.goTo(s1b);
        expect(m.engine.currentStep, equals(s1b));

        final future = m.engine.goToAndHandle(targetStep);
        expect(m.engine.currentStep, equals(targetStep));
        expect(m.engine.stepController.isLoading, isTrue);

        expect(m.engine.cancel(), isTrue);
        expect(m.engine.currentStep, equals(targetStep));
        expect(m.engine.stepController.isLoading, isFalse);

        completer.complete(s1c);
        await future;

        // Abandoned result ignored; engine stays on targetStep with its flowIndex & stack
        expect(m.engine.currentStep, equals(targetStep));
        await m.engine.handle();
        expect(m.engine.currentStep, equals(s2b));
        expect(m.engine.prevStackStep(), equals(targetStep));
        expect(m.engine.prevStackStep(), equals(s1b));
        expect(m.engine.prevStackStep(), equals(s1a));
        expect(m.engine.isStartPoint, isTrue);

        // With collapseStack=true, goToAndHandle collapses the stack and cancel keeps it collapsed
        final cycleCompleter = Completer<AtomStep?>();
        final cycleStep = ActionStep('cycle', onExecute: (_, __) => cycleCompleter.future);
        final m2 = createMachine(
          [
            TestScenario([s1a, cycleStep, s1c]),
          ],
          collapseStack: true,
        );
        m2.engine.goTo(cycleStep);
        m2.engine.goTo(s1c);
        // Stack is [s1a, cycleStep, s1c]; goToAndHandle(cycleStep) collapses to [s1a, cycleStep]
        final cycleFuture = m2.engine.goToAndHandle(cycleStep);
        expect(m2.engine.cancel(), isTrue);
        expect(m2.engine.currentStep, equals(cycleStep));
        expect(m2.engine.prevStackStep(), equals(s1a));
        expect(m2.engine.isStartPoint, isTrue);

        cycleCompleter.complete(null);
        await cycleFuture;
        expect(m2.engine.currentStep, equals(s1a));
      });

      test('cancel ignores late errors from executed step without calling onError', () async {
        final completer = Completer<AtomStep?>();
        final failingStep = ActionStep('fail', onExecute: (_, __) => completer.future);
        final m = createMachine([TestScenario([failingStep, s1b])]);

        final future = m.engine.handle();
        expect(m.engine.cancel(), isTrue);

        completer.completeError(Exception('late error'));
        await future;

        expect(m.ctx.errors, isEmpty);
        expect(m.engine.currentStep, equals(failingStep));
        expect(m.engine.stepController.isLoading, isFalse);
      });

      test('starting a new handle immediately after cancel is unaffected when abandoned future settles', () async {
        final slowCompleter = Completer<AtomStep?>();
        var runCount = 0;
        final step = ActionStep(
          'retryable',
          onExecute: (_, __) {
            runCount++;
            return runCount == 1 ? slowCompleter.future : Future.value(s1b);
          },
        );
        final m = createMachine([
          TestScenario([step, s1b, s1c]),
        ]);

        final firstFuture = m.engine.handle();
        expect(m.engine.cancel(), isTrue);

        // Start a second run immediately while firstFuture is still pending
        await m.engine.handle();
        expect(m.engine.currentStep, equals(s1b));
        expect(m.engine.stepController.isLoading, isFalse);

        // Abandoned run finishes later with explicit step — must not overwrite s1b
        slowCompleter.complete(s1c);
        await firstFuture;
        expect(m.engine.currentStep, equals(s1b));
        expect(m.engine.stepController.isLoading, isFalse);
      });

      test('synchronous cancel inside loading listener aborts before execute runs', () async {
        var executed = false;
        final step = ActionStep(
          'sync-cancel',
          onExecute: (_, __) async {
            executed = true;
            return s1b;
          },
        );
        final m = createMachine([
          TestScenario([step, s1b]),
        ]);

        m.engine.stepController.addListener(() {
          if (m.engine.stepController.isLoading) {
            m.engine.cancel();
          }
        });

        await m.engine.handle();
        expect(executed, isFalse);
        expect(m.engine.currentStep, equals(step));
        expect(m.engine.stepController.isLoading, isFalse);
      });

      test('synchronous cancel inside execute ignores returned step and errors', () async {
        late AtomEngine<TestContext> engineRef;
        final step = ActionStep(
          'in-exec-cancel',
          onExecute: (_, __) async {
            engineRef.cancel();
            return s1b;
          },
        );
        final failingStep = ActionStep(
          'in-exec-cancel-err',
          onExecute: (_, __) async {
            engineRef.cancel();
            throw Exception('ignored after cancel');
          },
        );
        final m = createMachine([
          TestScenario([step, failingStep, s1b]),
        ]);
        engineRef = m.engine;

        await m.engine.handle();
        expect(m.engine.currentStep, equals(step));
        expect(m.engine.stepController.isLoading, isFalse);

        m.engine.goTo(failingStep);
        await m.engine.handle();
        expect(m.ctx.errors, isEmpty);
        expect(m.engine.currentStep, equals(failingStep));
        expect(m.engine.stepController.isLoading, isFalse);
      });
    });

    group('resetFlow', () {
      test('resets current scenario to first step and clears stack', () {
        final m = createMachine([
          TestScenario([s1a, s1b, s1c]),
        ]);

        m.engine.goTo(s1b);
        m.engine.goTo(s1c);
        expect(m.engine.isStartPoint, isFalse);

        m.engine.resetFlow();
        expect(m.engine.currentStep, equals(s1a));
        expect(m.engine.isStartPoint, isTrue);
      });

      test('switches to specified scenario and resets stack', () async {
        final scenario1 = TestScenario([s1a, s1b]);
        final scenario2 = TestScenario([s2a, s2b]);
        final m = createMachine([scenario1, scenario2]);

        m.engine.goTo(s1b);
        m.engine.resetFlow(scenario: scenario2);

        expect(m.engine.currentStep, equals(s2a));
        expect(m.engine.isStartPoint, isTrue);

        await m.engine.handle();
        expect(m.engine.currentStep, equals(s2b));
      });

      test('throws ArgumentError when resetting to unknown scenario without corrupting stack or step', () {
        final unknownScenario = TestScenario([s2a]);
        final m = createMachine([
          TestScenario([s1a, s1b]),
        ]);

        m.engine.goTo(s1b);

        expect(
          () => m.engine.resetFlow(scenario: unknownScenario),
          throwsArgumentError,
        );
        expect(m.engine.currentStep, equals(s1b));
        expect(m.engine.isStartPoint, isFalse);
        expect(m.engine.prevStackStep(), equals(s1a));
        expect(m.engine.isStartPoint, isTrue);
      });
    });

    group('dispose & lifecycle safety', () {
      test('stepController is a read-only view: send/dispose are not reachable', () {
        final a = PassiveStep('A');
        final b = PassiveStep('B');
        final engine = AtomEngine(TestContext([TestScenario([a, b])]));
        final view = engine.stepController;

        expect(view, isA<StepStateListenable>());
        expect(view, isNot(isA<ChangeNotifier>()));
        expect(() => (view as dynamic).send(b, true), throwsNoSuchMethodError);
        expect(() => (view as dynamic).dispose(), throwsNoSuchMethodError);

        // State and notifications still reflect the engine.
        var notifications = 0;
        view.addListener(() => notifications++);
        engine.goTo(b);
        expect(view.step, equals(b));
        expect(view.isLoading, isFalse);
        expect(notifications, equals(1));
        expect(engine.isStartPoint, isFalse);
        engine.dispose();
      });

      test('dispose is idempotent and does not dispose AtomContext.eventController', () async {
        final ctx = TestContext([TestScenario([s1a, s1b])]);
        final engine = AtomEngine<TestContext>(ctx);

        engine.dispose();
        // Second dispose is a safe no-op
        expect(() => engine.dispose(), returnsNormally);

        // stepController is disposed
        expect(() => engine.stepController.addListener(() {}), throwsFlutterError);

        // eventController is still alive (owned by AtomContext, not AtomEngine)
        expect(ctx.eventController.isDisposed, isFalse);
        final received = <AtomEvent>[];
        final sub = ctx.eventController.stream.listen(received.add);
        ctx.eventController.send(const TestEvent('still alive'));
        await pumpEventQueue();
        expect(received.length, equals(1));
        await sub.cancel();

        // Disposing AtomContext disposes eventController and is idempotent
        ctx.dispose();
        expect(ctx.customDisposed, isTrue);
        expect(ctx.eventController.isDisposed, isTrue);
        expect(() => ctx.dispose(), returnsNormally);
        ctx.eventController.send(const TestEvent('after dispose'));
        await pumpEventQueue();
        expect(received.length, equals(1));
      });

      test('all public methods are safe no-ops after dispose', () async {
        final scenario1 = TestScenario([s1a, s1b]);
        final scenario2 = TestScenario([s2a, s2b]);
        final ctx = TestContext([scenario1, scenario2]);
        final engine = AtomEngine<TestContext>(ctx);
        addTearDown(ctx.dispose);

        engine.goTo(s1b);
        engine.dispose();

        expect(engine.goTo(s2a), equals(s1b));
        await expectLater(engine.handle(), completes);
        await expectLater(engine.goToAndHandle(s2a), completes);
        expect(engine.prevStackStep(), equals(s1b));
        expect(() => engine.resetFlow(scenario: scenario2), returnsNormally);
        expect(() => engine.resetStack(), returnsNormally);
      });

      test('dispose during in-flight handle that completes with null does not throw', () async {
        final completer = Completer<AtomStep?>();
        final slowStep = ActionStep('slow', onExecute: (_, __) => completer.future);
        final ctx = TestContext([TestScenario([slowStep, s1b])]);
        final engine = AtomEngine<TestContext>(ctx);
        addTearDown(ctx.dispose);

        final future = engine.handle();
        engine.dispose();

        completer.complete(null);
        await expectLater(future, completes);
        expect(ctx.errors, isEmpty);
      });

      test('dispose during in-flight handle that completes with explicit step does not throw', () async {
        final completer = Completer<AtomStep?>();
        final slowStep = ActionStep('slow', onExecute: (_, __) => completer.future);
        final ctx = TestContext([TestScenario([slowStep, s1b])]);
        final engine = AtomEngine<TestContext>(ctx);
        addTearDown(ctx.dispose);

        final future = engine.handle();
        engine.dispose();

        completer.complete(s1b);
        await expectLater(future, completes);
        expect(ctx.errors, isEmpty);
      });

      test('dispose during in-flight handle that throws does not crash or call onError', () async {
        final completer = Completer<AtomStep?>();
        final slowStep = ActionStep('slow', onExecute: (_, __) => completer.future);
        final ctx = TestContext([TestScenario([slowStep, s1b])]);
        final engine = AtomEngine<TestContext>(ctx);

        final future = engine.handle();
        engine.dispose();
        ctx.dispose();

        completer.completeError(Exception('late network error'));
        await expectLater(future, completes);
        expect(ctx.errors, isEmpty);
      });
    });
  });

  group('EventController', () {
    test('delivers event asynchronously to all listeners', () async {
      final controller = EventController();
      addTearDown(controller.dispose);

      final log1 = <String>[];
      final log2 = <String>[];
      final sub1 = controller.stream.listen((e) {
        if (e is TestEvent) log1.add(e.message);
      });
      final sub2 = controller.stream.listen((e) {
        if (e is TestEvent) log2.add(e.message);
      });
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
      });

      controller.send(const TestEvent('hello'));
      await pumpEventQueue();

      expect(log1, equals(['hello']));
      expect(log2, equals(['hello']));
    });

    test('re-entrant send delivers events in strict FIFO order without dropping events', () async {
      final controller = EventController();
      addTearDown(controller.dispose);

      final log1 = <String>[];
      final log2 = <String>[];

      final sub1 = controller.stream.listen((e) {
        if (e is TestEvent) {
          log1.add(e.message);
          if (e.message == 'first') {
            controller.send(const TestEvent('second'));
          }
        }
      });

      final sub2 = controller.stream.listen((e) {
        if (e is TestEvent) {
          log2.add(e.message);
        }
      });
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
      });

      controller.send(const TestEvent('first'));
      await pumpEventQueue();

      expect(log1, equals(['first', 'second']));
      expect(log2, equals(['first', 'second']));
    });

    test('dispose called inside listener drops newly queued events safely', () async {
      final controller = EventController();
      final received = <String>[];

      final sub = controller.stream.listen((e) {
        if (e is TestEvent) {
          received.add(e.message);
          if (e.message == 'first') {
            controller.send(const TestEvent('queued'));
            controller.dispose();
          }
        }
      });
      addTearDown(sub.cancel);

      expect(() => controller.send(const TestEvent('first')), returnsNormally);
      await pumpEventQueue();

      expect(received, equals(['first']));
      expect(controller.isDisposed, isTrue);
    });

    test('event sent right before return in execute arrives after transition with isLoading=false', () async {
      final completer = Completer<void>();
      final step = ActionStep(
        'send-and-return',
        onExecuteWithSession: (ctx, data, session) async {
          await completer.future;
          ctx.eventController.send(const TestEvent('done'), session: session);
          return s1b;
        },
      );
      final m = createMachine([TestScenario([step, s1b, s1c])]);

      bool? loadingInListener;
      AtomStep? stepInListener;
      final sub = m.ctx.eventController.stream.listen((e) {
        if (e is TestEvent && e.message == 'done') {
          loadingInListener = m.engine.isLoading;
          stepInListener = m.engine.currentStep;
          m.engine.goTo(s1c);
        }
      });
      addTearDown(sub.cancel);

      final future = m.engine.handle();
      completer.complete();
      await future;
      await pumpEventQueue();

      expect(loadingInListener, isFalse);
      expect(stepInListener, equals(s1b));
      expect(m.engine.currentStep, equals(s1c));
    });
  });

  group('AtomSession, AtomField & AtomLateField', () {
    test('session is read-only view and becomes inactive after normal completion, error, cancel, and dispose', () async {
      late AtomSession capturedNormal;
      late AtomSession capturedError;
      late AtomSession capturedCancel;
      late AtomSession capturedDispose;

      final normalStep = ActionStep(
        'normal',
        onExecuteWithSession: (ctx, data, session) async {
          capturedNormal = session;
          expect(session.isActive, isTrue);
          expect(() => (session as dynamic).invalidate(), throwsNoSuchMethodError);
          return null;
        },
      );
      final errorStep = ActionStep(
        'error',
        onExecuteWithSession: (ctx, data, session) async {
          capturedError = session;
          expect(session.isActive, isTrue);
          throw Exception('boom');
        },
      );
      final cancelCompleter = Completer<AtomStep?>();
      final cancelStep = ActionStep(
        'cancel',
        onExecuteWithSession: (ctx, data, session) {
          capturedCancel = session;
          return cancelCompleter.future;
        },
      );
      final disposeCompleter = Completer<AtomStep?>();
      final disposeStep = ActionStep(
        'dispose',
        onExecuteWithSession: (ctx, data, session) {
          capturedDispose = session;
          return disposeCompleter.future;
        },
      );

      final m = createMachine([
        TestScenario([normalStep, errorStep, cancelStep, disposeStep]),
      ]);

      // 1. Normal completion
      await m.engine.handle();
      expect(capturedNormal.isActive, isFalse);
      var normalCommitted = false;
      expect(capturedNormal.commit(() => normalCommitted = true), isFalse);
      expect(normalCommitted, isFalse);

      // 2. Error completion
      await m.engine.handle();
      expect(capturedError.isActive, isFalse);

      // 3. Cancel
      m.engine.goTo(cancelStep);
      final cancelFuture = m.engine.handle();
      expect(capturedCancel.isActive, isTrue);
      expect(m.engine.cancel(), isTrue);
      expect(capturedCancel.isActive, isFalse);
      cancelCompleter.complete(null);
      await cancelFuture;

      // 4. Dispose
      m.engine.goTo(disposeStep);
      final disposeFuture = m.engine.handle();
      expect(capturedDispose.isActive, isTrue);
      m.engine.dispose();
      expect(capturedDispose.isActive, isFalse);
      disposeCompleter.complete(null);
      await disposeFuture;
    });

    test('AtomField supports reads, unguarded writes, and session-guarded set/update', () async {
      final count = AtomField<int>(10);
      expect(count.value, equals(10));
      expect(count.toString(), equals('AtomField<int>(10)'));

      // External / UI writes without session
      expect(count.set(20), isTrue);
      expect(count.value, equals(20));
      expect(count.update((v) => v + 5), isTrue);
      expect(count.value, equals(25));

      late AtomSession captured;
      final step = ActionStep(
        'field-step',
        onExecuteWithSession: (ctx, data, session) async {
          captured = session;
          expect(count.set(30, session: session), isTrue);
          expect(count.update((v) => v * 2, session: session), isTrue);
          return null;
        },
      );
      final m = createMachine([TestScenario([step, s1b])]);
      await m.engine.handle();
      expect(count.value, equals(60));

      // Session is now inactive: set and update must be no-ops
      var updaterCalled = false;
      expect(count.set(999, session: captured), isFalse);
      expect(
        count.update(
          (v) {
            updaterCalled = true;
            return 999;
          },
          session: captured,
        ),
        isFalse,
      );
      expect(updaterCalled, isFalse);
      expect(count.value, equals(60));
    });

    test('AtomLateField handles uninitialized state, set, update, clear, and inactive session safely', () async {
      final model = AtomLateField<String>();
      expect(model.isInitialized, isFalse);
      expect(model.valueOrNull, isNull);
      expect(() => model.value, throwsStateError);
      expect(() => model.update((v) => '$v!'), throwsStateError);
      expect(model.toString(), equals('AtomLateField<String>(uninitialized)'));

      // Capture an inactive session
      late AtomSession inactiveSession;
      final step = ActionStep(
        'capture',
        onExecuteWithSession: (ctx, data, session) async {
          inactiveSession = session;
          return null;
        },
      );
      final m = createMachine([TestScenario([step, s1b])]);
      await m.engine.handle();

      // Inactive session on uninitialized AtomLateField returns false without throwing StateError
      expect(model.set('stale', session: inactiveSession), isFalse);
      expect(model.update((v) => '$v!', session: inactiveSession), isFalse);
      expect(model.clear(session: inactiveSession), isFalse);
      expect(model.isInitialized, isFalse);

      // Normal lifecycle without session (e.g. UI / reset)
      expect(model.set('Order#1'), isTrue);
      expect(model.isInitialized, isTrue);
      expect(model.value, equals('Order#1'));
      expect(model.valueOrNull, equals('Order#1'));
      expect(model.toString(), equals('AtomLateField<String>(Order#1)'));

      expect(model.update((v) => '$v-paid'), isTrue);
      expect(model.value, equals('Order#1-paid'));

      // Inactive session cannot clear or overwrite an initialized field
      expect(model.set('stale', session: inactiveSession), isFalse);
      expect(model.clear(session: inactiveSession), isFalse);
      expect(model.value, equals('Order#1-paid'));

      // Active clear
      expect(model.clear(), isTrue);
      expect(model.isInitialized, isFalse);
      expect(model.valueOrNull, isNull);
      expect(() => model.value, throwsStateError);
    });

    test('abandoned step after cancel cannot overwrite AtomField, AtomLateField, commit, or send AtomEvent', () async {
      final firstCompleter = Completer<void>();
      final counter = AtomField<int>(0);
      final order = AtomLateField<String>();
      var commitRanForStale = false;
      var runCount = 0;

      final step = ActionStep(
        'race',
        onExecuteWithSession: (ctx, data, session) async {
          runCount++;
          if (runCount == 1) {
            await firstCompleter.future;
            counter.set(111, session: session);
            order.set('STALE_ORDER', session: session);
            session.commit(() => commitRanForStale = true);
            ctx.eventController.send(const TestEvent('stale-event'), session: session);
            return s1c;
          } else {
            counter.set(222, session: session);
            order.set('FRESH_ORDER', session: session);
            ctx.eventController.send(const TestEvent('fresh-event'), session: session);
            return s1b;
          }
        },
      );

      final m = createMachine([TestScenario([step, s1b, s1c])]);
      final events = <String>[];
      final sub = m.ctx.eventController.stream.listen((e) {
        if (e is TestEvent) events.add(e.message);
      });
      addTearDown(sub.cancel);

      final firstFuture = m.engine.handle();
      expect(m.engine.cancel(), isTrue);

      // Second run completes cleanly
      await m.engine.handle();
      await pumpEventQueue();
      expect(m.engine.currentStep, equals(s1b));
      expect(counter.value, equals(222));
      expect(order.value, equals('FRESH_ORDER'));
      expect(events, equals(['fresh-event']));

      // First run wakes up late — all its writes and events must be rejected
      firstCompleter.complete();
      await firstFuture;
      await pumpEventQueue();

      expect(m.engine.currentStep, equals(s1b));
      expect(counter.value, equals(222));
      expect(order.value, equals('FRESH_ORDER'));
      expect(commitRanForStale, isFalse);
      expect(events, equals(['fresh-event']));
    });

    test('two independent active engines and contexts keep sessions completely isolated', () async {
      final c1 = Completer<void>();
      final c2 = Completer<void>();
      final f1 = AtomField<String>('init1');
      final f2 = AtomField<String>('init2');

      final step1 = ActionStep(
        'e1',
        onExecuteWithSession: (ctx, data, session) async {
          await c1.future;
          f1.set('from-e1', session: session);
          ctx.eventController.send(const TestEvent('ev1'), session: session);
          return null;
        },
      );
      final step2 = ActionStep(
        'e2',
        onExecuteWithSession: (ctx, data, session) async {
          await c2.future;
          f2.set('from-e2', session: session);
          ctx.eventController.send(const TestEvent('ev2'), session: session);
          return null;
        },
      );

      final m1 = createMachine([TestScenario([step1, s1b])]);
      final m2 = createMachine([TestScenario([step2, s2b])]);

      final events1 = <String>[];
      final events2 = <String>[];
      final sub1 = m1.ctx.eventController.stream.listen((e) {
        if (e is TestEvent) events1.add(e.message);
      });
      final sub2 = m2.ctx.eventController.stream.listen((e) {
        if (e is TestEvent) events2.add(e.message);
      });
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
      });

      final future1 = m1.engine.handle();
      final future2 = m2.engine.handle();

      // Cancel engine 1 only — engine 2 must remain unaffected
      expect(m1.engine.cancel(), isTrue);

      c1.complete();
      c2.complete();
      await Future.wait([future1, future2]);
      await pumpEventQueue();

      expect(f1.value, equals('init1'));
      expect(events1, isEmpty);
      expect(m1.engine.currentStep, equals(step1));

      expect(f2.value, equals('from-e2'));
      expect(events2, equals(['ev2']));
      expect(m2.engine.currentStep, equals(s2b));
    });

    test('fire-and-forget async leak after step finishes cannot write or send events via stale session', () async {
      final leakCompleter = Completer<void>();
      final field = AtomField<String>('ok');
      late Future<void> leakedTask;

      final step = ActionStep(
        'leaky',
        onExecuteWithSession: (ctx, data, session) async {
          leakedTask = leakCompleter.future.then((_) {
            field.set('corrupted', session: session);
            ctx.eventController.send(const TestEvent('leaked-event'), session: session);
          });
          return null;
        },
      );

      final m = createMachine([TestScenario([step, s1b])]);
      final events = <String>[];
      final sub = m.ctx.eventController.stream.listen((e) {
        if (e is TestEvent) events.add(e.message);
      });
      addTearDown(sub.cancel);

      await m.engine.handle();
      expect(m.engine.currentStep, equals(s1b));

      leakCompleter.complete();
      await leakedTask;
      await pumpEventQueue();

      expect(field.value, equals('ok'));
      expect(events, isEmpty);
    });
  });

  group('AtomObserver', () {
    test('receives engine, failedStep, error, stackTrace after isLoading=false and before ctx.onError', () async {
      final order = <String>[];
      final error = StateError('step boom');
      bool? loadingInObserver;
      late AtomEngine<TestContext> engineRef;

      final failingStep = ActionStep(
        'failing',
        onExecute: (_, __) async => throw error,
      );

      final observer = _RecordingAtomObserver(
        onErrorCallback: (engine, step, e, st) {
          order.add('observer');
          loadingInObserver = engine.isLoading;
          expect(engine, same(engineRef));
          expect(step, equals(failingStep));
          expect(e, same(error));
          expect(st, isNotNull);
        },
      );

      final ctx = _CallbackErrorContext(
        [TestScenario([failingStep, s1b])],
        onErrorCallback: (e, st) {
          order.add('context');
          engineRef.goTo(s1b);
        },
      );
      final engine = AtomEngine<TestContext>(ctx, observer: observer);
      engineRef = engine;
      addTearDown(() {
        engine.dispose();
        ctx.dispose();
      });

      await engine.handle();

      expect(loadingInObserver, isFalse);
      expect(order, equals(['observer', 'context']));
      expect(observer.errors.length, equals(1));
      expect(engine.currentStep, equals(s1b));
    });

    test('throwing inside observer.onError is isolated and does not block ctx.onError', () async {
      final error = Exception('business error');
      final failingStep = ActionStep(
        'failing',
        onExecute: (_, __) async => throw error,
      );

      final throwingObserver = _RecordingAtomObserver(
        onErrorCallback: (_, __, ___, ____) => throw StateError('logger crashed'),
      );

      final ctx = TestContext([TestScenario([failingStep, s1b])]);
      final engine = AtomEngine<TestContext>(ctx, observer: throwingObserver);
      addTearDown(() {
        engine.dispose();
        ctx.dispose();
      });

      await expectLater(engine.handle(), completes);
      expect(ctx.errors.length, equals(1));
      expect(ctx.errors.first.$1, same(error));
      expect(engine.isLoading, isFalse);
    });

    test('dispose called inside stepController listener on error skips observer.onError and ctx.onError', () async {
      final failingStep = ActionStep(
        'failing',
        onExecute: (_, __) async => throw Exception('boom'),
      );
      final observer = _RecordingAtomObserver();
      final ctx = TestContext([TestScenario([failingStep, s1b])]);
      final engine = AtomEngine<TestContext>(ctx, observer: observer);
      addTearDown(ctx.dispose);

      var sawLoading = false;
      engine.stepController.addListener(() {
        if (engine.stepController.isLoading) {
          sawLoading = true;
        } else if (sawLoading) {
          engine.dispose();
        }
      });

      await engine.handle();

      expect(observer.errors, isEmpty);
      expect(ctx.errors, isEmpty);
    });

    test('dispose called inside observer.onError skips ctx.onError', () async {
      final failingStep = ActionStep(
        'failing',
        onExecute: (_, __) async => throw Exception('boom'),
      );
      late AtomEngine<TestContext> engineRef;
      final observer = _RecordingAtomObserver(
        onErrorCallback: (_, __, ___, ____) => engineRef.dispose(),
      );
      final ctx = TestContext([TestScenario([failingStep, s1b])]);
      final engine = AtomEngine<TestContext>(ctx, observer: observer);
      engineRef = engine;
      addTearDown(ctx.dispose);

      await engine.handle();

      expect(observer.errors.length, equals(1));
      expect(ctx.errors, isEmpty);
    });

    test('observer.onError is not called for errors arriving after cancel() or dispose()', () async {
      final cancelCompleter = Completer<AtomStep?>();
      final disposeCompleter = Completer<AtomStep?>();
      final step1 = ActionStep('s1', onExecute: (_, __) => cancelCompleter.future);
      final step2 = ActionStep('s2', onExecute: (_, __) => disposeCompleter.future);
      final observer = _RecordingAtomObserver();

      final ctx = TestContext([TestScenario([step1, step2])]);
      final engine = AtomEngine<TestContext>(ctx, observer: observer);
      addTearDown(ctx.dispose);

      // Cancel then late error
      final f1 = engine.handle();
      expect(engine.cancel(), isTrue);
      cancelCompleter.completeError(Exception('late cancel error'));
      await f1;
      expect(observer.errors, isEmpty);

      // Dispose then late error
      engine.goTo(step2);
      final f2 = engine.handle();
      engine.dispose();
      disposeCompleter.completeError(Exception('late dispose error'));
      await f2;
      expect(observer.errors, isEmpty);
    });
  });
}

final class _RecordingAtomObserver extends AtomObserver {
  final List<(AtomEngine, AtomStep, Object, StackTrace)> errors = [];
  final void Function(AtomEngine, AtomStep, Object, StackTrace)? onErrorCallback;

  _RecordingAtomObserver({this.onErrorCallback});

  @override
  void onError(
    AtomEngine engine,
    AtomStep step,
    Object error,
    StackTrace stackTrace,
  ) {
    errors.add((engine, step, error, stackTrace));
    onErrorCallback?.call(engine, step, error, stackTrace);
  }
}

base class _CallbackErrorContext extends TestContext {
  final void Function(Object e, StackTrace? st) onErrorCallback;

  _CallbackErrorContext(super.scenarios, {required this.onErrorCallback});

  @override
  void onError(Object e, [StackTrace? st]) {
    super.onError(e, st);
    onErrorCallback(e, st);
  }
}
