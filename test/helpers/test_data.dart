import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_diary/models/program_models.dart';
import 'package:workout_diary/models/workout_models.dart';
import 'package:workout_diary/services/exercise_catalog_service.dart';
import 'package:workout_diary/services/workout_service.dart';

// Общие данные и помощники тестов сервисов.

const workoutsKey = 'wt.workouts.v1';
const programsKey = 'wt.programs.v1';
const currentIdKey = 'wt.currentWorkoutId.v1';

String muscleText(String key) => 'muscle:$key';

// Чистое хранилище с этими данными. WorkoutService кэширует SharedPreferences,
// поэтому после подмены его нужно инициализировать заново.
Future<void> setUpStorage({
  List<Workout> workouts = const [],
  List<TrainingProgram> programs = const [],
  String? currentId,
  Map<String, Object> raw = const {},
}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({
    workoutsKey: json.encode(workouts.map((w) => w.toJson()).toList()),
    programsKey: json.encode(programs.map((p) => p.toJson()).toList()),
    if (currentId != null) currentIdKey: currentId,
    ...raw,
  });
  await WorkoutService().init();
  await ExerciseCatalogService().reload();
}

Future<String?> rawString(String key) async =>
    (await SharedPreferences.getInstance()).getString(key);

WorkoutSet makeSet(String id, int reps, double weight, {bool done = true}) =>
    WorkoutSet(
        id: id, exerciseId: 'x', reps: reps, weight: weight, isDone: done);

Exercise makeExercise(
  String id,
  String templateId,
  List<WorkoutSet> sets, {
  int? plan,
  int? min,
  int? max,
  String? copiedFrom,
}) =>
    Exercise(
      id: id,
      workoutId: 'w',
      name: templateId,
      targetMuscle: 'text',
      templateId: templateId,
      sets: sets,
      plannedSets: plan,
      plannedRepsMin: min,
      plannedRepsMax: max,
      copiedFromExerciseId: copiedFrom,
    );

// Программа «Сила» с днём A: жим (4 × 8–12), присед (3 × 5), тяга (3 подхода)
TrainingProgram makeProgram() => TrainingProgram(
      id: 'p1',
      name: 'Сила',
      workouts: [
        ProgramWorkout(id: 'dayB', name: 'День B', exercises: []),
        ProgramWorkout(id: 'dayA', name: 'День A', exercises: [
          ProgramExercise(
              name: 'chest_1',
              templateId: 'chest_1',
              targetMuscle: 'chest',
              targetSets: 4,
              repsMin: 8,
              repsMax: 12),
          ProgramExercise(
              name: 'legs_1',
              templateId: 'legs_1',
              targetMuscle: 'legs',
              targetSets: 3,
              repsMin: 5,
              repsMax: 5),
          ProgramExercise(
              name: 'back_1',
              templateId: 'back_1',
              targetMuscle: 'back',
              targetSets: 3),
        ]),
      ],
    );

// Завершённая тренировка дня A. Во время неё присед удалили, добавили вручную
// arms_1, а в жиме сделали лишний пятый подход.
Workout makeDayWorkout({
  String id = 'w1',
  String date = '2026-01-10',
  double weight = 80,
  bool withDayId = true,
}) =>
    Workout(
      id: id,
      date: date,
      name: 'День A',
      status: 'done',
      startedAt: '${date}T10:00:00.000',
      finishedAt: '${date}T11:00:00.000',
      duration: 3600,
      programId: 'p1',
      programWorkoutId: withDayId ? 'dayA' : null,
      programWorkoutName: 'День A',
      programName: 'Сила',
      exercises: [
        makeExercise(
          '$id-chest',
          'chest_1',
          [
            for (var i = 0; i < 5; i++)
              makeSet('$id-c$i', 10 - i, weight + i * 2.5),
          ],
          plan: 4,
          min: 8,
          max: 12,
        ),
        makeExercise('$id-back', 'back_1', [makeSet('$id-b0', 7, 0)], plan: 3),
        makeExercise('$id-arms', 'arms_1', [makeSet('$id-a0', 12, 15)]),
      ],
    );

// Подходы как «повторы×вес»
List<String> setsOf(Exercise e) =>
    [for (final s in e.sets) '${s.reps}x${s.weight}'];

Exercise exerciseOf(Workout w, String templateId) =>
    w.exercises.singleWhere((e) => e.templateId == templateId);

// Содержимое тренировки без случайных id — чтобы сравнивать две копии
Object contentOf(Workout w) {
  final map = json.decode(json.encode(w.toJson())) as Map<String, dynamic>;
  map.remove('id');
  for (final e in map['exercises'] as List) {
    (e as Map)
      ..remove('id')
      ..remove('workoutId');
    for (final s in e['sets'] as List) {
      (s as Map)
        ..remove('id')
        ..remove('exerciseId');
    }
  }
  return map;
}
