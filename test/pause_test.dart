import 'package:flutter_test/flutter_test.dart';
import 'package:workout_diary/models/workout_models.dart';
import 'package:workout_diary/services/workout_service.dart';

import 'helpers/test_data.dart';

void main() {
  final service = WorkoutService();
  String ago(Duration d) =>
      DateTime.now().subtract(d).toIso8601String();

  Workout running({String? startedAt, String? pausedAt, int paused = 0}) =>
      Workout(
        id: 'd',
        date: '2026-01-15',
        startedAt: startedAt,
        pausedAt: pausedAt,
        totalPausedSeconds: paused,
      );

  group('Workout.elapsedSeconds', () {
    final now = DateTime(2026, 1, 15, 12);

    test('идёт: минус прошлые паузы', () {
      final w = running(startedAt: '2026-01-15T11:00:00.000', paused: 600);
      expect(w.elapsedSeconds(now: now), 3000);
    });

    test('на паузе стоит на её начале — и после чтения из хранилища', () {
      final w = running(
          startedAt: '2026-01-15T11:00:00.000',
          pausedAt: '2026-01-15T11:30:00.000',
          paused: 300);
      final reloaded = Workout.fromJson(w.toJson());
      for (final later in [Duration.zero, const Duration(hours: 5)]) {
        expect(w.elapsedSeconds(now: now.add(later)), 1500);
        expect(reloaded.elapsedSeconds(now: now.add(later)), 1500);
      }
    });

    test('не начата — 0, отрицательное время — 0', () {
      expect(running().elapsedSeconds(now: now), 0);
      expect(
          running(startedAt: '2026-01-15T11:59:00.000', paused: 600)
              .elapsedSeconds(now: now),
          0);
    });
  });

  test('завершение на паузе: незаконченная пауза вычитается', () async {
    await setUpStorage(workouts: [
      running(
          startedAt: ago(const Duration(minutes: 60)),
          pausedAt: ago(const Duration(minutes: 20)),
          paused: 600)
    ], currentId: 'd');
    await service.finishWorkout('d');

    final w = (await service.getWorkout('d'))!;
    expect(w.status, 'done');
    expect(w.pausedAt, isNull);
    // 60 мин − 10 мин прошлых пауз − 20 мин текущей (± секунда округления)
    expect(w.duration, closeTo(1800, 2));
    expect(w.totalPausedSeconds, closeTo(1800, 2));
  });

  test('пауза дважды не сдвигает её начало', () async {
    final pausedAt = ago(const Duration(minutes: 5));
    await setUpStorage(workouts: [
      running(startedAt: ago(const Duration(minutes: 30)), pausedAt: pausedAt)
    ]);
    expect(await service.pauseWorkout('d'), isTrue);
    expect((await service.getWorkout('d'))!.pausedAt, pausedAt);
  });

  test('продолжение добавляет паузу к общему времени пауз', () async {
    await setUpStorage(workouts: [
      running(
          startedAt: ago(const Duration(minutes: 30)),
          pausedAt: ago(const Duration(minutes: 5)),
          paused: 60)
    ]);
    await service.resumeWorkout('d');
    final w = (await service.getWorkout('d'))!;
    expect(w.pausedAt, isNull);
    expect(w.totalPausedSeconds, closeTo(360, 2));
    expect(w.elapsedSeconds(), closeTo(1440, 2));
  });
}
