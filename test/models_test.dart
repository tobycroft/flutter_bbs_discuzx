import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/core/format.dart';
import 'package:bbs_discuzx/data/models.dart';

void main() {
  test('UserProfile 从后端权限快照识别管理员与版主', () {
    final profile = UserProfile.fromJson({
      'uid': 7,
      'username': 'boss',
      'is_admin': true,
      'is_super_admin': false,
      'is_moderator': true,
      'can_manage_reports': true,
      'moderator_fids': [1, 3],
    });
    expect(profile.canAccessAdmin, isTrue);
    expect(profile.isSuperAdmin, isFalse);
    expect(profile.canAccessModeration, isTrue);
    expect(profile.moderatorFids, [1, 3]);

    final normal = UserProfile.fromJson({'uid': 8, 'username': 'member'});
    expect(normal.canAccessAdmin, isFalse);
    expect(normal.canAccessModeration, isFalse);
  });

  test('ForumGroup 与 Forum 解析子版块与未读新帖数', () {
    final group = ForumGroup.fromJson({
      'group_id': 2,
      'name': '分区',
      'forums': [
        {
          'fid': 10,
          'name': '主版',
          'new_thread_count': 3,
          'subforums': [
            {'fid': 11, 'name': '子版', 'new_thread_count': 2},
          ],
        },
      ],
    }, 0);
    expect(group.forums.single.newThreadCount, 3);
    expect(group.forums.single.subforums.single.fid, 11);
  });

  test('visibleForumGroups 按 canAccess 过滤游客无权版块', () {
    final groups = [
      ForumGroup.fromJson({
        'group_id': 1,
        'name': '公开分区',
        'forums': [
          {
            'fid': 10,
            'name': '公开版',
            'can_access': true,
            'subforums': [
              {'fid': 11, 'name': '公开子版', 'can_access': true},
              {'fid': 12, 'name': '受限子版', 'can_access': false},
            ],
          },
          {'fid': 13, 'name': '受限版', 'can_access': false},
        ],
      }, 0),
      ForumGroup.fromJson({
        'group_id': 2,
        'name': '全受限分区',
        'forums': [
          {'fid': 20, 'name': '内部版', 'can_access': false},
        ],
      }, 1),
    ];
    final visible = visibleForumGroups(groups);
    expect(visible.length, 1);
    expect(visible.single.forums.map((f) => f.fid), [10]);
    expect(visible.single.forums.single.subforums.map((s) => s.fid), [11]);
  });

  test('ThreadDetail 解析楼层、附件与分页', () {
    final detail = ThreadDetail.fromJson({
      'thread': {'tid': 99, 'title': '标题', 'content_html': '<p>正文</p>'},
      'posts': [
        {'pid': 1, 'position': 1, 'author_name': '楼主', 'content_html': '<p>1楼</p>'},
        {'pid': 2, 'position': 2, 'author_name': '路人', 'hidden': true, 'content_html': '<p>隐藏</p>'},
      ],
      'attachments': [
        {'id': 5, 'pid': 1, 'name': 'a.png', 'url': 'https://example.com/a.png'},
      ],
      'total': 2,
      'page': 1,
      'pageCount': 1,
      'can_post': true,
      'only_author': false,
      'only_author_visible': true,
    });
    expect(detail.info.tid, 99);
    expect(detail.posts.length, 2);
    expect(detail.posts[1].hidden, isTrue);
    expect(detail.posts[1].contentHtml, '');
    expect(detail.attachments.single.name, 'a.png');
  });

  test('format 工具兼容数字与字符串布尔值', () {
    expect(asInt('42'), 42);
    expect(asInt(null, 7), 7);
    expect(asBool('1'), isTrue);
    expect(asBool(true), isTrue);
    expect(asBool('0'), isFalse);
    expect(formatCount(12345), '1.2万');
    expect(formatTime('2026-12-31 12:00:00', full: true), '2026-12-31 12:00');
  });
}
