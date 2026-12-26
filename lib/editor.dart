import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'art.dart';
import 'notes.dart';

String _two(int value) => value.toString().padLeft(2, '0');

Future<Note?> showNoteEditor(
  BuildContext context, {
  required List<NoteCategory> categories,
  Note? note,
  String? initialCategoryId,
  DateTime? initialReminder,
  bool Function(Note)? onSave,
}) {
  return showDialog<Note>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _NoteEditor(
      categories: categories,
      note: note,
      initialCategoryId: initialCategoryId,
      initialReminder: initialReminder,
      onSave: onSave,
    ),
  );
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({
    required this.categories,
    this.note,
    this.initialCategoryId,
    this.initialReminder,
    this.onSave,
  });

  final List<NoteCategory> categories;
  final Note? note;
  final String? initialCategoryId;
  final DateTime? initialReminder;
  final bool Function(Note)? onSave;

  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final _title = TextEditingController(text: widget.note?.title);
  late final _body = TextEditingController(text: widget.note?.body);
  final _titleFocus = FocusNode();
  final _hour = TextEditingController();
  final _minute = TextEditingController();
  final _timeMenu = MenuController();
  late bool _pinned = widget.note?.pinned ?? false;
  late RepeatRule _repeat = widget.note?.repeat ?? RepeatRule.once;
  String? _categoryId;
  DateTime? _date;
  String? _error;

  @override
  void initState() {
    super.initState();
    final id = widget.note == null
        ? widget.initialCategoryId
        : widget.note!.categoryId;
    if (widget.categories.any((item) => item.id == id)) _categoryId = id;
    final reminder = widget.note == null
        ? widget.initialReminder
        : widget.note!.reminder;
    if (reminder != null) _setTime(reminder);
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _titleFocus.dispose();
    _hour.dispose();
    _minute.dispose();
    super.dispose();
  }

  void _setTime(DateTime time) {
    _date = time;
    _hour.text = _two(time.hour);
    _minute.text = _two(time.minute);
    _error = null;
  }

  DateTime? get _time {
    final date = _date;
    final hour = int.tryParse(_hour.text);
    final minute = int.tryParse(_minute.text);
    if (date == null ||
        hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return null;
    }
    final old = widget.note?.reminder;
    // The form shows minutes. Keep the precise original time on text-only edits.
    if (old != null &&
        DateUtils.isSameDay(date, old) &&
        old.hour == hour &&
        old.minute == minute) {
      return old;
    }
    final time = DateTime(date.year, date.month, date.day, hour, minute);
    return time.hour == hour && time.minute == minute ? time : null;
  }

  bool get _sameSchedule =>
      _time == widget.note?.reminder && _repeat == widget.note?.repeat;

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final selected = await showDatePicker(
      context: context,
      initialDate: _date!,
      firstDate: _date!.isBefore(today) ? _date! : today,
      lastDate: DateTime(9999, 12, 31),
      helpText: '选择提醒日期',
    );
    if (!mounted || selected == null) return;
    setState(() {
      _date = selected;
      _error = null;
    });
  }

  void _cancel() {
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }

  void _save() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请输入事项标题');
      _titleFocus.requestFocus();
      return;
    }
    final now = DateTime.now();
    final time = _time;
    if (_date != null && time == null) {
      setState(() => _error = '请填写有效的时、分');
      return;
    }
    if (time != null && !_sameSchedule && !time.isAfter(now)) {
      setState(() => _error = '请选择未来的提醒时间');
      return;
    }
    final old = widget.note;
    final updated = Note(
      id: old?.id ?? now.microsecondsSinceEpoch.toString(),
      title: title,
      body: _body.text.trim(),
      categoryId: _categoryId,
      pinned: _pinned,
      createdAt: old?.createdAt ?? now,
      completedAt: time != null && !_sameSchedule ? null : old?.completedAt,
      reminder: time,
      repeat: time == null ? RepeatRule.once : _repeat,
      snoozedUntil: _sameSchedule ? old?.snoozedUntil : null,
    );
    if (widget.onSave?.call(updated) == false) {
      setState(() => _error = '写入失败，请检查磁盘空间或权限后重试');
      return;
    }
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _cancel,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.numpadEnter, control: true):
            _save,
      },
      child: Dialog(
        backgroundColor: context.scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.all(20),
        child: SizedBox(
          width: 520,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      widget.note == null ? '新建事项' : '编辑事项',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: context.ink,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: _cancel,
                      icon: Icon(
                        Icons.close_rounded,
                        color: context.muted,
                        size: 21,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _title,
                          focusNode: _titleFocus,
                          autofocus: true,
                          decoration: _input('事项标题'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: context.ink,
                          ),
                          onChanged: (_) {
                            if (_error != null) setState(() => _error = null);
                          },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _body,
                          minLines: 3,
                          maxLines: 5,
                          decoration: _input('添加备注（选填）'),
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.55,
                            color: context.ink,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _categoryRow(),
                        Divider(height: 32, color: context.line),
                        ..._reminderFields(),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _error ?? '',
                        style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _cancel,
                      style: TextButton.styleFrom(
                        foregroundColor: context.muted,
                      ),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Ctrl + Enter',
                      child: FilledButton(
                        onPressed: _save,
                        style: FilledButton.styleFrom(
                          backgroundColor: context.blue,
                          foregroundColor: context.scheme.onPrimary,
                          minimumSize: const Size(96, 42),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('保存'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _input(String hint) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      isDense: true,
      hintText: hint,
      hintStyle: TextStyle(
        color: context.muted,
        fontSize: 14,
        fontWeight: FontWeight.normal,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      filled: true,
      fillColor: context.field,
      enabledBorder: border(context.line),
      focusedBorder: border(context.blue),
    );
  }

  Widget _categoryRow() {
    return Row(
      children: [
        Text('分类', style: TextStyle(color: context.muted)),
        const SizedBox(width: 12),
        Expanded(
          child: _menu<String>(
            value: _categoryId ?? '',
            options: {
              '': const Text('无分类'),
              for (final item in widget.categories)
                item.id: Row(
                  children: [
                    CircleAvatar(backgroundColor: Color(item.color), radius: 5),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(item.name, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
            },
            onSelected: (id) =>
                setState(() => _categoryId = id.isEmpty ? null : id),
          ),
        ),
        const SizedBox(width: 16),
        OutlinedButton.icon(
          onPressed: () => setState(() => _pinned = !_pinned),
          style: OutlinedButton.styleFrom(
            foregroundColor: _pinned ? context.blue : context.muted,
            backgroundColor: _pinned
                ? context.selection
                : context.scheme.surface,
            side: BorderSide(color: _pinned ? context.blue : context.line),
            minimumSize: const Size(100, 42),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: Icon(
            _pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
            size: 17,
          ),
          label: Text(_pinned ? '已置顶' : '置顶'),
        ),
      ],
    );
  }

  Widget _menu<T>({
    required T value,
    required Map<T, Widget> options,
    required ValueChanged<T> onSelected,
  }) {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border.all(color: context.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: DropdownButton<T>(
        isExpanded: true,
        underline: const SizedBox.shrink(),
        icon: Icon(Icons.expand_more_rounded, size: 19, color: context.muted),
        borderRadius: BorderRadius.circular(12),
        dropdownColor: context.scheme.surface,
        menuMaxHeight: 280,
        value: value,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: context.ink),
        items: [
          for (final entry in options.entries)
            DropdownMenuItem<T>(value: entry.key, child: entry.value),
        ],
        onChanged: (item) {
          if (item != null) onSelected(item);
        },
      ),
    );
  }

  List<Widget> _reminderFields() {
    final date = _date;
    final snoozed = widget.note?.snoozedUntil;
    return [
      Row(
        children: [
          Icon(
            Icons.notifications_none_rounded,
            color: context.muted,
            size: 21,
          ),
          const SizedBox(width: 7),
          Text(
            '提醒',
            style: TextStyle(color: context.ink, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          Switch(
            value: date != null,
            activeTrackColor: context.blue,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (enabled) => setState(() {
              _error = null;
              if (enabled) {
                _setTime(DateTime.now().add(const Duration(minutes: 10)));
              } else {
                _date = null;
              }
            }),
          ),
        ],
      ),
      if (date != null) ...[
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickDate,
                icon: Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: context.muted,
                ),
                label: Text('${date.year}年${date.month}月${date.day}日'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.ink,
                  side: BorderSide(color: context.line),
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            _timeFields(),
            const SizedBox(width: 12),
            SizedBox(
              width: 114,
              child: _menu<RepeatRule>(
                value: _repeat,
                options: const {
                  RepeatRule.once: Text('单次'),
                  RepeatRule.daily: Text('每天'),
                  RepeatRule.weekly: Text('每周'),
                },
                onSelected: (rule) => setState(() {
                  _repeat = rule;
                  _error = null;
                }),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        children: [
          _quickTime('10 分钟后', (now) => now.add(const Duration(minutes: 10))),
          _quickTime('1 小时后', (now) => now.add(const Duration(hours: 1))),
          _quickTime(
            '明天 09:00',
            (now) => DateTime(now.year, now.month, now.day + 1, 9),
          ),
        ],
      ),
      if (_sameSchedule && snoozed != null)
        Text(
          '已延后至 ${snoozed.month}月${snoozed.day}日 ${_two(snoozed.hour)}:${_two(snoozed.minute)}',
          style: TextStyle(fontSize: 13, color: context.muted),
        ),
      if (widget.note?.done == true && date != null && !_sameSchedule)
        Text(
          '保存新提醒后，此事项将恢复为待办。',
          style: TextStyle(fontSize: 13, color: context.muted),
        ),
    ];
  }

  Widget _quickTime(String label, DateTime Function(DateTime) pick) {
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: context.blue,
        backgroundColor: context.selection,
        textStyle: const TextStyle(fontSize: 13),
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: () => setState(() => _setTime(pick(DateTime.now()))),
      child: Text(label),
    );
  }

  Widget _timeFields() {
    return RawMenuAnchor(
      controller: _timeMenu,
      overlayBuilder: _timePicker,
      child: Focus(
        skipTraversal: true,
        onFocusChange: (focused) {
          if (!focused) _timeMenu.close();
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _timeField(_hour, '时'),
            Text(
              '  :  ',
              style: TextStyle(
                color: context.muted,
                fontWeight: FontWeight.bold,
              ),
            ),
            _timeField(_minute, '分'),
          ],
        ),
      ),
    );
  }

  Widget _timeField(TextEditingController controller, String label) {
    return SizedBox(
      width: 54,
      child: TextField(
        groupId: _timeMenu,
        controller: controller,
        decoration: _input(label),
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(2),
        ],
        onTap: () {
          controller.selection = TextSelection(
            baseOffset: 0,
            extentOffset: controller.text.length,
          );
          if (!_timeMenu.isOpen) _timeMenu.open();
        },
        onChanged: (_) {
          _timeMenu.close();
          setState(() => _error = null);
        },
        style: TextStyle(fontSize: 14, color: context.ink),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _timePicker(BuildContext context, RawMenuOverlayInfo info) {
    const width = 168.0;
    const gap = 6.0;
    const padding = 8.0;
    const headerHeight = 24.0;
    const height = padding * 2 + headerHeight + 5 * _TimeWheel.itemHeight;
    final anchor = info.anchorRect;
    final below = info.overlaySize.height - anchor.bottom;
    final above = anchor.top >= below;
    final space = above ? anchor.top : below;
    final header = TextStyle(fontSize: 13, color: context.muted);
    return Positioned(
      left: anchor.center.dx - width / 2,
      top: above ? null : anchor.bottom + gap,
      bottom: above ? info.overlaySize.height - anchor.top + gap : null,
      width: width,
      height: (space - 2 * gap).clamp(0.0, height),
      child: TapRegion(
        groupId: info.tapRegionGroupId,
        onTapOutside: (_) => _timeMenu.close(),
        child: Material(
          color: context.scheme.surface,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: context.line),
          ),
          child: Padding(
            padding: const EdgeInsets.all(padding),
            child: Column(
              children: [
                SizedBox(
                  height: headerHeight,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Text('小时', style: header),
                      Text('分钟', style: header),
                    ],
                  ),
                ),
                Expanded(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        height: _TimeWheel.itemHeight,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: context.selection,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(':', style: TextStyle(color: context.blue)),
                      ),
                      Row(children: [_wheel(_hour, 24), _wheel(_minute, 60)]),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _wheel(TextEditingController field, int count) {
    final value = int.tryParse(field.text) ?? 0;
    return Expanded(
      child: _TimeWheel(
        count: count,
        value: value < count ? value : 0,
        onChanged: (value) => setState(() {
          field.value = TextEditingValue(
            text: _two(value),
            selection: const TextSelection(baseOffset: 0, extentOffset: 2),
          );
          _error = null;
        }),
      ),
    );
  }
}

class _TimeWheel extends StatefulWidget {
  const _TimeWheel({
    required this.count,
    required this.value,
    required this.onChanged,
  });

  static const itemHeight = 32.0;
  final int count;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_TimeWheel> createState() => _TimeWheelState();
}

class _TimeWheelState extends State<_TimeWheel> {
  late final _controller = FixedExtentScrollController(
    initialItem: widget.value,
    keepScrollOffset: false,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final step = event.scrollDelta.dy > 0 ? 1 : -1;
      _controller.jumpToItem(_controller.selectedItem + step);
    });
  }

  Widget _item(BuildContext context, int index) {
    final value = index % widget.count;
    final selected = value == widget.value;
    return InkWell(
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        if (index == _controller.selectedItem) {
          widget.onChanged(value);
        } else {
          _controller.jumpToItem(index);
        }
      },
      child: Center(
        child: Text(
          _two(value),
          style: TextStyle(
            fontSize: 16,
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            color: selected ? context.blue : context.muted,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ListWheelScrollView.useDelegate(
          controller: _controller,
          itemExtent: _TimeWheel.itemHeight,
          physics: const FixedExtentScrollPhysics(),
          scrollBehavior: behavior.copyWith(
            scrollbars: false,
            dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
          ),
          onSelectedItemChanged: (index) =>
              widget.onChanged(index % widget.count),
          childDelegate: ListWheelChildBuilderDelegate(builder: _item),
        ),
        // Claim one step per tick across the whole wheel, including gaps
        // between projected rows. Taps and drags still reach the list.
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: _scroll,
        ),
      ],
    );
  }
}
