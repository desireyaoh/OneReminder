import 'package:material_ui/material_ui.dart';

import 'agenda.dart';
import 'art.dart';
import 'notes.dart';

class Overview extends StatelessWidget {
  const Overview({
    super.key,
    required this.agenda,
    required this.select,
    required this.small,
  });
  final Agenda agenda;
  final ValueChanged<Section> select;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final compact = small || MediaQuery.sizeOf(context).width < 920;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: CustomPaint(
        painter: AlpineLake(dark: context.isDark),
        child: SizedBox(
          width: double.infinity,
          height: small ? 116 : 158,
          child: Padding(
            padding: EdgeInsets.only(left: compact ? 16 : 26),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 16,
                      color: context.isDark
                          ? context.muted
                          : const Color(0xFF48648E),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      dayLabel(agenda.now),
                      style: TextStyle(
                        color: context.isDark
                            ? context.muted
                            : const Color(0xFF3D567D),
                        fontSize: compact ? 14 : 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: small ? 9 : 20),
                Row(
                  children: [
                    for (final (view, label, count) in [
                      (Section.all, '全部待办', agenda.pending),
                      (Section.today, '今日到期', agenda.today),
                      (Section.done, '已完成', agenda.done),
                    ]) ...[
                      if (view != Section.all)
                        Container(
                          margin: EdgeInsets.symmetric(
                            horizontal: compact ? 12 : 22,
                          ),
                          width: 1,
                          height: 33,
                          color: context.isDark
                              ? context.line
                              : const Color(0xFFCBDDF6),
                        ),
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => select(view),
                          borderRadius: BorderRadius.circular(6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$count',
                                style: TextStyle(
                                  color: view == Section.today
                                      ? context.blue
                                      : context.ink,
                                  fontSize: small ? 23 : 29,
                                  fontWeight: FontWeight.w700,
                                  height: 1.17,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                label,
                                style: TextStyle(
                                  color: context.isDark
                                      ? context.muted
                                      : const Color(0xFF536887),
                                  fontSize: compact ? 12 : 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Toolbar extends StatelessWidget {
  const Toolbar({
    super.key,
    required this.title,
    required this.order,
    required this.onOrder,
    required this.create,
    required this.completed,
  });
  final String title;
  final Ordering order;
  final ValueChanged<Ordering> onOrder;
  final VoidCallback create;
  final bool completed;
  String label(Ordering o) =>
      completed && o == Ordering.schedule ? '完成时间' : o.label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w700,
            color: context.ink,
            letterSpacing: .3,
          ),
        ),
      ),
      const SizedBox(width: 10),
      PopupMenuButton<Ordering>(
        initialValue: order,
        tooltip: '排序方式',
        onSelected: onOrder,
        itemBuilder: (_) => [
          for (final o in Ordering.values)
            PopupMenuItem(
              value: o,
              child: Row(
                children: [
                  Expanded(child: Text(label(o))),
                  if (o == order)
                    Icon(Icons.check_rounded, color: context.blue, size: 17),
                ],
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.sort_rounded, size: 19, color: context.muted),
              const SizedBox(width: 6),
              Text(
                label(order),
                style: TextStyle(fontSize: 14, color: context.muted),
              ),
              const SizedBox(width: 3),
              Icon(Icons.expand_more_rounded, size: 17, color: context.muted),
            ],
          ),
        ),
      ),
      const SizedBox(width: 14),
      Tooltip(
        message: 'Ctrl + N',
        child: FilledButton.icon(
          onPressed: create,
          icon: const Icon(Icons.add_rounded, size: 21),
          label: const Text(
            '新建事项',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    ],
  );
}

class EmptyList extends StatelessWidget {
  const EmptyList({super.key, required this.section});
  final Section section;
  @override
  Widget build(BuildContext context) {
    final (title, hint) = switch (section) {
      Section.search => ('没有匹配的事项', '换个关键词，或按 Esc 清空搜索'),
      Section.done => ('还没有已完成的事项', '勾选事项左侧的圆圈，就能在这里找到它'),
      Section.today => ('今天没有待办提醒', '设置在今天提醒的事项会显示在这里'),
      Section.upcoming => ('近期没有待办提醒', '未来 7 天内的提醒会显示在这里'),
      Section.category => ('这个分类还是空的', '在这里新建的事项会自动加入当前分类'),
      Section.all => ('还没有待办事项', '点击「新建事项」或按 Ctrl + N，记下第一件事'),
    };
    return LayoutBuilder(
      builder: (_, box) {
        final compact = box.maxHeight < 290;
        return Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (box.maxHeight > 150)
                  CustomPaint(
                    painter: EmptyPage(dark: context.isDark),
                    size: compact ? const Size(110, 82) : const Size(156, 116),
                  ),
                SizedBox(height: compact ? 8 : 15),
                Text(
                  title,
                  style: TextStyle(
                    color: context.ink,
                    fontWeight: FontWeight.w600,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  hint,
                  style: TextStyle(color: context.muted, fontSize: 13),
                ),
                SizedBox(height: compact ? 6 : 32),
              ],
            ),
          ),
        );
      },
    );
  }
}

class NoteTile extends StatelessWidget {
  const NoteTile({
    super.key,
    required this.note,
    required this.now,
    required this.category,
    required this.edit,
    required this.pin,
    required this.toggle,
    required this.remove,
  });
  final Note note;
  final NoteCategory? category;
  final DateTime now;
  final VoidCallback edit, pin, toggle, remove;

  @override
  Widget build(BuildContext context) {
    final completed = note.done;
    final time = completed ? note.completedAt : note.dueAt;
    final overdue = note.isDue(now);
    final clockColor = overdue
        ? context.warning
        : !completed && DateUtils.isSameDay(time, now)
        ? context.blue
        : context.muted;
    final repeat = note.repeat;
    return Material(
      color: context.scheme.surface,
      child: InkWell(
        onTap: edit,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 3),
          child: Row(
            children: [
              IconButton(
                tooltip: completed
                    ? '恢复待办'
                    : repeat == RepeatRule.once
                    ? '标为完成'
                    : '完成本次',
                onPressed: toggle,
                icon: Icon(
                  completed
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  size: 23,
                  color: completed
                      ? const Color(0xFF17AD91)
                      : const Color(0xFFA2B0C6),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      note.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: completed ? context.muted : context.ink,
                        decoration: completed
                            ? TextDecoration.lineThrough
                            : TextDecoration.none,
                        decorationColor: context.muted,
                      ),
                    ),
                    if (note.body.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          note.body,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: context.muted, fontSize: 13),
                        ),
                      ),
                    if (category != null || time != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 16,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (category case final c?)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircleAvatar(
                                    radius: 4,
                                    backgroundColor: Color(c.color),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    c.name,
                                    style: TextStyle(
                                      color: context.muted,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            if (time != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    completed
                                        ? Icons.done_rounded
                                        : note.snoozedUntil != null
                                        ? Icons.snooze_rounded
                                        : Icons.notifications_none_rounded,
                                    color: clockColor,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${overdue
                                        ? '已逾期  '
                                        : completed
                                        ? '完成于 '
                                        : note.snoozedUntil != null
                                        ? '已延后至 '
                                        : ''}${timeLabel(time, now)}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: clockColor,
                                    ),
                                  ),
                                ],
                              ),
                            if (!completed && repeat != RepeatRule.once)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.repeat_rounded,
                                    size: 15,
                                    color: context.muted,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    repeat == RepeatRule.daily ? '每天' : '每周',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: context.muted,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (!completed)
                IconButton(
                  tooltip: note.pinned ? '取消置顶' : '置顶',
                  onPressed: pin,
                  icon: Icon(
                    note.pinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    size: 19,
                    color: note.pinned ? context.blue : context.muted,
                  ),
                ),
              PopupMenuButton<bool>(
                tooltip: '更多操作',
                onSelected: (delete) => delete ? remove() : edit(),
                icon: Icon(
                  Icons.more_horiz_rounded,
                  size: 21,
                  color: context.muted,
                ),
                itemBuilder: (_) => [
                  PopupMenuItem(value: false, child: Text('编辑事项')),
                  PopupMenuItem(
                    value: true,
                    child: Text(
                      '删除事项',
                      style: TextStyle(color: context.warning),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
