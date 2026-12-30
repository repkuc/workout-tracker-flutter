import 'package:flutter_test/flutter_test.dart';
import 'package:workout_diary/models/workout_models.dart';
import 'package:workout_diary/services/workout_service.dart';

import 'helpers/test_data.dart';

// Не больше одного текущего черновика
void main() {
  final service = WorkoutService();
  Workout draft(String id) =>
      Workout(id: id, date: '2026-01-15', name: 'Черновик $id');

  test('замена: старый черновик удалён, остальное не тронуто', () async {
    final done = makeDayWorkout();
    // lost — старый невидимый черновик: его не трогаем
    await setUpStorage(
        workouts: [done, draft('lost'), draft('old')], currentId: 'old');
    var saves = 0;
    void onSave() => saves++;
    service.dataChanged.addListener(onSave);
    addTearDown(() => service.dataChanged.removeListener(onSave));

    final fresh = service.buildNewWorkout(name: 'Новая');
    await service.saveNewDraft(fresh, replaceDraftId: 'old');

    expect(saves, 1);
    final all = await service.loadAllWorkouts();
    expect(all.map((w) => w.id), ['w1', 'lost', fresh.id]);
    expect(all.first.toJson(), done.toJson());
    expect((await service.getDraftWorkout())!.id, fresh.id);
  });

  test('без невидимых черновиков остаётся ровно один', () async {
    await setUpStorage(
        workouts: [makeDayWorkout(), draft('old')], currentId: 'old');
    await service.saveNewDraft(service.buildNewWorkout(name: 'Новая'),
        replaceDraftId: 'old');
    final all = await service.loadAllWorkouts();
    expect(all.where((w) => w.status == 'draft').length, 1);
    expect(all.where((w) => w.status == 'done').length, 1);
  });

  test('завершённую тренировку заменой не удалить', () async {
    await setUpStorage(workouts: [makeDayWorkout()]);
    await service.saveNewDraft(service.buildNewWorkout(name: 'Новая'),
        replaceDraftId: 'w1');
    expect((await service.loadAllWorkouts()).length, 2);
  });

  test('история не читается → исключение, она не перезаписана', () async {
    await setUpStorage(currentId: 'old', raw: {workoutsKey: '[broken'});
    await expectLater(
        service.saveNewDraft(service.buildNewWorkout(name: 'Новая'),
            replaceDraftId: 'old'),
        throwsA(anything));
    expect(await rawString(workoutsKey), '[broken');
    expect(await rawString(currentIdKey), 'old');
  });
}
