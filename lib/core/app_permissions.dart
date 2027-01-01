import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

/// APP 权限用途说明，同时在 AndroidManifest.xml 中声明对应权限。
/// 所有敏感权限均只在用户触发相关功能时按需申请，不在启动时集中弹窗。
class AppPermissions {
  AppPermissions._();

  static const List<PermissionInfo> items = [
    PermissionInfo(
      title: '摄像头',
      android: 'android.permission.CAMERA',
      purpose: '仅在上传图片或直接拍照发帖/回复时调用，用于拍摄待上传的图片；不拍照、不上传时不会使用。',
      request: Permission.camera,
    ),
    PermissionInfo(
      title: '相册（图片/视频）',
      android: 'android.permission.READ_MEDIA_IMAGES / READ_MEDIA_VIDEO / READ_MEDIA_VISUAL_USER_SELECTED',
      purpose: '仅在上传内容（选择帖子图片、附件或头像）时读取你选中的图片或视频；仅浏览论坛不会读取相册。',
      request: Permission.photos,
    ),
    PermissionInfo(
      title: '麦克风',
      android: 'android.permission.RECORD_AUDIO',
      purpose: '仅在语音输入或录制语音附件时使用；不使用语音功能时不会录音。',
      request: Permission.microphone,
    ),
    PermissionInfo(
      title: '存储（文件与缓存）',
      android: 'android.permission.READ_EXTERNAL_STORAGE / WRITE_EXTERNAL_STORAGE / MANAGE_EXTERNAL_STORAGE',
      purpose:
          '用于把论坛图片与站点元数据缓存到 Download/discuz 目录，减少重复从 CDN 下载，并用于保存应用更新包。'
          '缓存经过轻量混淆且目录含 .nomedia，不会作为图片展示，也不会进入系统相册。',
      request: Permission.storage,
    ),
  ];

  /// 按需申请单项权限（例如点击“拍照上传”时申请摄像头）。
  static Future<bool> request(Permission permission) async {
    if (permission == Permission.storage && Platform.isAndroid) {
      // Android 11+ 公共 Download 目录依赖“所有文件访问权限”，
      // 系统不会为此弹出运行时对话框，需要到设置页开启。
      if (await Permission.manageExternalStorage.isGranted) return true;
    }
    final status = await permission.request();
    return status.isGranted;
  }

  /// 检查公共下载目录的“所有文件访问权限”是否已开启（Android 11+）。
  static Future<bool> hasManageExternalStorage() async {
    if (!Platform.isAndroid) return false;
    return Permission.manageExternalStorage.isGranted;
  }

  /// 跳转系统设置页开启“所有文件访问权限”或单项权限。
  static Future<bool> openSettings() => openAppSettings();
}

class PermissionInfo {
  const PermissionInfo({
    required this.title,
    required this.android,
    required this.purpose,
    required this.request,
  });

  final String title;
  final String android;
  final String purpose;
  final Permission request;
}
