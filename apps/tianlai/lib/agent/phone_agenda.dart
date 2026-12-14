import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const phoneChannel = MethodChannel('app.yanzhen.tianlai/phone_sources');

typedef CalendarEntry = ({
  String title,
  DateTime start,
  DateTime end,
  bool all,
});

/// One local opt-in shared by the daily brief and the app list.
final agendaChanges = ValueNotifier<int>(0);

Future<bool> agendaEnabled() async =>
    await phoneChannel.invokeMethod<bool>('agendaStatus') == true;

Future<bool> setAgendaEnabled(bool show) async {
  if (!show) {
    await phoneChannel.invokeMethod<void>('agendaOff');
  } else if (await phoneChannel.invokeMethod<bool>('agendaOn') != true) {
    return false;
  }
  agendaChanges.value++;
  return true;
}

Future<List<CalendarEntry>> todayCalendar() async {
  final values = await phoneChannel.invokeListMethod<Object?>('agendaToday');
  return [
    for (final value in values ?? const [])
      if (value case {
        'title': final String title,
        'start': final int start,
        'end': final int end,
        'all': final bool all,
      })
        (
          title: title,
          start: DateTime.fromMillisecondsSinceEpoch(start),
          end: DateTime.fromMillisecondsSinceEpoch(end),
          all: all,
        ),
  ];
}
