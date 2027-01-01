import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../config/api_config.dart';
import '../../core/app_permissions.dart';
import '../../core/utils.dart';
import '../widgets/common.dart';

/// “系统说明”：公开缓存存储地址、缓存占用与清理入口，以及所申请权限的用途。
class SystemInfoScreen extends StatefulWidget {
  const SystemInfoScreen({super.key});

  @override
  State<SystemInfoScreen> createState() => _SystemInfoScreenState();
}

class _SystemInfoScreenState extends State<SystemInfoScreen> {
  PackageInfo? _info;
  int _cacheCount = 0;
  int _cacheBytes = 0;
  int _imageCount = 0;
  int _imageBytes = 0;
  int _metaCount = 0;
  int _metaBytes = 0;
  bool _hasManageStorage = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    PackageInfo? info;
    try {
      info = await PackageInfo.fromPlatform();
    } catch (_) {}
    final stats = await Utils.instance.cacheStats();
    final manage = await AppPermissions.hasManageExternalStorage();
    if (!mounted) return;
    setState(() {
      _info = info;
      _cacheCount = stats.count;
      _cacheBytes = stats.bytes;
      _imageCount = stats.imageCount;
      _imageBytes = stats.imageBytes;
      _metaCount = stats.metaCount;
      _metaBytes = stats.metaBytes;
      _hasManageStorage = manage;
    });
  }

  Future<void> _clearCache() async {
    setState(() => _busy = true);
    await Utils.instance.clearAllCache();
    await _load();
    if (mounted) {
      setState(() => _busy = false);
      showToast(context, '本地缓存已清理');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final channel = const String.fromEnvironment('BBS_RELEASE_CHANNEL',
        defaultValue: 'preview');
    return Scaffold(
      appBar: AppBar(title: const Text('系统说明')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _section(
            title: '应用信息',
            icon: Icons.info_outline,
            children: [
              _row('应用名称', _info?.appName ?? 'bbs_discuzx'),
              _row('版本', '${_info?.version ?? '1.0.0'} (${_info?.buildNumber ?? '1'})'),
              _row('发布渠道', channel),
              _row('包名', _info?.packageName ?? 'cc.tuuz.bbs.bbs_discuzx.preview'),
              _row('接口地址', ApiConfig.baseUrl),
            ],
          ),
          _section(
            title: '存储与缓存',
            icon: Icons.folder_open_outlined,
            children: [
              _row('缓存目录', Utils.instance.cacheRootPath),
              _row('图片缓存', '$_imageCount 个文件 · ${Utils.formatBytes(_imageBytes)}'),
              _row('帖子与列表缓存', '$_metaCount 个文件 · ${Utils.formatBytes(_metaBytes)}'),
              _row('合计', '$_cacheCount 个文件 · ${Utils.formatBytes(_cacheBytes)}'),
              const SizedBox(height: 8),
              Text(
                '浏览过的帖子（主贴、楼层、附件、用户卡片）与首页/版块列表会保存在本地，'
                '再次打开时先显示离线缓存，随后在后台静默更新；断网时也可继续回看。'
                '论坛图片按 AOSS 取件码中的稳定文件标识命名，保存为无图片扩展名的 .bbs 混淆文件，'
                '并在缓存目录放置 .nomedia；文件已做轻量可逆处理，不是可直接打开的图片，'
                '纯属应用缓存，不会被系统相册/媒体库扫描或展示。'
                '元数据保存在同目录的 meta/ 下，图片上限 400 MB、元数据上限 60 MB，'
                '超出后自动淘汰最旧文件；也可在「我的 → 清空缓存」一键清理。',
                style: TextStyle(fontSize: 12, height: 1.5,
                    color: scheme.onSurfaceVariant),
              ),
              if (Platform.isAndroid &&
                  !_hasManageStorage &&
                  !Utils.instance.cacheRootPath.startsWith('/sdcard/Download/')) ...[
                const SizedBox(height: 10),
                Text(
                  'Android 11+ 如需写入公共 Download/discuz 目录，请在系统设置中授予“所有文件访问权限”；'
                  '未授予时自动使用应用私有缓存目录，功能不受影响。',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => AppPermissions.openSettings(),
                  icon: const Icon(Icons.manage_accounts_outlined),
                  label: const Text('前往设置开启存储权限'),
                ),
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _clearCache,
                icon: const Icon(Icons.delete_outline),
                label: Text(_busy ? '清理中…' : '清空全部缓存'),
              ),
            ],
          ),
          _section(
            title: '权限说明',
            icon: Icons.shield_outlined,
            children: [
              Text(
                '以下权限已在 AndroidManifest.xml 中声明，均只在触发对应功能时按需向系统申请，'
                '浏览论坛不会主动调用摄像头、麦克风或相册。',
                style: TextStyle(fontSize: 12, height: 1.5,
                    color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              ...AppPermissions.items.map(
                (p) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.title,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 3),
                      Text(p.purpose,
                          style: TextStyle(fontSize: 12, height: 1.4,
                              color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 2),
                      Text(p.android,
                          style: TextStyle(fontSize: 10,
                              color: scheme.outline)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          _section(
            title: '网络与更新',
            icon: Icons.network_check_outlined,
            children: [
              Text(
                '在“我的 → 网络代理”开启 HTTP / SOCKS5 代理后，论坛接口请求、图片缓存下载'
                '以及 APP 自更新（版本清单与 APK 下载）均走代理。'
                '登录/搜索的人机验证页面由原生 WebView 加载，不受 Dart 代理设置影响。',
                style: TextStyle(fontSize: 12, height: 1.5,
                    color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _section({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ],
            ),
            const Divider(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 76,
              child: Text(label,
                  style: TextStyle(fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
            Expanded(
              child: Text(value,
                  style: const TextStyle(fontSize: 12, height: 1.35)),
            ),
          ],
        ),
      );
}
