import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import '../services/workout_service.dart';
import '../services/body_weight_service.dart';
import '../services/backup_service.dart';
import '../models/workout_models.dart';
import '../models/body_weight_entry.dart';
import 'workout_editor_page.dart';
import '../theme/app_colors.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_dialog.dart';
import '../widgets/tab_visibility.dart';
import '../widgets/start_workout.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  // Месяц, с которого открывается календарь; null — текущий. Только для тестов.
  @visibleForTesting
  static DateTime? initialMonth;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with ReloadWhenVisible {
  final _service = WorkoutService();
  final _bodyWeightService = BodyWeightService();

  List<Workout> _completedWorkouts = [];
  Workout? _currentWorkout;
  BodyWeightEntry? _todayWeight;
  bool _isLoading = true;

  // Текущий месяц на календаре
  DateTime _calendarMonth = HomePage.initialMonth ?? DateTime.now();
  String _selectedColor = '#F97316'; // оранжевый по умолчанию
  List<String> _selectedMuscleGroups = [];

  final _newWorkoutNameController = TextEditingController();

  // Цвета для тренировок — такие же как в графике объёма
  final List<Color> _workoutColors = [
    const Color(0xFFF97316), // оранжевый
    const Color(0xFF34D399), // зелёный
    const Color(0xFF60A5FA), // голубой
    const Color(0xFFF472B6), // розовый
    const Color(0xFFA78BFA), // фиолетовый
    const Color(0xFFFBBF24), // жёлтый
  ];

// Map: название тренировки → цвет
  Map<String, Color> _nameColors = {};

// Map: дата → тренировка (для быстрого поиска)
  Map<String, Workout> _workoutByDate = {};

  @override
  void initState() {
    super.initState();
    _loadData();
    _service.dataChanged.addListener(onWorkoutDataChanged);
  }

  @override
  void dispose() {
    _service.dataChanged.removeListener(onWorkoutDataChanged);
    _newWorkoutNameController.dispose();
    super.dispose();
  }

  // Изменение данных: видимая вкладка перечитывает сразу, скрытая — при показе
  @override
  void reloadVisibleData() => _loadData(showSpinner: false);

  Future<void> _loadData({bool showSpinner = true}) async {
    if (showSpinner) setState(() => _isLoading = true);
    final workouts = await _service.getCompletedWorkouts();
    final draft = await _service.getDraftWorkout();
    final todayWeight = await _bodyWeightService.getTodayEntry();
    // Назначаем цвета уникальным названиям тренировок
    // Назначаем цвета уникальным названиям тренировок
    final Map<String, Color> nameColors = {};
    int colorIndex = 0;
    for (final w in workouts) {
      if (!nameColors.containsKey(w.name)) {
        nameColors[w.name] = _workoutColors[colorIndex % _workoutColors.length];
        colorIndex++;
      }
    }

// Map дата → тренировка
    final Map<String, Workout> workoutByDate = {};
    for (final w in workouts) {
      workoutByDate[w.date] = w;
    }

    if (!mounted) return;
    setState(() {
      _completedWorkouts = workouts;
      _currentWorkout = draft;
      _todayWeight = todayWeight;
      _nameColors = nameColors; // ← добавь
      _workoutByDate = workoutByDate; // ← добавь
      _isLoading = false;
    });
  }

  // Дни в которых были тренировки
  Set<String> get _workoutDays => _completedWorkouts.map((w) => w.date).toSet();

  // Общий объём за всё время — только выполненные подходы (как в «Статистике»)
  double get _totalVolume =>
      _completedWorkouts.fold(0, (sum, w) => sum + w.doneVolume);

  // Общее время за всё время (секунды)
  int get _totalDuration =>
      _completedWorkouts.fold(0, (sum, w) => sum + (w.duration ?? 0));

  String _formatDuration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    if (hours > 0)
      return '${hours}${'workout.hours_short'.tr()} ${minutes}${'workout.minutes_short'.tr()}';
    return '${minutes}${'workout.minutes_short'.tr()}';
  }

  // Заголовок календаря: именительный падеж месяца (LLLL, «Октябрь», а не «октября»)
  // с заглавной буквы — в lv/ru месяцы пишутся со строчной.
  String _monthHeader(BuildContext context) {
    final text = DateFormat('LLLL yyyy', context.locale.languageCode)
        .format(_calendarMonth);
    if (text.isEmpty) return text;
    return text[0].toUpperCase() + text.substring(1);
  }

  String _formatVolume(double kg) {
    if (kg >= 1000)
      return '${(kg / 1000).toStringAsFixed(1)}${'workout.t'.tr()}';
    return '${kg.toStringAsFixed(0)}${'workout.kg'.tr()}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.accent))
            : LayoutBuilder(
                // Обычно страница ровно по высоте экрана и не прокручивается.
                // Прокрутка включается, только если календарь не помещается
                // даже с самыми низкими строками (см. _buildCalendar).
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minHeight: constraints.maxHeight),
                    child: IntrinsicHeight(
                      child: _buildContent(constraints.maxWidth),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildContent(double width) {
    return Column(
      children: [
        // Шапка — фиксированная
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: _buildHeader(),
        ),

        // Виджет веса — фиксированный
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _buildWeightWidget(),
        ),

        const SizedBox(height: 10),

        // Календарь — занимает всё доступное место
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildCalendar(width - 32),
          ),
        ),

        const SizedBox(height: 10),

        // Карточки статистики — фиксированная высота
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: IntrinsicHeight(
            child: _buildStatsRow(width - 32),
          ),
        ),

        // Тренировка идёт (в том числе на паузе) — её показывает
        // ActiveWorkoutBanner, условие то же самое. Кнопка была бы второй
        // такой же, поэтому её место отдаём календарю.
        if (_currentWorkout?.startedAt != null)
          const SizedBox(height: 12)
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: _buildStartButton(),
          ),
      ],
    );
  }

  // Шапка с названием и меню
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.fitness_center,
                  color: Colors.white, size: 22),
            ),
            const SizedBox(width: 10),
            Text(
              'home.title'.tr(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _showAddWeightDialog() async {
    final controller = TextEditingController();

    // Ошибку неверного веса показываем прямо под полем
    String? weightError;

    final result = await showDialog<double>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AppDialog(
          title: 'progress.add_weight_title'.tr(),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: Colors.white, fontSize: 14),
                // Начали печатать — убираем ошибку
                onChanged: (_) {
                  if (weightError != null) {
                    setDialogState(() => weightError = null);
                  }
                },
                decoration: appDialogInputDecoration(
                  labelText: 'progress.weight_kg'.tr(),
                  icon: Icons.monitor_weight,
                  errorText: weightError,
                ),
              ),
            ],
          ),
          actions: [
            AppDialogCancelButton(
              label: 'workout.cancel'.tr(),
              onPressed: () => Navigator.pop(context, null),
            ),
            AppDialogConfirmButton(
              label: 'progress.save_weight'.tr(),
              onPressed: () {
                final weight = double.tryParse(controller.text.trim());
                if (weight == null || weight <= 0) {
                  setDialogState(
                      () => weightError = 'progress.weight_invalid'.tr());
                  return;
                }
                Navigator.pop(context, weight);
              },
            ),
          ],
        ),
      ),
    );

    // Если пользователь ввёл вес — сохраняем
    if (result != null) {
      await _bodyWeightService.saveEntry(result);
      // Перезагружаем данные чтобы график обновился
      await _loadData();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('progress.weight_saved'.tr()),
            backgroundColor: AppColors.success,
          ),
        );
      }
    }
  }

  // Виджет веса тела
  Widget _buildWeightWidget() {
    return GestureDetector(
      onTap: () async {
        await _showAddWeightDialog();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _todayWeight != null
                ? AppColors.bodyWeight.withOpacity(0.4)
                : AppColors.inactive.withOpacity(0.2),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.bodyWeight.withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.monitor_weight,
                  color: AppColors.bodyWeight, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'progress.weight_title'.tr(),
                    style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                        letterSpacing: 1),
                  ),
                  Text(
                    _todayWeight != null
                        ? '${_todayWeight!.weight} ${'workout.kg'.tr()}'
                        : 'progress.no_weight_today'.tr(),
                    style: TextStyle(
                      color: _todayWeight != null
                          ? Colors.white
                          : AppColors.textMuted,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              _todayWeight != null
                  ? 'progress.edit_weight'.tr()
                  : 'progress.add_weight_short'.tr(),
              style: const TextStyle(color: AppColors.bodyWeight, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  // Получить цвет тренировки — из модели или автоматически
  Color _getWorkoutColor(Workout workout) {
    if (workout.color != null && workout.color!.isNotEmpty) {
      return Color(int.parse('0xFF${workout.color!.substring(1)}'));
    }
    // Запасной вариант для старых тренировок без цвета
    return _nameColors[workout.name] ?? const Color(0xFFF97316);
  }

  // Календарь с днями тренировок. Месяц всегда виден целиком: высота строки —
  // обычная (ширина ячейки / 1.1) или меньше, если строкам не хватает места.
  Widget _buildCalendar(double width) {
    final now = DateTime.now();
    final firstDay = DateTime(_calendarMonth.year, _calendarMonth.month, 1);
    final lastDay = DateTime(_calendarMonth.year, _calendarMonth.month + 1, 0);
    int startWeekday = firstDay.weekday - 1;
    final rowCount = ((startWeekday + lastDay.day) / 7).ceil(); // 4, 5 или 6
    final naturalRowHeight = (width - 24) / 7 / 1.1; // 24 — отступы карточки

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          // Заголовок месяца
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left,
                    color: Colors.white, size: 18),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => setState(() {
                  _calendarMonth =
                      DateTime(_calendarMonth.year, _calendarMonth.month - 1);
                }),
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _monthHeader(context),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right,
                    color: Colors.white, size: 18),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => setState(() {
                  _calendarMonth =
                      DateTime(_calendarMonth.year, _calendarMonth.month + 1);
                }),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Дни недели
          Row(
            children: [
              'calendar.mon'.tr(),
              'calendar.tue'.tr(),
              'calendar.wed'.tr(),
              'calendar.thu'.tr(),
              'calendar.fri'.tr(),
              'calendar.sat'.tr(),
              'calendar.sun'.tr(),
            ]
                .map(
                  (day) => Expanded(
                    child: Center(
                      child: Text(day,
                          style: const TextStyle(
                              color: AppColors.textMuted, fontSize: 10)),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 4),

          // Дни месяца — занимают всё оставшееся место
          Expanded(
            child: Column(
              children: [
                for (int row = 0; row < rowCount; row++)
                  // Flexible делит высоту поровну между строками
                  Flexible(
                    child: ConstrainedBox(
                      // Ниже 24 dp (или высоты числа с точкой при крупном
                      // шрифте) строка не сжимается — прокрутится страница
                      constraints: BoxConstraints(
                          minHeight: 24, maxHeight: naturalRowHeight),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (int column = 0; column < 7; column++)
                            Expanded(
                              child: _buildDayCell(
                                  row * 7 + column - startWeekday + 1,
                                  lastDay.day,
                                  now),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // День календаря; вне месяца — пустая ячейка
  Widget _buildDayCell(int day, int daysInMonth, DateTime now) {
    if (day < 1 || day > daysInMonth) return const SizedBox();

    final date =
        DateTime(_calendarMonth.year, _calendarMonth.month, day);
    final dateStr = '${date.year}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${day.toString().padLeft(2, '0')}';

    final isToday = date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;

    final workout = _workoutByDate[dateStr];
    final hasWorkout = workout != null;
    final workoutColor =
        hasWorkout ? _getWorkoutColor(workout) : null;

    return GestureDetector(
      onTap:
          hasWorkout ? () => _showWorkoutDaySheet(workout) : null,
      child: Container(
        margin: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          color: isToday
              ? AppColors.accent
              : hasWorkout
                  ? workoutColor!.withOpacity(0.15)
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: hasWorkout && !isToday
              ? Border.all(color: workoutColor!, width: 1)
              : null,
        ),
        // FittedBox — запас для очень крупного шрифта
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$day',
                style: TextStyle(
                  color: isToday
                      ? Colors.white
                      : hasWorkout
                          ? workoutColor
                          : Colors.white,
                  fontSize: 11,
                  fontWeight: hasWorkout || isToday
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
              if (hasWorkout && !isToday)
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: workoutColor,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // 3 карточки статистики
  Widget _buildStatsRow(double width) {
    final cardSize = (width - 20) / 3; // 20 — два промежутка
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildStatCard(
          size: cardSize,
          icon: Icons.fitness_center,
          color: AppColors.count,
          value: '${_completedWorkouts.length}',
          label: 'home.total_workouts'.tr(),
        ),
        const SizedBox(width: 10),
        _buildStatCard(
          size: cardSize,
          icon: Icons.monitor_weight,
          color: AppColors.volume,
          value: _formatVolume(_totalVolume),
          label: 'workout.total_volume_short'.tr(),
        ),
        const SizedBox(width: 10),
        _buildStatCard(
          size: cardSize,
          icon: Icons.timer,
          color: AppColors.duration,
          value: _totalDuration > 0 ? _formatDuration(_totalDuration) : '—',
          label: 'workout.duration'.tr(),
        ),
      ],
    );
  }

  // Карточка статистики
  Widget _buildStatCard({
    required double size,
    required IconData icon,
    required Color color,
    required String value,
    required String label,
  }) {
    return Expanded(
      child: ConstrainedBox(
        // Квадратные; выше — только если не помещается крупный шрифт
        constraints: BoxConstraints(minHeight: size),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, color: color, size: 14),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // FittedBox — уменьшает текст автоматически
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      style: TextStyle(
                        color: color,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                    ),
                  ),
                  Text(
                    label,
                    style:
                        const TextStyle(color: AppColors.textMuted, fontSize: 9),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Кнопка начать тренировку
  Widget _buildStartButton() {
    final hasDraft = _currentWorkout != null;
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: () async {
          if (hasDraft) {
            if (context.mounted) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) =>
                      WorkoutEditorPage(workoutId: _currentWorkout!.id),
                ),
              ).then((_) => _onEditorClosed());
            }
          } else {
            await startWorkout(
              context,
              build: () async {
                final result = await _showCreateWorkoutDialog();
                if (result == null) return null;
                return _service.buildNewWorkout(
                  name: result['name'] as String,
                  color: result['color'] as String,
                  muscleGroups: result['muscleGroups'] as List<String>,
                );
              },
              onEditorClosed: _onEditorClosed,
            );
          }
        },
        icon: Icon(hasDraft ? Icons.play_arrow : Icons.add_circle, size: 22),
        label: Text(
          (hasDraft ? 'workout.continue_workout' : 'home.start_workout')
              .tr()
              .toUpperCase(),
          style: const TextStyle(
              fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: 1),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor:
              hasDraft ? AppColors.draft : AppColors.active,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
      ),
    );
  }

  // Диалог создания новой тренировки
  Future<Map<String, dynamic>?> _showCreateWorkoutDialog() async {
    _newWorkoutNameController.text = 'workout.new_workout'.tr();
    _selectedColor = '#F97316';
    _selectedMuscleGroups = [];

    // Ошибку пустого названия показываем прямо под полем
    String? nameError;

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AppDialog(
          title: 'workout.create_workout_dialog_title'.tr(),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),

              // Название
              TextField(
                controller: _newWorkoutNameController,
                autofocus: true,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                // Начали печатать — убираем ошибку
                onChanged: (_) {
                  if (nameError != null) {
                    setDialogState(() => nameError = null);
                  }
                },
                decoration: appDialogInputDecoration(
                  labelText: 'workout.workout_name'.tr(),
                  hintText: 'workout.workout_name_hint'.tr(),
                  icon: Icons.fitness_center,
                  errorText: nameError,
                ),
              ),

              const SizedBox(height: 14),

              // Цвет
              Text(
                'workout.color'.tr(),
                style: const TextStyle(
                    color: AppColors.textMuted, fontSize: 11, letterSpacing: 1),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  '#F97316',
                  '#34D399',
                  '#60A5FA',
                  '#F472B6',
                  '#A78BFA',
                  '#FBBF24',
                ].map((color) {
                  final c = Color(int.parse('0xFF${color.substring(1)}'));
                  final isSelected = _selectedColor == color;
                  return GestureDetector(
                    onTap: () => setDialogState(() => _selectedColor = color),
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: isSelected
                            ? Border.all(color: Colors.white, width: 2.5)
                            : null,
                      ),
                      child: isSelected
                          ? const Icon(Icons.check,
                              color: Colors.white, size: 16)
                          : null,
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 14),

              // Группы мышц
              Text(
                'workout.muscle_groups'.tr(),
                style: const TextStyle(
                    color: AppColors.textMuted, fontSize: 11, letterSpacing: 1),
              ),
              const SizedBox(height: 8),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 3,
                childAspectRatio: 1.1,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                children: [
                  ('chest', 'workout.muscle_chest'.tr()),
                  ('back', 'workout.muscle_back'.tr()),
                  ('legs', 'workout.muscle_legs'.tr()),
                  ('shoulders', 'workout.muscle_shoulders'.tr()),
                  ('arms', 'workout.muscle_arms'.tr()),
                  ('abs', 'workout.muscle_abs'.tr()),
                ].map((item) {
                  final key = item.$1;
                  final label = item.$2;
                  final isSelected = _selectedMuscleGroups.contains(key);
                  final accentColor =
                      Color(int.parse('0xFF${_selectedColor.substring(1)}'));

                  return GestureDetector(
                    onTap: () => setDialogState(() {
                      if (isSelected) {
                        _selectedMuscleGroups.remove(key);
                      } else {
                        _selectedMuscleGroups.add(key);
                      }
                    }),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isSelected
                            ? accentColor.withOpacity(0.15)
                            : AppColors.surfaceInset,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              isSelected ? accentColor : Colors.transparent,
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (key != 'full_body')
                            Image.asset(
                              'assets/images/muscles/$key.png',
                              width: 36,
                              height: 36,
                              errorBuilder: (_, __, ___) => Icon(
                                  Icons.fitness_center,
                                  color: isSelected
                                      ? accentColor
                                      : AppColors.textMuted,
                                  size: 24),
                            )
                          else
                            Icon(Icons.accessibility_new,
                                color: isSelected
                                    ? accentColor
                                    : AppColors.textMuted,
                                size: 28),
                          const SizedBox(height: 3),
                          Text(
                            label,
                            style: TextStyle(
                              color: isSelected
                                  ? accentColor
                                  : AppColors.textMuted,
                              fontSize: 9,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            AppDialogCancelButton(
              label: 'workout.cancel'.tr(),
              onPressed: () => Navigator.pop(context, null),
            ),
            AppDialogConfirmButton(
              label: 'workout.create'.tr(),
              onPressed: () {
                final name = _newWorkoutNameController.text.trim();
                if (name.isEmpty) {
                  setDialogState(
                      () => nameError = 'workout.workout_name_required'.tr());
                  return;
                }
                Navigator.pop(context, {
                  'name': name,
                  'color': _selectedColor,
                  'muscleGroups': _selectedMuscleGroups,
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  // Лист с деталями тренировки при нажатии на день в календаре
  void _showWorkoutDaySheet(Workout workout) {
    final color = _getWorkoutColor(workout);

    // Считаем статистику
    final totalSets =
        workout.exercises.fold<int>(0, (sum, e) => sum + e.sets.length);
    // Объём — только выполненные подходы (как в истории и «Статистике»)
    final totalVolume = workout.doneVolume;

    showAppBottomSheet(
      context: context,
      builder: (context) => [
        // Шапка: цвет тренировки, название, дата и бейдж программы
        AppSheetHeader(
          leading: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          title: workout.name,
          bottom: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                workout.date,
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),

              // Бейдж "из программы" — такой же как в истории.
              if (workout.programId != null) ...[
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.program.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: AppColors.program.withOpacity(0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.assignment,
                          color: AppColors.program, size: 10),
                      const SizedBox(width: 4),
                      // Показываем "Название программы · Название дня".
                      // Если по какой-то причине programName не сохранился
                      // (например очень старая тренировка) — используем
                      // только название дня, чтобы не показывать пустоту.
                      Flexible(
                        child: Text(
                          workout.programName != null
                              ? '${workout.programName} · ${workout.programWorkoutName ?? ''}'
                              : workout.programWorkoutName ??
                                  'programs.title'.tr(),
                          style: const TextStyle(
                            color: AppColors.program,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            children: [
              // Статистика
              Row(
                children: [
                  _buildSheetStat(
                      Icons.fitness_center,
                      '${workout.exercises.length}',
                      'history.exercises'.tr(),
                      color),
                  const SizedBox(width: 10),
                  _buildSheetStat(
                      Icons.repeat, '$totalSets', 'history.sets'.tr(), color),
                  const SizedBox(width: 10),
                  _buildSheetStat(
                      Icons.monitor_weight,
                      _formatVolume(totalVolume),
                      'workout.total_volume_short'.tr(),
                      color),
                  if (workout.duration != null) ...[
                    const SizedBox(width: 10),
                    _buildSheetStat(
                        Icons.timer,
                        _formatDuration(workout.duration!),
                        'workout.duration'.tr(),
                        color),
                  ],
                ],
              ),

              const SizedBox(height: 12),

              // Кнопка повторить
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    Navigator.pop(context);
                    await repeatWorkout(this.context, workout.id,
                        onEditorClosed: _onEditorClosed);
                  },
                  icon: const Icon(Icons.repeat, size: 18),
                  label: Text(
                    'workout.repeat_workout'.tr(),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSheetStat(
      IconData icon, String value, String label, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text(
              label,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 9),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  // После кадра и без спиннера — в тот же момент, что и баннер (ReloadWhenVisible).
  // Сразу нельзя: на один кадр не было бы ни кнопки, ни баннера.
  void _onEditorClosed() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadData(showSpinner: false);
    });
  }
}
