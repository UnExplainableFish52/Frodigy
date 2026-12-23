import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/workspace.dart';
import 'design.dart';

typedef SaveRecord = Future<void> Function(String command, Fields fields);

class EditField {
  const EditField(
    this.key,
    this.label, {
    this.hint,
    this.numeric = false,
    this.choices,
    this.clears = const [],
  });

  final String key;
  final String label;
  final String? hint;
  final bool numeric;
  final Map<int, String>? choices;
  final List<String> clears;
}

Future<void> editRecord(
  BuildContext context, {
  required String title,
  required Fields initial,
  required List<EditField> Function(Fields) fields,
  required Future<void> Function(Fields) save,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (context) =>
      _Editor(title: title, initial: initial, fields: fields, save: save),
);

class _Editor extends StatefulWidget {
  const _Editor({
    required this.title,
    required this.initial,
    required this.fields,
    required this.save,
  });

  final String title;
  final Fields initial;
  final List<EditField> Function(Fields) fields;
  final Future<void> Function(Fields) save;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final _values = Fields.of(widget.initial);
  String? _error;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final submission = Fields.of(_values);
      for (final field
          in widget.fields(_values).where((item) => item.numeric)) {
        final value = submission[field.key]?.toString().trim() ?? '';
        submission[field.key] = value.isEmpty ? null : int.tryParse(value);
        if (value.isNotEmpty && submission[field.key] == null) {
          throw WorkspaceError('${field.label} must be a whole number.');
        }
      }
      await widget.save(submission);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = widget.fields(_values);
    return PopScope(
      canPop: !_saving,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        },
        child: AlertDialog(
          constraints: const BoxConstraints(maxWidth: 520),
          title: Text(widget.title),
          scrollable: true,
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, field) in fields.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: field.choices == null
                        ? TextFormField(
                            key: ValueKey(field.key),
                            initialValue: _values[field.key]?.toString() ?? '',
                            autofocus: index == 0,
                            enabled: !_saving,
                            decoration: InputDecoration(
                              labelText: field.label,
                              hintText: field.hint,
                            ),
                            keyboardType: field.numeric
                                ? TextInputType.number
                                : TextInputType.text,
                            onChanged: (value) => _values[field.key] = value,
                            onFieldSubmitted: (_) => _save(),
                          )
                        : DropdownButtonFormField<int>(
                            key: ValueKey((
                              field.key,
                              Object.hashAll(field.choices!.keys),
                            )),
                            initialValue:
                                field.choices!.containsKey(_values[field.key])
                                ? _values[field.key] as int
                                : field.choices!.keys.first,
                            decoration: InputDecoration(labelText: field.label),
                            isExpanded: true,
                            items: [
                              for (final option in field.choices!.entries)
                                DropdownMenuItem(
                                  value: option.key,
                                  child: Text(option.value),
                                ),
                            ],
                            onChanged: _saving
                                ? null
                                : (value) => setState(() {
                                    _values[field.key] = value == 0
                                        ? null
                                        : value;
                                    for (final key in field.clears) {
                                      _values[key] = null;
                                    }
                                  }),
                          ),
                  ),
                if (_error case final message?)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: const TextStyle(color: FrodigyColors.danger),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
