import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:easy_localization/easy_localization.dart';
import '../theme/app_colors.dart';
import 'app_bottom_sheet.dart';

// Кнопка ⋮ на строке упражнения (зона нажатия 48×48). Открывает нижнее меню
// «Переместить вверх / вниз», «Удалить упражнение» — одно и то же в редакторе
// тренировки и в диалоге дня программы.
// onMoveUp / onMoveDown == null — пункт неактивен (первое / последнее).
class ExerciseMenuButton extends StatelessWidget {
  final String title; // название упражнения — шапка меню
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onDelete;

  const ExerciseMenuButton({
    super.key,
    required this.title,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () => _showMenu(context),
      icon: const Icon(Icons.more_vert, size: 20),
      color: AppColors.iconNeutral,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      tooltip: 'workout.exercise_menu'.tr(),
    );
  }

  void _showMenu(BuildContext context) {
    // Меню может открыться поверх диалога с полем ввода — убираем клавиатуру,
    // иначе она закрыла бы лист
    FocusManager.instance.primaryFocus?.unfocus();
    showAppBottomSheet<void>(
      context: context,
      builder: (sheetContext) => [
        AppSheetHeader(
          leading: const Icon(Icons.fitness_center,
              color: AppColors.accent, size: 20),
          title: title,
        ),
        _item(sheetContext, Icons.arrow_upward, 'workout.move_up'.tr(),
            onMoveUp),
        _item(sheetContext, Icons.arrow_downward, 'workout.move_down'.tr(),
            onMoveDown),
        _item(sheetContext, Icons.delete, 'workout.delete_exercise'.tr(),
            onDelete,
            danger: true),
      ],
    );
  }

  Widget _item(BuildContext sheetContext, IconData icon, String label,
      VoidCallback? onTap,
      {bool danger = false}) {
    final enabled = onTap != null;
    return ListTile(
      enabled: enabled,
      leading: Icon(icon,
          color: !enabled
              ? AppColors.inactive.withValues(alpha: 0.5)
              : danger
                  ? AppColors.danger
                  : AppColors.accent),
      title: Text(label,
          style: TextStyle(
              color: !enabled
                  ? AppColors.textMuted.withValues(alpha: 0.5)
                  : danger
                      ? AppColors.danger
                      : Colors.white)),
      onTap: enabled
          ? () {
              Navigator.pop(sheetContext);
              onTap();
            }
          : null,
    );
  }
}

// Прокрутить список так, чтобы перемещённая карточка осталась на экране.
// Уже видна (хотя бы её верх с названием) — ничего не делаем.
void keepCardVisible(BuildContext cardContext) {
  const headerHeight = 64.0; // столько сверху карточки должно быть видно
  final box = cardContext.findRenderObject();
  final position = Scrollable.maybeOf(cardContext)?.position;
  if (box is! RenderBox || !box.hasSize || position == null) return;

  final viewport = RenderAbstractViewport.of(box);
  // Смещение, при котором верх карточки стоит у верхнего края списка
  final top = viewport.getOffsetToReveal(box, 0).offset;
  final height = position.viewportDimension;
  double? target;
  if (top < position.pixels) {
    target = top;
  } else if (top + headerHeight > position.pixels + height) {
    // Показываем карточку целиком, а если не помещается — с её начала
    target = top - (height - box.size.height).clamp(0.0, height);
  }
  if (target == null) return;
  position.animateTo(
    target.clamp(position.minScrollExtent, position.maxScrollExtent),
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeOut,
  );
}
