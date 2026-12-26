import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'agenda.dart';
import 'art.dart';
import 'notes.dart';

class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    required this.agenda,
    required this.section,
    required this.categoryId,
    required this.search,
    required this.focus,
    required this.onSearch,
    required this.onSelect,
    required this.onEdit,
    required this.onDelete,
    required this.onSettings,
  });

  final Agenda agenda;
  final Section section;
  final String? categoryId;
  final TextEditingController search;
  final FocusNode focus;
  final ValueChanged<String> onSearch;
  final void Function(Section, String?) onSelect;
  final void Function(NoteCategory?) onEdit;
  final ValueChanged<NoteCategory> onDelete;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 940;
    return Container(
      width: compact ? 188 : 222,
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: context.line)),
      ),
      child: Material(
        color: context.isDark
            ? const Color(0xFF101827)
            : const Color(0xFFF6F8FC),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(8, compact ? 18 : 26, 8, 22),
                child: Row(
                  children: [
                    const CustomPaint(
                      size: Size.square(37),
                      painter: AppMark(),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'ONE提醒',
                          style: TextStyle(
                            color: context.ink,
                            fontSize: compact ? 18 : 21,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () {
                    search.clear();
                    onSearch('');
                    focus.unfocus();
                  },
                },
                child: TextField(
                  controller: search,
                  focusNode: focus,
                  onChanged: onSearch,
                  style: TextStyle(fontSize: 14, color: context.ink),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: context.scheme.surface,
                    hintText: '搜索事项',
                    hintStyle: TextStyle(color: context.muted, fontSize: 13),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: context.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: context.blue),
                    ),
                    prefixIconConstraints: const BoxConstraints.tightFor(
                      width: 36,
                      height: 40,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: context.muted,
                    ),
                    suffixIconConstraints: const BoxConstraints(maxHeight: 36),
                    suffixIcon: search.text.isNotEmpty
                        ? IconButton(
                            tooltip: '清除搜索',
                            onPressed: () {
                              search.clear();
                              onSearch('');
                              focus.requestFocus();
                            },
                            icon: Icon(
                              Icons.close_rounded,
                              color: context.muted,
                              size: 16,
                            ),
                          )
                        : compact
                        ? null
                        : Padding(
                            padding: EdgeInsets.only(right: 10),
                            child: Text(
                              'Ctrl K',
                              style: TextStyle(
                                fontSize: 11,
                                color: context.muted,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final (item, count) in [
                      (Section.all, agenda.pending),
                      (Section.today, agenda.today),
                      (Section.upcoming, agenda.upcoming),
                      (Section.done, agenda.done),
                    ])
                      _entry(context, item, count),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child: Divider(color: context.line, height: 28),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 13, right: 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '我的分类',
                              style: TextStyle(
                                color: context.muted,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => onEdit(null),
                            tooltip: '新建分类',
                            icon: Icon(
                              Icons.add_rounded,
                              color: context.muted,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final category in agenda.book.categories)
                      _entry(
                        context,
                        Section.category,
                        agenda.categoryCount[category.id] ?? 0,
                        category,
                      ),
                  ],
                ),
              ),
              Divider(color: context.line, height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onSettings,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.settings_outlined,
                          color: context.muted,
                          size: 21,
                        ),
                        SizedBox(width: 12),
                        Text(
                          '设置',
                          style: TextStyle(fontSize: 15, color: context.ink),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _entry(
    BuildContext context,
    Section view,
    int count, [
    NoteCategory? category,
  ]) {
    final selected =
        section == view && (category == null || categoryId == category.id);
    final color = selected
        ? context.blue
        : context.isDark
        ? context.ink
        : const Color(0xFF41516A);
    final radius = BorderRadius.circular(10);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        borderRadius: radius,
        color: selected ? context.selection : Colors.transparent,
        // Apply selection immediately without animating both rows on each click.
        animationDuration: Duration.zero,
        child: InkWell(
          onTap: () => onSelect(view, category?.id),
          hoverDuration: Duration.zero,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          borderRadius: radius,
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                const SizedBox(width: 13),
                if (category == null)
                  Icon(
                    view.icon,
                    size: 21,
                    color: selected ? context.blue : context.muted,
                  )
                else
                  SizedBox(
                    width: 21,
                    child: Center(
                      child: CircleAvatar(
                        backgroundColor: Color(category.color),
                        radius: 5.5,
                      ),
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    category?.name ?? view.title,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ),
                if (category == null || count > 0)
                  Text(
                    '$count',
                    style: TextStyle(
                      color: selected ? context.blue : context.muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                if (category == null)
                  const SizedBox(width: 15)
                else
                  PopupMenuButton<bool>(
                    tooltip: '管理${category.name}',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 122),
                    iconSize: 17,
                    iconColor: context.muted,
                    icon: const Icon(Icons.more_horiz_rounded),
                    onSelected: (remove) =>
                        remove ? onDelete(category) : onEdit(category),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: false, child: Text('编辑分类')),
                      PopupMenuItem(
                        value: true,
                        child: Text(
                          '删除分类',
                          style: TextStyle(color: context.warning),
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
}
