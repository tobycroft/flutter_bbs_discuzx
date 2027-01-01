import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/proxy_manager.dart';
import 'core/utils.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = ProxyHttpOverrides();
  await ProxyManager.instance.load();
  await Utils.instance.init();
  runApp(const ProviderScope(child: BbsApp()));
}
