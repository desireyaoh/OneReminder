import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'agenda.dart';
import 'ai_settings.dart';
import 'art.dart';
import 'editor.dart';
import 'list_view.dart';
import 'notes.dart';
import 'preferences.dart';
import 'recognition.dart';
import 'reminders.dart';
import 'sidebar.dart';
import 'smart_input.dart';
import 'speech.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await loadAiSettings(AiSettings.fromEnvironment());
  runApp(ShikeApp(store: NoteStore(), aiSettings: settings));
}

Future<AiSettings> loadAiSettings(AiSettings environment) async {
  try {
    final saved = await desktop.invokeMethod<String>('readOpenAiKey');
    return environment.withSavedKey(saved ?? '');
  } on Exception {
    // Do not silently switch accounts if Credential Manager is unavailable.
    return environment.withSavedKey('', readFailed: true);
  }
}

// Only the main engine opens NoteStore. The popup renders a snapshot and
// returns a choice, even when the main window has never been shown.
@pragma('vm:entry-point')
void reminderMain() {
  WidgetsFlutterBinding.ensureInitialized();
  reminderWindow.setMethodCallHandler((call) async {
    if (call.method != 'present') throw MissingPluginException();
    final data = call.arguments as Map;
    final serial = data['serial'] as int;
    final card = GlobalKey();
    // The navigator would otherwise request native focus on its first frame.
    runApp(
      ExcludeFocus(
        child: _AppShell(
          appearance: Appearance.values.byName(data['appearance'] as String),
          home: Material(
            child: Align(
              alignment: Alignment.topCenter,
              child: ReminderCard(
                key: card,
                note: Note.fromJson(
                  Map<String, dynamic>.from(data['note'] as Map),
                ),
                minutes: data['minutes'] as int,
                failed: data['failed'] as bool,
                onAction: (action) => reminderWindow.invokeMethod<void>(
                  'action',
                  [serial, action],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final size = card.currentContext?.size;
      if (size != null) {
        unawaited(
          reminderWindow.invokeMethod<void>('fit', [serial, size.height]),
        );
      }
    });
  });
  unawaited(reminderWindow.invokeMethod<void>('ready'));
}

class ShikeApp extends StatefulWidget {
  const ShikeApp({
    super.key,
    required this.store,
    required this.aiSettings,
    this.recognizer,
    this.speech,
  });
  final NoteStore store;
  final AiSettings aiSettings;
  final ReminderRecognizer? recognizer;
  final SpeechInput? speech;

  @override
  State<ShikeApp> createState() => _ShikeAppState();
}

class _ShikeAppState extends State<ShikeApp> {
  Appearance _appearance = Appearance.system;
  NoteBook? _initialBook;
  Object? _initialError;

  @override
  void initState() {
    super.initState();
    try {
      _initialBook = widget.store.load();
      _appearance = _initialBook!.appearance;
    } catch (error) {
      _initialError = error;
    }
  }

  void _setAppearance(Appearance value) {
    if (_appearance != value) setState(() => _appearance = value);
  }

  @override
  Widget build(BuildContext context) => _AppShell(
    appearance: _appearance,
    home: _Home(
      widget.store,
      _initialBook,
      _initialError,
      _setAppearance,
      aiSettings: widget.aiSettings,
      recognizer: widget.recognizer,
      speech: widget.speech,
    ),
  );
}

class _AppShell extends StatelessWidget {
  const _AppShell({required this.appearance, required this.home});

  final Appearance appearance;
  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ONE提醒',
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    themeMode: switch (appearance) {
      Appearance.system => ThemeMode.system,
      Appearance.light => ThemeMode.light,
      Appearance.dark => ThemeMode.dark,
    },
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: home,
  );

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF141D2C) : Colors.white;
    final ink = dark ? const Color(0xFFEAF0FB) : const Color(0xFF182542);
    final line = dark ? const Color(0xFF35445D) : const Color(0xFFE5EAF2);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    return ThemeData(
      fontFamily: 'Microsoft YaHei UI',
      fontFamilyFallback: const ['Microsoft YaHei', 'Segoe UI'],
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: brandBlue,
            brightness: brightness,
          ).copyWith(
            primary: dark ? const Color(0xFF99BBFF) : brandBlue,
            onPrimary: dark ? const Color(0xFF082451) : Colors.white,
            onSurface: ink,
            surface: surface,
            surfaceContainerLow: dark
                ? const Color(0xFF202C40)
                : const Color(0xFFF8FAFD),
            primaryContainer: dark
                ? const Color(0xFF243D67)
                : const Color(0xFFE4EDFF),
            onSurfaceVariant: dark
                ? const Color(0xFFABBBD3)
                : const Color(0xFF62738E),
            outlineVariant: line,
            outline: line,
            error: dark ? const Color(0xFFFF969B) : const Color(0xFFC43E44),
          ),
      scaffoldBackgroundColor: surface,
      dividerColor: line,
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: shape,
        elevation: 5,
        textStyle: TextStyle(color: ink, fontSize: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(88, 42),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(88, 42),
          side: BorderSide(color: line),
          shape: shape,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF263752),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: shape,
        actionTextColor: const Color(0xFF9FC5FF),
      ),
    );
  }
}

class _Home extends StatefulWidget {
  const _Home(
    this.store,
    this.initialBook,
    this.initialError,
    this.onAppearance, {
    required this.aiSettings,
    this.recognizer,
    this.speech,
  });
  final NoteBook? initialBook;
  final Object? initialError;
  final ValueChanged<Appearance> onAppearance;
  final NoteStore store;
  final AiSettings aiSettings;
  final ReminderRecognizer? recognizer;
  final SpeechInput? speech;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final _search = TextEditingController();
  final _quick = SmartDraft();
  final _input = GlobalKey<SmartInputState>();
  late final _recognizer = widget.recognizer ?? ReminderRecognizer();
  late final _speech = widget.speech ?? SpeechInput();
  late AiSettings _source = widget.aiSettings;
  AiSettings get _ai => _source.withEnabled(_book.aiTypingEnabled);
  final _searchFocus = FocusNode();
  final _workspace = FocusNode(skipTraversal: true);
  final _list = ScrollController();
  late final _queue = ReminderQueue(context, () => _book, _replace);
  late NoteBook _book;
  Object? _readError;
  Timer? _timer;
  Timer? _fallback;
  Future<bool>? _lastSync;
  bool _preparingForTray = false;
  int _editors = 0;
  DateTime _now = DateTime.now();
  Section _section = Section.all;
  Section get _view => _search.text.trim().isEmpty ? _section : Section.search;
  String? _category;
  Ordering _order = Ordering.schedule;

  @override
  void initState() {
    super.initState();
    _readError = widget.initialError;
    if (_readError == null) _load(initial: widget.initialBook);
    desktop.setMethodCallHandler(_handleDesktop);
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      setState(() => _now = DateTime.now());
    });
  }

  Future<Object?> _handleDesktop(MethodCall call) async {
    if (!mounted) return false;
    switch (call.method) {
      case 'newNote':
        if (_readError == null && ModalRoute.of(context)?.isCurrent == true) {
          unawaited(_edit());
        }
        return null;
      case 'remindersDue':
        if (_readError != null) return false;
        setState(() => _now = DateTime.now());
        _queue.deliver(call.arguments, _now);
        return true;
      case 'refreshReminders':
        // Parse local timestamps again after a change of time zone.
        setState(() => _load(refresh: true));
        return _readError == null;
      case 'prepareForTray':
        return _prepareForTray(quit: call.arguments == true);
      case 'finishReminders':
        return _prepareForTray(quit: call.arguments == true, background: true);
      default:
        throw MissingPluginException();
    }
  }

  void _load({bool refresh = false, NoteBook? initial}) {
    try {
      _book = initial ?? widget.store.load();
      if (initial == null || _book.appearance != Appearance.system) {
        unawaited(_applyAppearance());
      }
      _readError = null;
      _now = DateTime.now();
      if (refresh) _syncReminders();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _readError != null) return;
        if (widget.store.recoveredFromBackup) _message('数据文件异常，已恢复上一次备份。');
        if (!refresh) _syncReminders();
      });
    } catch (error) {
      _readError = error;
    }
  }

  Future<void> _applyAppearance() async {
    widget.onAppearance(_book.appearance);
    try {
      await desktop.invokeMethod<void>('appearance', _book.appearance.name);
    } on Exception catch (error) {
      debugPrint('窗口外观同步失败：$error');
    }
  }

  void _syncReminders() {
    _queue.forgetChanged();
    final schedule = reminderSchedule(_book);
    final previous = _lastSync ?? Future.value(true);
    _lastSync = previous.then((_) => _sendSchedule(schedule));
  }

  Future<bool> _sendSchedule(List<List<Object>> schedule) async {
    if (!mounted || _readError != null) return false;
    bool ready = false;
    try {
      ready =
          await desktop
              .invokeMethod<bool>('syncReminders', schedule)
              .timeout(const Duration(seconds: 5)) ??
          false;
    } on Exception catch (error) {
      debugPrint('后台提醒同步失败：$error');
    }
    if (!mounted || _readError != null) return false;
    if (ready) {
      _fallback?.cancel();
      _fallback = null;
    } else if (_fallback == null) {
      _message('后台提醒同步失败，已改用前台提醒，请保持窗口打开。');
      _checkInForeground();
      _fallback = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _checkInForeground(),
      );
    }
    return ready;
  }

  void _checkInForeground() {
    if (_readError == null) _queue.check(DateTime.now());
  }

  Future<bool> _prepareForTray({
    required bool quit,
    bool background = false,
  }) async {
    if (_preparingForTray) return false;
    _preparingForTray = true;
    try {
      if (quit) return background || await _confirmClose(quit: true);
      if (_readError != null) return false;
      if (_lastSync == null || _fallback != null) _syncReminders();
      // A save can arrive while an earlier snapshot is awaiting its reply.
      while (mounted && _readError == null) {
        final pending = _lastSync!;
        final ready = await pending;
        if (!mounted || _readError != null) return false;
        if (pending != _lastSync) continue;
        if (!ready) {
          _message('后台提醒同步失败，无法收起到托盘。请保持窗口打开。');
          return false;
        }
        if (!background && !await _confirmClose(quit: false)) return false;
        if (pending != _lastSync) continue;
        return _readError == null;
      }
      return false;
    } finally {
      _preparingForTray = false;
    }
  }

  Future<bool> _confirmClose({required bool quit}) async {
    final busy = _input.currentState?.busy == true;
    if (_editors > 0 || busy || _quick.hasDraft) {
      _input.currentState?.cancelWork();
      final discard = await _confirm(
        '放弃未保存的内容？',
        quit
            ? '退出后未保存的内容将丢失。下次启动时会补提醒。'
            : '收起到托盘会关闭编辑窗口，未保存的内容将丢失。已保存的提醒会继续运行。',
        action: quit ? '放弃并退出' : '放弃并收起',
      );
      if (!discard || !mounted) return false;
    }
    if (!quit && _queue.hasWaiting) {
      return _confirm(
        '还有未查看的提醒',
        '收起后会关闭当前和排队中的提醒，相关待办将保留。下次重新启动ONE提醒时会补提醒。',
        action: '仍然收起',
      );
    }
    return true;
  }

  Future<T> _trackEditor<T>(Future<T> editor) {
    _editors++;
    return editor.whenComplete(() => _editors--);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _fallback?.cancel();
    desktop.setMethodCallHandler(null);
    _search.dispose();
    _quick.text.dispose();
    _searchFocus.dispose();
    _workspace.dispose();
    _list.dispose();
    super.dispose();
  }

  void _message(String text, {VoidCallback? undo}) {
    final bar = ScaffoldMessenger.of(context);
    bar.clearSnackBars();
    bar.showSnackBar(
      SnackBar(
        content: Text(text),
        width: 410,
        action: undo == null
            ? null
            : SnackBarAction(label: '撤销', onPressed: undo),
      ),
    );
  }

  bool _commit(NoteBook next) {
    try {
      widget.store.save(next);
    } catch (e) {
      _message('保存失败，请检查磁盘空间和数据目录的写入权限。');
      return false;
    }
    setState(() {
      _now = DateTime.now();
      _book = next;
    });
    _syncReminders();
    return true;
  }

  Note? _lookup(String id) => _book.notes.where((n) => n.id == id).firstOrNull;

  bool _replace(Note item) => _commit(
    _book.copyWith(
      notes: [for (final n in _book.notes) n.id == item.id ? item : n],
    ),
  );

  void _toggle(Note note) {
    final changed = note.toggleDone(DateTime.now());
    if (!_replace(changed)) return;
    final text = changed.done
        ? '已完成事项'
        : note.done
        ? '已恢复待办'
        : '下次提醒  ${timeLabel(changed.dueAt!, _now)}';
    _message(
      text,
      undo: () {
        if (identical(changed, _lookup(note.id))) _replace(note);
      },
    );
  }

  void _jump() {
    if (_list.hasClients) _list.jumpTo(0);
  }

  void _select(Section view, [String? category]) {
    _input.currentState?.cancelWork();
    _workspace.requestFocus();
    setState(() {
      _section = view;
      _category = category;
      _search.clear();
    });
    _jump();
  }

  void _searchFor(String query) {
    if (query.trim().isNotEmpty) _input.currentState?.cancelWork();
    setState(() {});
    _jump();
  }

  void _startSearch() {
    _searchFocus.requestFocus();
    _search.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _search.text.length,
    );
  }

  bool _quickAdd(Recognition result) {
    if (_readError != null || result.title.trim().isEmpty) return false;
    final now = DateTime.now();
    final time = result.reminder;
    if (time != null && !time.isAfter(now)) {
      _message('提醒时间已经过去，请重新输入。');
      return false;
    }
    final item = Note(
      id: now.microsecondsSinceEpoch.toString(),
      title: result.title.trim(),
      body: result.body,
      reminder: time,
      repeat: result.repeat,
      createdAt: now,
      categoryId: _category,
    );
    if (_commit(_book.copyWith(notes: [item, ..._book.notes]))) {
      final repeat = switch (item.repeat) {
        RepeatRule.once => '',
        RepeatRule.daily => ' · 每天',
        RepeatRule.weekly => ' · 每周',
      };
      final schedule = time == null ? '' : '  ${timeLabel(time, now)}$repeat';
      _message(
        '已添加「${_short(item.title)}」$schedule',
        undo: () {
          if (identical(item, _lookup(item.id))) _remove(item);
        },
      );
      return true;
    }
    return false;
  }

  String _short(String title) =>
      title.characters.length > 18 ? '${title.characters.take(18)}…' : title;

  Future<void> _edit([Note? old]) async {
    _input.currentState?.cancelWork();
    final now = DateTime.now();
    final suggested = (_view == Section.upcoming || _view == Section.today)
        ? now.add(const Duration(minutes: 10))
        : null;
    final item = await _trackEditor(
      showNoteEditor(
        context,
        categories: _book.categories,
        note: old,
        initialCategoryId: _view == Section.category ? _category : null,
        initialReminder: suggested,
        onSave: (edited) {
          final updated = mergeEdit(old, edited, _lookup(edited.id));
          return _commit(
            _book.copyWith(
              notes: [
                updated,
                for (final n in _book.notes)
                  if (n.id != updated.id) n,
              ],
            ),
          );
        },
      ),
    );
    if (item == null || !mounted) return;
    if (old == null) {
      final visible = Agenda(_book, _now)
          .select(_view, categoryId: _category, query: _search.text)
          .contains(item);
      if (!visible) _select(Section.all);
      _jump();
      _message(
        item.reminder == null
            ? '已添加「${_short(item.title)}」'
            : '提醒已设置为 ${timeLabel(item.reminder!, _now)}',
      );
    }
  }

  Future<bool> _confirm(
    String title,
    String description, {
    String action = '删除',
  }) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.warning,
              foregroundColor: context.scheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return accepted == true && mounted;
  }

  void _remove(Note note) => _commit(
    _book.copyWith(notes: _book.notes.where((n) => n.id != note.id).toList()),
  );

  Future<void> _delete(Note item) async {
    if (await _confirm('删除事项', '确定删除「${_short(item.title)}」吗？相关提醒也会一并取消。')) {
      _remove(item);
    }
  }

  Future<void> _editCategory(NoteCategory? category) async {
    _input.currentState?.cancelWork();
    final item = await _trackEditor(
      showCategoryEditor(context, _book.categories, category: category),
    );
    if (item == null || !mounted) return;
    if (_commit(
          _book.copyWith(
            categories: [
              for (final c in _book.categories) c.id == item.id ? item : c,
              if (category == null) item,
            ],
          ),
        ) &&
        category == null) {
      _select(Section.category, item.id);
    }
  }

  Future<void> _deleteCategory(NoteCategory category) async {
    if (!await _confirm('删除分类', '确定删除「${category.name}」吗？其中的事项会保留，分类将被清空。')) {
      return;
    }
    if (_commit(
          _book.copyWith(
            notes: [
              for (final n in _book.notes)
                n.categoryId == category.id ? n.withCategory(null) : n,
            ],
            categories: _book.categories
                .where((c) => c.id != category.id)
                .toList(),
          ),
        ) &&
        _category == category.id) {
      _select(Section.all);
    }
  }

  Future<void> _settings() async {
    _input.currentState?.cancelWork();
    bool ready = false;
    try {
      ready = await desktop.invokeMethod<bool>('trayReady') ?? false;
    } on MissingPluginException {
      ready = false;
    }
    String? version;
    try {
      version = await desktop.invokeMethod<String>('version');
    } on Exception catch (error) {
      debugPrint('读取版本失败：$error');
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final prefs = await _trackEditor(
      showPreferences(
        context,
        _book,
        path: widget.store.file.path,
        trayReady: ready,
        version: version,
        aiSettings: _ai,
        recognizer: _recognizer,
        onExit: () => desktop.invokeMethod<void>('exit'),
      ),
    );
    if (prefs != null && mounted) {
      final previous = _book;
      final sourceChanged =
          _source.apiKey != prefs.aiSettings.apiKey ||
          _source.readFailed != prefs.aiSettings.readFailed;
      setState(() => _source = prefs.aiSettings);
      if (sourceChanged) {
        _quick.changeTypingDefault(previous.aiTypingEnabled);
      }
      if (previous.sound == prefs.sound &&
          previous.snoozeMinutes == prefs.minutes &&
          previous.appearance == prefs.appearance &&
          previous.aiTypingEnabled == prefs.aiTypingEnabled) {
        return;
      }
      final saved = _commit(
        _book.copyWith(
          sound: prefs.sound,
          snoozeMinutes: prefs.minutes,
          appearance: prefs.appearance,
          aiTypingEnabled: prefs.aiTypingEnabled,
        ),
      );
      if (!saved) return;
      if (previous.aiTypingEnabled != prefs.aiTypingEnabled) {
        _quick.changeTypingDefault(prefs.aiTypingEnabled);
      }
      if (previous.appearance != prefs.appearance) await _applyAppearance();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_readError != null) {
      return Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 40,
                  color: context.warning,
                ),
                const SizedBox(height: 14),
                const Text(
                  '无法读取本地数据，请检查文件或其 .bak 备份。',
                  style: TextStyle(fontSize: 18),
                ),
                const SizedBox(height: 12),
                SelectableText('${widget.store.file.path}\n$_readError'),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: () => setState(_load),
                  child: const Text('重新加载'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final agenda = Agenda(_book, _now);
    final items = agenda.select(
      _view,
      categoryId: _category,
      query: _search.text,
      order: _order,
    );
    final small = MediaQuery.sizeOf(context).height < 640;
    final margin = MediaQuery.sizeOf(context).width < 940 ? 20.0 : 32.0;
    final name = _view == Section.category
        ? agenda.categories[_category]?.name
        : null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _edit,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _startSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _startSearch,
      },
      child: Focus(
        autofocus: true,
        focusNode: _workspace,
        child: Scaffold(
          body: Row(
            children: [
              Sidebar(
                agenda: agenda,
                section: _view,
                categoryId: _category,
                search: _search,
                focus: _searchFocus,
                onSearch: _searchFor,
                onSelect: _select,
                onEdit: _editCategory,
                onDelete: _deleteCategory,
                onSettings: _settings,
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    small ? 16 : 24,
                    margin,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Toolbar(
                        title: name ?? _view.title,
                        order: _order,
                        onOrder: (sort) {
                          setState(() => _order = sort);
                          _jump();
                        },
                        create: _edit,
                        completed: _view == Section.done,
                      ),
                      SizedBox(height: small ? 14 : 22),
                      if (_view != Section.search)
                        // Keep sidebar and list repaints off the lake illustration.
                        RepaintBoundary(
                          child: Overview(
                            agenda: agenda,
                            select: _select,
                            small: small,
                          ),
                        ),
                      SizedBox(height: small ? 14 : 22),
                      if (_view == Section.all || _view == Section.category)
                        SmartInput(
                          key: _input,
                          draft: _quick,
                          settings: _ai,
                          recognizer: _recognizer,
                          speech: _speech,
                          configure: _settings,
                          save: _quickAdd,
                          message: _message,
                        )
                      else
                        Text(
                          switch (_view) {
                            Section.search => '共找到 ${items.length} 项，包含已完成事项',
                            Section.upcoming =>
                              '未来 7 天内到期  ·  ${items.length} 项',
                            Section.today => '今天的提醒  ·  ${items.length} 项',
                            _ => '已完成  ·  ${items.length} 项',
                          },
                          style: TextStyle(color: context.muted, fontSize: 14),
                        ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: items.isEmpty
                            ? EmptyList(section: _view)
                            : ListView.separated(
                                controller: _list,
                                itemCount: items.length,
                                padding: const EdgeInsets.only(bottom: 70),
                                separatorBuilder: (_, _) =>
                                    Divider(height: 1, color: context.line),
                                itemBuilder: (_, i) {
                                  final n = items[i];
                                  return NoteTile(
                                    key: ValueKey(n.id),
                                    note: n,
                                    now: _now,
                                    category: agenda.categories[n.categoryId],
                                    edit: () => _edit(n),
                                    pin: () => _replace(n.withPin(!n.pinned)),
                                    toggle: () => _toggle(n),
                                    remove: () => _delete(n),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
