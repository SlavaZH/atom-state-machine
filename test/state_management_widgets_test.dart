import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:atom_state_machine/atom_state_machine.dart';


base class TestStep extends AtomStep<TestContext> {
  final String id;
  final Future<AtomStep?> Function(TestContext ctx, String? data)? onExecute;
  final Future<AtomStep?> Function(
    TestContext ctx,
    String? data,
    AtomSession session,
  )? onExecuteWithSession;

  const TestStep(
      this.id, {
        this.onExecute,
        this.onExecuteWithSession,
        super.exceptFromStack = false,
        super.allowBack = true,
      });

  @override
  Future<AtomStep?> execute({
    required TestContext ctx,
    Object? data,
    required AtomSession session,
  }) {
    final payload = data as String?;
    if (onExecuteWithSession != null) {
      return onExecuteWithSession!(ctx, payload, session);
    }
    if (onExecute != null) {
      return onExecute!(ctx, payload);
    }
    return Future.value(null);
  }

  @override
  String toString() => 'TestStep($id)';
}

final class TestScenario implements AtomScenario<TestContext> {
  @override
  final List<AtomStep<TestContext>> steps;

  const TestScenario(this.steps);
}

final class TestEvent implements AtomEvent {
  final String message;
  const TestEvent(this.message);
}

base class TestContext extends AtomContext {
  bool disposed = false;

  @override
  final List<AtomScenario<TestContext>> scenarios;

  final AtomScenario<TestContext>? _initialScenario;

  TestContext(this.scenarios, {AtomScenario<TestContext>? initialScenario})
      : _initialScenario = initialScenario;

  @override
  AtomScenario get initialScenario => _initialScenario ?? super.initialScenario;

  @override
  void onError(Object e, [StackTrace? st]) {
    eventController.send(TestEvent(e.toString()));
  }

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

base class SecondaryStep extends AtomStep<SecondaryContext> {
  final String id;
  const SecondaryStep(this.id, {super.exceptFromStack = false});
}

final class SecondaryScenario implements AtomScenario<SecondaryContext> {
  @override
  final List<AtomStep<SecondaryContext>> steps;

  const SecondaryScenario(this.steps);
}

base class SecondaryContext extends AtomContext {
  @override
  final List<AtomScenario<SecondaryContext>> scenarios;

  SecondaryContext(this.scenarios);

  @override
  void onError(Object e, [StackTrace? st]) {}
}

class _StatefulChild extends StatefulWidget {
  final String label;
  const _StatefulChild({required this.label});

  @override
  State<_StatefulChild> createState() => _StatefulChildState();
}

class _StatefulChildState extends State<_StatefulChild> {
  int initCount = 0;

  @override
  void initState() {
    super.initState();
    initCount++;
  }

  @override
  Widget build(BuildContext context) => Text('${widget.label}:init=$initCount');
}

class _AutoHandleHost extends StatefulWidget {
  final void Function(BuildContext context) onFirstFrame;
  final Widget child;

  const _AutoHandleHost({required this.onFirstFrame, required this.child});

  @override
  State<_AutoHandleHost> createState() => _AutoHandleHostState();
}

class _AutoHandleHostState extends State<_AutoHandleHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFirstFrame(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

void main() {
  group('AtomScope', () {
    testWidgets('creates context once and provides context and engine down the tree', (tester) async {
      const stepA = TestStep('A');
      const stepB = TestStep('B');
      var createCalls = 0;
      late TestContext createdCtx;
      late TestContext retrievedCtx;
      late AtomEngine<TestContext> retrievedEngine;
      late StateSetter setHostState;
      var counter = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return AtomScope<TestContext>(
                create: (_) {
                  createCalls++;
                  createdCtx = TestContext([const TestScenario([stepA, stepB])]);
                  return createdCtx;
                },
                child: Builder(
                  builder: (ctx) {
                    retrievedCtx = AtomScope.contextOf<TestContext>(ctx);
                    retrievedEngine = AtomScope.engineOf<TestContext>(ctx);
                    return Text('Scoped:$counter');
                  },
                ),
              );
            },
          ),
        ),
      );

      expect(find.text('Scoped:0'), findsOneWidget);
      expect(createCalls, equals(1));
      expect(retrievedCtx, same(createdCtx));
      expect(retrievedEngine.currentStep, equals(stepA));

      // Rebuilding parent does NOT recreate context or engine
      retrievedEngine.goTo(stepB);
      setHostState(() => counter++);
      await tester.pump();

      expect(find.text('Scoped:1'), findsOneWidget);
      expect(createCalls, equals(1));
      expect(retrievedEngine.currentStep, equals(stepB));
    });

    testWidgets('forwards collapseStack and uses AtomContext.initialScenario', (tester) async {
      const stepA = TestStep('A');
      const stepB = TestStep('B');
      const stepC = TestStep('C');
      const scenario1 = TestScenario([stepA, stepB]);
      const scenario2 = TestScenario([stepC]);
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            collapseStack: true,
            create: (_) => TestContext(
              [scenario1, scenario2],
              initialScenario: scenario2,
            ),
            child: Builder(
              builder: (ctx) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(engine.currentStep, equals(stepC));
      engine.goTo(stepA);
      engine.goTo(stepB);
      // collapseStack=true collapses [stepC, stepA, stepB] -> [stepC]
      engine.goTo(stepC);
      expect(engine.isStartPoint, isTrue);
    });

    testWidgets('supports nested AtomScope of different context types', (tester) async {
      const outerStep = TestStep('Outer');
      const innerStep = SecondaryStep('Inner');

      late TestContext outerCtx;
      late AtomEngine<TestContext> outerEngine;
      late SecondaryContext innerCtx;
      late AtomEngine<SecondaryContext> innerEngine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([outerStep])]),
            child: AtomScope<SecondaryContext>(
              create: (_) => SecondaryContext([const SecondaryScenario([innerStep])]),
              child: Builder(
                builder: (ctx) {
                  outerCtx = AtomScope.contextOf<TestContext>(ctx);
                  outerEngine = AtomScope.engineOf<TestContext>(ctx);
                  innerCtx = AtomScope.contextOf<SecondaryContext>(ctx);
                  innerEngine = AtomScope.engineOf<SecondaryContext>(ctx);
                  return const Text('Nested');
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('Nested'), findsOneWidget);
      expect(outerCtx, isA<TestContext>());
      expect(outerEngine.currentStep, equals(outerStep));
      expect(innerCtx, isA<SecondaryContext>());
      expect(innerEngine.currentStep, equals(innerStep));
    });

    testWidgets('throws StateError when scope of requested type is missing', (tester) async {
      Object? contextError;
      Object? engineError;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([TestStep('A')])]),
            child: Builder(
              builder: (ctx) {
                try {
                  AtomScope.contextOf<SecondaryContext>(ctx);
                } catch (e) {
                  contextError = e;
                }
                try {
                  AtomScope.engineOf<SecondaryContext>(ctx);
                } catch (e) {
                  engineError = e;
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(contextError, isA<StateError>());
      expect(engineError, isA<StateError>());
    });

    testWidgets('disposes engine and context on unmount', (tester) async {
      const stepA = TestStep('A');
      late TestContext ctxRef;
      late AtomEngine<TestContext> engineRef;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) {
              ctxRef = TestContext([const TestScenario([stepA])]);
              return ctxRef;
            },
            child: Builder(
              builder: (ctx) {
                engineRef = AtomScope.engineOf<TestContext>(ctx);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));

      expect(ctxRef.disposed, isTrue);
      expect(() => engineRef.stepController.addListener(() {}), throwsFlutterError);
      expect(ctxRef.eventController.isDisposed, isTrue);
    });

    testWidgets('recreates context and engine when Key changes', (tester) async {
      const stepA = TestStep('A');
      const stepB = TestStep('B');
      final createdContexts = <TestContext>[];
      late AtomEngine<TestContext> currentEngine;

      Widget buildTree(String keyValue) => MaterialApp(
        home: AtomScope<TestContext>(
          key: ValueKey(keyValue),
          create: (_) {
            final c = TestContext([const TestScenario([stepA, stepB])]);
            createdContexts.add(c);
            return c;
          },
          child: Builder(
            builder: (ctx) {
              currentEngine = AtomScope.engineOf<TestContext>(ctx);
              return Text('Key:$keyValue');
            },
          ),
        ),
      );

      await tester.pumpWidget(buildTree('first'));
      currentEngine.goTo(stepB);
      expect(currentEngine.currentStep, equals(stepB));

      await tester.pumpWidget(buildTree('second'));
      expect(createdContexts.length, equals(2));
      expect(createdContexts.first.disposed, isTrue);
      expect(createdContexts.last.disposed, isFalse);
      expect(currentEngine.currentStep, equals(stepA));
    });

    testWidgets('onCreated runs once after first frame with created ctx and engine', (tester) async {
      const stepA = TestStep('A');
      TestContext? createdCtx;
      var calls = 0;
      TestContext? cbCtx;
      AtomEngine<TestContext>? cbEngine;
      late AtomEngine<TestContext> scopeEngine;

      Widget buildTree() => MaterialApp(
            home: AtomScope<TestContext>(
              create: (_) => createdCtx = TestContext([const TestScenario([stepA])]),
              onCreated: (ctx, engine) {
                calls++;
                cbCtx = ctx;
                cbEngine = engine;
              },
              child: Builder(
                builder: (c) {
                  scopeEngine = AtomScope.engineOf<TestContext>(c);
                  return const SizedBox.shrink();
                },
              ),
            ),
          );

      await tester.pumpWidget(buildTree());
      expect(calls, equals(1));
      expect(cbCtx, same(createdCtx));
      expect(cbEngine, same(scopeEngine));

      // Rebuild does not call it again.
      await tester.pumpWidget(buildTree());
      await tester.pump();
      expect(calls, equals(1));
    });

    testWidgets('onCreated can start process with engine.handle() without build-phase errors', (tester) async {
      final completer = Completer<AtomStep?>();
      final slowStep = TestStep('A', onExecute: (_, __) => completer.future);
      const stepB = TestStep('B');
      final seen = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([slowStep, stepB])]),
            onCreated: (ctx, engine) => engine.handle(),
            child: StepBuilder<TestContext>(
              builder: (context, step, isLoading) {
                seen.add('${(step as TestStep).id}:$isLoading');
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(seen.last, equals('A:true'));

      completer.complete(null);
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(seen.last, equals('B:false'));
    });

    testWidgets('onCreated fires only after the first frame, not during initState/build', (tester) async {
      const stepA = TestStep('A');
      final order = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) {
              order.add('create');
              return TestContext([const TestScenario([stepA])]);
            },
            onCreated: (_, __) => order.add('onCreated'),
            child: Builder(
              builder: (_) {
                order.add('build');
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(order, equals(['create', 'build', 'onCreated']));
    });

    testWidgets('create may use dependOnInheritedWidget (Theme.of) and is called once', (tester) async {
      const stepA = TestStep('A');
      var createCalls = 0;
      Color? seenColor;
      late TestContext ctxRef;

      Widget buildTree(Color primary) => MaterialApp(
            theme: ThemeData(colorScheme: ColorScheme.light(primary: primary)),
            home: AtomScope<TestContext>(
              create: (c) {
                createCalls++;
                seenColor = Theme.of(c).colorScheme.primary;
                return ctxRef = TestContext([const TestScenario([stepA])]);
              },
              child: const SizedBox.shrink(),
            ),
          );

      await tester.pumpWidget(buildTree(Colors.red));
      expect(tester.takeException(), isNull);
      expect(createCalls, equals(1));
      expect(seenColor, equals(Colors.red));
      final first = ctxRef;

      // Dependency change must not recreate or dispose the context.
      await tester.pumpWidget(buildTree(Colors.blue));
      await tester.pump();
      expect(createCalls, equals(1));
      expect(first.disposed, isFalse);
    });

    testWidgets('create throwing does not break dispose and surfaces the error', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => throw StateError('boom'),
            child: const SizedBox.shrink(),
          ),
        ),
      );
      expect(tester.takeException(), isA<StateError>());

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      expect(tester.takeException(), isNull);
    });

    testWidgets('onCreated is optional and does not affect other behavior', (tester) async {
      const stepA = TestStep('A');
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([stepA])]),
            child: Builder(
              builder: (c) {
                engine = AtomScope.engineOf<TestContext>(c);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(engine.currentStep, equals(stepA));
      expect(tester.takeException(), isNull);
    });

    testWidgets('unmounting during active handle completes safely without errors', (tester) async {
      final completer = Completer<AtomStep?>();
      final slowStep = TestStep('A', onExecute: (_, __) => completer.future);
      const stepB = TestStep('B');
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([slowStep, stepB])]),
            child: Builder(
              builder: (ctx) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final future = engine.handle();
      await tester.pump();

      // Unmount while async step is still running
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));

      completer.completeError(Exception('late error'));
      await expectLater(future, completes);
      expect(tester.takeException(), isNull);
    });
  });

  group('StepBuilder', () {
    testWidgets('renders current step and reflects isLoading during async handle', (tester) async {
      final completer = Completer<AtomStep?>();
      final stepA = TestStep('A', onExecute: (_, __) => completer.future);
      const stepB = TestStep('B');
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([stepA, stepB])]),
            child: StepBuilder<TestContext>(
              builder: (ctx, step, isLoading) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                if (isLoading) return const Text('Loading');
                return Text('Step:${(step as TestStep).id}');
              },
            ),
          ),
        ),
      );

      expect(find.text('Step:A'), findsOneWidget);

      final future = engine.handle();
      await tester.pump();
      expect(find.text('Loading'), findsOneWidget);

      completer.complete(null);
      await future;
      await tester.pump();

      expect(find.text('Step:B'), findsOneWidget);
    });

    testWidgets('clears isLoading when handle throws an error', (tester) async {
      final completer = Completer<AtomStep?>();
      final stepA = TestStep('A', onExecute: (_, __) => completer.future);
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([stepA])]),
            child: StepBuilder<TestContext>(
              builder: (ctx, step, isLoading) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                return Text('${(step as TestStep).id}:$isLoading');
              },
            ),
          ),
        ),
      );

      expect(find.text('A:false'), findsOneWidget);

      final future = engine.handle();
      await tester.pump();
      expect(find.text('A:true'), findsOneWidget);

      completer.completeError(Exception('fail'));
      await future;
      await tester.pump();
      expect(find.text('A:false'), findsOneWidget);
    });

    testWidgets('does not rebuild on redundant goTo(currentStep) or blocked prevStackStep', (tester) async {
      const stepA = TestStep('A');
      var buildCount = 0;
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([stepA])]),
            child: StepBuilder<TestContext>(
              builder: (ctx, step, isLoading) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                buildCount++;
                return Text('${(step as TestStep).id}:$buildCount');
              },
            ),
          ),
        ),
      );

      expect(buildCount, equals(1));

      engine.goTo(stepA);
      engine.prevStackStep();
      await tester.pump();

      expect(buildCount, equals(1));
    });

    testWidgets('rebuilds when resetStack changes isStartPoint', (tester) async {
      const stepA = TestStep('A');
      const stepB = TestStep('B');
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([stepA, stepB])]),
            child: StepBuilder<TestContext>(
              builder: (ctx, step, isLoading) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                return Text('${(step as TestStep).id}:start=${engine.isStartPoint}');
              },
            ),
          ),
        ),
      );

      expect(find.text('A:start=true'), findsOneWidget);

      engine.goTo(stepB);
      await tester.pump();
      expect(find.text('B:start=false'), findsOneWidget);

      engine.resetStack();
      await tester.pump();
      expect(find.text('B:start=true'), findsOneWidget);
    });

    testWidgets('updates UI cleanly when goToAndHandle is cancelled via engine.cancel()', (tester) async {
      final completer = Completer<AtomStep?>();
      const stepA = TestStep('A');
      final stepB = TestStep('B', onExecute: (_, __) => completer.future);
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([stepA, stepB])]),
            child: StepBuilder<TestContext>(
              builder: (ctx, step, isLoading) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                if (isLoading) {
                  return ElevatedButton(
                    onPressed: engine.cancel,
                    child: const Text('Cancel'),
                  );
                }
                return Text('Step:${(step as TestStep).id}');
              },
            ),
          ),
        ),
      );

      expect(find.text('Step:A'), findsOneWidget);

      final future = engine.goToAndHandle(stepB);
      await tester.pump();
      expect(find.text('Cancel'), findsOneWidget);
      expect(engine.canCancel, isTrue);

      await tester.tap(find.text('Cancel'));
      await tester.pump();

      // UI stays on stepB with loading cleared immediately even while the abandoned future is still pending
      expect(find.text('Step:B'), findsOneWidget);
      expect(engine.canCancel, isFalse);

      completer.complete(null);
      await future;
      await tester.pump();
      expect(find.text('Step:B'), findsOneWidget);
    });

    testWidgets('cancelled step using AtomSession does not mutate AtomField or deliver stale events to UI', (tester) async {
      final completer = Completer<void>();
      final label = AtomField<String>('initial');
      final receivedEvents = <String>[];

      const stepA = TestStep('A');
      final stepB = TestStep(
        'B',
        onExecuteWithSession: (ctx, data, session) async {
          await completer.future;
          label.set('stale', session: session);
          ctx.eventController.send(const TestEvent('stale-toast'), session: session);
          return null;
        },
      );
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([stepA, stepB])]),
            child: AtomConsumer<TestContext>(
              eventListener: (_, event) {
                if (event is TestEvent) receivedEvents.add(event.message);
              },
              builder: (ctx, step, isLoading) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                if (isLoading) {
                  return ElevatedButton(
                    onPressed: engine.cancel,
                    child: const Text('Cancel'),
                  );
                }
                return Text('Step:${(step as TestStep).id}:${label.value}');
              },
            ),
          ),
        ),
      );

      expect(find.text('Step:A:initial'), findsOneWidget);

      final future = engine.goToAndHandle(stepB);
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(find.text('Step:B:initial'), findsOneWidget);

      completer.complete();
      await future;
      await tester.pump();

      expect(label.value, equals('initial'));
      expect(receivedEvents, isEmpty);
      expect(find.text('Step:B:initial'), findsOneWidget);
    });
  });

  group('StepListener', () {
    testWidgets('fires initial step post-frame and reports isLoading transitions on success and error', (tester) async {
      var shouldFail = true;
      late Completer<AtomStep?> completer;
      final stepA = TestStep('A', onExecute: (_, __) => completer.future);
      const stepB = TestStep('B');
      final received = <(AtomStep, bool)>[];
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([stepA, stepB])]),
            child: StepListener<TestContext>(
              listener: (ctx, step, isLoading) {
                received.add((step, isLoading));
              },
              child: Builder(
                builder: (ctx) {
                  engine = AtomScope.engineOf<TestContext>(ctx);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      // Post-frame callback fires initial state
      await tester.pump();
      expect(received, equals([(stepA, false)]));

      // Failed handle: notifies loading=true (e.g. disable scanner), then loading=false (restore scanner)
      completer = Completer<AtomStep?>();
      final errFuture = engine.handle();
      await tester.pump();
      expect(received, equals([(stepA, false), (stepA, true)]));

      if (shouldFail) {
        completer.completeError(Exception('err'));
        shouldFail = false;
      }
      await errFuture;
      await tester.pump();
      expect(received, equals([(stepA, false), (stepA, true), (stepA, false)]));

      // Successful handle: loading=true -> (stepB, false)
      completer = Completer<AtomStep?>();
      final okFuture = engine.handle();
      await tester.pump();
      expect(received.last, equals((stepA, true)));

      completer.complete(null);
      await okFuture;
      await tester.pump();
      expect(
        received,
        equals([
          (stepA, false),
          (stepA, true),
          (stepA, false),
          (stepA, true),
          (stepB, false),
        ]),
      );
    });

    testWidgets('does not double-fire on initial frame when parent post-frame triggers handle first', (tester) async {
      final completer = Completer<AtomStep?>();
      final stepA = TestStep('A', onExecute: (_, __) => completer.future);
      const stepB = TestStep('B');
      final received = <(AtomStep, bool)>[];

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([stepA, stepB])]),
            child: _AutoHandleHost(
              onFirstFrame: (ctx) {
                AtomScope.engineOf<TestContext>(ctx).handle();
              },
              child: StepListener<TestContext>(
                listener: (_, step, isLoading) => received.add((step, isLoading)),
                child: const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );

      await tester.pump();

      // Parent's post-frame fired handle() -> (stepA, true) once; StepListener's post-frame must NOT duplicate it!
      expect(received, equals([(stepA, true)]));

      completer.complete(null);
      await tester.pump();
      expect(received, equals([(stepA, true), (stepB, false)]));
    });

    testWidgets('supports navigation inside initial post-frame listener without build error', (tester) async {
      const stepA = TestStep('A');

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([stepA])]),
            child: StepListener<TestContext>(
              listener: (ctx, step, isLoading) {
                Navigator.of(ctx).push(
                  MaterialPageRoute<void>(builder: (_) => const Text('Navigated')),
                );
              },
              child: const Text('Home'),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Navigated'), findsOneWidget);
    });

    testWidgets('handles null listener cleanly', (tester) async {
      const stepA = TestStep('A');

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([stepA])]),
            child: const StepListener<TestContext>(
              listener: null,
              child: Text('NullStepListener'),
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.text('NullStepListener'), findsOneWidget);
    });

    testWidgets('unsubscribes cleanly on dispose', (tester) async {
      const stepA = TestStep('A');
      const stepB = TestStep('B');
      final receivedSteps = <(AtomStep, bool)>[];
      var showListener = true;
      late StateSetter setHostState;
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([stepA, stepB])]),
            child: StatefulBuilder(
              builder: (ctx, setState) {
                setHostState = setState;
                engine = AtomScope.engineOf<TestContext>(ctx);
                if (!showListener) return const Text('NoListener');
                return StepListener<TestContext>(
                  listener: (_, step, isLoading) => receivedSteps.add((step, isLoading)),
                  child: const Text('WithListener'),
                );
              },
            ),
          ),
        ),
      );

      await tester.pump();
      expect(receivedSteps, equals([(stepA, false)]));

      setHostState(() => showListener = false);
      await tester.pump();

      engine.goTo(stepB);
      await tester.pump();
      expect(receivedSteps, equals([(stepA, false)]));
    });
  });

  group('EventListener', () {
    testWidgets('receives events and does not replay previous events to new listeners', (tester) async {
      const stepA = TestStep('A');
      late TestContext machineCtx;
      final firstEvents = <String>[];
      final secondEvents = <String>[];
      var mountSecond = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) {
              machineCtx = TestContext([const TestScenario([stepA])]);
              return machineCtx;
            },
            child: StatefulBuilder(
              builder: (ctx, setState) {
                setHostState = setState;
                return Column(
                  children: [
                    EventListener<TestContext>(
                      listener: (_, e) => firstEvents.add((e as TestEvent).message),
                      child: const SizedBox.shrink(),
                    ),
                    if (mountSecond)
                      EventListener<TestContext>(
                        listener: (_, e) => secondEvents.add((e as TestEvent).message),
                        child: const SizedBox.shrink(),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );

      machineCtx.eventController.send(const TestEvent('first'));
      await tester.pump();
      expect(firstEvents, equals(['first']));

      setHostState(() => mountSecond = true);
      await tester.pump();
      expect(secondEvents, isEmpty);

      machineCtx.eventController.send(const TestEvent('second'));
      await tester.pump();
      expect(firstEvents, equals(['first', 'second']));
      expect(secondEvents, equals(['second']));
    });

    testWidgets('re-entrant send inside one EventListener delivers FIFO to all EventListeners', (tester) async {
      const stepA = TestStep('A');
      late TestContext machineCtx;
      final firstEvents = <String>[];
      final secondEvents = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) {
              machineCtx = TestContext([const TestScenario([stepA])]);
              return machineCtx;
            },
            child: Column(
              children: [
                EventListener<TestContext>(
                  listener: (_, e) {
                    final msg = (e as TestEvent).message;
                    firstEvents.add(msg);
                    if (msg == 'A') {
                      machineCtx.eventController.send(const TestEvent('B'));
                    }
                  },
                  child: const SizedBox.shrink(),
                ),
                EventListener<TestContext>(
                  listener: (_, e) => secondEvents.add((e as TestEvent).message),
                  child: const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      );

      machineCtx.eventController.send(const TestEvent('A'));
      await tester.pump();

      expect(firstEvents, equals(['A', 'B']));
      expect(secondEvents, equals(['A', 'B']));
    });

    testWidgets('handles null listener cleanly', (tester) async {
      const stepA = TestStep('A');
      late TestContext machineCtx;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) {
              machineCtx = TestContext([const TestScenario([stepA])]);
              return machineCtx;
            },
            child: const EventListener<TestContext>(
              listener: null,
              child: Text('NullEventListener'),
            ),
          ),
        ),
      );

      machineCtx.eventController.send(const TestEvent('ignored'));
      await tester.pump();
      expect(find.text('NullEventListener'), findsOneWidget);
    });

    testWidgets('unsubscribes cleanly on dispose', (tester) async {
      const stepA = TestStep('A');
      late TestContext machineCtx;
      final receivedEvents = <String>[];
      var showListener = true;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) {
              machineCtx = TestContext([const TestScenario([stepA])]);
              return machineCtx;
            },
            child: StatefulBuilder(
              builder: (ctx, setState) {
                setHostState = setState;
                if (!showListener) return const Text('NoEventListener');
                return EventListener<TestContext>(
                  listener: (_, event) => receivedEvents.add((event as TestEvent).message),
                  child: const Text('WithEventListener'),
                );
              },
            ),
          ),
        ),
      );

      machineCtx.eventController.send(const TestEvent('before'));
      await tester.pump();
      expect(receivedEvents, equals(['before']));

      // Unmount EventListener
      setHostState(() => showListener = false);
      await tester.pump();

      machineCtx.eventController.send(const TestEvent('after'));
      await tester.pump();
      expect(receivedEvents, equals(['before']));
    });

    testWidgets('EventListener receives event from execute after transition with isLoading=false and can navigate', (tester) async {
      const stepB = TestStep('B');
      const stepC = TestStep('C');
      final stepA = TestStep(
        'A',
        onExecuteWithSession: (ctx, data, session) async {
          ctx.eventController.send(const TestEvent('jump-c'), session: session);
          return stepB;
        },
      );
      late AtomEngine<TestContext> engine;
      bool? loadingWhenReceived;
      AtomStep? stepWhenReceived;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([stepA, stepB, stepC])]),
            child: AtomConsumer<TestContext>(
              eventListener: (ctx, event) {
                if (event is TestEvent && event.message == 'jump-c') {
                  final e = AtomScope.engineOf<TestContext>(ctx);
                  loadingWhenReceived = e.isLoading;
                  stepWhenReceived = e.currentStep;
                  e.goTo(stepC);
                }
              },
              builder: (ctx, step, isLoading) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                return Text('UI:${(step as TestStep).id}:$isLoading');
              },
            ),
          ),
        ),
      );

      expect(find.text('UI:A:false'), findsOneWidget);

      await engine.handle();
      await tester.pump();

      expect(loadingWhenReceived, isFalse);
      expect(stepWhenReceived, equals(stepB));
      expect(find.text('UI:C:false'), findsOneWidget);
    });
  });

  group('AtomConsumer', () {
    testWidgets('coordinates eventListener, stepListener, and builder across error and transitions', (tester) async {
      final completer = Completer<AtomStep?>();
      final stepA = TestStep('A', onExecute: (_, __) => completer.future);
      const stepB = TestStep('B');

      final events = <AtomEvent>[];
      final listenerCalls = <(AtomStep, bool)>[];
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([TestScenario([stepA, stepB])]),
            child: AtomConsumer<TestContext>(
              eventListener: (_, event) => events.add(event),
              stepListener: (_, step, isLoading) => listenerCalls.add((step, isLoading)),
              builder: (ctx, step, isLoading) {
                engine = AtomScope.engineOf<TestContext>(ctx);
                return Text(isLoading ? 'Loading' : 'UI:${(step as TestStep).id}');
              },
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.text('UI:A'), findsOneWidget);
      expect(listenerCalls, equals([(stepA, false)]));

      // Error flow triggers loading=true -> onError -> eventListener -> loading=false
      final errFuture = engine.handle();
      await tester.pump();
      expect(find.text('Loading'), findsOneWidget);
      expect(listenerCalls, equals([(stepA, false), (stepA, true)]));

      completer.completeError(Exception('network'));
      await errFuture;
      await tester.pump();

      expect(find.text('UI:A'), findsOneWidget);
      expect(events.length, equals(1));
      expect((events.first as TestEvent).message, contains('network'));
      expect(listenerCalls, equals([(stepA, false), (stepA, true), (stepA, false)]));

      // Direct transition updates builder and stepListener
      engine.goTo(stepB);
      await tester.pump();
      expect(find.text('UI:B'), findsOneWidget);
      expect(
        listenerCalls,
        equals([
          (stepA, false),
          (stepA, true),
          (stepA, false),
          (stepB, false),
        ]),
      );
    });

    testWidgets('works with builder only when listeners are omitted', (tester) async {
      const stepA = TestStep('A');

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([stepA])]),
            child: AtomConsumer<TestContext>(
              builder: (_, step, isLoading) => Text('OnlyBuilder:${(step as TestStep).id}:$isLoading'),
            ),
          ),
        ),
      );

      expect(find.text('OnlyBuilder:A:false'), findsOneWidget);
    });

    testWidgets('preserves child widget State when listeners toggle between null and non-null', (tester) async {
      const stepA = TestStep('A');
      var attachListeners = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomScope<TestContext>(
            create: (_) => TestContext([const TestScenario([stepA])]),
            child: StatefulBuilder(
              builder: (ctx, setState) {
                setHostState = setState;
                return AtomConsumer<TestContext>(
                  eventListener: attachListeners ? (_, __) {} : null,
                  stepListener: attachListeners ? (_, __, ___) {} : null,
                  builder: (_, step, __) => _StatefulChild(label: (step as TestStep).id),
                );
              },
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.text('A:init=1'), findsOneWidget);

      // Toggle listeners from null -> non-null: child State must NOT be recreated!
      setHostState(() => attachListeners = true);
      await tester.pump();
      expect(find.text('A:init=1'), findsOneWidget);

      // Toggle back to null: child State must STILL be preserved!
      setHostState(() => attachListeners = false);
      await tester.pump();
      expect(find.text('A:init=1'), findsOneWidget);
    });
  });

  group('AtomObserverScope', () {
    testWidgets('AtomScope automatically picks up AtomObserver from AtomObserverScope', (tester) async {
      final globalObserver = _TestAtomObserver();
      final err = Exception('scoped error');
      final stepA = TestStep('A', onExecute: (_, __) async => throw err);
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomObserverScope(
            observer: globalObserver,
            child: AtomScope<TestContext>(
              create: (_) => TestContext([TestScenario([stepA])]),
              child: Builder(
                builder: (ctx) {
                  engine = AtomScope.engineOf<TestContext>(ctx);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      await engine.handle();
      expect(globalObserver.errors.length, equals(1));
      expect(globalObserver.errors.first.$1, same(engine));
      expect(globalObserver.errors.first.$2, equals(stepA));
      expect(globalObserver.errors.first.$3, same(err));
    });

    testWidgets('local AtomScope(observer: ...) overrides AtomObserverScope', (tester) async {
      final globalObserver = _TestAtomObserver();
      final localObserver = _TestAtomObserver();
      final err = Exception('local error');
      final stepA = TestStep('A', onExecute: (_, __) async => throw err);
      late AtomEngine<TestContext> engine;

      await tester.pumpWidget(
        MaterialApp(
          home: AtomObserverScope(
            observer: globalObserver,
            child: AtomScope<TestContext>(
              observer: localObserver,
              create: (_) => TestContext([TestScenario([stepA])]),
              child: Builder(
                builder: (ctx) {
                  engine = AtomScope.engineOf<TestContext>(ctx);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      await engine.handle();
      expect(globalObserver.errors, isEmpty);
      expect(localObserver.errors.length, equals(1));
      expect(localObserver.errors.first.$3, same(err));
    });

    testWidgets('AtomObserverScope.maybeOf returns null when absent', (tester) async {
      AtomObserver? found;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              found = AtomObserverScope.maybeOf(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(found, isNull);
    });
  });
}

final class _TestAtomObserver extends AtomObserver {
  final List<(AtomEngine, AtomStep, Object, StackTrace)> errors = [];

  @override
  void onError(
    AtomEngine engine,
    AtomStep step,
    Object error,
    StackTrace stackTrace,
  ) {
    errors.add((engine, step, error, stackTrace));
  }
}
