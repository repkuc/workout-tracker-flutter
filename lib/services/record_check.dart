import '../models/workout_models.dart';

// Проверка «новый рекорд» (вес подхода). sets — все подходы одного и того же
// упражнения (exerciseKey) в тренировке, по порядку; historyBest — рекорд из
// завершённых тренировок (0 — ещё нет).

// Подход setId отмечают выполненным: рекорд ли это? Он должен быть тяжелее
// истории и ВСЕХ других выполненных подходов, а не только стоящих выше:
// подходы можно отмечать в любом порядке.
bool isNewRecord(List<WorkoutSet> sets, String setId, double historyBest) {
  final weight = sets.firstWhere((s) => s.id == setId).weight;
  return weight > 0 &&
      weight > historyBest &&
      sets.every((s) => s.id == setId || !s.isDone || s.weight < weight);
}

// Показывать ли на подходе значок PR: выполнен, тяжелее истории и самый тяжёлый
// среди выполненных. При равном весе значок — только на первом из них.
bool isRecordSet(List<WorkoutSet> sets, String setId, double historyBest) {
  WorkoutSet? best;
  for (final s in sets) {
    if (s.isDone && s.weight > (best?.weight ?? 0)) best = s;
  }
  return best != null && best.id == setId && best.weight > historyBest;
}
