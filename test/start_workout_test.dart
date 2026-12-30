import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_diary/models/workout_models.dart';
import 'package:workout_diary/pages/workout_editor_page.dart';
import 'package:workout_diary/services/workout_service.dart';
import 'package:workout_diary/widgets/active_workout_banner.dart';
import 'package:workout_diary/widgets/start_workout.dart';

import 'helpers/test_data.dart';

// Переводы читаем с диска синхронно: загрузка ассетов в testWidgets зависает
class _FileLoader extends AssetLoader {
  const _FileLoader();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      json.decode(File('$path/${locale.languageCode}.json').readAsStringSync());
}

const _texts = {
  'ru': [
    'У вас уже идёт тренировка',
    'Отмечено подходов: 2',
    'Если начать новую, текущая будет удалена.',
    'Продолжить текущую',
    'Удалить и начать новую',
  ],
  'lv': [
    'Jums jau ir iesākts treniņš',
    'Atzīmēti piegājieni: 2',
    'Ja sāksiet jaunu, pašreizējais treniņš tiks dzēsts.',
    'Turpināt pašreizējo',
    'Dzēst un sākt jaunu',
  ],
  'en': [
    'You already have a workout in progress',
    'Sets marked: 2',
    'If you start a new one, the current one will be deleted.',
    'Continue current',
    'Delete and start new',
  ],
};

// Идущая тренировка: 2 из 3 подходов отмечены, на паузе (прошло 25:00)
Workout _draft() {
  final now = DateTime.now();
  return Workout(
    id: 'draft',
    date: '2026-01-15',
    name: 'Грудь и спина с очень длинным названием тренировки на две строки',
    startedAt: now.subtract(const Duration(minutes: 60)).toIso8601String(),
    pausedAt: now.subtract(const Duration(minutes: 30)).toIso8601String(),
    totalPausedSeconds: 300,
    exercises: [
      makeExercise('e1', 'chest_1', [
        makeSet('s1', 8, 80),
        makeSet('s2', 8, 80),
        makeSet('s3', 8, 80, done: false),
      ]),
    ],
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    EasyLocalization.logger.enableBuildModes = []; // без отладочного вывода
    await EasyLocalization.ensureInitialized();
    // Настоящий Roboto — ширина текста как на телефоне
    final fonts = Directory(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts');
    final loader = FontLoader('Roboto');
    for (final name in ['Roboto-Regular.ttf', 'Roboto-Bold.ttf']) {
      final file = File('${fonts.path}/$name');
      loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await loader.load();
  });

  setUp(() {
    // Звук таймера отдыха: в тестах плагина нет — на всё отвечаем «ок»
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.allMessagesHandler = (channel, handler, message) =>
        channel.startsWith('xyz.luan/audioplayers')
            ? Future.value(
                const StandardMethodCodec().encodeSuccessEnvelope(null))
            : handler?.call(message);
    addTearDown(() => messenger.allMessagesHandler = null);
  });

  // Приложение шириной 320 dp; child получает context внутри навигатора
  Future<void> pumpApp(WidgetTester tester, String lang, Widget child) async {
    tester.view.physicalSize = const Size(320, 640) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ru'), Locale('lv'), Locale('en')],
      path: 'assets/translations',
      assetLoader: const _FileLoader(),
      startLocale: Locale(lang),
      fallbackLocale: const Locale('en'),
      saveLocale: false,
      child: Builder(
        builder: (context) => MaterialApp(
          theme: ThemeData.dark(),
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          home: Scaffold(body: child),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  // Нажать на стартовую кнопку; onTap — то, что проверяем
  Future<void> pumpAndTap(WidgetTester tester, String lang,
      Future<void> Function(BuildContext) onTap) async {
    await pumpApp(
        tester,
        lang,
        Builder(
          builder: (context) => TextButton(
              onPressed: () => onTap(context), child: const Text('go')),
        ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  // Дать экрану открыться и дочитать данные (таймер редактора не даёт settle)
  Future<void> pumpPage(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  for (final lang in _texts.keys) {
    testWidgets('диалог о текущей тренировке, 320 dp, $lang', (tester) async {
      final results = <DraftChoice?>[];
      await pumpAndTap(tester, lang, (context) async {
        results.add(await showWorkoutInProgressDialog(context, _draft()));
      });

      expect(tester.takeException(), isNull); // ничего не вылезло
      expect(find.text('15.01.2026'), findsOneWidget);
      for (final text in _texts[lang]!) {
        expect(find.text(text), findsOneWidget);
      }
      // Подписи кнопок — в одну строку и целиком на экране
      for (final text in _texts[lang]!.skip(3)) {
        final button = tester.getRect(find.ancestor(
            of: find.text(text), matching: find.byType(ElevatedButton)));
        // У стиля кнопки нет семейства шрифта, и тест рисует её квадратным
        // шрифтом (вдвое шире) — ширину подписи меряем настоящим Roboto
        final label = TextPainter(
          text: TextSpan(
              text: text,
              style: const TextStyle(fontFamily: 'Roboto', fontSize: 13)),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        expect(label.width, inInclusiveRange(60, button.width - 32));
        expect(button.left, greaterThanOrEqualTo(16));
        expect(button.right, lessThanOrEqualTo(304));
      }

      await tester.tap(find.text(_texts[lang]![3]));
      await tester.pumpAndSettle();
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_texts[lang]![4]));
      await tester.pumpAndSettle();
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5)); // мимо диалога
      await tester.pumpAndSettle();
      expect(
          results, [DraftChoice.continueCurrent, DraftChoice.replace, null]);
    });
  }

  group('startWorkout при текущем черновике', () {
    final service = WorkoutService();
    var built = 0;
    var confirms = 0;

    Future<Workout?> build() async {
      built++;
      return service.buildNewWorkout(name: 'Новая');
    }

    Future<bool> confirm() async {
      confirms++;
      return true;
    }

    Future<void> storage(WidgetTester tester) async {
      built = confirms = 0;
      await tester.runAsync(() => setUpStorage(
          workouts: [makeDayWorkout(), _draft()], currentId: 'draft'));
    }

    String openedId(WidgetTester tester) => tester
        .widget<WorkoutEditorPage>(find.byType(WorkoutEditorPage))
        .workoutId;

    testWidgets('мимо диалога — ничего не меняется', (tester) async {
      await storage(tester);
      final raw = await rawString(workoutsKey);
      await pumpAndTap(tester, 'ru',
          (c) => startWorkout(c, build: build, confirm: confirm));
      await tester.tapAt(const Offset(5, 5));
      await pumpPage(tester);
      expect(find.byType(WorkoutEditorPage), findsNothing);
      expect(await rawString(workoutsKey), raw);
      expect([built, confirms], [0, 0]); // второго диалога подряд нет
    });

    testWidgets('«Продолжить» открывает черновик, ничего не создаёт',
        (tester) async {
      await storage(tester);
      final raw = await rawString(workoutsKey);
      await pumpAndTap(tester, 'ru', (c) => startWorkout(c, build: build));
      await tester.tap(find.text('Продолжить текущую'));
      await pumpPage(tester);
      expect(openedId(tester), 'draft');
      expect(built, 0);
      expect(await rawString(workoutsKey), raw);
    });

    testWidgets('«Удалить и начать» меняет черновик на новый', (tester) async {
      await storage(tester);
      await pumpAndTap(tester, 'ru',
          (c) => startWorkout(c, build: build, confirm: confirm));
      await tester.tap(find.text('Удалить и начать новую'));
      await pumpPage(tester);
      final all = await service.loadAllWorkouts();
      expect(all.length, 2);
      expect(all.first.id, 'w1');
      expect(all.last.name, 'Новая');
      expect(openedId(tester), all.last.id);
      expect(confirms, 0);
    });

    testWidgets('новую собрать не удалось — ошибка, черновик на месте',
        (tester) async {
      await storage(tester);
      final raw = await rawString(workoutsKey);
      await pumpAndTap(tester, 'ru',
          (c) => startWorkout(c, build: () async => throw Exception('x')));
      await tester.tap(find.text('Удалить и начать новую'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Ошибка'), findsOneWidget);
      expect(find.byType(WorkoutEditorPage), findsNothing);
      expect(await rawString(workoutsKey), raw);
      expect(await rawString(currentIdKey), 'draft');
      await tester.pumpAndSettle();
    });

    testWidgets('«Повторить» самого черновика просто открывает его',
        (tester) async {
      await storage(tester);
      await pumpApp(
          tester,
          'ru',
          Builder(
            builder: (c) => TextButton(
                onPressed: () => repeatWorkout(c, 'draft', confirm: confirm),
                child: const Text('go')),
          ));
      await tester.tap(find.text('go'));
      await pumpPage(tester);
      expect(openedId(tester), 'draft');
      expect(confirms, 0);
      expect((await service.loadAllWorkouts()).length, 2);
    });

    testWidgets('пауза: редактор и баннер показывают одно стоящее время',
        (tester) async {
      await storage(tester);
      await pumpApp(tester, 'ru', const WorkoutEditorPage(workoutId: 'draft'));
      await pumpPage(tester);
      expect(find.text('25:00'), findsOneWidget);
      expect(find.text('workout.paused'.tr()), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('25:00'), findsOneWidget);

      await pumpApp(tester, 'ru', const ActiveWorkoutBanner());
      await pumpPage(tester);
      expect(find.byType(WorkoutEditorPage), findsNothing);
      expect(find.text('25:00'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('25:00'), findsOneWidget);
    });
  });
}
