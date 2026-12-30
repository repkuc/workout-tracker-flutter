import 'package:flutter_test/flutter_test.dart';
import 'package:workout_diary/models/workout_models.dart';
import 'package:workout_diary/services/workout_service.dart';

import 'helpers/test_data.dart';

// «Повторить»: упражнения и цели — из программы, подходы — из повторяемой тренировки
void main() {
  final service = WorkoutService();

  Future<Workout> repeat(String id) =>
      service.buildRepeatWorkout(id, muscleText: muscleText);

  group('тренировка из программы', () {
    // Повторяем НЕ самую новую тренировку дня: w1 (80 кг), есть более новая w2
    setUp(() => setUpStorage(
          programs: [makeProgram()],
          workouts: [
            makeDayWorkout(),
            makeDayWorkout(id: 'w2', date: '2026-01-20', weight: 100),
          ],
        ));

    test('поля программы, цели и связи для сравнения', () async {
      final copy = await repeat('w1');

      expect(copy.status, 'draft');
      expect(copy.date, service.getTodayDate());
      expect(copy.programId, 'p1');
      expect(copy.programWorkoutId, 'dayA');
      expect(copy.programWorkoutName, 'День A');
      expect(copy.programName, 'Сила');
      expect(copy.copiedFromWorkoutId, 'w1');

      final chest = exerciseOf(copy, 'chest_1');
      expect([chest.plannedSets, chest.plannedRepsMin, chest.plannedRepsMax],
          [4, 8, 12]);
      expect(chest.copiedFromExerciseId, 'w1-chest');
      expect(exerciseOf(copy, 'back_1').copiedFromExerciseId, 'w1-back');
    });

    test('подходы из выбранной тренировки, лишний подход сохраняется',
        () async {
      final chest = exerciseOf(await repeat('w1'), 'chest_1');
      expect(setsOf(chest),
          ['10x80.0', '9x82.5', '8x85.0', '7x87.5', '6x90.0']);
      expect(chest.sets.every((s) => !s.isDone), isTrue);
    });

    test('добавленное вручную не переносится, удалённое возвращается',
        () async {
      final copy = await repeat('w1');
      expect(copy.exercises.map((e) => e.templateId),
          ['chest_1', 'legs_1', 'back_1']);
      final legs = exerciseOf(copy, 'legs_1');
      expect(legs.sets, isEmpty);
      expect(legs.plannedSets, 3);
      expect(legs.copiedFromExerciseId, isNull);
    });

    test('после завершения это последняя тренировка дня программы', () async {
      final copy = await repeat('w1');
      await service.saveNewDraft(copy);
      await service.finishWorkout(copy.id);
      final last = await service.getLastWorkoutsForProgramDays(makeProgram());
      expect(last['dayA']!.id, copy.id);
    });

    test('из Истории и из программы — одно и то же', () async {
      final last = await service.getLastWorkoutsForProgramDays(makeProgram());
      final program = makeProgram();
      final fromProgram = service.buildProgramDayWorkout(
        program: program,
        day: program.workouts[1],
        lastWorkout: last['dayA'],
        muscleText: muscleText,
      );
      expect(last['dayA']!.id, 'w2');
      expect(contentOf(await repeat('w2')), contentOf(fromProgram));
    });
  });

  test('старая тренировка без id дня находит день по названию', () async {
    await setUpStorage(
        programs: [makeProgram()],
        workouts: [makeDayWorkout(withDayId: false)]);
    final copy = await repeat('w1');
    expect(copy.programWorkoutId, 'dayA');
    expect(copy.exercises.length, 3);
    expect(exerciseOf(copy, 'legs_1').plannedSets, 3);
  });

  // Копия как есть: те же упражнения и подходы, программа и цели сохранены
  Future<void> expectPlainProgramCopy() async {
    final copy = await repeat('w1');
    expect(copy.exercises.map((e) => e.templateId),
        ['chest_1', 'back_1', 'arms_1']);
    expect([
      copy.programId,
      copy.programWorkoutId,
      copy.programWorkoutName,
      copy.programName
    ], ['p1', 'dayA', 'День A', 'Сила']);
    final chest = exerciseOf(copy, 'chest_1');
    expect([chest.plannedSets, chest.plannedRepsMin, chest.plannedRepsMax],
        [4, 8, 12]);
    expect(chest.sets.length, 5);
    expect(copy.copiedFromWorkoutId, 'w1');
    expect(chest.copiedFromExerciseId, 'w1-chest');
  }

  test('программа удалена', () async {
    await setUpStorage(workouts: [makeDayWorkout()]);
    await expectPlainProgramCopy();
  });

  test('день программы удалён', () async {
    final program = makeProgram()
      ..workouts.removeWhere((d) => d.id == 'dayA');
    await setUpStorage(programs: [program], workouts: [makeDayWorkout()]);
    await expectPlainProgramCopy();
  });

  test('тренировка без программы: копия с цветом и группами мышц', () async {
    await setUpStorage(programs: [
      makeProgram()
    ], workouts: [
      Workout(
        id: 'free',
        date: '2026-01-05',
        name: 'Своя',
        status: 'done',
        color: '#60A5FA',
        muscleGroups: ['chest', 'arms'],
        exercises: [
          makeExercise('e1', 'arms_1', [makeSet('s1', 12, 17.5)])
        ],
      )
    ]);
    final copy = await repeat('free');
    expect(copy.name, 'Своя');
    expect(copy.color, '#60A5FA');
    expect(copy.muscleGroups, ['chest', 'arms']);
    expect(copy.programId, isNull);
    expect(copy.exercises.single.hasPlan, isFalse);
    expect(setsOf(copy.exercises.single), ['12x17.5']);
    expect(copy.exercises.single.sets.single.isDone, isFalse);
    expect(copy.copiedFromWorkoutId, 'free');
    expect(copy.exercises.single.copiedFromExerciseId, 'e1');
  });

  test('программы не читаются → исключение, ничего не создано', () async {
    await setUpStorage(
        workouts: [makeDayWorkout()], raw: {programsKey: '{broken'});
    final before = await rawString(workoutsKey);
    await expectLater(repeat('w1'), throwsA(anything));
    expect(await rawString(workoutsKey), before);
    expect(await rawString(currentIdKey), isNull);
  });
}
