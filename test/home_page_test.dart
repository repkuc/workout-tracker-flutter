import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_diary/models/workout_models.dart';
import 'package:workout_diary/pages/home_page.dart';
import 'package:workout_diary/pages/main_page.dart';
import 'package:workout_diary/pages/workout_editor_page.dart';
import 'package:workout_diary/services/workout_service.dart';
import 'package:workout_diary/theme/app_colors.dart';

import 'helpers/test_app.dart';
import 'helpers/test_data.dart';

// Главная внутри настоящей MainPage: место занимают строка состояния (24 dp),
// нижняя навигация и, если тренировка идёт, баннер.

const _statusBar = 24.0;

// Месяц → число строк календаря
final _months = {
  DateTime(2027, 2): 4,
  DateTime(2026, 12): 5,
  DateTime(2026, 11): 6,
};

Workout _draft({bool started = true, bool paused = false}) {
  final now = DateTime.now();
  return Workout(
    id: 'draft',
    date: '2026-01-15',
    name: 'Идёт',
    startedAt: started
        ? now.subtract(const Duration(minutes: 10)).toIso8601String()
        : null,
    pausedAt: paused
        ? now.subtract(const Duration(minutes: 5)).toIso8601String()
        : null,
  );
}

void main() {
  final service = WorkoutService();

  setUpAll(initTestApp);
  setUp(() {
    HomePage.initialMonth = DateTime(2026, 11);
    mockPlugins();
  });
  tearDown(() => HomePage.initialMonth = null);

  // Таймер баннера не даёт settle — просто несколько кадров
  Future<void> frames(WidgetTester tester, [void Function()? check]) async {
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      check?.call();
    }
  }

  // Завершённая тренировка — в последний день показанного месяца
  Future<void> pumpHome(
    WidgetTester tester, {
    Workout? draft,
    Size size = const Size(360, 800),
    double textScale = 1,
  }) async {
    final month = HomePage.initialMonth!;
    final last = DateTime(month.year, month.month + 1, 0);
    await tester.runAsync(() => setUpStorage(
          workouts: [
            makeDayWorkout(date: last.toIso8601String().substring(0, 10)),
            if (draft != null) draft,
          ],
          currentId: draft?.id,
        ));
    await pumpTestApp(tester, const MainPage(),
        size: size, textScale: textScale, statusBar: _statusBar);
    await frames(tester);
  }

  Finder inHome(Finder finder) =>
      find.descendant(of: find.byType(HomePage), matching: finder);

  Finder dayCell(int day) => find
      .ancestor(
          of: inHome(find.text('$day')), matching: find.byType(GestureDetector))
      .first;

  double scrollExtent(WidgetTester tester) => tester
      .state<ScrollableState>(inHome(find.byType(Scrollable)).first)
      .position
      .maxScrollExtent;

  // Обычная высота строки: ширина ячейки / 1.1
  double naturalHeight(Size size) => (size.width - 32 - 24) / 7 / 1.1;

  // Последний день месяца целиком в карточке календаря
  void expectWholeMonth(WidgetTester tester, DateTime month) {
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    final cell = tester.getRect(dayCell(lastDay));
    final card = tester.getRect(find
        .ancestor(
          of: dayCell(lastDay),
          matching: find.byWidgetPredicate((w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == AppColors.surface),
        )
        .first);
    expect(cell.bottom, lessThanOrEqualTo(card.bottom - 12 + 0.01));
    expect(cell.height, greaterThanOrEqualTo(24));
    // Число и точка целиком внутри ячейки
    final number = tester.getRect(inHome(find.text('$lastDay')));
    expect(number.top, greaterThanOrEqualTo(cell.top));
    expect(number.bottom, lessThanOrEqualTo(cell.bottom));
  }

  for (final textScale in [1.0, 1.3]) {
    for (final size in const [Size(360, 640), Size(360, 800), Size(411, 915)]) {
      for (final running in [false, true]) {
        for (final MapEntry(key: month, value: rows) in _months.entries) {
          testWidgets(
              'календарь: $rows строк, ${size.width.toInt()}x'
              '${size.height.toInt()}, шрифт $textScale, '
              '${running ? 'тренировка идёт' : 'без тренировки'}',
              (tester) async {
            HomePage.initialMonth = month;
            await pumpHome(tester,
                draft: running ? _draft() : null,
                size: size,
                textScale: textScale);
            expect(tester.takeException(), isNull); // ничего не вылезло
            expectWholeMonth(tester, month);

            final height = tester.getSize(dayCell(15)).height;
            if (size.height >= 800) {
              // Места хватает: обычная высота, страница не прокручивается
              expect(height, moreOrLessEquals(naturalHeight(size)));
              expect(scrollExtent(tester), 0);
            } else {
              // Низкий экран: строки ниже, но не выше обычных
              expect(height, lessThan(naturalHeight(size)));
            }
          });
        }
      }
    }
  }

  testWidgets('очень низкий экран: страница прокручивается до конца',
      (tester) async {
    await pumpHome(tester, size: const Size(360, 480));
    expect(tester.takeException(), isNull);
    expectWholeMonth(tester, DateTime(2026, 11));
    expect(scrollExtent(tester), greaterThan(0));

    await tester.drag(inHome(find.byType(Scrollable)).first,
        const Offset(0, -1000));
    await frames(tester);
    final label = tester.getRect(
        find.text('home.start_workout'.tr().toUpperCase()));
    expect(label.bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(NavigationBar)).top));
  });

  testWidgets('стрелки месяца и нажатие на день с тренировкой', (tester) async {
    await pumpHome(tester);
    await tester.tap(inHome(find.byIcon(Icons.chevron_right)));
    await tester.pump();
    expect(find.text('Декабрь 2026'), findsOneWidget);
    expectWholeMonth(tester, DateTime(2026, 12));
    await tester.tap(inHome(find.byIcon(Icons.chevron_left)));
    await tester.pump();
    expect(find.text('Ноябрь 2026'), findsOneWidget);

    await tester.tap(dayCell(29)); // без тренировки — ничего
    await frames(tester);
    expect(find.text('workout.repeat_workout'.tr()), findsNothing);
    await tester.tap(dayCell(30));
    await frames(tester);
    expect(find.text('workout.repeat_workout'.tr()), findsOneWidget);
  });

  group('кнопка или баннер — всегда что-то одно:', () {
    // Что сейчас на экране: start / continue / banner
    List<String> shown() => [
          if (find
              .text('home.start_workout'.tr().toUpperCase())
              .evaluate()
              .isNotEmpty)
            'start',
          if (find
              .text('workout.continue_workout'.tr().toUpperCase())
              .evaluate()
              .isNotEmpty)
            'continue',
          if (find.text('workout.open'.tr()).evaluate().isNotEmpty) 'banner',
        ];
    void onlyOne() => expect(shown(), hasLength(1));

    for (final (name, draft, expected) in [
      ('нет черновика', null, 'start'),
      ('не начата', _draft(started: false), 'continue'),
      ('идёт', _draft(), 'banner'),
      ('на паузе', _draft(paused: true), 'banner'),
    ]) {
      testWidgets(name, (tester) async {
        await pumpHome(tester, draft: draft);
        expect(shown(), [expected]);
      });
    }

    testWidgets('меняется сразу: начали, пауза, завершили, удалили',
        (tester) async {
      await pumpHome(tester, draft: _draft(started: false));
      await service.startWorkoutTimer('draft');
      await frames(tester, onlyOne);
      expect(shown(), ['banner']);
      await service.pauseWorkout('draft');
      await frames(tester, onlyOne);
      expect(shown(), ['banner']);
      await service.finishWorkout('draft');
      await frames(tester, onlyOne);
      expect(shown(), ['start']);

      await pumpHome(tester, draft: _draft());
      await service.deleteWorkout('draft');
      await frames(tester, onlyOne);
      expect(shown(), ['start']);
    });

    testWidgets('после редактора: тренировку начали', (tester) async {
      await pumpHome(tester, draft: _draft(started: false));
      await tester
          .tap(find.text('workout.continue_workout'.tr().toUpperCase()));
      await frames(tester);
      expect(find.byType(WorkoutEditorPage), findsOneWidget);
      await service.startWorkoutTimer('draft');
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await frames(tester, onlyOne);
      expect(shown(), ['banner']);
    });

    testWidgets('после редактора: создали и не начали', (tester) async {
      await pumpHome(tester);
      await tester.tap(find.text('home.start_workout'.tr().toUpperCase()));
      await frames(tester);
      await tester.tap(find.text('workout.create'.tr()));
      await frames(tester);
      expect(find.byType(WorkoutEditorPage), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await frames(tester, onlyOne);
      expect(shown(), ['continue']);
    });

    testWidgets('завершили, открыв редактор с другой вкладки', (tester) async {
      await pumpHome(tester, draft: _draft());
      await tester.tap(find.byIcon(Icons.history_outlined));
      await frames(tester);
      await tester.tap(find.text('workout.open'.tr()));
      await frames(tester);
      expect(find.byType(WorkoutEditorPage), findsOneWidget);
      await service.finishWorkout('draft');
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await frames(tester);
      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pump(); // самый первый кадр Главной
      onlyOne();
      await frames(tester, onlyOne);
      expect(shown(), ['start']);
    });
  });
}
