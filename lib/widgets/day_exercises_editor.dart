import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import '../models/program_models.dart';
import '../theme/app_colors.dart';
import 'exercise_actions_menu.dart';
import 'exercise_display.dart';
import 'exercise_info_button.dart';
import 'exercise_plan_editor.dart';

// Список упражнений в диалоге дня программы (создание программы и её
// просмотр): название, ⓘ, меню ⋮ (вверх / вниз / удалить), ниже — план.
// Меняет переданный список прямо на месте: это копия дня, поэтому «Отмена»
// диалога ничего не сохраняет.
// Удаление — без вопроса, с «Вернуть» строкой на месте удалённого
// (SnackBar оказался бы за фоном диалога).
class DayExercisesEditor extends StatefulWidget {
  final List<ProgramExercise> exercises;

  const DayExercisesEditor({super.key, required this.exercises});

  @override
  State<DayExercisesEditor> createState() => _DayExercisesEditorState();
}

class _DayExercisesEditorState extends State<DayExercisesEditor> {
  // Последнее удалённое упражнение и его место — для «Вернуть»
  ProgramExercise? _removed;
  int _removedIndex = 0;

  List<ProgramExercise> get _list => widget.exercises;

  void _move(ProgramExercise ex, int delta) {
    final from = _list.indexOf(ex);
    final to = from + delta;
    if (from == -1 || to < 0 || to >= _list.length) return;
    setState(() {
      _list.removeAt(from);
      _list.insert(to, ex);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final rowContext = GlobalObjectKey(ex).currentContext;
      if (rowContext != null) keepCardVisible(rowContext);
    });
  }

  void _delete(ProgramExercise ex) {
    final index = _list.indexOf(ex);
    if (index == -1) return;
    setState(() {
      _list.removeAt(index);
      _removed = ex;
      _removedIndex = index;
    });
  }

  void _undoDelete() {
    setState(() {
      _list.insert(_removedIndex.clamp(0, _list.length), _removed!);
      _removed = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      for (var i = 0; i < _list.length; i++) _buildRow(_list[i], i),
    ];
    if (_removed != null) {
      rows.insert(_removedIndex.clamp(0, rows.length), _buildUndoRow());
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: rows,
    );
  }

  Widget _buildRow(ProgramExercise ex, int index) {
    final name = programExerciseDisplayName(context, ex);
    return Container(
      // Ключ — само упражнение: при перемещении поля плана остаются при нём
      key: GlobalObjectKey(ex),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 4, 8, 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceInset,
        borderRadius: BorderRadius.circular(8),
      ),
      // Первая строка — название, ниже — подходы и «повторы от — до»
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
              ExerciseInfoButton(templateId: ex.templateId, name: ex.name),
              ExerciseMenuButton(
                title: name,
                onMoveUp: index > 0 ? () => _move(ex, -1) : null,
                onMoveDown:
                    index < _list.length - 1 ? () => _move(ex, 1) : null,
                onDelete: () => _delete(ex),
              ),
            ],
          ),
          ExercisePlanEditor(exercise: ex),
        ],
      ),
    );
  }

  // «Упражнение удалено   Вернуть» (не «Отменить» — так называется кнопка диалога)
  Widget _buildUndoRow() {
    return Padding(
      padding: const EdgeInsets.only(left: 10, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'workout.exercise_deleted'.tr(),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: _undoDelete,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accent,
              minimumSize: const Size(48, 48),
            ),
            child: Text('programs.restore_exercise'.tr(),
                style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
