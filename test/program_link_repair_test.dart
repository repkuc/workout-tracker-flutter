import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_diary/models/workout_models.dart';
import 'package:workout_diary/services/backup_service.dart';
import 'package:workout_diary/services/program_link_repair.dart';
import 'package:workout_diary/services/workout_service.dart';

import 'helpers/test_data.dart';

// Повтор, сделанный старой версией: связи копий есть, программы и плана нет
Workout lostCopy(String id, String fromId, {String date = '2026-02-01'}) =>
    Workout(
      id: id,
      date: date,
      name: 'Переименована',
      notes: 'заметка',
      status: 'done',
      startedAt: '${date}T10:00:00.000',
      finishedAt: '${date}T10:40:00.000',
      duration: 2400,
      copiedFromWorkoutId: fromId,
      exercises: [
        makeExercise('$id-chest', 'chest_1', [makeSet('$id-s', 6, 92.5)],
            copiedFrom: '$fromId-chest'),
        makeExercise('$id-arms', 'arms_1', [makeSet('$id-a', 10, 20)],
            copiedFrom: '$fromId-arms'),
        makeExercise('$id-new', 'abs_1', [makeSet('$id-n', 20, 0)]),
      ],
    );

// Всё, кроме полей, которые починка имеет право менять
Object untouchedPart(Workout w) {
  final map = json.decode(json.encode(w.toJson())) as Map<String, dynamic>;
  for (final key in [
    'programId',
    'programWorkoutId',
    'programWorkoutName',
    'programName'
  ]) {
    map.remove(key);
  }
  for (final e in map['exercises'] as List) {
    (e as Map)
      ..remove('plannedSets')
      ..remove('plannedRepsMin')
      ..remove('plannedRepsMax');
  }
  return map;
}

void main() {
  final service = WorkoutService();
  final repair = ProgramLinkRepair();

  Future<Map<String, Workout>> load() async =>
      {for (final w in await service.loadAllWorkoutsStrict()) w.id: w};

  void expectRepaired(Workout w) {
    expect([
      w.programId,
      w.programWorkoutId,
      w.programWorkoutName,
      w.programName
    ], ['p1', 'dayA', 'День A', 'Сила']);
    final chest = exerciseOf(w, 'chest_1');
    expect([chest.plannedSets, chest.plannedRepsMin, chest.plannedRepsMax],
        [4, 8, 12]);
    // У источника плана нет / источника нет — остаётся без плана
    expect(exerciseOf(w, 'arms_1').hasPlan, isFalse);
    expect(exerciseOf(w, 'abs_1').hasPlan, isFalse);
  }

  test('прямая копия и копия копии; остальные данные не меняются', () async {
    final copy = lostCopy('c1', 'w1');
    final copyOfCopy = lostCopy('c2', 'c1', date: '2026-02-08');
    // Копия копии стоит раньше источников — порядок не важен
    await setUpStorage(workouts: [copyOfCopy, copy, makeDayWorkout()]);

    expect(await repair.run(), 2);

    final after = await load();
    expectRepaired(after['c1']!);
    expectRepaired(after['c2']!);
    expect(untouchedPart(after['c1']!), untouchedPart(copy));
    expect(untouchedPart(after['c2']!), untouchedPart(copyOfCopy));
    expect(after['w1']!.toJson(), makeDayWorkout().toJson());
  });

  test('второй запуск ничего не меняет (и обычный, и force)', () async {
    await setUpStorage(workouts: [makeDayWorkout(), lostCopy('c1', 'w1')]);
    await repair.run();
    final raw = await rawString(workoutsKey);
    expect(await repair.run(), 0);
    expect(await repair.run(force: true), 0);
    expect(await rawString(workoutsKey), raw);
  });

  test('без программы, с удалённым источником и с кругом — не тронуты',
      () async {
    await setUpStorage(workouts: [
      Workout(id: 'free', date: '2026-01-01', status: 'done'),
      lostCopy('freeCopy', 'free'),
      lostCopy('orphan', 'deleted'),
      lostCopy('loopA', 'loopB'),
      lostCopy('loopB', 'loopA'),
      lostCopy('self', 'self'),
    ]);
    final raw = await rawString(workoutsKey);
    expect(await repair.run(), 0);
    expect(await rawString(workoutsKey), raw);
    expect(
        (await SharedPreferences.getInstance())
            .getBool(ProgramLinkRepair.flagKey),
        isTrue);
  });

  test('история не читается: ничего не записано, флага нет', () async {
    await setUpStorage(raw: {workoutsKey: '[{"id": broken'});
    expect(await repair.run(), 0);
    expect(await rawString(workoutsKey), '[{"id": broken');
    expect(
        (await SharedPreferences.getInstance())
            .containsKey(ProgramLinkRepair.flagKey),
        isFalse);
  });

  test('импорт старого бэкапа чинит связи, хотя флаг уже стоит', () async {
    await setUpStorage();
    await repair.run();
    final backup = json.decode(json.encode({
      'workouts': [
        makeDayWorkout().toJson(),
        lostCopy('c1', 'w1').toJson(),
      ],
    }));
    expect(await BackupService().importDecoded(backup), 2);
    expectRepaired((await load())['c1']!);
  });
}
