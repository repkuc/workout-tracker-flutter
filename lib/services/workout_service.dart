import 'dart:convert'; // для json
import 'package:shared_preferences/shared_preferences.dart'; // для сохранения данных
import 'package:uuid/uuid.dart'; // для генерации уникальных ID
import '../models/workout_models.dart'; // импорт моделей
import '../models/program_models.dart';
import 'package:flutter/foundation.dart';
import 'exercise_catalog_service.dart';
import 'exercise_library_service.dart';
import 'program_service.dart';

// Сервис для работы с тренировками (аналог workouts.js)
class WorkoutService {
  // Ключи для SharedPreferences (аналог localStorage)
  static const String _workoutsKey = 'wt.workouts.v1';
  static const String _currentWorkoutIdKey = 'wt.currentWorkoutId.v1';

  // Генератор уникальных ID
  final _uuid = const Uuid();
  // Уведомление об изменении данных — слушают Home и History страницы
  final ValueNotifier<int> dataChanged = ValueNotifier<int>(0);

  // Singleton паттерн (один экземпляр на всё приложение)
  static final WorkoutService _instance = WorkoutService._internal();
  factory WorkoutService() => _instance;
  WorkoutService._internal();

  // Кэш для быстрого доступа
  SharedPreferences? _prefs;
  // Инициализация SharedPreferences
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  // Получить SharedPreferences
  Future<SharedPreferences> get _preferences async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  // === ЗАГРУЗКА/СОХРАНЕНИЕ ===

  // Загрузить все тренировки
  Future<List<Workout>> loadAllWorkouts() async {
    try {
      return await loadAllWorkoutsStrict();
    } catch (e) {
      // Если произошла ошибка при парсинге, возвращаем пустой список
      print('Error parsing workouts JSON: $e');
      return [];
    }
  }

  // То же, но битые данные — исключение, а не пустой список.
  // Для изменений, которым нельзя принять битые данные за «тренировок нет»
  // (см. loadDataForChange в data_read_guard.dart).
  Future<List<Workout>> loadAllWorkoutsStrict() async {
    final prefs = await _preferences; // Получаем SharedPreferences
    final jsonString = prefs.getString(_workoutsKey); // Получаем JSON строку

    if (jsonString == null || jsonString.isEmpty) {
      return []; // Если нет данных, возвращаем пустой список
    }

    final List<dynamic> jsonList = json.decode(jsonString);
    return jsonList.map((json) => Workout.fromJson(json)).toList();
  }

  // Сохранить все тренировки
  Future<void> saveAllWorkouts(List<Workout> workouts) async {
    final prefs = await _preferences;
    final jsonString = json.encode(workouts.map((w) => w.toJson()).toList());
    await prefs.setString(_workoutsKey, jsonString);
    dataChanged.value++;
  }

  // Получить ID текущей тренировки (черновик)
  Future<String?> getCurrentWorkoutId() async {
    final prefs = await _preferences;
    return prefs.getString(_currentWorkoutIdKey);
  }

  // Установить ID текущей тренировки
  Future<void> setCurrentWorkoutId(String? id) async {
    final prefs = await _preferences;
    if (id == null || id.isEmpty) {
      await prefs.remove(_currentWorkoutIdKey);
    } else {
      await prefs.setString(_currentWorkoutIdKey, id);
    }
  }

  // === РАБОТА С ТРЕНИРОВКАМИ ===

  // Собрать в памяти новую пустую тренировку (Главная → «Начать тренировку»).
  // Сохраняет её saveNewDraft.
  Workout buildNewWorkout({
    required String name,
    String? color,
    List<String>? muscleGroups,
  }) =>
      Workout(
        id: _uuid.v4(),
        date: getTodayDate(),
        name: name,
        status: 'draft',
        color: color,
        muscleGroups: muscleGroups,
      );

  // Получить тренировку по ID
  Future<Workout?> getWorkout(String id) async {
    final workouts = await loadAllWorkouts();
    try {
      return workouts.firstWhere((w) => w.id == id);
    } catch (e) {
      return null;
    }
  }

  // Получить текущий черновик
  Future<Workout?> getDraftWorkout() async {
    final currentId = await getCurrentWorkoutId();
    if (currentId == null) return null;

    final workout = await getWorkout(currentId);
    if (workout?.status == 'draft') {
      return workout;
    }
    return null;
  }

  // Ключ «одного и того же упражнения» для статистики и рекордов:
  // id шаблона, иначе id по названию на любом языке, иначе 'name:<название>'.
  // Названия только для показа (exerciseKeyLabel), группируем всегда по ключу.
  String exerciseKey(Exercise exercise) => ExerciseCatalogService()
      .identityKey(templateId: exercise.templateId, name: exercise.name);

  // Ключ упражнения → самое новое сохранённое название (запасная подпись
  // для упражнений без шаблона в каталоге)
  Future<Map<String, String>> getLatestExerciseNames() async {
    final names = <String, String>{};
    // Тренировки уже отсортированы от новых к старым
    for (final workout in await getCompletedWorkouts()) {
      for (final exercise in workout.exercises) {
        names.putIfAbsent(exerciseKey(exercise), () => exercise.name);
      }
    }
    return names;
  }

  // Получить список завершённых тренировок
  Future<List<Workout>> getCompletedWorkouts() async {
    final workouts = await loadAllWorkouts();
    final completed = workouts.where((w) => w.status == 'done').toList();

    // Сортируем по дате (новые первые)
    completed.sort((a, b) {
      final aKey = a.finishedAt ?? '${a.date}T00:00:00';
      final bKey = b.finishedAt ?? '${b.date}T00:00:00';
      return bKey.compareTo(aKey);
    });

    return completed;
  }

  // Завершить тренировку
  Future<bool> finishWorkout(String id) async {
    final workouts = await loadAllWorkouts();
    final index = workouts.indexWhere((w) => w.id == id);

    if (index == -1) return false;

    final now = DateTime.now();
    workouts[index].status = 'done';
    workouts[index].finishedAt = now.toIso8601String();

    // Завершили на паузе — незаконченная пауза тоже не входит в длительность
    workouts[index].closePause(now);
    if (workouts[index].startedAt != null) {
      workouts[index].duration = workouts[index].elapsedSeconds(now: now);
    }

    await saveAllWorkouts(workouts);

    // Очищаем ID текущей тренировки
    final currentId = await getCurrentWorkoutId();
    if (currentId == id) {
      await setCurrentWorkoutId(null);
    }

    return true;
  }

  // Запустить таймер тренировки
  Future<bool> startWorkoutTimer(String workoutId) async {
    final workouts = await loadAllWorkouts();
    final index = workouts.indexWhere((w) => w.id == workoutId);

    if (index == -1) return false;

    // Устанавливаем время начала
    workouts[index].startedAt = DateTime.now().toIso8601String();

    await saveAllWorkouts(workouts);
    return true;
  }

  // Поставить тренировку на паузу
  Future<bool> pauseWorkout(String workoutId) async {
    final workouts = await loadAllWorkouts();
    final index = workouts.indexWhere((w) => w.id == workoutId);
    if (index == -1) return false;

    // Уже на паузе — её начало не перезаписываем
    if (workouts[index].pausedAt != null) return true;

    // Сохраняем время начала паузы
    workouts[index].pausedAt = DateTime.now().toIso8601String();
    await saveAllWorkouts(workouts);
    return true;
  }

// Продолжить тренировку после паузы
  Future<bool> resumeWorkout(String workoutId) async {
    final workouts = await loadAllWorkouts();
    final index = workouts.indexWhere((w) => w.id == workoutId);
    if (index == -1) return false;

    // Считаем сколько секунд была пауза и добавляем к общему времени паузы
    workouts[index].closePause(DateTime.now());

    await saveAllWorkouts(workouts);
    return true;
  }

  // Удалить тренировку
  Future<bool> deleteWorkout(String id) async {
    final workouts = await loadAllWorkouts();
    final index = workouts.indexWhere((w) => w.id == id);

    if (index == -1) return false;

    workouts.removeAt(index);
    await saveAllWorkouts(workouts);

    // Очищаем ID если это текущая
    final currentId = await getCurrentWorkoutId();
    if (currentId == id) {
      await setCurrentWorkoutId(null);
    }

    return true;
  }

  // === РАБОТА С УПРАЖНЕНИЯМИ ===

  // Добавить упражнение в тренировку.
  // templateId / muscleGroup — id шаблона и ключ группы мышц (name и
  // targetMuscle остаются «снимком» на языке добавления).
  // plannedSets / plannedRepsMin / plannedRepsMax — план из дня программы
  // (только для Начать / Повторить); при ручном добавлении остаются null.
  Future<bool> addExercise(
    String workoutId, {
    required String name,
    String targetMuscle = '',
    String? templateId,
    String? muscleGroup,
    int? plannedSets,
    int? plannedRepsMin,
    int? plannedRepsMax,
  }) async {
    final workouts = await loadAllWorkouts();
    final index = workouts.indexWhere((w) => w.id == workoutId);

    if (index == -1) return false;

    final exercise = Exercise(
      id: _uuid.v4(),
      workoutId: workoutId,
      name: name,
      targetMuscle: targetMuscle,
      templateId: templateId,
      muscleGroup: muscleGroup,
      position: workouts[index].exercises.length,
      plannedSets: plannedSets,
      plannedRepsMin: plannedRepsMin,
      plannedRepsMax: plannedRepsMax,
    );

    workouts[index].exercises.add(exercise);
    await saveAllWorkouts(workouts);

    return true;
  }

  // Изменить список упражнений незавершённой тренировки: одно чтение, одна
  // запись, position после изменения — снова 0…n-1. Завершённые тренировки
  // не меняются (false). change возвращает false, если менять нечего.
  Future<bool> _changeExercises(
      String workoutId, bool Function(List<Exercise> exercises) change) async {
    final workouts = await loadAllWorkouts();
    final index = workouts.indexWhere((w) => w.id == workoutId);
    if (index == -1 || workouts[index].status == 'done') return false;

    final exercises = workouts[index].exercises;
    if (!change(exercises)) return false;
    renumberExercises(exercises);
    await saveAllWorkouts(workouts);
    return true;
  }

  // position упражнений = их место в списке
  static void renumberExercises(List<Exercise> exercises) {
    for (var i = 0; i < exercises.length; i++) {
      exercises[i].position = i;
    }
  }

  // Удалить упражнение
  Future<bool> removeExercise(String workoutId, String exerciseId) =>
      _changeExercises(workoutId, (exercises) {
        final index = exercises.indexWhere((e) => e.id == exerciseId);
        if (index == -1) return false;
        exercises.removeAt(index);
        return true;
      });

  // Вернуть удалённое упражнение (со всеми подходами) на место index
  Future<bool> restoreExercise(
          String workoutId, Exercise exercise, int index) =>
      _changeExercises(workoutId, (exercises) {
        // Уже на месте (удаление не сохранилось) — второй раз не вставляем
        if (exercises.every((e) => e.id != exercise.id)) {
          exercises.insert(index.clamp(0, exercises.length), exercise);
        }
        return true;
      });

  // Поменять упражнение местами с соседом: delta -1 — вверх, 1 — вниз
  Future<bool> moveExercise(String workoutId, String exerciseId, int delta) =>
      _changeExercises(workoutId, (exercises) {
        final from = exercises.indexWhere((e) => e.id == exerciseId);
        final to = from + delta;
        if (from == -1 || to < 0 || to >= exercises.length) return false;
        exercises.insert(to, exercises.removeAt(from));
        return true;
      });

  // Переключить статус завершенности упражнения
  Future<bool> toggleExerciseCompleted(
      String workoutId, String exerciseId, bool isCompleted) async {
    final workouts = await loadAllWorkouts();
    final wIndex = workouts.indexWhere((w) => w.id == workoutId);

    if (wIndex == -1) return false;

    final eIndex =
        workouts[wIndex].exercises.indexWhere((e) => e.id == exerciseId);
    if (eIndex == -1) return false;

    // Переключаем статус
    workouts[wIndex].exercises[eIndex].isCompleted = isCompleted;

    await saveAllWorkouts(workouts);
    return true;
  }

  // Переключить статус выполнения подхода
  Future<bool> toggleSetDone(
    String workoutId,
    String exerciseId,
    String setId,
    bool isDone,
  ) async {
    final workouts = await loadAllWorkouts();
    final workoutIndex = workouts.indexWhere((w) => w.id == workoutId);

    if (workoutIndex == -1) return false;

    // Находим упражнение
    final exerciseIndex = workouts[workoutIndex].exercises.indexWhere(
          (e) => e.id == exerciseId,
        );

    if (exerciseIndex == -1) return false;

    // Находим подход
    final setIndex = workouts[workoutIndex]
        .exercises[exerciseIndex]
        .sets
        .indexWhere((s) => s.id == setId);

    if (setIndex == -1) return false;

    // Меняем статус
    workouts[workoutIndex].exercises[exerciseIndex].sets[setIndex].isDone =
        isDone;

    await saveAllWorkouts(workouts);
    return true;
  }

  // === РАБОТА С ПОДХОДАМИ ===

  // Добавить подход к упражнению
  Future<bool> addSet(
    String workoutId,
    String exerciseId, {
    required int reps,
    required double weight,
  }) async {
    final workouts = await loadAllWorkouts();
    final wIndex = workouts.indexWhere((w) => w.id == workoutId);

    if (wIndex == -1) return false;

    final eIndex =
        workouts[wIndex].exercises.indexWhere((e) => e.id == exerciseId);
    if (eIndex == -1) return false;

    final set = WorkoutSet(
      id: _uuid.v4(),
      exerciseId: exerciseId,
      reps: reps,
      weight: weight,
      isDone: false,
    );

    workouts[wIndex].exercises[eIndex].sets.add(set);
    await saveAllWorkouts(workouts);

    return true;
  }

  // Удалить подход
  Future<bool> removeSet(
      String workoutId, String exerciseId, String setId) async {
    final workouts = await loadAllWorkouts();
    final wIndex = workouts.indexWhere((w) => w.id == workoutId);

    if (wIndex == -1) return false;

    final eIndex =
        workouts[wIndex].exercises.indexWhere((e) => e.id == exerciseId);
    if (eIndex == -1) return false;

    workouts[wIndex].exercises[eIndex].sets.removeWhere((s) => s.id == setId);
    await saveAllWorkouts(workouts);

    return true;
  }

  // Обновить подход (отметить выполнение, изменить вес/повторы)
  Future<bool> updateSet(
    String workoutId,
    String exerciseId,
    String setId, {
    int? reps,
    double? weight,
    bool? isDone,
  }) async {
    final workouts = await loadAllWorkouts();
    final wIndex = workouts.indexWhere((w) => w.id == workoutId);

    if (wIndex == -1) return false;

    final eIndex =
        workouts[wIndex].exercises.indexWhere((e) => e.id == exerciseId);
    if (eIndex == -1) return false;

    final sIndex = workouts[wIndex]
        .exercises[eIndex]
        .sets
        .indexWhere((s) => s.id == setId);
    if (sIndex == -1) return false;

    final set = workouts[wIndex].exercises[eIndex].sets[sIndex];

    // Создаём новый подход с обновлёнными данными
    workouts[wIndex].exercises[eIndex].sets[sIndex] = WorkoutSet(
      id: set.id,
      exerciseId: set.exerciseId,
      reps: reps ?? set.reps,
      weight: weight ?? set.weight,
      isDone: isDone ?? set.isDone,
    );

    await saveAllWorkouts(workouts);
    return true;
  }

  // Обновить мета-информацию тренировки (имя, дату, заметки)
  Future<bool> updateWorkoutMeta(
    String workoutId, {
    String? name,
    String? date,
    String? notes,
  }) async {
    final workouts = await loadAllWorkouts();
    final index = workouts.indexWhere((w) => w.id == workoutId);

    if (index == -1) return false;

    if (name != null) workouts[index].name = name;
    if (date != null) workouts[index].date = date;
    if (notes != null) workouts[index].notes = notes;

    await saveAllWorkouts(workouts);
    return true;
  }

  // «Повторить» тренировку sourceId — общий путь для Истории, Главной и
  // деталей тренировки. Только собирает в памяти, сохраняет saveNewDraft.
  // Правило: список упражнений и цели — из программы, подходы (вес и повторы) —
  // из ПОВТОРЯЕМОЙ тренировки, а не из самой новой тренировки этого дня.
  // - программа и её день есть → buildProgramDayWorkout с этой тренировкой;
  // - программа или день удалены, либо тренировка без программы → копия как есть.
  // Программы не читаются → исключение: молча делать копию без них нельзя.
  Future<Workout> buildRepeatWorkout(
    String sourceId, {
    required String Function(String muscleKey) muscleText,
  }) async {
    final workouts = await loadAllWorkoutsStrict();
    final index = workouts.indexWhere((w) => w.id == sourceId);
    if (index == -1) throw Exception('Workout not found');
    final source = workouts[index];

    if (source.programId != null) {
      for (final program in await ProgramService().loadAllPrograms()) {
        for (final day in program.workouts) {
          if (!_belongsToProgramDay(source, program.id, day.id, day.name)) {
            continue;
          }
          return buildProgramDayWorkout(
            program: program,
            day: day,
            lastWorkout: source,
            muscleText: muscleText,
          );
        }
      }
    }
    return _copyOf(source);
  }

  // Копия тренировки как есть: упражнения с планом, подходы (невыполненными),
  // цвет, группы мышц и связь с программой (её может уже не быть — бейдж остаётся)
  Workout _copyOf(Workout original) {
    // Создаём новую тренировку с тем же названием
    final newWorkout = Workout(
      id: _uuid.v4(),
      date: getTodayDate(),
      name: original.name,
      notes: original.notes,
      status: 'draft',
      color: original.color,
      muscleGroups: List.of(original.muscleGroups),
      programId: original.programId,
      programWorkoutId: original.programWorkoutId,
      programWorkoutName: original.programWorkoutName,
      programName: original.programName,
      copiedFromWorkoutId: original.id, // ← НОВОЕ: сохраняем ID оригинала
    );

    // Копируем все упражнения
    for (final exercise in original.exercises) {
      final newExercise = Exercise(
        id: _uuid.v4(),
        workoutId: newWorkout.id,
        name: exercise.name,
        targetMuscle: exercise.targetMuscle,
        templateId: exercise.templateId,
        muscleGroup: exercise.muscleGroup,
        position: exercise.position,
        copiedFromExerciseId:
            exercise.id, // ← НОВОЕ: сохраняем ID оригинального упражнения
        plannedSets: exercise.plannedSets,
        plannedRepsMin: exercise.plannedRepsMin,
        plannedRepsMax: exercise.plannedRepsMax,
      );

      // Копируем все подходы (но делаем их невыполненными)
      for (final set in exercise.sets) {
        final newSet = WorkoutSet(
          id: _uuid.v4(),
          exerciseId: newExercise.id,
          reps: set.reps,
          weight: set.weight,
          isDone: false, // ← НЕ выполнен
        );
        newExercise.sets.add(newSet);
      }

      newWorkout.exercises.add(newExercise);
    }

    return newWorkout;
  }

  // Оригинальные упражнения (для сравнения «было / стало» в скопированной
  // тренировке): id исходного упражнения → упражнение. История читается
  // один раз на все id (раньше — заново на каждое упражнение). Не найденных нет в Map.
  Future<Map<String, Exercise>> getOriginalExercises(Set<String> ids) async {
    final result = <String, Exercise>{};
    if (ids.isEmpty) return result;
    for (final workout in await loadAllWorkouts()) {
      for (final exercise in workout.exercises) {
        if (ids.contains(exercise.id)) result.putIfAbsent(exercise.id, () => exercise);
      }
    }
    return result;
  }

  // Получить сегодняшнюю дату в формате YYYY-MM-DD
  String getTodayDate() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  // Начало периода фильтра статистики «последние N дней» как 'YYYY-MM-DD'
  // (null = всё время). Тренировка входит в период по своей дате
  // (workout.date >= начала) — одинаково для итогов «Статистики» и всех графиков.
  String? periodStartDate(int? days) {
    if (days == null) return null;
    final cutoff = DateTime.now().subtract(Duration(days: days));
    return '${cutoff.year}-'
        '${cutoff.month.toString().padLeft(2, '0')}-'
        '${cutoff.day.toString().padLeft(2, '0')}';
  }

// Получить объём по завершённым тренировкам за период
// Теперь возвращает также название тренировки для цвета
  Future<List<Map<String, dynamic>>> getVolumeByDateWithName(
      {int? days}) async {
    final workouts = await getCompletedWorkouts();

    final cutoffStr = periodStartDate(days);

    final List<Map<String, dynamic>> result = [];

    for (final workout in workouts) {
      if (cutoffStr != null && workout.date.compareTo(cutoffStr) < 0) {
        continue;
      }

      // Только выполненные подходы — то же правило, что в итогах «Статистики»
      // (раньше здесь считались все подходы, и итог графика расходился)
      final totalVolume = workout.doneVolume;

      if (totalVolume == 0) continue;

      result.add({
        'date': workout.date,
        'volume': totalVolume,
        'name': workout.name, // ← название тренировки для цвета
        'color': workout.color,
      });
    }

    // Сортируем по дате (старые слева)
    result.sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));

    return result;
  }

  // Создать объект Workout из JSON Map (нужен для импорта)
  Workout workoutFromJson(Map<String, dynamic> json) {
    return Workout.fromJson(json);
  }

  // Получить максимальный вес по каждому упражнению за период
// Возвращает Map где ключ = ключ упражнения (exerciseKey),
// значение = список пар (дата, макс. вес)
  Future<Map<String, List<MapEntry<String, double>>>>
      getExerciseProgressByDate({
    int? days,
  }) async {
    final workouts = await getCompletedWorkouts();

    // Граница периода — общая для итогов «Статистики» и графиков
    final cutoffStr = periodStartDate(days);

    // Map: { "chest_1": { "2024-03-15": 100.0, ... }, ... }
    final Map<String, Map<String, double>> result = {};

    for (final workout in workouts) {
      // Пропускаем если тренировка старше выбранного периода
      if (cutoffStr != null && workout.date.compareTo(cutoffStr) < 0) {
        continue;
      }
      // Ищем максимальный вес по каждому упражнению в этой тренировке
      for (final exercise in workout.exercises) {
        if (exercise.sets.isEmpty) continue; // Если нет подходов, пропускаем

        // Находим максимальный вес среди выполненных сетов
        final maxWeight = exercise.sets
            .where((s) =>
                s.isDone &&
                s.weight > 0) // Только выполненные подходы с весом > 0
            .fold<double>(
                0,
                (max, s) => s.weight > max
                    ? s.weight
                    : max); // Если maxWeight остался 0, значит не было выполненных подходов с весом > 0, пропускаем

        if (maxWeight == 0) continue;

        // Добавляем в результат (одно упражнение на разных языках — одна линия)
        final key = exerciseKey(exercise);
        result[key] ??= {};
        // Если в этот день уже есть запись — берём максимум
        final existing = result[key]![workout.date] ?? 0;
        if (maxWeight > existing) {
          result[key]![workout.date] = maxWeight;
        }
      }
    }

    // Превращаем каждый Map в отсортированный список
    return result.map((name, dateMap) {
      final sorted = dateMap.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      return MapEntry(name, sorted);
    });
  }

// Получить топ-N упражнений (ключи exerciseKey) по количеству использований
  Future<List<String>> getTopExercises({int limit = 5}) async {
    final workouts = await getCompletedWorkouts();

    // Считаем сколько раз встречается каждое упражнение
    final Map<String, int> counts = {};
    for (final workout in workouts) {
      for (final exercise in workout.exercises) {
        final key = exerciseKey(exercise);
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }

    // Сортируем по частоте и берём топ N
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return sorted.take(limit).map((e) => e.key).toList();
  }

  // Получить максимальный вес по каждому упражнению (рекорды), ключ — exerciseKey
  Future<Map<String, double>> getPersonalRecords() async {
    final workouts = await getCompletedWorkouts();
    final Map<String, double> records = {};

    for (final workout in workouts) {
      for (final exercise in workout.exercises) {
        for (final set in exercise.sets) {
          if (set.isDone && set.weight > 0) {
            final key = exerciseKey(exercise);
            final current = records[key] ?? 0;
            if (set.weight > current) {
              records[key] = set.weight;
            }
          }
        }
      }
    }

    // Сортируем по весу — самые тяжёлые сверху
    final sorted = Map.fromEntries(
      records.entries.toList()..sort((a, b) => b.value.compareTo(a.value)),
    );

    return sorted;
  }

  // Относится ли тренировка к этому дню программы.
  // Сначала по ID дня; у старых тренировок (без programWorkoutId) — по названию дня,
  // как раньше, чтобы их история не потерялась.
  bool _belongsToProgramDay(
      Workout w, String programId, String dayId, String dayName) {
    if (w.programId != programId) return false;
    if (w.programWorkoutId != null) return w.programWorkoutId == dayId;
    return w.programWorkoutName == dayName;
  }

  // Последняя завершённая тренировка каждого дня программы (id дня → тренировка)
  // для «Последний раз» и источника подходов в «Повторить».
  // История читается ОДИН раз на все дни (раньше — заново на каждый день).
  // День без тренировок в Map не попадает.
  Future<Map<String, Workout>> getLastWorkoutsForProgramDays(
      TrainingProgram program) async {
    // getCompletedWorkouts() уже отсортирован от новых к старым,
    // поэтому первое совпадение для дня и есть последнее по времени.
    final completed = await getCompletedWorkouts();
    final result = <String, Workout>{};
    for (final day in program.workouts) {
      for (final w in completed) {
        if (_belongsToProgramDay(w, program.id, day.id, day.name)) {
          result[day.id] = w;
          break;
        }
      }
    }
    return result;
  }

  // id шаблона упражнения программы (если вдруг нет — ищем по названию)
  String? _programExerciseTemplateId(ProgramExercise exercise) =>
      exercise.templateId ?? ExerciseCatalogService().idForName(exercise.name);

  // Ключ группы мышц для тренировки: из программы, иначе из шаблона
  String? _programExerciseMuscleGroup(ProgramExercise exercise) {
    if (ExerciseLibraryService.validGroups.contains(exercise.targetMuscle)) {
      return exercise.targetMuscle;
    }
    final group = ExerciseCatalogService()
            .templateById(_programExerciseTemplateId(exercise))
            ?.muscleGroup ??
        '';
    return group.isEmpty ? null : group;
  }

  // Собрать в памяти тренировку по дню программы («Начать» / «Повторить»).
  // Упражнения — из АКТУАЛЬНОГО шаблона дня (с планом-«снимком»). Если передан
  // lastWorkout («Повторить») — у каждого упражнения, которое было в прошлой
  // тренировке (по identityKey: id шаблона, иначе название на любом языке),
  // копируются её подходы (вес и повторы), невыполненными.
  // muscleText — переведённый текст группы мышц по ключу (снимок targetMuscle).
  Workout buildProgramDayWorkout({
    required TrainingProgram program,
    required ProgramWorkout day,
    Workout? lastWorkout,
    required String Function(String muscleKey) muscleText,
  }) {
    final workout = Workout(
      id: _uuid.v4(),
      date: getTodayDate(),
      name: day.name,
      status: 'draft',
      muscleGroups: [],
      programId: program.id,
      programWorkoutName: day.name,
      programWorkoutId: day.id, // Связь с днём по ID — переживает переименование дня
      programName: program.name, // «Снимок» названия программы
      // Связь с прошлой тренировкой — для сравнения «было / стало» в редакторе
      copiedFromWorkoutId: lastWorkout?.id,
    );

    final catalog = ExerciseCatalogService();
    // Упражнения прошлой тренировки, уже связанные через copiedFromExerciseId:
    // одно и то же старое упражнение не связываем дважды (иначе его объём
    // посчитался бы в «было» два раза, если упражнение стоит в дне дважды).
    final linkedOldIds = <String>{};
    for (final templateExercise in day.exercises) {
      final exercise = Exercise(
        id: _uuid.v4(),
        workoutId: workout.id,
        name: templateExercise.name,
        targetMuscle: templateExercise.targetMuscle.isNotEmpty
            ? muscleText(templateExercise.targetMuscle)
            : '',
        templateId: _programExerciseTemplateId(templateExercise),
        muscleGroup: _programExerciseMuscleGroup(templateExercise),
        position: workout.exercises.length,
        plannedSets: templateExercise.targetSets,
        plannedRepsMin: templateExercise.repsMin,
        plannedRepsMax: templateExercise.repsMax,
      );

      if (lastWorkout != null) {
        // То же упражнение в прошлой тренировке — по id шаблона, а не по
        // тексту названия: день мог быть собран на другом языке.
        final key = catalog.identityKey(
            templateId: templateExercise.templateId,
            name: templateExercise.name);
        for (final old in lastWorkout.exercises) {
          if (catalog.identityKey(templateId: old.templateId, name: old.name) !=
              key) {
            continue;
          }
          // Связь с упражнением прошлой тренировки — как в _copyOf: по ней
          // редактор показывает прошлый объём и разницу (у тренировки и у
          // каждого упражнения). Новые в дне упражнения остаются без связи.
          if (linkedOldIds.add(old.id)) exercise.copiedFromExerciseId = old.id;
          for (final oldSet in old.sets) {
            exercise.sets.add(WorkoutSet(
              id: _uuid.v4(),
              exerciseId: exercise.id,
              reps: oldSet.reps,
              weight: oldSet.weight,
              isDone: false,
            ));
          }
          break; // берём только первое совпадение, как раньше
        }
      }
      workout.exercises.add(exercise);
    }
    return workout;
  }

  // Сохранить новую тренировку-черновик целиком: одно чтение и одна запись
  // истории (а не по записи на каждое упражнение и подход), текущий черновик = она.
  // replaceDraftId — прежний черновик, который она заменяет: удаляется той же
  // записью, поэтому при сбое он не теряется. Завершённую тренировку так не удалить.
  // Битая история → исключение: иначе одна новая тренировка затёрла бы её целиком.
  Future<void> saveNewDraft(Workout workout, {String? replaceDraftId}) async {
    final workouts = await loadAllWorkoutsStrict();
    workouts.removeWhere((w) => w.id == replaceDraftId && w.status == 'draft');
    workouts.add(workout);
    await saveAllWorkouts(workouts);
    await setCurrentWorkoutId(workout.id);
  }

  // Время последней тренировки каждой программы (id программы → время):
  // самая новая завершённая тренировка любого дня программы — та же привязка,
  // что у getLastWorkoutsForProgramDays (id дня, у старых — название).
  // Время = startedAt, без него — дата тренировки. Нигде не хранится,
  // считается заново (для сортировки «Моих» программ и строки на карточке).
  Future<Map<String, DateTime>> getLastWorkoutTimesForPrograms(
      List<TrainingProgram> programs) async {
    final completed = await getCompletedWorkouts();
    final result = <String, DateTime>{};
    for (final w in completed) {
      final time =
          (w.startedAt != null ? DateTime.tryParse(w.startedAt!) : null) ??
              DateTime.tryParse(w.date);
      if (time == null) continue;
      for (final program in programs) {
        final linked = program.workouts.any(
            (day) => _belongsToProgramDay(w, program.id, day.id, day.name));
        if (!linked) continue;
        final current = result[program.id];
        if (current == null || time.isAfter(current)) result[program.id] = time;
      }
    }
    return result;
  }

  // Привязать старые тренировки дня (созданные до появления programWorkoutId,
  // найденные по названию дня) к ID дня. Вызывается перед сохранением
  // отредактированного дня — после переименования история дня не теряется.
  // Возвращает количество привязанных тренировок.
  Future<int> linkOldWorkoutsToProgramDay(
    String programId, {
    required String dayId,
    required String dayName,
  }) async {
    final workouts = await loadAllWorkouts();
    int linked = 0;
    for (final w in workouts) {
      if (w.programId == programId &&
          w.programWorkoutId == null &&
          w.programWorkoutName == dayName) {
        w.programWorkoutId = dayId;
        linked++;
      }
    }
    if (linked > 0) await saveAllWorkouts(workouts);
    return linked;
  }
}
