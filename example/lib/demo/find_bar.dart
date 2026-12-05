import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';

class OpenMessageFind extends Intent {
  const OpenMessageFind();
}

class CloseMessageFind extends Intent {
  const CloseMessageFind();
}

class _FindStep extends Intent {
  const _FindStep(this.previous);
  final bool previous;
}

class DemoFindBar extends StatefulWidget {
  const DemoFindBar({
    super.key,
    required this.controller,
    required this.onClose,
  });
  final HtmlEmailController controller;
  final VoidCallback onClose;

  @override
  State<DemoFindBar> createState() => DemoFindBarState();
}

class DemoFindBarState extends State<DemoFindBar> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  bool _caseSensitive = false;
  bool _wholeWord = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focus();
    });
  }

  void focus() => _focus.requestFocus();

  void search() => unawaited(
    widget.controller.find(
      _query.text,
      caseSensitive: _caseSensitive,
      wholeWord: _wholeWord,
    ),
  );

  void _step(bool previous) {
    final controller = widget.controller;
    unawaited(previous ? controller.findPrevious() : controller.findNext());
  }

  void _searchQuotes() {
    widget.controller.quotedText.expandAll();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) search();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Actions(
        actions: {
          _FindStep: CallbackAction<_FindStep>(
            onInvoke: (intent) {
              _step(intent.previous);
              return null;
            },
          ),
          CloseMessageFind: CallbackAction<CloseMessageFind>(
            onInvoke: (_) {
              widget.onClose();
              return null;
            },
          ),
        },
        child: Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.f3): _FindStep(false),
            SingleActivator(LogicalKeyboardKey.f3, shift: true): _FindStep(
              true,
            ),
            SingleActivator(LogicalKeyboardKey.enter): _FindStep(false),
            SingleActivator(LogicalKeyboardKey.enter, shift: true): _FindStep(
              true,
            ),
            SingleActivator(LogicalKeyboardKey.escape): CloseMessageFind(),
          },
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _query,
                      focusNode: _focus,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        labelText: 'Find in message',
                      ),
                      onChanged: (_) => search(),
                      onEditingComplete: () {},
                      onSubmitted: (_) => _step(false),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close find',
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              ListenableBuilder(
                listenable: Listenable.merge([
                  widget.controller,
                  widget.controller.quotedText,
                ]),
                builder: (context, child) {
                  final result = widget.controller.findResult;
                  final label = _query.text.isEmpty
                      ? ''
                      : result.hasMatches
                      ? '${result.currentIndex + 1} of ${result.isTruncated ? '10000+' : result.matchCount}'
                      : 'No matches';
                  return Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (label.isNotEmpty)
                        Semantics(liveRegion: true, child: Text(label)),
                      IconButton(
                        tooltip: 'Previous match',
                        icon: const Icon(Icons.keyboard_arrow_up),
                        onPressed: result.hasMatches ? () => _step(true) : null,
                      ),
                      IconButton(
                        tooltip: 'Next match',
                        icon: const Icon(Icons.keyboard_arrow_down),
                        onPressed: result.hasMatches
                            ? () => _step(false)
                            : null,
                      ),
                      IconButton(
                        tooltip: 'Match case',
                        isSelected: _caseSensitive,
                        icon: const Icon(Icons.text_fields),
                        onPressed: () {
                          setState(() => _caseSensitive = !_caseSensitive);
                          search();
                        },
                      ),
                      IconButton(
                        tooltip: 'Whole word',
                        isSelected: _wholeWord,
                        icon: const Icon(Icons.short_text),
                        onPressed: () {
                          setState(() => _wholeWord = !_wholeWord);
                          search();
                        },
                      ),
                      if (_query.text.isNotEmpty &&
                          !result.hasMatches &&
                          widget.controller.quotedText.hasCollapsedSections)
                        TextButton(
                          onPressed: _searchQuotes,
                          child: const Text('Search quoted text'),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
