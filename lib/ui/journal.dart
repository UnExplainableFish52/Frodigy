import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/workspace.dart';
import '../data/workspace_worker.dart';
import 'design.dart';
import 'record_editor.dart';

enum _JournalSaveState { clean, unsaved, saving, saved, failed }

class JournalPage extends StatefulWidget {
  const JournalPage({
    super.key,
    required this.data,
    required this.now,
    required this.save,
  });

  final WorkspaceSnapshot data;
  final DateTime now;
  final SaveRecord save;

  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  final _searchController = TextEditingController();
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  String _search = '';
  int? _selectedId;
  int? _selectedRevision;
  String _draftDay = '';
  bool _creatingNew = false;
  bool _compactEditor = false;
  bool _dirty = false;
  _JournalSaveState _saveState = _JournalSaveState.clean;
  String? _error;

  @override
  void initState() {
    super.initState();
    _draftDay = localDay(widget.now);
    final first = widget.data.journalEntries.firstOrNull;
    if (first != null) {
      _loadEntry(first, notify: false);
    }
  }

  @override
  void didUpdateWidget(JournalPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_creatingNew &&
        _selectedId == null &&
        _saveState == _JournalSaveState.saved &&
        widget.data.journalEntries.isNotEmpty) {
      final match = widget.data.journalEntries.firstWhere(
        (row) =>
            row.text('title') == _titleController.text.trim() &&
            row.text('body') == _bodyController.text,
        orElse: () => widget.data.journalEntries.first,
      );
      _selectedId = match.number('id');
      _selectedRevision = match.number('revision');
      _creatingNew = false;
      return;
    }
    if (_creatingNew || _dirty) return;
    if (_selectedId == null) {
      final first = widget.data.journalEntries.firstOrNull;
      if (first != null) _loadEntry(first, notify: false);
    } else {
      final match = widget.data.journalEntries
          .where((row) => row['id'] == _selectedId)
          .firstOrNull;
      if (match != null && match['revision'] != _selectedRevision) {
        _loadEntry(match, notify: false);
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  List<Fields> get _visible => widget.data.journalEntries.where((entry) {
    if (_search.isEmpty) return true;
    final haystack =
        '${entry.text('title')} ${entry.text('body')} ${entry.text('entry_day')}'
            .toLowerCase();
    return haystack.contains(_search);
  }).toList();

  int? _lifeDay(String entryDay) {
    final birthday = widget.data.profile.text('birth_day');
    if (birthday.isEmpty || entryDay.isEmpty) return null;
    try {
      final diff = calendarDay(entryDay).difference(calendarDay(birthday)).inDays;
      return diff >= 0 ? diff + 1 : null;
    } catch (_) {
      return null;
    }
  }

  void _loadEntry(Fields entry, {bool notify = true}) {
    void assign() {
      _selectedId = entry.number('id');
      _selectedRevision = entry.number('revision');
      _draftDay = entry.text('entry_day');
      _creatingNew = false;
      _dirty = false;
      _saveState = _JournalSaveState.saved;
      _error = null;
      _titleController.text = entry.text('title');
      _bodyController.text = entry.text('body');
    }

    if (notify) {
      setState(assign);
    } else {
      assign();
    }
  }

  void _startNewEntry({bool openEditor = true}) {
    setState(() {
      _selectedId = null;
      _selectedRevision = null;
      _draftDay = localDay(widget.now);
      _creatingNew = true;
      _compactEditor = openEditor;
      _dirty = false;
      _saveState = _JournalSaveState.unsaved;
      _error = null;
      _titleController.clear();
      _bodyController.clear();
    });
  }

  void _markDirty() {
    if (!_dirty || _saveState != _JournalSaveState.unsaved) {
      setState(() {
        _dirty = true;
        _saveState = _JournalSaveState.unsaved;
        _error = null;
      });
    } else {
      setState(() {});
    }
  }

  Future<bool> _saveCurrent() async {
    if (_saveState == _JournalSaveState.saving) return false;
    setState(() {
      _saveState = _JournalSaveState.saving;
      _error = null;
    });
    final previousIds = {
      for (final row in widget.data.journalEntries) row.number('id'),
    };
    try {
      final payload = <String, Object?>{
        if (_selectedId != null) ...{
          'id': _selectedId,
          'revision': _selectedRevision,
        },
        'entry_day': _draftDay.isEmpty ? localDay(widget.now) : _draftDay,
        'title': _titleController.text,
        'body': _bodyController.text,
      };
      await widget.save('saveJournalEntry', payload);
      if (!mounted) return true;
      setState(() {
        _dirty = false;
        _saveState = _JournalSaveState.saved;
        if (_selectedId == null) {
          final created = widget.data.journalEntries
              .where((row) => !previousIds.contains(row.number('id')))
              .firstOrNull ??
              widget.data.journalEntries.firstOrNull;
          if (created != null) {
            _selectedId = created.number('id');
            _selectedRevision = created.number('revision');
            _creatingNew = false;
          }
        } else {
          _creatingNew = false;
          final updated = widget.data.journalEntries
              .where((row) => row['id'] == _selectedId)
              .firstOrNull;
          if (updated != null) _selectedRevision = updated.number('revision');
        }
      });
      return true;
    } catch (error) {
      if (mounted) {
        setState(() {
          _saveState = _JournalSaveState.failed;
          _error = error.toString();
        });
      }
      return false;
    }
  }

  Future<bool> _confirmDiscardOrSave() async {
    if (!_dirty) return true;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Unsaved journal changes'),
        constraints: const BoxConstraints(maxWidth: 460),
        content: const Text(
          'You have unsaved text in this entry. Save it before switching?',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, 'keep'),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text('Discard changes'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (choice == 'discard') return true;
    if (choice == 'save') return _saveCurrent();
    return false;
  }

  Future<void> _selectEntry(Fields entry) async {
    if (_selectedId == entry.number('id') && !_creatingNew) {
      setState(() => _compactEditor = true);
      return;
    }
    if (!await _confirmDiscardOrSave()) return;
    if (!mounted) return;
    _loadEntry(entry);
    setState(() => _compactEditor = true);
  }

  Future<void> _handleNewEntry() async {
    if (!await _confirmDiscardOrSave()) return;
    if (!mounted) return;
    _startNewEntry();
  }

  int _wordCount(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(RegExp(r'\s+')).length;
  }

  Widget _saveStatusBadge() {
    final (label, color, icon) = switch (_saveState) {
      _JournalSaveState.unsaved => (
        'Unsaved',
        FrodigyColors.warning,
        Icons.edit_note,
      ),
      _JournalSaveState.saving => (
        'Saving…',
        FrodigyColors.primary,
        Icons.sync,
      ),
      _JournalSaveState.saved => (
        'Saved locally',
        FrodigyColors.success,
        Icons.check_circle_outline,
      ),
      _JournalSaveState.failed => (
        "Couldn't save",
        FrodigyColors.danger,
        Icons.error_outline,
      ),
      _JournalSaveState.clean => (
        'Saved locally',
        FrodigyColors.muted,
        Icons.check_circle_outline,
      ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 4),
        Text(label, style: mono.copyWith(color: color)),
      ],
    );
  }

  Widget _listPane(BuildContext context) {
    final visible = _visible;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            'Personal Journal',
            action: FilledButton.icon(
              onPressed: _handleNewEntry,
              icon: const Icon(Icons.edit_note, size: 16),
              label: const Text('New entry'),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              labelText: 'Search journal entries',
              prefixIcon: Icon(Icons.search, size: 16),
            ),
            onChanged: (value) =>
                setState(() => _search = value.trim().toLowerCase()),
          ),
          const SizedBox(height: 8),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                widget.data.journalEntries.isEmpty
                    ? 'Write your first entry.'
                    : 'No entries match your search.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          for (final entry in visible) _entryCard(context, entry),
        ],
      ),
    );
  }

  Widget _entryCard(BuildContext context, Fields entry) {
    final selected = !_creatingNew && _selectedId == entry['id'];
    final day = entry.text('entry_day');
    final lifeDay = _lifeDay(day);
    final title = entry.text('title').isEmpty
        ? 'Untitled entry'
        : entry.text('title');
    final excerpt = entry.text('body').trim().replaceAll(RegExp(r'\s+'), ' ');
    return RowSurface(
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _selectEntry(entry),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                lifeDay != null ? 'Day $lifeDay · $day' : day,
                style: mono.copyWith(color: FrodigyColors.primary),
              ),
              const SizedBox(height: 2),
              Text(
                title,
                style: heading(14, 20),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (excerpt.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  excerpt,
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _editorPane(BuildContext context, {required bool compact}) {
    if (!_creatingNew && _selectedId == null) {
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PanelHeading('Write your first entry'),
            const SizedBox(height: 8),
            Text(
              'Capture daily experiences, learning progress, reflections, and ideas. Entries stay local in SQLite and outside external tooling.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _handleNewEntry,
              icon: const Icon(Icons.edit_note, size: 16),
              label: const Text('New entry'),
            ),
          ],
        ),
      );
    }
    final localizations = MaterialLocalizations.of(context);
    final lifeDay = _lifeDay(_draftDay);
    String formattedDate = _draftDay;
    try {
      formattedDate = localizations.formatFullDate(calendarDay(_draftDay));
    } catch (_) {}
    final body = _bodyController.text;
    final words = _wordCount(body);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
            _saveCurrent(),
      },
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    if (await _confirmDiscardOrSave() && mounted) {
                      setState(() => _compactEditor = false);
                    }
                  },
                  icon: const Icon(Icons.arrow_back, size: 16),
                  label: const Text('Back to entries'),
                ),
              ),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (lifeDay != null)
                      Text(
                        'Day $lifeDay',
                        style: mono.copyWith(color: FrodigyColors.primary),
                      ),
                    Text(
                      formattedDate,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _saveStatusBadge(),
                    FilledButton.icon(
                      onPressed: _saveState == _JournalSaveState.saving
                          ? null
                          : _saveCurrent,
                      icon: const Icon(Icons.save_outlined, size: 16),
                      label: Text(
                        _saveState == _JournalSaveState.saving
                            ? 'Saving…'
                            : 'Save',
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (_error case final message?) ...[
              const SizedBox(height: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: FrodigyColors.dangerContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 16,
                        color: FrodigyColors.onDangerContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          message,
                          style: const TextStyle(
                            color: FrodigyColors.onDangerContainer,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _saveCurrent,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _titleController,
              style: heading(24, 30, tracking: -.3),
              decoration: const InputDecoration(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 4),
                hintText: 'Untitled entry',
                labelText: 'Entry title',
                floatingLabelBehavior: FloatingLabelBehavior.never,
              ),
              onChanged: (_) => _markDirty(),
            ),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: compact ? 1400 : 720),
                child: TextField(
                  controller: _bodyController,
                  minLines: 16,
                  maxLines: null,
                  style: const TextStyle(fontSize: 15, height: 24 / 15),
                  decoration: const InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    alignLabelWithHint: true,
                    labelText: 'Journal notes',
                    floatingLabelBehavior: FloatingLabelBehavior.never,
                    hintText:
                        'Write about what happened, what you learned, challenges, or ideas…',
                  ),
                  onChanged: (_) => _markDirty(),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  '$words words · ${body.length} characters',
                  style: mono.copyWith(color: FrodigyColors.quiet),
                ),
                Text(
                  'Global journal · stored offline in SQLite',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      if (space.maxWidth < 716) {
        return _compactEditor && (_creatingNew || _selectedId != null)
            ? _editorPane(context, compact: true)
            : _listPane(context);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 280, maxWidth: 360),
            child: SizedBox(
              width: (space.maxWidth - 16) / 3,
              child: _listPane(context),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(child: _editorPane(context, compact: false)),
        ],
      );
    },
  );
}
