import 'package:flutter_test/flutter_test.dart';
import 'package:bbs_discuzx/ui/screens/home_screen.dart';

void main() {
  test('播放条 10~12 段从左至右均分映射轮播索引', () {
    for (final count in [10, 11, 12]) {
      const width = 360.0;
      final segment = width / count;
      for (var i = 0; i < count; i++) {
        final center = segment * (i + 0.5);
        expect(bannerIndexFromX(center, width, count), i);
      }
      expect(bannerIndexFromX(0, width, count), 0);
      expect(bannerIndexFromX(width, width, count), count - 1);
      expect(bannerIndexFromX(-10, width, count), 0);
      expect(bannerIndexFromX(width + 10, width, count), count - 1);
    }
  });

  test('空轮播与异常宽度不抛错', () {
    expect(bannerIndexFromX(0, 0, 12), 0);
    expect(bannerIndexFromX(50, 360, 0), 0);
  });
}
