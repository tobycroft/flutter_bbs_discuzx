import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/predownload_controller.dart';

/// 预下载二级细节设置页：细则开关、并发线程拖动条与功能/原理说明。
class PreDownloadSettingsScreen extends ConsumerWidget {
  const PreDownloadSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(preDownloadProvider);
    final notifier = ref.read(preDownloadProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('预下载细节设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
        children: [
          if (!state.enabled)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline,
                        size: 18, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '「我的」页的总开关尚未开启，以下设置暂不生效。',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('帖子预下载'),
                  subtitle: Text(
                    '预下载首页帖子的正文与楼层，离线也可直接阅读',
                    style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                  ),
                  value: state.threadEnabled,
                  onChanged: notifier.setThreadEnabled,
                ),
                Divider(height: 1, color: scheme.outlineVariant),
                SwitchListTile(
                  title: const Text('图片预下载'),
                  subtitle: Text(
                    '连同帖子正文、楼层及附件中的图片一起缓存（自动开启帖子预下载）',
                    style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                  ),
                  value: state.imageEnabled,
                  onChanged: notifier.setImageEnabled,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('预下载线程',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      Text('${state.concurrency} 线程',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: scheme.primary,
                          )),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Slider(
                    value: state.concurrency.toDouble(),
                    min: minPreDownloadThreads.toDouble(),
                    max: maxPreDownloadThreads.toDouble(),
                    divisions: maxPreDownloadThreads - minPreDownloadThreads,
                    label: '${state.concurrency}',
                    onChanged: (v) => notifier.setConcurrency(
                      v.round(),
                      persist: false,
                    ),
                    onChangeEnd: (v) => notifier.setConcurrency(v.round()),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('$minPreDownloadThreads（省流量）',
                            style: TextStyle(
                                fontSize: 11, color: scheme.onSurfaceVariant)),
                        Text('$maxPreDownloadThreads（更快）',
                            style: TextStyle(
                                fontSize: 11, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text('功能说明',
                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _docBlock(
                    '作用',
                    '这是一个「主动缓存」机制，用来缩短访问原站的等待时间。'
                    '打开应用时，首页轮播图、新贴列表与所有可访问板块的主题列表会先于页面打开自动缓存；'
                    '开启主开关后，一旦首页出现新帖，应用会在后台抢先下载这些帖子的正文与图片。'
                    '这样点开帖子或板块时直接读取本地缓存，不再等原站响应，断网或信号差时也能流畅阅读。',
                    text,
                  ),
                  const Divider(height: 20),
                  _docBlock(
                    '工作原理',
                    '1. 登录态恢复后立刻并发预热首页与全部可访问板块的详情、主题列表及看板数据，不依赖进入对应页面；\n'
                    '2. 对比首页内容指纹（主题、发帖/最后回复时间与回复数），有新增主题或回复变化即触发预下载；\n'
                    '3. 打开应用、下拉/滚动刷新首页、切换设置或回到前台时都会主动检查；首页出现两个新帖就立刻缓存这两个新帖；\n'
                    '4. 按游标翻取首页新贴（最多 10 页 / 200 条），按「预下载线程」设定的并发数同时拉取帖子详情；已缓存的不重复下载；\n'
                    '5. 开启图片预下载时，从主贴、楼层与附件中提取图片地址去重后加入同一并发队列预热到本地；\n'
                    '6. 全程在后台进行，不阻塞浏览；个别请求失败会在下次启动或刷新时自动补齐。',
                    text,
                  ),
                  const Divider(height: 20),
                  _docBlock(
                    '联动与线程',
                    '图片预下载依赖帖子预下载：打开「图片预下载」会自动打开「帖子预下载」；'
                    '只打开「帖子预下载」则仅缓存正文，不下载图片；关闭帖子预下载会同时关闭图片预下载。'
                    '并发线程默认 1，可在 1～16 之间拖动调节：线程越多下载越快，但流量与耗电也会相应增加。',
                    text,
                  ),
                  const Divider(height: 20),
                  _docBlock(
                    '存储说明',
                    '预下载内容复用 APP 的本地缓存目录，图片按文件唯一标识去重并以混淆文件保存，'
                    '不会被系统相册扫描。在「我的 → 清空缓存」中会一并清除，下次内容更新时重新预下载。',
                    text,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _docBlock(String title, String body, TextTheme text) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body,
              style: text.bodySmall?.copyWith(height: 1.6) ??
                  const TextStyle(fontSize: 12.5, height: 1.6)),
        ],
      );
}
