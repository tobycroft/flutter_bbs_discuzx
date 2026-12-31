import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/api_client.dart';
import '../core/api_error.dart';
import '../data/models.dart';
import '../data/repositories.dart';

const _uidKey = 'bbs_uid';
const _tokenKey = 'bbs_token';

class AuthState {
  final String uid;
  final String token;
  final UserProfile? profile;
  final bool initializing;
  final bool busy;

  const AuthState({
    this.uid = '',
    this.token = '',
    this.profile,
    this.initializing = true,
    this.busy = false,
  });

  bool get isLogin => uid.isNotEmpty && token.isNotEmpty;
  bool get isAdmin => profile?.canAccessAdmin ?? false;
  bool get isSuperAdmin => profile?.isSuperAdmin ?? false;
  bool get canModerate => profile?.canAccessModeration ?? false;
  String get username => profile?.username ?? '';
  String get avatarUrl => profile?.avatarUrl ?? '';

  AuthState copyWith({
    String? uid,
    String? token,
    UserProfile? profile,
    bool? initializing,
    bool? busy,
    bool clearProfile = false,
  }) =>
      AuthState(
        uid: uid ?? this.uid,
        token: token ?? this.token,
        profile: clearProfile ? null : (profile ?? this.profile),
        initializing: initializing ?? this.initializing,
        busy: busy ?? this.busy,
      );
}

final secureStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => const FlutterSecureStorage(),
);

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

class AuthNotifier extends Notifier<AuthState> {
  late final AppRepository _repo;
  late final ApiClient _api;
  late final FlutterSecureStorage _storage;

  @override
  AuthState build() {
    _repo = ref.watch(repositoryProvider);
    _api = ref.watch(apiClientProvider);
    _storage = ref.watch(secureStorageProvider);
    Future.microtask(restore);
    return const AuthState();
  }

  Future<void> restore() async {
    try {
      final uid = await _storage.read(key: _uidKey) ?? '';
      final token = await _storage.read(key: _tokenKey) ?? '';
      if (uid.isEmpty || token.isEmpty) {
        state = state.copyWith(initializing: false);
        return;
      }
      _api.setCredentials(uid: uid, token: token);
      state = state.copyWith(uid: uid, token: token, initializing: false);
      await refreshProfile();
    } catch (_) {
      state = state.copyWith(initializing: false);
    }
  }

  Future<UserProfile?> refreshProfile() async {
    if (!state.isLogin) return null;
    try {
      final profile = await _repo.profile();
      state = state.copyWith(profile: profile);
      return profile;
    } on ApiException catch (e) {
      if (e.isAuthExpired) {
        await _clearLocal();
      }
      return null;
    } catch (_) {
      return state.profile;
    }
  }

  Future<UserProfile> login({
    required String username,
    required String password,
    required String captchaId,
    required String captchaCode,
  }) async {
    state = state.copyWith(busy: true);
    try {
      final data = await _repo.login(
        username: username,
        password: password,
        captchaId: captchaId,
        captchaCode: captchaCode,
      );
      final uid = '${data['uid'] ?? ''}';
      final token = '${data['token'] ?? ''}';
      await _saveCredentials(uid, token);
      final profile = await _repo.profile();
      state = state.copyWith(
        uid: uid,
        token: token,
        profile: profile,
        busy: false,
        initializing: false,
      );
      return profile;
    } catch (e) {
      state = state.copyWith(busy: false);
      rethrow;
    }
  }

  Future<UserProfile> register({
    required String username,
    required String password,
    required String captchaId,
    required String captchaCode,
  }) async {
    state = state.copyWith(busy: true);
    try {
      final data = await _repo.register(
        username: username,
        password: password,
        captchaId: captchaId,
        captchaCode: captchaCode,
      );
      final uid = '${data['uid'] ?? ''}';
      final token = '${data['token'] ?? ''}';
      await _saveCredentials(uid, token);
      final profile = await _repo.profile();
      state = state.copyWith(
        uid: uid,
        token: token,
        profile: profile,
        busy: false,
        initializing: false,
      );
      return profile;
    } catch (e) {
      state = state.copyWith(busy: false);
      rethrow;
    }
  }

  Future<void> logout() async {
    try {
      if (state.isLogin) await _repo.logout();
    } catch (_) {
      // 即使服务端登出失败，也清理本地登录态。
    }
    await _clearLocal();
  }

  Future<void> _saveCredentials(String uid, String token) async {
    _api.setCredentials(uid: uid, token: token);
    await _storage.write(key: _uidKey, value: uid);
    await _storage.write(key: _tokenKey, value: token);
  }

  Future<void> _clearLocal() async {
    _api.clearCredentials();
    await _storage.delete(key: _uidKey);
    await _storage.delete(key: _tokenKey);
    state = state.copyWith(
      uid: '',
      token: '',
      clearProfile: true,
      initializing: false,
      busy: false,
    );
  }
}
