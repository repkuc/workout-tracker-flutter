import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/workout_models.dart';
import 'workout_service.dart';

// Разовая починка повторов, потерявших связь с программой: раньше «Повторить»
// в Истории, на Главной и в деталях тренировки не копировало поля программы и
// план упражнений. Для тренировки без programId ищем по цепочке
// copiedFromWorkoutId ближайший источник с программой и берём у него 4 поля
// программы, а упражнениям без плана — план по цепочке copiedFromExerciseId.
// Больше ничего не меняется. Запуск: при старте после миграций (один раз) и
// после импорта бэкапа (force): в старых бэкапах такие тренировки есть.
class ProgramLinkRepair {
  static const String flagKey = 'wt.program_links_repaired.v1';

  static final ProgramLinkRepair _instance = ProgramLinkRepair._internal();
  factory ProgramLinkRepair() => _instance;
  ProgramLinkRepair._internal();

  // Возвращает число исправленных тренировок. Никогда не бросает: историю не
  // удалось прочитать — ничего не пишем, флаг не ставим (повторим при
  // следующем запуске).
  Future<int> run({bool force = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!force && (prefs.getBool(flagKey) ?? false)) return 0;

      final service = WorkoutService();
      final workouts = await service.loadAllWorkoutsStrict();
      final repaired = repairLinks(workouts);
      if (repaired > 0) await service.saveAllWorkouts(workouts);
      await prefs.setBool(flagKey, true);
      debugPrint('Program link repair: $repaired workouts');
      return repaired;
    } catch (e) {
      debugPrint('Program link repair failed: $e');
      return 0;
    }
  }

  // Починка в памяти. Возвращает число изменённых тренировок.
  static int repairLinks(List<Workout> workouts) {
    final workoutById = {for (final w in workouts) w.id: w};
    final exerciseById = {
      for (final w in workouts)
        for (final e in w.exercises) e.id: e,
    };

    var repaired = 0;
    for (final workout in workouts) {
      if (workout.programId != null) continue;
      final source = _nearestSource<Workout>(workout, workoutById,
          (w) => w.copiedFromWorkoutId, (w) => w.programId != null);
      if (source == null) continue;

      workout.programId = source.programId;
      workout.programWorkoutId = source.programWorkoutId;
      workout.programWorkoutName = source.programWorkoutName;
      workout.programName = source.programName;
      for (final exercise in workout.exercises) {
        if (exercise.hasPlan) continue;
        final planned = _nearestSource<Exercise>(exercise, exerciseById,
            (e) => e.copiedFromExerciseId, (e) => e.hasPlan);
        if (planned == null) continue;
        exercise.plannedSets = planned.plannedSets;
        exercise.plannedRepsMin = planned.plannedRepsMin;
        exercise.plannedRepsMax = planned.plannedRepsMax;
      }
      repaired++;
    }
    return repaired;
  }

  // Ближайший предок в цепочке копий, подходящий под test. Источник удалён
  // или цепочка замкнулась в круг → null.
  static T? _nearestSource<T>(T from, Map<String, T> byId,
      String? Function(T) sourceIdOf, bool Function(T) test) {
    final visited = <String>{};
    var id = sourceIdOf(from);
    while (id != null && visited.add(id)) {
      final source = byId[id];
      if (source == null) return null;
      if (test(source)) return source;
      id = sourceIdOf(source);
    }
    return null;
  }
}
