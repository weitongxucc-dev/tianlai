import '../album/album_store.dart';
import '../records/record.dart';
import '../records/record_repository.dart';
import '../ui/app_theme.dart';

/// 记录回顾的时间范围。边界都按本地日期计算，与记录列表的日期语义一致。
enum CompanionRecordRange {
  today('今天'),
  last7Days('最近 7 天'),
  thisMonth('本月'),
  all('全部');

  const CompanionRecordRange(this.label);

  final String label;

  DateTime? start(DateTime now) => switch (this) {
    CompanionRecordRange.today => DateTime(now.year, now.month, now.day),
    CompanionRecordRange.last7Days => DateTime(
      now.year,
      now.month,
      now.day - 6,
    ),
    CompanionRecordRange.thisMonth => DateTime(now.year, now.month),
    CompanionRecordRange.all => null,
  };

  DateTime? end(DateTime now) => switch (this) {
    CompanionRecordRange.thisMonth => DateTime(now.year, now.month + 1),
    CompanionRecordRange.all => null,
    _ => DateTime(now.year, now.month, now.day + 1),
  };
}

/// 找照片的时间范围。
enum CompanionPhotoRange {
  today('今天'),
  last30Days('最近 30 天'),
  all('全部');

  const CompanionPhotoRange(this.label);

  final String label;

  DateTime? start(DateTime now) => switch (this) {
    CompanionPhotoRange.today => DateTime(now.year, now.month, now.day),
    CompanionPhotoRange.last30Days => DateTime(
      now.year,
      now.month,
      now.day - 29,
    ),
    CompanionPhotoRange.all => null,
  };

  DateTime? end(DateTime now) => switch (this) {
    CompanionPhotoRange.all => null,
    _ => DateTime(now.year, now.month, now.day + 1),
  };
}

enum CompanionGreetingAction { createRecord, openAlbum }

class CompanionGreeting {
  const CompanionGreeting({required this.text, this.action});

  final String text;
  final CompanionGreetingAction? action;
}

class CompanionData {
  const CompanionData({
    required this.greeting,
    required this.records,
    required this.photos,
    required this.query,
  });

  final CompanionGreeting greeting;
  final List<RecordEntry> records;
  final List<AlbumPhotoHit> photos;
  final String query;

  bool get hasQuery => query.trim().isNotEmpty;
}

/// 根据本地时间和本机真实数据生成一条问候。
///
/// 只陈述可以核对的记录数、最后一条标题和照片数；没有数据时给出可开始
/// 的动作，不推断心情，也不把资料说成 AI 已经读过。
CompanionGreeting buildCompanionGreeting({
  required DateTime now,
  required List<RecordEntry> weekRecords,
  required RecordEntry? latest,
  required int photoCount,
}) {
  final todayStart = DateTime(now.year, now.month, now.day);
  final todayRecords = weekRecords
      .where((entry) => !entry.createdAt.isBefore(todayStart))
      .toList();
  final photoSentence = photoCount > 0 ? '相册有 $photoCount 张照片。' : '相册还没有照片。';
  final String fact;
  if (todayRecords.isNotEmpty) {
    fact =
        '今天写了 ${todayRecords.length} 条，'
        '最后一条是《${todayRecords.first.displayTitle}》。';
  } else if (weekRecords.isNotEmpty) {
    fact =
        '今天还没有记录；最近 7 天写了 ${weekRecords.length} 条，'
        '最后一条是《${weekRecords.first.displayTitle}》。';
  } else if (latest != null) {
    fact =
        '最近 7 天还没有记录，'
        '上次是 ${dateLabel(latest.createdAt)}《${latest.displayTitle}》。';
  } else {
    fact = '还没有记录。';
  }
  final action = latest == null
      ? CompanionGreetingAction.createRecord
      : photoCount == 0
      ? CompanionGreetingAction.openAlbum
      : null;
  return CompanionGreeting(
    text: '${_timeOfDayGreeting(now)}$fact$photoSentence',
    action: action,
  );
}

String _timeOfDayGreeting(DateTime now) {
  final hour = now.hour;
  if (hour >= 5 && hour < 11) return '早上好。';
  if (hour >= 11 && hour < 13) return '中午好。';
  if (hour >= 13 && hour < 18) return '下午好。';
  if (hour >= 18 && hour < 23) return '晚上好。';
  return '夜深了。';
}

/// 陪伴页的数据读取。只做本机查询，不发起网络请求。
class CompanionController {
  CompanionController(this.repository, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final RecordRepository repository;
  final DateTime Function() _now;

  CompanionRecordRange recordRange = CompanionRecordRange.last7Days;
  CompanionPhotoRange photoRange = CompanionPhotoRange.last30Days;
  String query = '';

  bool get hasQuery => query.trim().isNotEmpty;

  Future<CompanionData> load() async {
    final now = _now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final weekStart = DateTime(now.year, now.month, now.day - 6);
    final weekRecords = await repository.recordsInRange(
      from: weekStart,
      until: tomorrow,
    );
    final latest = weekRecords.isNotEmpty
        ? weekRecords.first
        : await repository.latest();
    final photoCount = await repository.album.count();
    final records = await repository.recordsInRange(
      search: query,
      from: recordRange.start(now),
      until: recordRange.end(now),
    );
    final photos = await repository.album.searchPhotos(
      search: query,
      from: photoRange.start(now),
      until: photoRange.end(now),
    );
    return CompanionData(
      greeting: buildCompanionGreeting(
        now: now,
        weekRecords: weekRecords,
        latest: latest,
        photoCount: photoCount,
      ),
      records: records,
      photos: photos,
      query: query.trim(),
    );
  }
}
