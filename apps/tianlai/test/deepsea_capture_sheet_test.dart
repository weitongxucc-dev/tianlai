import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tianlai/records/deepsea_capture_sheet.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

void main() {
  sqfliteFfiInit();

  testWidgets('无框深海书写面可保存关联歌曲与播放位置的记录', (tester) async {
    final repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);

    RecordEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  final res = await openDeepSeaSongCapture(
                    context,
                    repo,
                    song: const SongSnapshot(
                      id: 'song-coast',
                      title: '海岸线',
                      artist: '林屿',
                      positionMs: 119000,
                    ),
                  );
                  saved = res.entry;
                },
                child: const Text('打开书写面'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开书写面'));
    await tester.pumpAndSettle();

    expect(find.text('海岸线'), findsOneWidget);
    expect(find.text('1:59'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('deepsea-capture-input')),
      '走到木栈道尽头时刚好放到这一段。',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('deepsea-capture-save')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.body, '走到木栈道尽头时刚好放到这一段。');
    expect(saved!.song?.id, 'song-coast');
    expect(saved!.song?.positionMs, 119000);

    final stored = await repo.list();
    expect(stored, hasLength(1));
    expect(stored.single.song?.positionMs, 119000);
  });

  testWidgets('点击底部录原音返回语音切换信号并保留草稿', (tester) async {
    final repo = await RecordRepository.open(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(repo.close);

    DeepSeaCaptureHandoff? handoff;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  final res = await openDeepSeaSongCapture(
                    context,
                    repo,
                    song: const SongSnapshot(
                      id: 'song-voice',
                      title: '海岸线',
                      artist: '林屿',
                      positionMs: 36000,
                    ),
                  );
                  handoff = res.handoff;
                },
                child: const Text('打开书写面'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开书写面'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('deepsea-capture-input')),
      '先写半句再转录音',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('录原音'));
    await tester.pumpAndSettle();

    expect(handoff, DeepSeaCaptureHandoff.voice);
    final draft = await repo.readDraft('deepsea:song-voice');
    expect(draft?.body, '先写半句再转录音');
  });
}
