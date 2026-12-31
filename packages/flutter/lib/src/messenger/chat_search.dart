import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'host.dart';

class SearchBox extends StatelessWidget {
  const SearchBox({
    super.key,
    required this.host,
    required this.hint,
    required this.onChanged,
    this.controller,
  });

  final MessengerHost host;
  final String hint;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: TextStyle(fontSize: 14, color: c.ink),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: c.alt,
          hintText: hint,
          hintStyle: TextStyle(color: c.muted),
          prefixIcon: Icon(Icons.search_rounded, color: c.muted, size: 20),
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class ChatSearchField extends StatefulWidget {
  const ChatSearchField({super.key, required this.host});

  final MessengerHost host;

  @override
  State<ChatSearchField> createState() => _ChatSearchFieldState();
}

class _ChatSearchFieldState extends State<ChatSearchField> {
  Timer? _wait;
  late final _text = TextEditingController(text: widget.host.snapshot.query);

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SearchBox(
    host: widget.host,
    controller: _text,
    hint: 'Search messages and people',
    onChanged: (q) {
      _wait?.cancel();
      _wait = Timer(
        const Duration(milliseconds: 350),
        () => unawaited(widget.host.data.loadHistory(query: q.trim())),
      );
    },
  );
}
