import 'dart:convert';
import 'dart:io';

enum Appearance { system, light, dark }

enum RepeatRule { once, daily, weekly }

class Note {
  const Note({
    required this.id,
    required this.title,
    required this.createdAt,
    this.body = '',
    this.categoryId,
    this.pinned = false,
    this.completedAt,
    this.reminder,
    this.repeat = RepeatRule.once,
    this.snoozedUntil,
  });

  final String id;
  final String title;
  final String body;
  final String? categoryId;
  final bool pinned;
  final DateTime createdAt;
  final DateTime? completedAt;
  final DateTime? reminder;
  final RepeatRule repeat;
  final DateTime? snoozedUntil;

  bool get done => completedAt != null;
  DateTime? get dueAt => snoozedUntil ?? reminder;

  bool isDue(DateTime now) {
    final due = dueAt;
    return !done && due != null && !due.isAfter(now);
  }

  Note toggleDone(DateTime now) {
    final schedule = reminder;
    if (!done && schedule != null && repeat != RepeatRule.once) {
      return _update(
        categoryId: categoryId,
        completedAt: null,
        snoozedUntil: null,
        reminder: nextOccurrence(now),
      );
    }
    return _update(
      categoryId: categoryId,
      completedAt: done ? null : now,
      snoozedUntil: null,
    );
  }

  DateTime? nextOccurrence(DateTime now) {
    final schedule = reminder;
    if (schedule == null || repeat == RepeatRule.once) return null;
    // Compute calendar dates from the original time, even after a snooze,
    // daylight saving change, or a long pause between launches.
    final calendar = schedule.isUtc ? DateTime.utc : DateTime.new;
    final today = schedule.isUtc ? now.toUtc() : now.toLocal();
    final period = repeat == RepeatRule.daily ? 1 : 7;
    final offset = (schedule.weekday - today.weekday) % period;
    DateTime onDay(DateTime date, int days) => calendar(
      date.year,
      date.month,
      date.day + days,
      schedule.hour,
      schedule.minute,
      schedule.second,
      schedule.millisecond,
      schedule.microsecond,
    );

    if (schedule.isAfter(now)) return onDay(schedule, period);
    final candidate = onDay(today, offset);
    return candidate.isAfter(now) ? candidate : onDay(today, offset + period);
  }

  Note snooze(DateTime until) =>
      _update(categoryId: categoryId, completedAt: null, snoozedUntil: until);

  Note withPin(bool pinned) => _update(
    categoryId: categoryId,
    completedAt: completedAt,
    snoozedUntil: snoozedUntil,
    pinned: pinned,
  );

  Note withCategory(String? categoryId) => _update(
    categoryId: categoryId,
    completedAt: completedAt,
    snoozedUntil: snoozedUntil,
  );

  Note _update({
    required String? categoryId,
    required DateTime? completedAt,
    required DateTime? snoozedUntil,
    bool? pinned,
    DateTime? reminder,
  }) => Note(
    id: id,
    title: title,
    body: body,
    createdAt: createdAt,
    categoryId: categoryId,
    completedAt: completedAt,
    snoozedUntil: snoozedUntil,
    pinned: pinned ?? this.pinned,
    reminder: reminder ?? this.reminder,
    repeat: repeat,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'categoryId': categoryId,
    'pinned': pinned,
    'createdAt': createdAt.toIso8601String(),
    'completedAt': completedAt?.toIso8601String(),
    'reminder': reminder?.toIso8601String(),
    'repeat': repeat.name,
    'snoozedUntil': snoozedUntil?.toIso8601String(),
  };

  factory Note.fromJson(Map<String, dynamic> json) {
    DateTime? time(String key) =>
        json[key] == null ? null : DateTime.parse(json[key] as String);
    return Note(
      id: json['id'] as String,
      title: json['title'] as String,
      body: json['body'] as String,
      categoryId: json['categoryId'] as String?,
      pinned: json['pinned'] as bool,
      createdAt: DateTime.parse(json['createdAt'] as String),
      completedAt: time('completedAt'),
      reminder: time('reminder'),
      repeat: RepeatRule.values.byName(json['repeat'] as String),
      snoozedUntil: time('snoozedUntil'),
    );
  }
}

class NoteCategory {
  const NoteCategory({
    required this.id,
    required this.name,
    required this.color,
  });

  final String id;
  final String name;
  final int color;

  Map<String, Object> toJson() => {'id': id, 'name': name, 'color': color};

  factory NoteCategory.fromJson(Map<String, dynamic> json) => NoteCategory(
    id: json['id'] as String,
    name: json['name'] as String,
    color: json['color'] as int,
  );
}

class NoteBook {
  NoteBook({
    required List<Note> notes,
    required List<NoteCategory> categories,
    this.appearance = Appearance.system,
    this.sound = true,
    this.snoozeMinutes = 10,
    this.aiTypingEnabled = false,
  }) : notes = List.unmodifiable(notes),
       categories = List.unmodifiable(categories);

  final List<Note> notes;
  final List<NoteCategory> categories;
  final Appearance appearance;
  final bool sound;
  final int snoozeMinutes;
  final bool aiTypingEnabled;

  factory NoteBook.empty() => NoteBook(
    notes: const [],
    categories: const [
      NoteCategory(id: 'work', name: '工作', color: 0xFF4775EF),
      NoteCategory(id: 'life', name: '生活', color: 0xFF10AC91),
      NoteCategory(id: 'study', name: '学习', color: 0xFFF3A444),
    ],
  );

  NoteBook copyWith({
    List<Note>? notes,
    List<NoteCategory>? categories,
    Appearance? appearance,
    bool? sound,
    int? snoozeMinutes,
    bool? aiTypingEnabled,
  }) => NoteBook(
    notes: notes ?? this.notes,
    categories: categories ?? this.categories,
    appearance: appearance ?? this.appearance,
    sound: sound ?? this.sound,
    snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
    aiTypingEnabled: aiTypingEnabled ?? this.aiTypingEnabled,
  );

  Map<String, Object> toJson() => {
    'version': 1,
    'notes': [for (final item in notes) item.toJson()],
    'categories': [for (final item in categories) item.toJson()],
    'appearance': appearance.name,
    'sound': sound,
    'snoozeMinutes': snoozeMinutes,
    'aiTypingEnabled': aiTypingEnabled,
  };

  void _validate() {
    if (snoozeMinutes <= 0 ||
        notes.map((note) => note.id).toSet().length != notes.length ||
        categories.map((c) => c.id).toSet().length != categories.length) {
      throw const FormatException('本地数据格式有误');
    }
  }

  factory NoteBook.fromJson(Map<String, dynamic> json) {
    final version = json['version'] as int;
    if (version != 1) throw UnsupportedError('不支持的数据版本 $version');
    final notes = [
      for (final item in json['notes'] as List)
        Note.fromJson(item as Map<String, dynamic>),
    ];
    final categories = [
      for (final item in json['categories'] as List)
        NoteCategory.fromJson(item as Map<String, dynamic>),
    ];
    return NoteBook(
      notes: notes,
      categories: categories,
      appearance: Appearance.values.firstWhere(
        (value) => value.name == json['appearance'],
        orElse: () => Appearance.system,
      ),
      sound: json['sound'] as bool,
      snoozeMinutes: json['snoozeMinutes'] as int,
      aiTypingEnabled: json['aiTypingEnabled'] == true,
    ).._validate();
  }
}

class NoteStore {
  NoteStore([Directory? directory])
    : file = File.fromUri(
        (directory ?? _defaultDirectory()).uri.resolve('notes.json'),
      );

  final File file;
  File get _backup => File('${file.path}.bak');
  bool _recovered = false;
  bool get recoveredFromBackup => _recovered;

  static Directory _defaultDirectory() {
    final env = Platform.environment;
    final root = env['LOCALAPPDATA'] ?? env['USERPROFILE'] ?? env['HOME'];
    if (root == null) throw const FileSystemException('找不到本地用户目录');
    return Directory('$root${Platform.pathSeparator}Shike');
  }

  NoteBook _decode(List<int> bytes) {
    try {
      return NoteBook.fromJson(
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
      );
    } on TypeError {
      throw const FormatException('本地数据字段有误');
    } on ArgumentError {
      throw const FormatException('本地数据取值有误');
    }
  }

  NoteBook load() {
    _recovered = false;
    if (file.existsSync()) {
      try {
        return _decode(file.readAsBytesSync());
      } on FormatException {
        if (!_backup.existsSync()) rethrow;
      }
    } else if (!_backup.existsSync()) {
      return NoteBook.empty();
    }
    final restored = _decode(_backup.readAsBytesSync());
    _recovered = true;
    // A backup may predate the user's decision to disable cloud processing.
    return restored.copyWith(aiTypingEnabled: false);
  }

  void save(NoteBook book) {
    book._validate();
    file.parent.createSync(recursive: true);
    final next = utf8.encode(jsonEncode(book));
    if (file.existsSync()) {
      final previous = file.readAsBytesSync();
      try {
        _decode(previous);
        _replace(_backup, previous);
      } on FormatException {
        // Only replace a damaged file after successfully loading a backup.
        // Preserve the damaged bytes separately for manual recovery.
        if (!_recovered) rethrow;
        final stamp = DateTime.now().microsecondsSinceEpoch;
        File('${file.path}.corrupt-$stamp')
            .writeAsBytesSync(previous, flush: true);
      }
    }
    _replace(file, next);
    _recovered = false;
  }

  void _replace(File target, List<int> bytes) {
    final temp = File('${target.path}.tmp');
    temp.writeAsBytesSync(bytes, flush: true);
    temp.renameSync(target.path);
  }
}
