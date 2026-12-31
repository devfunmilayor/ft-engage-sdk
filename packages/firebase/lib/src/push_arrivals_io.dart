import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'push_arrivals.dart';

class FilePushArrivals implements PushArrivals {
  FilePushArrivals({Future<Directory> Function()? root})
    : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;

  static const _limit = 200;
  static final _send = RegExp(r'^[0-9a-fA-F-]{36}$');

  Future<Directory> _folder() async =>
      Directory('${(await _root()).path}/ft_engage_arrivals');

  @override
  Future<void> keep(String send) async {
    if (!_send.hasMatch(send)) return;
    final folder = await _folder();
    await folder.create(recursive: true);
    if (await folder.list().length >= _limit) return;
    await File('${folder.path}/$send').create();
  }

  @override
  Future<List<String>> take() async {
    final folder = await _folder();
    if (!await folder.exists()) return const [];
    final sends = <String>[];
    await for (final file in folder.list()) {
      final name = file.uri.pathSegments.last;
      try {
        await file.delete();
      } on FileSystemException {
        continue;
      }
      if (_send.hasMatch(name)) sends.add(name);
    }
    return sends;
  }
}
