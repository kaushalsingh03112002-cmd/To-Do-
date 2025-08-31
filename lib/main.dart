import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lottie/lottie.dart';
import 'task.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  Hive.registerAdapter(TaskAdapter());
  await Hive.openBox<Task>('tasksBox');
  await Hive.openBox('settings');
  runApp(const ToDoApp());
}

class ToDoApp extends StatelessWidget {
  const ToDoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = Hive.box('settings');
    return ValueListenableBuilder(
      valueListenable: settings.listenable(keys: ['darkMode']),
      builder: (context, Box box, _) {
        final isDark = box.get('darkMode', defaultValue: false) as bool;
        return MaterialApp(
          title: 'To-Do',
          debugShowCheckedModeBanner: false,
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: Colors.indigo,
            brightness: Brightness.light,
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: Colors.indigo,
            brightness: Brightness.dark,
          ),
          home: const ToDoScreen(),
        );
      },
    );
  }
}

enum FilterOption { all, pending, completed }
enum SortOption { createdNewest, createdOldest, dueSoonest, dueLatest }

class ToDoScreen extends StatefulWidget {
  const ToDoScreen({super.key});

  @override
  State<ToDoScreen> createState() => _ToDoScreenState();
}

class _ToDoScreenState extends State<ToDoScreen> with TickerProviderStateMixin {
  final TextEditingController _addController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  DateTime? _selectedDueDate;
  late Box<Task> tasksBox;
  late Box settingsBox;
  FilterOption _filter = FilterOption.all;
  SortOption _sort = SortOption.createdNewest;
  String _searchQuery = "";
  late final ConfettiController _confettiCtrl;

  @override
  void initState() {
    super.initState();
    tasksBox = Hive.box<Task>('tasksBox');
    settingsBox = Hive.box('settings');
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.toLowerCase());
    });
    _confettiCtrl = ConfettiController(duration: const Duration(milliseconds: 900));
  }

  @override
  void dispose() {
    _addController.dispose();
    _searchController.dispose();
    _confettiCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDueDate({DateTime? initial}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null) setState(() => _selectedDueDate = picked);
  }

  void _resetDueDateSelection() => setState(() => _selectedDueDate = null);

  void _addTask() {
    final title = _addController.text.trim();
    if (title.isEmpty) return;
    tasksBox.add(Task(title: title, dueDate: _selectedDueDate));
    _addController.clear();
    _resetDueDateSelection();
    HapticFeedback.lightImpact();
  }

  void _editTask(Task task) {
    final controller = TextEditingController(text: task.title);
    DateTime? tempDue = task.dueDate;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          left: 16, right: 16, top: 16,
        ),
        child: StatefulBuilder(
          builder: (context, setStateDialog) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text("Edit Task", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: controller,
                  decoration: const InputDecoration(
                    labelText: "Task title",
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(tempDue != null ? "Due: ${_formatDate(tempDue!)}" : "No due date"),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: tempDue ?? DateTime.now(),
                          firstDate: DateTime(DateTime.now().year - 1),
                          lastDate: DateTime(DateTime.now().year + 5),
                        );
                        if (picked != null) setStateDialog(() => tempDue = picked);
                      },
                      icon: const Icon(Icons.event),
                      label: const Text("Pick"),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: "Clear due date",
                      onPressed: () => setStateDialog(() => tempDue = null),
                      icon: const Icon(Icons.clear),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.save),
                    label: const Text("Save"),
                    onPressed: () {
                      final newTitle = controller.text.trim();
                      if (newTitle.isNotEmpty) task.title = newTitle;
                      task.dueDate = tempDue;
                      task.save();
                      HapticFeedback.selectionClick();
                      Navigator.pop(context);
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _deleteTask(Task task) {
    task.delete();
    HapticFeedback.mediumImpact();
  }

  void _toggleTask(Task task) {
    final wasDone = task.isDone;
    task.isDone = !task.isDone;
    task.save();
    if (!wasDone && task.isDone) {
      // Completed now
      HapticFeedback.heavyImpact();
      _confettiCtrl.play();
    } else {
      HapticFeedback.lightImpact();
    }
  }

  List<Task> _getPreparedTasks(Box<Task> box) {
    List<Task> list = box.values.toList();
    // Filter
    list = switch (_filter) {
      FilterOption.pending => list.where((t) => !t.isDone).toList(),
      FilterOption.completed => list.where((t) => t.isDone).toList(),
      FilterOption.all => list,
    };
    // Search
    if (_searchQuery.isNotEmpty) {
      list = list.where((t) => t.title.toLowerCase().contains(_searchQuery)).toList();
    }
    // Sort
    int cmpDateNullsLast(DateTime? a, DateTime? b) {
      if (a == null && b == null) return 0;
      if (a == null) return 1;
      if (b == null) return -1;
      return a.compareTo(b);
    }
    switch (_sort) {
      case SortOption.createdNewest:
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
      case SortOption.createdOldest:
        list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        break;
      case SortOption.dueSoonest:
        list.sort((a, b) => cmpDateNullsLast(a.dueDate, b.dueDate));
        break;
      case SortOption.dueLatest:
        list.sort((a, b) => cmpDateNullsLast(b.dueDate, a.dueDate));
        break;
    }
    return list;
  }

  bool _isOverdue(Task t) {
    if (t.isDone) return false;
    if (t.dueDate == null) return false;
    final now = DateTime.now();
    final due = DateTime(t.dueDate!.year, t.dueDate!.month, t.dueDate!.day);
    final today = DateTime(now.year, now.month, now.day);
    return due.isBefore(today);
  }

  String _formatDate(DateTime date) {
    return "${date.day.toString().padLeft(2, '0')}/"
        "${date.month.toString().padLeft(2, '0')}/"
        "${date.year}";
  }

  @override
  Widget build(BuildContext context) {
    final isDark = settingsBox.get('darkMode', defaultValue: false) as bool;
    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: const Text("To-Do"),
            flexibleSpace: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            actions: [
              IconButton(
                tooltip: isDark ? "Light mode" : "Dark mode",
                icon: Icon(isDark ? Icons.dark_mode : Icons.light_mode, color: Colors.white),
                onPressed: () {
                  final newVal = !isDark;
                  settingsBox.put('darkMode', newVal);
                  HapticFeedback.selectionClick();
                },
              ),
              PopupMenuButton<FilterOption>(
                tooltip: "Filter",
                icon: const Icon(Icons.filter_list, color: Colors.white),
                initialValue: _filter,
                onSelected: (val) => setState(() => _filter = val),
                itemBuilder: (context) => const [
                  PopupMenuItem(value: FilterOption.all, child: Text("All")),
                  PopupMenuItem(value: FilterOption.pending, child: Text("Pending")),
                  PopupMenuItem(value: FilterOption.completed, child: Text("Completed")),
                ],
              ),
              PopupMenuButton<SortOption>(
                tooltip: "Sort",
                icon: const Icon(Icons.sort, color: Colors.white),
                initialValue: _sort,
                onSelected: (val) => setState(() => _sort = val),
                itemBuilder: (context) => const [
                  PopupMenuItem(value: SortOption.createdNewest, child: Text("Created: Newest")),
                  PopupMenuItem(value: SortOption.createdOldest, child: Text("Created: Oldest")),
                  PopupMenuItem(value: SortOption.dueSoonest, child: Text("Due: Soonest")),
                  PopupMenuItem(value: SortOption.dueLatest, child: Text("Due: Latest")),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              // Search
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: "Search tasks...",
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.grey.withOpacity(0.08),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              // Add row with due date
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _addController,
                        decoration: const InputDecoration(
                          hintText: "New task",
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDueDate(),
                        icon: const Icon(Icons.event),
                        label: Text(
                          _selectedDueDate != null ? _formatDate(_selectedDueDate!) : "Due date",
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _addTask,
                      icon: const Icon(Icons.add),
                      label: const Text("Add"),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: tasksBox.listenable(),
                  builder: (context, Box<Task> box, _) {
                    final list = _getPreparedTasks(box);

                    if (list.isEmpty) {
                      // Lottie empty state
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Lottie.network(
                              'https://assets1.lottiefiles.com/packages/lf20_jtbfg2nb.json',
                              width: 175,
                            ),
                            const SizedBox(height: 10),
                            const Text("No tasks yet — add one!", style: TextStyle(fontSize: 15)),
                          ],
                        ),
                      );
                    }


                    return AnimationLimiter(
                      child: ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (context, index) {
                          final task = list[index];
                          final overdue = _isOverdue(task);
                          return AnimationConfiguration.staggeredList(
                            position: index,
                            duration: const Duration(milliseconds: 400),
                            child: SlideAnimation(
                              verticalOffset: 20,
                              child: FadeInAnimation(
                                child: _AnimatedTaskTile(
                                  task: task,
                                  overdue: overdue,
                                  onToggle: () => _toggleTask(task),
                                  onEdit: () => _editTask(task),
                                  onDelete: () => _deleteTask(task),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        // Confetti overlay
        IgnorePointer(
          child: Align(
            alignment: const Alignment(0, -0.3),
            child: ConfettiWidget(
              confettiController: _confettiCtrl,
              blastDirectionality: BlastDirectionality.explosive,
              numberOfParticles: 30,
              gravity: 0.7,
              shouldLoop: false,
            ),
          ),
        ),
      ],
    );
  }
}

class _AnimatedTaskTile extends StatefulWidget {
  final Task task;
  final bool overdue;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  const _AnimatedTaskTile({
    required this.task,
    required this.overdue,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<_AnimatedTaskTile> createState() => _AnimatedTaskTileState();
}

class _AnimatedTaskTileState extends State<_AnimatedTaskTile> with SingleTickerProviderStateMixin {
  late final AnimationController _checkCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: widget.task.isDone ? 1.0 : 0.0,
  );

  @override
  void didUpdateWidget(covariant _AnimatedTaskTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.task.isDone != oldWidget.task.isDone) {
      if (widget.task.isDone) {
        _checkCtrl.forward();
      } else {
        _checkCtrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _checkCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cardGradient = widget.task.isDone
        ? const LinearGradient(colors: [Color(0xFFE5E7EB), Color(0xFFF3F4F6)])
        : const LinearGradient(colors: [Color(0xFFEEF2FF), Color(0xFFEDE9FE)]);

    return Dismissible(
      key: ValueKey(widget.task.key),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => widget.onDelete(),
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.red.shade400,
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          gradient: cardGradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          leading: GestureDetector(
            onTap: widget.onToggle,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 26,
              width: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: widget.task.isDone ? Colors.green : Colors.grey,
                  width: 2,
                ),
                color: widget.task.isDone ? Colors.green.withOpacity(0.1) : Colors.transparent,
              ),
              child: ScaleTransition(
                scale: Tween(begin: 0.0, end: 1.0).animate(_checkCtrl),
                child: const Icon(Icons.check, size: 18, color: Colors.green),
              ),
            ),
          ),
          title: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            style: TextStyle(
              fontSize: 16,
              decoration: widget.task.isDone ? TextDecoration.lineThrough : TextDecoration.none,
              color: widget.task.isDone
                  ? Colors.grey
                  : (widget.overdue ? Colors.red.shade700 : Colors.black87),
              fontWeight: widget.overdue && !widget.task.isDone ? FontWeight.w600 : FontWeight.w500,
            ),
            child: Text(widget.task.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          subtitle: Row(
            children: [
              Text("Created: ${_formatDate(widget.task.createdAt)}"),
              const SizedBox(width: 10),
              Text(widget.task.dueDate != null ? "Due: ${_formatDate(widget.task.dueDate!)}" : "No due date"),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: "Edit",
                icon: const Icon(Icons.edit),
                onPressed: widget.onEdit,
              ),
              IconButton(
                tooltip: "Delete",
                icon: const Icon(Icons.delete_outline),
                onPressed: widget.onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    return "${date.day.toString().padLeft(2, '0')}/"
        "${date.month.toString().padLeft(2, '0')}/"
        "${date.year}";
  }
}