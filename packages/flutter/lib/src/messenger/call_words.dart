import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'format.dart';

String callName(CallItem c) => c.agentName ?? 'Support line';

bool callMissed(CallItem c) => c.direction == CallDirection.missed;

String callLine(CallItem c) {
  final word = switch (c.direction) {
    CallDirection.missed => 'Missed',
    CallDirection.dialled => 'Dialled',
    CallDirection.received => 'Received',
  };
  final seconds = c.seconds;
  if (seconds != null) return '$word, ${spoken(seconds)}';
  return switch (c.reason) {
    'no_answer' when c.direction == CallDirection.dialled => '$word, no answer',
    'declined' => '$word, declined',
    'cancelled' when c.direction == CallDirection.dialled => '$word, cancelled',
    _ => word,
  };
}

IconData callArrow(CallDirection d) => switch (d) {
  CallDirection.missed => Icons.call_missed_rounded,
  CallDirection.dialled => Icons.north_east_rounded,
  CallDirection.received => Icons.south_west_rounded,
};

String refusalText(String? code) => switch (code) {
  'no_agent' || 'take_the_chat_first' =>
    'No one is on your chat yet. Send a message and '
        'call once a person joins.',
  'minutes_used' || 'call_minutes_used' =>
    'Calls are not available right now. Please send a message.',
  'recording_unavailable' =>
    'Calls cannot be recorded right now, so they are off.',
  'calls_off' ||
  'customer_calls_off' => 'Calls are turned off. Please send a message.',
  'rate_limited' => 'Too many calls. Please wait a minute.',
  _ => 'The call could not be connected. Please try again.',
};
