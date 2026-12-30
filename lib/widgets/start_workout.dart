import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../models/workout_models.dart';
import '../pages/workout_editor_page.dart';
import '../services/workout_service.dart';
import '../theme/app_colors.dart';
import 'app_dialog.dart';

// Начало новой тренировки — единственный путь для всех экранов: Главная
// (новая и «Повторить»), История, детали тренировки, день программы.
// Следит за правилом «не больше одного черновика».

// Ответ в диалоге «У вас уже идёт тренировка» (закрыли мимо / Назад — null)
enum DraftChoice { continueCurrent, replace }

// Уже начинаем тренировку — повторные нажатия игнорируются
bool _starting = false;

// build — собрать новую тренировку В ПАМЯТИ (null — пользователь передумал);
// вызывается только когда черновика нет или его согласились удалить.
// confirm — обычное подтверждение экрана; при черновике вместо него диалог
// о текущей тренировке. repeatOfId — что повторяем: если это и есть текущий
// черновик, просто открываем его. replacePage — редактор вместо этого экрана.
Future<void> startWorkout(
  BuildContext context, {
  required Future<Workout?> Function() build,
  Future<bool> Function()? confirm,
  String? repeatOfId,
  String? createdMessage,
  bool replacePage = false,
  VoidCallback? onEditorClosed,
}) async {
  if (_starting) return;
  _starting = true;

  void openEditor(String workoutId) {
    final route = MaterialPageRoute<void>(
        builder: (context) => WorkoutEditorPage(workoutId: workoutId));
    if (replacePage) {
      Navigator.pushReplacement(context, route);
    } else {
      Navigator.push(context, route).then((_) => onEditorClosed?.call());
    }
  }

  try {
    final service = WorkoutService();
    final draft = await service.getDraftWorkout();
    if (!context.mounted) return;

    if (draft != null) {
      final choice = draft.id == repeatOfId
          ? DraftChoice.continueCurrent
          : await showWorkoutInProgressDialog(context, draft);
      if (!context.mounted || choice == null) return;
      if (choice == DraftChoice.continueCurrent) {
        openEditor(draft.id);
        return;
      }
    } else if (confirm != null && !await confirm()) {
      return;
    }

    // Сначала собираем новую, потом одной записью меняем черновик на неё:
    // при любой ошибке прежняя тренировка остаётся на месте
    final workout = await build();
    if (workout == null) return;
    await service.saveNewDraft(workout, replaceDraftId: draft?.id);
    if (!context.mounted) return;

    if (createdMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(createdMessage),
          backgroundColor: AppColors.success,
        ),
      );
    }
    openEditor(workout.id);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${'workout.error'.tr()}: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  } finally {
    _starting = false;
  }
}

// «Повторить» тренировку — одинаково в Истории, на Главной и в деталях
Future<void> repeatWorkout(
  BuildContext context,
  String workoutId, {
  Future<bool> Function()? confirm,
  String? createdMessage,
  bool replacePage = false,
  VoidCallback? onEditorClosed,
}) =>
    startWorkout(
      context,
      build: () => WorkoutService()
          .buildRepeatWorkout(workoutId, muscleText: workoutMuscleText),
      confirm: confirm,
      repeatOfId: workoutId,
      createdMessage: createdMessage,
      replacePage: replacePage,
      onEditorClosed: onEditorClosed,
    );

// Текст группы мышц для снимка Exercise.targetMuscle
String workoutMuscleText(String key) => 'workout.muscle_$key'.tr();

// Диалог «У вас уже идёт тренировка»
Future<DraftChoice?> showWorkoutInProgressDialog(
    BuildContext context, Workout draft) {
  final date = DateTime.tryParse(draft.date);
  return showDialog<DraftChoice>(
    context: context,
    builder: (context) => AppDialog(
      title: 'workout.draft_exists_title'.tr(),
      icon: Icons.fitness_center,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            draft.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 2),
          Text(
            date != null ? DateFormat('dd.MM.yyyy').format(date) : draft.date,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Text(
            'workout.draft_exists_sets'
                .tr(namedArgs: {'count': '${draft.doneSetsCount}'}),
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Text(
            'workout.draft_exists_warning'.tr(),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        ],
      ),
      // Кнопки одна под другой: длинные подписи не влезают в ряд
      actions: [
        SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppDialogConfirmButton(
                label: 'workout.draft_exists_continue'.tr(),
                onPressed: () =>
                    Navigator.pop(context, DraftChoice.continueCurrent),
              ),
              AppDialogConfirmButton(
                label: 'workout.draft_exists_replace'.tr(),
                color: AppColors.danger,
                onPressed: () => Navigator.pop(context, DraftChoice.replace),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
