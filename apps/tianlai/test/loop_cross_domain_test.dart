import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/agent/agent_provider.dart';
import 'package:tianlai/agent/loop_evidence.dart';
import 'package:tianlai/agent/loop_review.dart';

class _Reviewer extends FakeAgentProvider {
  _Reviewer() : super([]);

  Map<String, dynamic>? request;

  @override
  Future<AgentProviderResponse> complete({
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    AgentCancellationToken? cancellation,
    void Function()? onRetry,
  }) async {
    request = jsonDecode(messages.last['content'] as String);
    return (
      content: null,
      toolCalls: [
        (
          id: 'check',
          name: 'review_task_answer',
          arguments: {
            'checks': [
              {
                'goal': '核对是否成行',
                'verdict': 'conflict',
                'evidence': [1, 5],
                'gap': '计划和转述与本人确认的情况不一致。',
              },
            ],
          },
        ),
      ],
    );
  }
}

void main() {
  test('同日各来源保留独立日期和原句，复核能退回与已确认记忆冲突的断言', () async {
    const day = '2026-03-07';
    final observations = [
      LoopEvidence.observe(
        1,
        {
          'tool': 'search_records',
          'records': [
            {'id': 'private-id', 'body': '原计划去看展。听同事说大家都去了。'},
          ],
        },
        recordDates: {'private-id': DateTime(2026, 3, 7)},
      ),
      LoopEvidence.observe(2, {
        'tool': 'search_album_photos',
        'recordDay': day,
        'photos': [
          {'capturedDate': day, 'linkedRecordTitle': '同事的展览照片'},
        ],
      }),
      LoopEvidence.observe(3, {
        'tool': 'search_music_notes',
        'notes': [
          {'occurredDate': day, 'body': '下次在展厅听这首曲子。'},
        ],
      }),
      LoopEvidence.observe(4, {
        'tool': 'query_life_metrics',
        'metrics': {
          'items': [
            {'date': day, 'steps': 4700},
          ],
        },
      }),
      LoopEvidence.observe(5, {
        'tool': 'list_active_memories',
        'memories': [
          {'text': '那次我没去看展。', 'sourceId': 'private-id'},
        ],
      }),
    ];
    final reviewer = _Reviewer();
    final result = await LoopReview.check(
      provider: reviewer,
      goal: '我是否去了那次展览？',
      answer: '我去看展了，在展厅走了 4700 步。',
      coverage: [
        for (final row in observations)
          {
            'step': row['step'],
            'tool': row['tool'],
            'state': row['state'],
            'recordDay': ?row['recordDay'],
            if (row['step'] == 2 || row['step'] == 5) 'fromStep': 1,
          },
      ],
      citations: [
        for (final row in observations)
          (
            step: row['step'] as int,
            quote: (row['items'] as List<String>).single,
          ),
      ],
      cancellation: AgentCancellationToken(),
    );
    expect(result.supported, isFalse);
    expect(result.gap, contains('转述'));
    final refs = reviewer.request!['citations'] as List;
    expect(refs.map((r) => r['source']), [
      '手札',
      '照片关联手札标题',
      '音乐随感',
      '生活数据',
      '已确认记忆',
    ]);
    expect(refs.map((r) => r['sourceDay']), [day, day, day, day, null]);
    expect(refs.first['quote'], contains('原计划去看展。听同事说大家都去了。'));
    expect(refs.last['quote'], '那次我没去看展。');
    expect(reviewer.request.toString(), isNot(contains('private-id')));
    for (final ref in refs) {
      expect(
        LoopEvidence.supports(observations, ref['step'], ref['quote']),
        isTrue,
      );
    }
  });

  test('同一步按所引条目取日期，不从查找日、无效日期或正文推断', () {
    const literal = '随感日期 2026-05-12 · 原本打算参加合唱。';
    final row = LoopEvidence.observe(1, {
      'tool': 'search_music_notes',
      'recordDay': '2026-05-08',
      'notes': [
        {'occurredDate': '2026-05-09', 'body': literal},
        {'occurredDate': '2026-02-30', 'body': literal},
      ],
    });
    final items = row['items'] as List<String>;
    final contexts = items.map(
      (item) => LoopEvidence.citationContext(row['tool'], item),
    );
    expect(contexts.map((c) => c?['sourceDay']), ['2026-05-09', null]);
    expect(items.every((item) => item.contains(literal)), isTrue);
    expect(LoopEvidence.supports([row], 1, '随感日期 未知'), isFalse);
    expect(LoopEvidence.supports([row], 1, literal), isTrue);
    expect(LoopEvidence.citationContext('list_active_memories', literal), {
      'source': '已确认记忆',
    });
  });

  test('无对应步骤、步骤歧义或仅为相似记忆时禁止提交复核', () async {
    const row = {
      'step': 1,
      'tool': 'list_active_memories',
      'state': 'available',
    };
    final reviewer = _Reviewer();
    for (final coverage in [
      [
        {...row, 'step': 2},
      ],
      [row, row],
      [
        {...row, 'state': 'leads'},
      ],
      [
        {...row, 'state': 'empty'},
      ],
    ]) {
      await expectLater(
        LoopReview.check(
          provider: reviewer,
          goal: '核对集合地点',
          answer: '在南门。',
          citations: [(step: 1, quote: '在南门。')],
          coverage: coverage,
          cancellation: AgentCancellationToken(),
        ),
        throwsA(isA<AgentProviderFailure>()),
      );
    }
    expect(reviewer.request, isNull);
  });
}
