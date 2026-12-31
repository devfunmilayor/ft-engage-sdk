import 'package:flutter/material.dart';

String clock(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

String listTime(BuildContext context, DateTime t, {DateTime? now}) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final l = t.toLocal();
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final day = DateUtils.dateOnly(l);
  final ago = today.difference(day).inHours / 24;
  if (ago < 0.5) return clock(t);
  if (ago < 1.5) return 'Yesterday';
  if (ago < 6.5) return days[l.weekday - 1];
  return '${l.day} ${months[l.month - 1]}';
}

String dayLabel(BuildContext context, DateTime t, {DateTime? now}) {
  final day = DateUtils.dateOnly(t.toLocal());
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  if (day == today) return 'Today';
  return listTime(context, t, now: now);
}

String spoken(int seconds) => seconds < 60
    ? '$seconds s'
    : '${seconds ~/ 60} min ${(seconds % 60).toString().padLeft(2, '0')} s';

String timer(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

String fileSize(int bytes) => bytes >= 1024 * 1024
    ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
    : '${(bytes / 1024).ceil()} KB';
