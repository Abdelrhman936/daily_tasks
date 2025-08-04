import 'dart:async';
import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzData;
import 'dart:io';
import 'dart:convert';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
Future<void> initializeNotifications() async {
  const AndroidInitializationSettings initializationSettingsAndroid =
      AndroidInitializationSettings('@mipmap/ic_launcher');
  const InitializationSettings initializationSettings = InitializationSettings(
    android: initializationSettingsAndroid,
  );
  tz.initializeTimeZones();
  await flutterLocalNotificationsPlugin.initialize(initializationSettings);
}
class NotificationService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();
  static Future<void> initialize() async {
    tzData.initializeTimeZones();
    final InitializationSettings settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );
    await _notificationsPlugin.initialize(settings);
  }
  static Future<void> scheduleWeeklyNotification({
    required int id,
    required String title,
    required String body,
    required int day,
    required TimeOfDay time,
  }) async {
    final now = tz.TZDateTime.now(tz.local);
    var scheduledDate = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      time.hour,
      time.minute,
    );
    while (scheduledDate.weekday % 7 != day) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }
    await _notificationsPlugin.zonedSchedule(
      id,
      title,
      body,
      scheduledDate,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'habit_channel',
          'Habit Reminders',
          importance: Importance.max,
          priority: Priority.high,
        ),
      ),
      androidAllowWhileIdle: true,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
    );
  }
}
Future<void> exportData() async {
  var status = await Permission.storage.request();
  if (!status.isGranted) {
    print("Permission denied");
    return;
  }
  final habitsBox = await Hive.openBox('habitsBox');
  final tasksBox = await Hive.openBox('tasksBox');
  final habitsData = habitsBox.values.map((e) => e.toJson()).toList();
  final tasksData = tasksBox.values.map((e) => e.toJson()).toList();
  final exportData = {
    'habits': habitsData,
    'tasks': tasksData,
  };
  final jsonString = jsonEncode(exportData);
  final downloadDir = Directory('/storage/emulated/0/Download');
  final file = File('${downloadDir.path}/DailyTasksBackup.json');
  await file.writeAsString(jsonString);
  print("Export successful to ${file.path}");
}
Future<void> importData() async {
  try {
    final filePath = '/storage/emulated/0/Download/DailyTasksBackup.json';
    final file = File(filePath);
    if (await file.exists()) {
      final content = await file.readAsString();
      final data = json.decode(content);
      final tasksBox = await Hive.openBox<Task>('tasks');
      final habitsBox = await Hive.openBox<Habit>('habits');
      final List tasks = data['tasks'] ?? [];
      for (var task in tasks) {
        tasksBox.add(Task.fromJson(task));
      }
      final List habits = data['habits'] ?? [];
      for (var habit in habits) {
        habitsBox.add(Habit.fromJson(habit));
      }
      print('Data imported successfully!');
    } else {
      print('Backup file not found');
    }
  } catch (e) {
    print('Error importing data: $e');
  }
}
class ThemeNotifier extends ValueNotifier<ThemeMode> {
  ThemeNotifier() : super(ThemeMode.light);

  void toggleTheme(bool isDark) async {
    value = isDark ? ThemeMode.dark : ThemeMode.light;
    final box = Hive.box('settingsBox');
    await box.put('theme', isDark ? 'dark' : 'light');
  }
}
final ThemeNotifier themeNotifier = ThemeNotifier();
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  await initializeNotifications();
  Hive.registerAdapter(TaskAdapter());
  await Hive.openBox<Task>('tasks');
  Hive.registerAdapter(HabitAdapter());
  await Hive.openBox<Habit>('habits');
  await Hive.openBox('settingsBox');
  final savedTheme = Hive.box('settingsBox').get('theme', defaultValue: 'light');
  final ThemeMode initialMode = savedTheme == 'dark' ? ThemeMode.dark : ThemeMode.light;
  runApp(MyApp(initialMode));
}
class MyApp extends StatelessWidget {
  final ThemeMode initialMode;
  MyApp(this.initialMode);
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: themeNotifier..value = initialMode,
      builder: (context, ThemeMode currentMode, _) {
        return MaterialApp(
          title: 'Daily Tasks',
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: currentMode,
          debugShowCheckedModeBanner: false,
          home: MainPage(),
        );
      },
    );
  }
}
@HiveType(typeId: 0)
class Task extends HiveObject {
  @HiveField(0)
  String title;
  @HiveField(1)
  String note;
  @HiveField(2)
  bool isCompleted;
  @HiveField(3)
  DateTime createdAt;
  @HiveField(4)
  bool isPending;
  @HiveField(5)
  DateTime date;
  @HiveField(6)
  DateTime? reminderTime;
  @HiveField(7)
  bool hasReminder;
  Task({
    required this.title,
    required this.note,
    required this.date,
    this.isCompleted = false,
    DateTime? createdAt,
    this.hasReminder = false,
    this.reminderTime,
    this.isPending = false,
  }) : this.createdAt = createdAt ?? DateTime.now();
  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'note': note,
      'isCompleted': isCompleted,
      'createdAt': createdAt.toIso8601String(),
      'isPending': isPending,
      'date': date.toIso8601String(),
      'reminderTime': reminderTime,
      'hasReminder': hasReminder
    };
  }
  factory Task.fromJson(Map<String, dynamic> json) {
    return Task(
      title: json['title'],
      note: json['note'],
      isCompleted: json['isCompleted'],
      reminderTime: json['reminderTime'] != null
          ? DateTime.parse(json['reminderTime'])
          : null,
      createdAt : json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : null,
      isPending: json['isPending'],
      date : json['date'],
      hasReminder: json['hasReminder'],
    );
  }
}
class TaskAdapter extends TypeAdapter<Task> {
  @override
  final int typeId = 0;
  @override
  Task read(BinaryReader reader) {
    return Task(
      title: reader.readString(),
      note: reader.readString(),
      isCompleted: reader.readBool(),
      createdAt: DateTime.parse(reader.readString()),
      isPending: reader.readBool(),
      date: DateTime.parse(reader.readString()),
    );
  }
  @override
  void write(BinaryWriter writer, Task obj) {
    writer.writeString(obj.title);
    writer.writeString(obj.note);
    writer.writeBool(obj.isCompleted);
    writer.writeString(obj.createdAt.toIso8601String());
    writer.writeBool(obj.isPending);
    writer.writeString(obj.date.toIso8601String());
  }
}
@HiveType(typeId: 1)
class Habit extends HiveObject {
  @HiveField(0)
  String title;
  @HiveField(1)
  String description;
  @HiveField(2)
  List<int> activeDays;
  @HiveField(3)
  bool isCompletedToday;
  @HiveField(4)
  DateTime createdDate;
  @HiveField(5)
  DateTime? reminderTime;
  @HiveField(6)
  bool hasReminder;
  Habit({
    required this.title,
    this.description = '',
    required this.activeDays,
    this.isCompletedToday = false,
    DateTime? createdDate,
    this.reminderTime,
    this.hasReminder = false,
  }) : createdDate = createdDate ?? DateTime.now();
  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'description': description,
      'isCompletedToday': isCompletedToday,
      'createdDate': createdDate.toIso8601String(),
      'reminderTime': reminderTime?.toIso8601String(),
      'hasReminder': hasReminder,
    };
  }
  factory Habit.fromJson(Map<String, dynamic> json) {
    return Habit(
      title: json['title'],
      description: json['description'],
      isCompletedToday: json['isCompletedToday'],
      createdDate: DateTime.parse(json['createdDate']),
      reminderTime: json['reminderTime'] != null
          ? DateTime.parse(json['reminderTime'])
          : null,
      hasReminder: json['hasReminder'],
      activeDays: json['activeDays']
    );
  }
}
class HabitAdapter extends TypeAdapter<Habit> {
  @override
  final int typeId = 1;
  @override
  Habit read(BinaryReader reader) {
    return Habit(
      title: reader.readString(),
      description: reader.readString(),
      activeDays: reader.readList().cast<int>(),
      isCompletedToday: reader.readBool(),
      createdDate: DateTime.fromMillisecondsSinceEpoch(reader.readInt()),
    );
  }
  @override
  void write(BinaryWriter writer, Habit obj) {
    writer.writeString(obj.title);
    writer.writeString(obj.description);
    writer.writeList(obj.activeDays);
    writer.writeBool(obj.isCompletedToday);
    writer.writeInt(obj.createdDate.millisecondsSinceEpoch);
  }
}
class MainPage extends StatefulWidget {
  final DateTime? selectedDate;
  MainPage({this.selectedDate});
  @override
  _MainPageState createState() => _MainPageState();
}
class _MainPageState extends State<MainPage> {
  late Box<Task> taskBox;
  late Box<Habit> habitBox;
  late DateTime _currentDate;
  @override
  void initState() {
    super.initState();
    taskBox = Hive.box<Task>('tasks');
    habitBox = Hive.box<Habit>('habits');
    _currentDate = widget.selectedDate ?? DateTime.now();
  }
  String getFormattedTitle() {
    final today = DateTime.now();
    if (_isSameDay(today, _currentDate)) {
      return 'Today';
    } else {
      return DateFormat('EEEE, dd/MM/yyyy').format(_currentDate);
    }
  }
  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
  Widget _buildTaskTile(Task task) {
    return ListTile(
      title: Text(
        task.title,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              decoration: task.isCompleted ? TextDecoration.lineThrough : null,
            ),
      ),
      subtitle: Text("(Task)", style: Theme.of(context).textTheme.bodySmall),
      leading: Checkbox(
        value: task.isCompleted,
        onChanged: (value) {
          setState(() {
            task.isCompleted = value ?? false;
            task.save();
          });
        },
        activeColor: Colors.green[700],
        checkColor: Colors.white,
        hoverColor: Colors.white,
      ),
    );
  }
  Widget _buildHabitTile(Habit habit) {
    return ListTile(
      title: Text(
        habit.title,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              decoration: habit.isCompletedToday ? TextDecoration.lineThrough : null,
            ),
      ),
      subtitle: Text("(Habit)", style: Theme.of(context).textTheme.bodySmall),
      leading: Checkbox(
        value: habit.isCompletedToday,
        onChanged: (value) {
          setState(() {
            habit.isCompletedToday = value ?? false;
            habit.save();
          });
        },
        activeColor: Colors.green[700],
        checkColor: Colors.white,
        hoverColor: Colors.white,
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(getFormattedTitle()),
        actions: [
          IconButton(
            icon: Icon(Icons.calendar_today, size: 20),
            onPressed: () async {
              final selected = await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => CalendarPage()),
              );
              if (selected != null && selected is DateTime) {
                setState(() {
                  _currentDate = selected;
                });
              }
            },
          ),
        ],
      ),
      drawer: Drawer(
        child: Column(
          children: [
            DrawerHeader(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Daily Tasks',
                    style: theme.textTheme.headlineSmall,
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Organize Your Tasks And Habits',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  DrawerButton(
                    icon: Icons.library_add_check_outlined,
                    label: 'Tasks',
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => TasksPage()));
                    },
                  ),
                  DrawerButton(
                    icon: Icons.cached_rounded,
                    label: 'Habits',
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => HabitsPage()));
                    },
                  ),
                  DrawerButton(
                    icon: Icons.alarm_rounded,
                    label: 'Timer',
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => TimerPage()));
                    },
                  ),
                  DrawerButton(
                    icon: Icons.settings,
                    label: 'Settings',
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => SettingsPage()));
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: ValueListenableBuilder(
        valueListenable: taskBox.listenable(),
        builder: (context, Box<Task> taskBox, _) {
          return ValueListenableBuilder(
            valueListenable: habitBox.listenable(),
            builder: (context, Box<Habit> habitBox, _) {
              final tasksForDate = taskBox.values.where((task) {
                return _isSameDay(task.date, _currentDate);
              }).toList();
              final habitsForToday = habitBox.values.where((habit) {
                return habit.activeDays.contains(_currentDate.weekday % 7);
              }).toList();
              final allItems = [...habitsForToday, ...tasksForDate];
              if (allItems.isEmpty) {
                return Center(
                  child: Text(
                    'No tasks or habits for this day.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.disabledColor),
                  ),
                );
              }
              return ListView.separated(
                itemCount: allItems.length,
                itemBuilder: (context, index) {
                  final item = allItems[index];
                  if (item is Task) return _buildTaskTile(item);
                  if (item is Habit) return _buildHabitTile(item);
                  return SizedBox.shrink();
                },
                separatorBuilder: (context, index) => Divider(
                  color: theme.dividerColor,
                  thickness: 1,
                  indent: 16,
                  endIndent: 16,
                ),
              );
            },
          );
        },
      ),
    );
  }
}
class DrawerButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const DrawerButton({
    required this.icon,
    required this.label,
    required this.onTap,
    Key? key,
  }) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final iconColor = Theme.of(context).iconTheme.color;
    final textColor = Theme.of(context).textTheme.bodyLarge?.color;
    return ListTile(
      leading: Icon(icon, color: iconColor, size: 20),
      title: Text(
        label,
        style: TextStyle(color: textColor, fontSize: 14),
      ),
      onTap: onTap,
    );
  }
}
class HabitsPage extends StatefulWidget {
  @override
  _HabitsPageState createState() => _HabitsPageState();
}
class _HabitsPageState extends State<HabitsPage> {
  late Box<Habit> habitBox;
  late DateTime currentDate;
  @override
  void initState() {
    super.initState();
    habitBox = Hive.box<Habit>('habits');
    currentDate = DateTime.now();
  }
  String _getDaysText(List<int> activeDays) {
    const daysMap = {
      1: 'Mon',
      2: 'Tue',
      3: 'Wed',
      4: 'Thu',
      5: 'Fri',
      6: 'Sat',
      7: 'Sun',
    };
    if (activeDays.isEmpty) return 'No days selected';
    return activeDays.map((day) => daysMap[day] ?? '').join(', ');
  }
  @override
  Widget build(BuildContext context) {
    final allHabits = habitBox.values.toList();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('Habits'),
        leading: IconButton(icon: Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context))
      ),
      body: allHabits.isEmpty
          ? Center(
              child: Text(
                'No habits.',
                style: theme.textTheme.bodyLarge!.copyWith(color: theme.colorScheme.onBackground.withOpacity(0.5)),
              ),
            )
          : ListView.builder(
              itemCount: allHabits.length,
              itemBuilder: (context, index) {
                final habit = allHabits[index];
                return Card(
                  color: theme.cardColor,
                  child: ListTile(
                    leading: Checkbox(
                      value: habit.isCompletedToday,
                      onChanged: (value) {
                        setState(() {
                          habit.isCompletedToday = value ?? false;
                          habit.save();
                        });
                      },
                      activeColor: Colors.green[700],
                      checkColor: Colors.white,
                      hoverColor: Colors.white,
                    ),
                    title: Text(
                      habit.title,
                      style: theme.textTheme.bodyLarge!.copyWith(
                        decoration: habit.isCompletedToday ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    subtitle: Text(
                      _getDaysText(habit.activeDays),
                      style: theme.textTheme.bodySmall,
                    ),
                    trailing: IconButton(
                      icon: Icon(Icons.keyboard_control, color: theme.iconTheme.color),
                      onPressed: () async {
                        final result = await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => EditHabitPage(habit: habit),
                          ),
                        );
                        if (result == 'deleted') {
                          setState(() {
                            allHabits.remove(habit);
                          });
                        }
                      },
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final result = await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => NewHabitPage(),
            ),
          );
          if (result != null) {
            setState(() {});
          }
        },
        child: Icon(Icons.add),
        foregroundColor: Colors.white,
        backgroundColor: Colors.grey[800],
      ),
    );
  }
}
class NewHabitPage extends StatefulWidget {
  @override
  _NewHabitPageState createState() => _NewHabitPageState();
}
class _NewHabitPageState extends State<NewHabitPage> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  List<int> activeDays = [];
  TimeOfDay? reminderTime;
  DateTime? _selectedReminderTime;
  void _toggleDay(int dayIndex) {
    setState(() {
      if (activeDays.contains(dayIndex)) {
        activeDays.remove(dayIndex);
      } else {
        activeDays.add(dayIndex);
      }
    });
  }
  @override
  Widget build(BuildContext context) {
    final days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('New Habit')),
      body: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _titleController,
              decoration: InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
              ),
            ),
            SizedBox(height: 16),
            TextField(
              controller: _descriptionController,
              decoration: InputDecoration(
                labelText: 'Description',
                border: OutlineInputBorder(),
              ),
            ),
            SizedBox(height: 16),
            Text("Repeat on:", style: theme.textTheme.bodyLarge),
            Wrap(
              spacing: 8,
              runSpacing: 12,
              children: List.generate(days.length, (index) {
                return FilterChip(
                  label: Text(days[index]),
                  selected: activeDays.contains(index),
                  onSelected: (_) => _toggleDay(index),
                  selectedColor: Colors.grey[300],
                  checkmarkColor:Colors.grey[450],
                );
              }),
            ),
            SizedBox(height: 16),
            GestureDetector(
              onTap: () async {
                final now = DateTime.now();
                final picked = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(now),
                );
                if (picked != null) {
                  final selectedDateTime = DateTime(
                    now.year,
                    now.month,
                    now.day,
                    picked.hour,
                    picked.minute,
                  );
                  setState(() {
                    _selectedReminderTime = selectedDateTime;
                    reminderTime = picked;
                  });
                }
              },
              child: Card(
                child: ListTile(
                  leading: Icon(Icons.alarm, color: theme.iconTheme.color),
                  title: Text(
                    _selectedReminderTime == null
                        ? "Set Reminder"
                        : "Reminder: ${DateFormat.jm().format(_selectedReminderTime!)}",
                  ),
                ),
              ),
            ),
            Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text("Cancel"),
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)
                    ),
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.grey[800]
                  ),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final newHabit = Habit(
                      title: _titleController.text,
                      description: _descriptionController.text,
                      activeDays: activeDays,
                      isCompletedToday: false,
                      reminderTime: _selectedReminderTime,
                      hasReminder: _selectedReminderTime != null,
                    );

                    final box = Hive.box<Habit>('habits');
                    final habitKey = await box.add(newHabit);

                    if (_selectedReminderTime != null) {
                      scheduleHabitNotification(habitKey, newHabit);
                    }

                    Navigator.pop(context, newHabit);
                  },
                  child: Text('Confirm'),
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)
                    ),
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.grey[800]
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
  void scheduleHabitNotification(int id, Habit habit) async {
    final androidDetails = AndroidNotificationDetails(
      'habit_channel',
      'Habit Reminders',
      channelDescription: 'Channel for habit reminders',
      importance: Importance.max,
      priority: Priority.high,
    );
    final notificationDetails = NotificationDetails(android: androidDetails);
    await flutterLocalNotificationsPlugin.zonedSchedule(
      id,
      'Reminder: ${habit.title}',
      habit.description,
      tz.TZDateTime.from(habit.reminderTime!, tz.local),
      notificationDetails,
      androidAllowWhileIdle: true,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }
}
class EditHabitPage extends StatefulWidget {
  final Habit habit;
  EditHabitPage({required this.habit});
  @override
  _EditHabitPageState createState() => _EditHabitPageState();
}
class _EditHabitPageState extends State<EditHabitPage> {
  late String title;
  late String description;
  late Habit habit;
  @override
  void initState() {
    super.initState();
    habit = widget.habit;
    title = habit.title;
    description = habit.description;
  }
  void _editTitle() async {
    final result = await _showTextFieldDialog('Edit Title', title);
    if (result != null) {
      setState(() {
        title = result;
      });
    }
  }
  void _editNote() async {
    final result = await _showTextFieldDialog('Edit Description', description);
    if (result != null) {
      setState(() {
        description = result;
      });
    }
  }
  Future<String?> _showTextFieldDialog(String title, String initialValue) async {
    TextEditingController controller = TextEditingController(text: initialValue);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(controller: controller),
        actions: [
          TextButton(
            child: Text('Cancel', style: TextStyle(color:Colors.black)),
            onPressed: () => Navigator.pop(context),
          ),
          TextButton(
            child: Text('OK', style: TextStyle(color:Colors.black)),
            onPressed: () => Navigator.pop(context, controller.text),
          ),
        ],
      ),
    );
  }
  Future<bool> _showDeleteConfirmation(BuildContext context) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Delete Habit'),
            content: Text('Are you sure to delete this habit?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text('Cancel', style: TextStyle(color:Colors.black)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text('Delete', style: TextStyle(color:Colors.black)),
              ),
            ],
          ),
        ) ??
        false;
  }
  void _deleteHabit(BuildContext context, Habit habit) async {
    final confirmed = await _showDeleteConfirmation(context);
    if (confirmed) {
      await habit.delete();
      Navigator.pop(context, 'deleted');
    }
  }
  void _saveChanges() async {
    widget.habit.title = title;
    widget.habit.description = description;
    await widget.habit.save();
    if (!mounted) return;
    Navigator.pop(context, true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Changes Saved Successfully')),
    );
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('Edit Habit')),
      body: Column(
        children: [
          _buildCard('Title:', title, Icons.edit, _editTitle, context),
          _buildCard('Description:', description, Icons.edit, _editNote, context),
          Card(
            color: theme.cardColor,
            margin: EdgeInsets.all(12),
            child: ListTile(
              leading: Text('Delete:', style: theme.textTheme.bodyMedium),
              trailing: IconButton(
                icon: Icon(Icons.delete, color: theme.colorScheme.error),
                onPressed: () => _deleteHabit(context, widget.habit),
              ),
            ),
          ),
          Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              ElevatedButton(
                onPressed: _saveChanges,
                child: Text('Save'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.grey[800],
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: Text('Cancel'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.grey[800],
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
        ],
      ),
    );
  }
  Widget _buildCard(String leading, String value, IconData icon, Function() onTap, BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.cardColor,
      margin: EdgeInsets.all(12),
      child: ListTile(
        leading: Text(leading, style: theme.textTheme.bodyMedium),
        title: Text(value, style: theme.textTheme.bodyLarge),
        trailing: IconButton(icon: Icon(icon, color: theme.iconTheme.color), onPressed: onTap),
      ),
    );
  }
}
class TasksPage extends StatefulWidget {
  @override
  _TasksPageState createState() => _TasksPageState();
}
class _TasksPageState extends State<TasksPage> {
  late Box<Task> taskBox;
  @override
  void initState() {
    super.initState();
    taskBox = Hive.box<Task>('tasks');
  }
  void _addTask(Task task) {
    final newKey = DateTime.now().millisecondsSinceEpoch;
    taskBox.put(newKey, task);
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('Tasks'),
        leading: IconButton(onPressed: () => Navigator.pop(context), icon: Icon(Icons.close_rounded)),
      ),
      body: ValueListenableBuilder(
        valueListenable: taskBox.listenable(),
        builder: (context, Box<Task> box, _) {
          final allTasks = box.values.toList();
          if (allTasks.isEmpty) {
            return Center(
              child: Text(
                'No tasks.',
                style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey),
              ),
            );
          }
          return ListView.builder(
            itemCount: allTasks.length,
            itemBuilder: (context, index) {
              final task = allTasks[index];
              return Card(
                color: theme.cardColor,
                margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: ListTile(
                  leading: Checkbox(
                    value: task.isCompleted,
                    onChanged: (value) {
                      setState(() {
                        task.isCompleted = value ?? false;
                        task.save();
                      });
                    },
                    activeColor: Colors.green[700],
                    checkColor: Colors.white,
                    hoverColor: Colors.white
                  ),
                  title: Text(
                    task.title,
                    style: TextStyle(
                      color: theme.textTheme.bodyLarge?.color,
                      decoration: task.isCompleted ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  subtitle: Text(
                    task.note,
                    style: TextStyle(
                      color: theme.textTheme.bodySmall?.color?.withOpacity(0.6),
                    ),
                  ),
                  trailing: IconButton(
                    icon: Icon(Icons.keyboard_control, color: theme.iconTheme.color),
                    onPressed: () async {
                      final result = await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => EditTaskPage(task: task),
                        ),
                      );
                      if (result == true) setState(() {});
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final newTask = await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => NewTaskScreen(),
            ),
          );
          if (newTask != null) {
            _addTask(newTask);
          }
        },
        child: Icon(Icons.add),
        foregroundColor: Colors.white,
        backgroundColor: Colors.grey[800],
      ),
    );
  }
}
class NewTaskScreen extends StatefulWidget {
  @override
  _NewTaskScreenState createState() => _NewTaskScreenState();
}
class _NewTaskScreenState extends State<NewTaskScreen> {
  final TextEditingController taskController = TextEditingController();
  final TextEditingController noteController = TextEditingController();
  bool isPending = false;
  DateTime? _selectedReminderTime;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text("New Task"),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(
              controller: taskController,
              decoration: InputDecoration(
                labelText: "Task",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: noteController,
              decoration: InputDecoration(
                labelText: "Note",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: Icon(Icons.push_pin, color: theme.iconTheme.color),
                title: Text("Pending Task"),
                trailing: Checkbox(
                  value: isPending,
                  onChanged: (value) {
                    setState(() {
                      isPending = value ?? false;
                    });
                  },
                  activeColor: Colors.green[700],
                  checkColor: Colors.white,
                  hoverColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () async {
                final now = DateTime.now();
                final picked = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(now),
                );
                if (picked != null) {
                  final selectedDateTime = DateTime(
                    now.year,
                    now.month,
                    now.day,
                    picked.hour,
                    picked.minute,
                  );
                  setState(() {
                    _selectedReminderTime = selectedDateTime;
                  });
                }
              },
              child: Card(
                child: ListTile(
                  leading: Icon(Icons.alarm, color: theme.iconTheme.color),
                  title: Text(
                    _selectedReminderTime == null
                        ? "Set Reminder"
                        : "Reminder: ${DateFormat.jm().format(_selectedReminderTime!)}",
                  ),
                ),
              ),
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text("Cancel"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey[800],
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final newTask = Task(
                      title: taskController.text,
                      note: noteController.text,
                      isCompleted: false,
                      isPending: isPending,
                      reminderTime: _selectedReminderTime,
                      hasReminder: _selectedReminderTime != null,
                      date: DateTime.now(),
                    );
                    final box = Hive.box<Task>('tasks');
                    final taskKey = await box.add(newTask);
                    if (_selectedReminderTime != null) {
                      scheduleNotification(taskKey, newTask);
                    }
                    Navigator.pop(context, newTask);
                  },
                  child: Text("Confirm"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey[800],
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
  void scheduleNotification(int id, Task task) async {
    final androidDetails = AndroidNotificationDetails(
      'reminder_channel',
      'Reminders',
      channelDescription: 'Channel for task reminders',
      importance: Importance.max,
      priority: Priority.high,
    );
    final notificationDetails = NotificationDetails(android: androidDetails);
    await flutterLocalNotificationsPlugin.zonedSchedule(
      id,
      'Reminder: ${task.title}',
      task.note,
      tz.TZDateTime.from(task.reminderTime!, tz.local),
      notificationDetails,
      androidAllowWhileIdle: true,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }
}
class EditTaskPage extends StatefulWidget {
  final Task task;
  EditTaskPage({required this.task});
  @override
  _EditTaskPageState createState() => _EditTaskPageState();
}
class _EditTaskPageState extends State<EditTaskPage> {
  late String title;
  late String note;
  late DateTime date;
  late bool isPending;
  late Task task;
  @override
  void initState() {
    super.initState();
    title = widget.task.title;
    note = widget.task.note;
    date = widget.task.date;
    isPending = widget.task.isPending;
  }
  void _editTitle() async {
    final result = await _showTextFieldDialog('Edit Title', title);
    if (result != null) {
      setState(() {
        title = result;
      });
    }
  }
  void _editNote() async {
    final result = await _showTextFieldDialog('Edit Note', note);
    if (result != null) {
      setState(() {
        note = result;
      });
    }
  }
  void _editDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        date = picked;
      });
    }
  }
  Future<String?> _showTextFieldDialog(String title, String initialValue) async {
    TextEditingController controller = TextEditingController(text: initialValue);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(controller: controller),
        actions: [
          TextButton(
            child: Text('Cancel', style: TextStyle(color:Colors.black)),
            onPressed: () => Navigator.pop(context),
          ),
          TextButton(
            child: Text('OK', style: TextStyle(color:Colors.black)),
            onPressed: () => Navigator.pop(context, controller.text),
          ),
        ],
      ),
    );
  }
  void _deleteTask(BuildContext context, Task task) async {
    final confirmed = await _showDeleteConfirmation(context);
    if (confirmed) {
      await task.delete();
      Navigator.pop(context);
    }
  }
  Future<bool> _showDeleteConfirmation(BuildContext context) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Delete Task'),
            content: Text('Are You Sure To Delete This Task?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text('Cancel', style: TextStyle(color:Colors.black)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text('Delete', style: TextStyle(color:Colors.black)),
              ),
            ],
          ),
        ) ??
        false;
  }
  void _saveChanges() async {
    widget.task.title = title;
    widget.task.note = note;
    widget.task.date = date;
    widget.task.isPending = isPending;
    await widget.task.save();
    if (!mounted) return;
    Navigator.pop(context, true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Changes Saved Successfuly')),
    );
  }
  @override
  Widget build(BuildContext context) {
    final formattedDate = DateFormat('dd/MM/yyyy').format(date);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('Edit Task'),
      ),
      body: Column(
        children: [
          _buildCard('Title:', title, Icons.edit, _editTitle, context),
          _buildCard('Note:', note, Icons.edit, _editNote, context),
          _buildCard('Date:', formattedDate, Icons.calendar_today, _editDate, context),
          Card(
            color: theme.cardColor,
            margin: EdgeInsets.all(12),
            child: ListTile(
              leading: Text('Delete:', style: theme.textTheme.bodyMedium),
              trailing: IconButton(
                icon: Icon(Icons.delete, color: theme.colorScheme.error),
                onPressed: () => _deleteTask(context, widget.task),
              ),
            ),
          ),
          Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  backgroundColor: Colors.grey[800],
                  foregroundColor: Colors.white
                ),
                onPressed: _saveChanges,
                child: Text('Save'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  backgroundColor: Colors.grey[800],
                  foregroundColor: Colors.white
                ),
                child: Text('Cancel'),
              ),
            ],
          ),
          SizedBox(height: 16),
        ],
      ),
    );
  }
  Widget _buildCard(String leading, String value, IconData icon, Function() onTap, BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.cardColor,
      margin: EdgeInsets.all(12),
      child: ListTile(
        leading: Text(leading, style: theme.textTheme.bodyMedium),
        title: Text(value, style: theme.textTheme.bodyLarge),
        trailing: IconButton(icon: Icon(icon, color: theme.iconTheme.color), onPressed: onTap),
      ),
    );
  }
}
class CalendarPage extends StatefulWidget {
  @override
  _CalendarPageState createState() => _CalendarPageState();
}
class _CalendarPageState extends State<CalendarPage> {
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(title: Text('Pick a Date'), leading: IconButton(onPressed: () => Navigator.pop(context), icon: Icon(Icons.close_rounded))),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: TableCalendar(
          firstDay: DateTime.utc(2000, 1, 1),
          lastDay: DateTime.utc(2100, 12, 31),
          focusedDay: _focusedDay,
          selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
          onDaySelected: (selectedDay, focusedDay) {
            Navigator.pop(context, selectedDay);
          },
          calendarStyle: CalendarStyle(
            todayDecoration: BoxDecoration(
              color: theme.colorScheme.primary,
              shape: BoxShape.circle,
            ),
            selectedDecoration: BoxDecoration(
              color: theme.colorScheme.secondary,
              shape: BoxShape.circle,
            ),
            defaultTextStyle: theme.textTheme.bodyMedium!,
            weekendTextStyle: theme.textTheme.bodyMedium!.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          headerStyle: HeaderStyle(
            titleTextStyle: theme.textTheme.titleMedium!,
            formatButtonVisible: false,
            leftChevronIcon: Icon(Icons.chevron_left, color: theme.iconTheme.color),
            rightChevronIcon: Icon(Icons.chevron_right, color: theme.iconTheme.color),
          ),
        ),
      ),
    );
  }
}
class TimerPage extends StatefulWidget {
  @override
  _TimerPageState createState() => _TimerPageState();
}
class _TimerPageState extends State<TimerPage> {
  bool isStopwatchMode = true;
  bool isStopwatchRunning = false;
  Duration stopwatchTime = Duration.zero;
  Timer? stopwatchTimer;
  TextEditingController hoursController = TextEditingController();
  TextEditingController minutesController = TextEditingController();
  TextEditingController secondsController = TextEditingController();
  bool isCountdownRunning = false;
  Duration countdownTime = Duration.zero;
  Timer? countdownTimer;
  bool isCountdownInitialized = false;
  Widget _buildTimeField({
    required TextEditingController controller,
    required String label,  }) {
    return SizedBox(
      width: 90,
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        style: TextStyle(color: Colors.black),
        decoration: InputDecoration(
          hintStyle: TextStyle(color: Colors.black),
          labelText: label,
          labelStyle: TextStyle(color: Colors.black),
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          focusColor: Colors.grey,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }
  String formatTime(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    String hours = twoDigits(duration.inHours);
    String minutes = twoDigits(duration.inMinutes.remainder(60));
    String seconds = twoDigits(duration.inSeconds.remainder(60));
    return "$hours:$minutes:$seconds";
  }
  void startStopwatch() {
    stopwatchTimer = Timer.periodic(Duration(seconds: 1), (_) {
      setState(() {
        stopwatchTime += Duration(seconds: 1);
      });
    });
    setState(() {
      isStopwatchRunning = true;
    });
  }
  void stopStopwatch() {
    stopwatchTimer?.cancel();
    setState(() {
      isStopwatchRunning = false;
    });
  }
  void resetStopwatch() {
    stopwatchTimer?.cancel();
    setState(() {
      stopwatchTime = Duration.zero;
      isStopwatchRunning = false;
    });
  }
  void startCountdown() {
    countdownTimer = Timer.periodic(Duration(seconds: 1), (_) {
      setState(() {
        if (countdownTime > Duration.zero) {
          countdownTime -= Duration(seconds: 1);
        } else {
          countdownTimer?.cancel();
        }
      });
    });
    setState(() {
      isCountdownRunning = true;
    });
  }
  void stopCountdown() {
    countdownTimer?.cancel();
    setState(() {
      isCountdownRunning = false;
    });
  }
  void resetCountdown() {
    countdownTimer?.cancel();
    setState(() {
      countdownTime = Duration.zero;
      hoursController.clear();
      minutesController.clear();
      secondsController.clear();
      isCountdownRunning = false;
      isCountdownInitialized = false;
    });
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Timer'),
        leading: IconButton(onPressed: () => Navigator.pop(context), icon: Icon(Icons.close_rounded)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      isStopwatchMode = true;
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    backgroundColor: Colors.grey[600],
                  ),
                  child: Text(
                    'Stopwatch',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
                SizedBox(width: 2),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      isStopwatchMode = false;
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    backgroundColor: Colors.grey[600],
                  ),
                  child: Text(
                    'Countdown',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: isStopwatchMode
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        formatTime(stopwatchTime),
                        style: TextStyle(color: Colors.black, fontSize: 48),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (!isStopwatchRunning)
                            ElevatedButton(
                              onPressed: startStopwatch,
                              style: ElevatedButton.styleFrom(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                backgroundColor: Colors.grey[800],
                              ),
                              child: Text('Start', style: TextStyle(color: Colors.white)),
                            ),

                          if (isStopwatchRunning)
                            ElevatedButton(
                              onPressed: stopStopwatch,
                              style: ElevatedButton.styleFrom(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                backgroundColor: Colors.grey[800],
                              ),
                              child: Text('Stop', style: TextStyle(color: Colors.white)),
                            ),

                          SizedBox(width: 10),

                          ElevatedButton(
                            onPressed: resetStopwatch,
                            style: ElevatedButton.styleFrom(
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              backgroundColor: Colors.grey[800],
                            ),
                            child: Text('Reset', style: TextStyle(color: Colors.white)),
                          ),
                        ],
                      ),
                    ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (!isCountdownRunning && countdownTime == Duration.zero)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildTimeField(controller: hoursController, label: "Hours"),
                            SizedBox(width: 8),
                            _buildTimeField(controller: minutesController, label: "Minutes"),
                            SizedBox(width: 8),
                            _buildTimeField(controller: secondsController, label: "Seconds"),
                          ],
                        ),
                      SizedBox(height: 20),
                      Text(
                        formatTime(countdownTime),
                        style: TextStyle(color: Colors.black, fontSize: 48),
                      ),
                      SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (!isCountdownRunning)
                            ElevatedButton(
                              onPressed: () {
                                if (!isCountdownInitialized) {
                                  int hours = int.tryParse(hoursController.text) ?? 0;
                                  int minutes = int.tryParse(minutesController.text) ?? 0;
                                  int seconds = int.tryParse(secondsController.text) ?? 0;
                                  setState(() {
                                    countdownTime = Duration(hours: hours, minutes: minutes, seconds: seconds);
                                    isCountdownInitialized = true;
                                  });
                                }
                                startCountdown();
                              },
                              style: ElevatedButton.styleFrom(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                backgroundColor: Colors.grey[800],
                              ),
                              child: Text('Start', style: TextStyle(color: Colors.white)),
                            ),
                          if (isCountdownRunning)
                            ElevatedButton(
                              onPressed: stopCountdown,
                              style: ElevatedButton.styleFrom(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                backgroundColor: Colors.grey[800],
                              ),
                              child: Text('Stop', style: TextStyle(color: Colors.white)),
                            ),

                          SizedBox(width: 10),

                          ElevatedButton(
                            onPressed: resetCountdown,
                            style: ElevatedButton.styleFrom(
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              backgroundColor: Colors.grey[800],
                            ),
                            child: Text('Reset', style: TextStyle(color: Colors.white)),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
class SettingsPage extends StatelessWidget {
  const SettingsPage({Key? key}) : super(key: key);
  Future<String> _getDownloadPath() async {
    final directory = await getExternalStorageDirectory();
    return directory!.path;
  }
  Future<void> _exportData(BuildContext context) async {
    final tasks = Hive.box('tasks').values.toList();
    final habits = Hive.box('habits').values.toList();
    final data = {
      'tasks': tasks.map((e) => e.toJson()).toList(),
      'habits': habits.map((e) => e.toJson()).toList(),
    };
    final jsonString = jsonEncode(data);
    final path = await _getDownloadPath();
    final file = File('$path/DailyTasksBackup.json');
    await file.writeAsString(jsonString);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Export completed to Downloads folder')),
    );
  }
  Future<void> _importData(BuildContext context) async {
    final path = await _getDownloadPath();
    final file = File('$path/DailyTasksBackup.json');
    if (await file.exists()) {
      final content = await file.readAsString();
      final data = jsonDecode(content);
      final taskBox = Hive.box('tasks');
      final habitBox = Hive.box('habits');
      await taskBox.clear();
      await habitBox.clear();
      for (var t in data['tasks']) {
        taskBox.add(Task.fromJson(t));
      }
      for (var h in data['habits']) {
        habitBox.add(Habit.fromJson(h));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Import completed')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Backup file not found')),
      );
    }
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.background,
      appBar: AppBar(title: const Text('Settings'), leading: IconButton(onPressed: () => Navigator.pop(context), icon: Icon(Icons.close_rounded)),),
      body: ListView(
        children: [
          ListTile(
            leading: Icon(Icons.delete_forever_rounded),
            title: Text('Reset Data', style: theme.textTheme.bodyLarge),
            onTap: () => _showResetDialog(context),
          ),
          ListTile(
            leading: Icon(Icons.info_outline_rounded),
            title: Text('Info', style: theme.textTheme.bodyLarge),
            onTap: () => _showInfoDialog(context),
          ),
          ListTile(
            leading: Icon(Icons.chat_rounded),
            title: Text('Contact Us', style: theme.textTheme.bodyLarge),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ContactUsPage()),
            ),
          ),
          ListTile(
            leading: Icon(Icons.help_outline),
            title: Text('Help', style: theme.textTheme.bodyLarge),
            onTap: () => _showHelpDialog(context),
          ),
        ],
      ),
    );
  }
  void _showResetDialog(BuildContext context) {
    final theme = Theme.of(context);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: theme.colorScheme.surface,
        titleTextStyle: theme.textTheme.titleLarge,
        contentTextStyle: theme.textTheme.bodyMedium,
        title: const Text('Reset Data'),
        content: const Text('Are you sure you want to reset all data?'),
        actions: [
          TextButton(
            child: const Text('Cancel', style: TextStyle(color:Colors.black)),
            onPressed: () => Navigator.pop(context),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            child: const Text('Reset', style: TextStyle(color:Colors.black)),
            onPressed: () async {
              await Hive.box<Task>('tasks').clear();
              await Hive.box<Habit>('habits').clear();
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }
  void _showBackUpDialog(BuildContext context) {
    final theme = Theme.of(context);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: theme.colorScheme.surface,
        titleTextStyle: theme.textTheme.titleLarge,
        contentTextStyle: theme.textTheme.bodyMedium,
        title: const Text('Back Up'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.primary),
            child: const Text('Export', style: TextStyle(color:Colors.black)),
            onPressed: () => _exportData(context),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.primary),
            child: const Text('Import', style: TextStyle(color:Colors.black)),
            onPressed: () => _importData(context),
          ),
        ],
      ),
    );
  }
  void _showInfoDialog(BuildContext context) {
    final theme = Theme.of(context);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: theme.colorScheme.surface,
        titleTextStyle: theme.textTheme.titleLarge,
        contentTextStyle: theme.textTheme.bodyMedium,
        title: const Text('Info'),
        content: const Text('Daily Tasks Created To Help The Community\nCreator: Abdelrhman Mohamed Gamal Elkomey\n'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.primary),
            child: const Text('OK', style: TextStyle(color:Colors.black)),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
  void _showHelpDialog(BuildContext context) {
    final theme = Theme.of(context);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: theme.colorScheme.surface,
        titleTextStyle: theme.textTheme.titleLarge,
        contentTextStyle: theme.textTheme.bodyMedium,
        title: const Text('Help'),
        content: const SingleChildScrollView(
          child: const Text(
            "• To create a new habit, go to the Habits tab and tap +.\n"
            "• To create a task, go to the Tasks tab and tap +.\n"
            "• Use the timer to track time.\n"
            "• Set reminders to stay consistent.\n\n"
            "For more support, contact us.",
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.primary),
            child: const Text('OK', style: TextStyle(color:Colors.black)),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}
class ContactUsPage extends StatefulWidget {
  @override
  _ContactUsPageState createState() => _ContactUsPageState();
}
class _ContactUsPageState extends State<ContactUsPage> {
  final TextEditingController _messageController = TextEditingController();
  Future<void> _sendEmail() async {
    final message = _messageController.text;
    final email = 'daily_tasks@outlook.com';
    final uri = Uri(
      scheme: 'mailto',
      path: email,
      query: 'subject=Message from the app&body=$message',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Could not open the email app")),
      );
    }
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.background,
      appBar: AppBar(title: const Text('Contact Us')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(
              controller: _messageController,
              maxLines: 5,
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: 'Type your message here...',
                hintStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.hintColor,
                ),
                filled: true,
                fillColor: colorScheme.surface,
                border: OutlineInputBorder(
                  borderSide: BorderSide(color: colorScheme.outline),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _sendEmail,
        foregroundColor: Colors.white,
        backgroundColor: Colors.green[700],
        child: const Icon(Icons.send_rounded),
      ),
    );
  }
}