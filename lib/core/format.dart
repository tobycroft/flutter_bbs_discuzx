import 'package:intl/intl.dart';

/// 兼容后端 datetime 字符串、Unix 时间戳与常见日期格式。
DateTime? parseDate(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  if (s.isEmpty || s == '0000-00-00 00:00:00' || s == '0000-00-00') return null;
  final n = int.tryParse(s);
  if (n != null && n > 0) {
    return n > 100000000000
        ? DateTime.fromMillisecondsSinceEpoch(n)
        : DateTime.fromMillisecondsSinceEpoch(n * 1000);
  }
  try {
    return DateTime.parse(s.replaceFirst(' ', 'T'));
  } catch (_) {
    return null;
  }
}

String formatTime(dynamic v, {bool full = false}) {
  final dt = parseDate(v);
  if (dt == null) return '—';
  final now = DateTime.now();
  final diff = now.difference(dt);
  if (!full && diff.inMinutes < 1 && diff.inSeconds >= -60) return '刚刚';
  if (!full && diff.inHours < 1 && diff.inMinutes >= 0) return '${diff.inMinutes}分钟前';
  if (!full && dt.year == now.year && dt.month == now.month && dt.day == now.day) {
    return DateFormat('HH:mm').format(dt);
  }
  if (dt.year == now.year && !full) return DateFormat('MM-dd HH:mm').format(dt);
  return DateFormat('yyyy-MM-dd HH:mm').format(dt);
}

String formatCount(dynamic v) {
  final n = int.tryParse('$v') ?? 0;
  if (n >= 100000000) return '${(n / 100000000).toStringAsFixed(1)}亿';
  if (n >= 10000) return '${(n / 10000).toStringAsFixed(1)}万';
  return '$n';
}

int asInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('$v'.trim()) ?? fallback;
}

double asDouble(dynamic v, [double fallback = 0]) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  return double.tryParse('$v'.trim()) ?? fallback;
}

String asStr(dynamic v, [String fallback = '']) {
  if (v == null) return fallback;
  final s = '$v';
  return s.isEmpty ? fallback : s;
}

bool asBool(dynamic v) {
  if (v is bool) return v;
  final s = asStr(v).toLowerCase();
  return s == '1' || s == 'true' || s == 'yes';
}

List<dynamic> asList(dynamic v) => v is List ? v : const [];

Map<String, dynamic> asMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
