import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backend.dart';

enum RequestStatus { pending, approved, rejected }

class AppUser {
  final String id;
  final String name;
  const AppUser({required this.id, required this.name});
}

class AccessRequest {
  final String id;
  final String userId;
  final String userName;
  final int amount;
  final String note;
  final DateTime createdAt;
  final RequestStatus status;
  final DateTime? reviewedAt;

  const AccessRequest({
    required this.id,
    required this.userId,
    required this.userName,
    this.amount = AccessStore.requestAmount,
    this.note = '',
    required this.createdAt,
    this.status = RequestStatus.pending,
    this.reviewedAt,
  });

  AccessRequest copyWith({RequestStatus? status, DateTime? reviewedAt}) => AccessRequest(
        id: id,
        userId: userId,
        userName: userName,
        amount: amount,
        note: note,
        createdAt: createdAt,
        status: status ?? this.status,
        reviewedAt: reviewedAt ?? this.reviewedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'userId': userId,
        'userName': userName,
        'amount': amount,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        'reviewedAt': reviewedAt?.toIso8601String(),
      };

  static AccessRequest fromJson(Map<String, dynamic> j) => AccessRequest(
        id: (j['id'] ?? '').toString(),
        userId: (j['userId'] ?? '').toString(),
        userName: (j['userName'] ?? '').toString(),
        amount: (j['amount'] as num?)?.toInt() ?? AccessStore.requestAmount,
        note: (j['note'] ?? '').toString(),
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ?? DateTime.now(),
        status: RequestStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => RequestStatus.pending),
        reviewedAt: DateTime.tryParse((j['reviewedAt'] ?? '').toString()),
      );
}

class AccessStore extends ChangeNotifier {
  AccessStore._();
  static final AccessStore instance = AccessStore._();

  static const _kUsers = 'fardin_users_v1';
  static const _kRequests = 'fardin_payment_requests_v1';
  static const _kAccess = 'fardin_access_expiry_v1';
  static const _kBackendUsersCache = 'backend_users_cache_v1';
  static const requestAmount = 200;
  static const accessDays = 30;

  final List<AppUser> users = [];
  final List<AccessRequest> requests = [];
  final Map<String, DateTime> _expiry = {};
  Future<void>? _initFuture;
  String? syncError;
  bool backendOnline = false;

  Future<void> init() => _initFuture ??= refresh();

  Future<void> refresh() async {
    final backendOn = await Backend.isEnabled();
    await _loadLocal(useLocalAccounts: !backendOn);
    if (backendOn) {
      await _loadCachedBackendUsers();
      await pullFromBackend();
    } else {
      notifyListeners();
    }
  }

  Future<void> _loadLocal({required bool useLocalAccounts}) async {
    final prefs = await SharedPreferences.getInstance();
    if (useLocalAccounts) {
      users.clear();
      try {
        final raw = prefs.getString(_kUsers);
        if (raw != null) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            decoded.forEach((key, value) {
              final name = value is Map ? (value['name'] ?? key).toString() : key.toString();
              users.add(AppUser(id: key.toString(), name: name));
            });
          }
        }
      } catch (_) {}
    }
    requests.clear();
    try {
      final raw = prefs.getString(_kRequests);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) requests.add(AccessRequest.fromJson(Map<String, dynamic>.from(item)));
          }
        }
      }
    } catch (_) {}
    _expiry.clear();
    try {
      final raw = prefs.getString(_kAccess);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            final date = DateTime.tryParse(value.toString());
            if (date != null) _expiry[key.toString()] = date;
          });
        }
      }
    } catch (_) {}
    requests.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<void> _loadCachedBackendUsers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kBackendUsersCache);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        users.clear();
        for (final item in decoded) {
          if (item is Map && item['id'] != null) {
            users.add(AppUser(id: item['id'].toString(), name: (item['name'] ?? '').toString()));
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _saveCachedBackendUsers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kBackendUsersCache, jsonEncode(users.map((u) => {'id': u.id, 'name': u.name}).toList()));
    } catch (_) {}
  }

  Future<void> pullFromBackend() async {
    if (!await Backend.isEnabled()) return;
    if (!await Backend.hasSession()) return;
    try {
      final reqRows = await Backend.allRequests();
      final accRows = await Backend.allAccess();
      final profRows = await Backend.allProfiles();
      final fetched = <AccessRequest>[];
      for (final r in reqRows) {
        final status = RequestStatus.values.firstWhere((s) => s.name == (r['status'] ?? 'pending'), orElse: () => RequestStatus.pending);
        fetched.add(AccessRequest(
          id: (r['id'] ?? '').toString(),
          userId: (r['user_id'] ?? '').toString(),
          userName: (r['user_name'] ?? '').toString(),
          amount: (r['amount'] as num?)?.toInt() ?? requestAmount,
          note: (r['note'] ?? '').toString(),
          createdAt: DateTime.tryParse((r['created_at'] ?? '').toString()) ?? DateTime.now(),
          status: status,
          reviewedAt: DateTime.tryParse((r['reviewed_at'] ?? '').toString()),
        ));
      }
      fetched.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      requests
        ..clear()
        ..addAll(fetched);
      if (profRows.isNotEmpty) {
        users.clear();
        for (final p in profRows) {
          final id = (p['id'] ?? '').toString();
          if (id.isEmpty) continue;
          users.add(AppUser(id: id, name: (p['name'] ?? '').toString()));
        }
        await _saveCachedBackendUsers();
      }
      final nextExpiry = <String, DateTime>{};
      for (final a in accRows) {
        final id = (a['user_id'] ?? '').toString();
        final date = DateTime.tryParse((a['expires_at'] ?? '').toString());
        if (id.isNotEmpty && date != null) nextExpiry[id] = date.toLocal();
      }
      _expiry
        ..clear()
        ..addAll(nextExpiry);
      backendOnline = true;
      syncError = null;
      await _saveRequests();
      await _saveExpiry();
    } on BackendException catch (e) {
      backendOnline = false;
      syncError = e.message;
    } catch (_) {
      backendOnline = false;
      syncError = 'همگام‌سازی با سرور انجام نشد؛ داده‌های ذخیره‌شده روی دستگاه نمایش داده می‌شوند.';
    }
    notifyListeners();
  }

  int get pendingCount => requests.where((r) => r.status == RequestStatus.pending).length;

  bool hasPendingRequest(String userId) => requests.any((r) => r.userId == userId && r.status == RequestStatus.pending);

  AccessRequest? latestRequestFor(String userId) {
    for (final r in requests) {
      if (r.userId == userId) return r;
    }
    return null;
  }

  Future<bool> submitRequest({required String userId, required String userName}) async {
    if (userId.isEmpty) return false;
    if (await Backend.isEnabled()) {
      return _backendAction(() async {
        await Backend.submitPaymentRequest(userName: userName);
      });
    }
    if (hasPendingRequest(userId)) return true;
    final request = AccessRequest(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      userId: userId,
      userName: userName,
      amount: requestAmount,
      createdAt: DateTime.now(),
    );
    requests.insert(0, request);
    await _saveRequests();
    notifyListeners();
    return true;
  }

  Future<bool> _backendAction(Future<void> Function() action) async {
    if (!await Backend.hasSession()) {
      syncError = 'ابتدا با حساب کاربری وارد شو.';
      notifyListeners();
      return false;
    }
    try {
      await action();
      await pullFromBackend();
      if (syncError != null) return false;
      return true;
    } on BackendException catch (e) {
      syncError = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      syncError = 'انجام نشد؛ اتصال به سرور را بررسی کن.';
      notifyListeners();
      return false;
    }
  }

  DateTime? expiryOf(String userId) => _expiry[userId];

  bool isActive(String userId) {
    final expiry = _expiry[userId];
    return expiry != null && expiry.isAfter(DateTime.now());
  }

  String accessLabel(String userId) {
    final expiry = _expiry[userId];
    if (expiry == null) return 'بدون دسترسی';
    if (!expiry.isAfter(DateTime.now())) return 'منقضی شده';
    final days = expiry.difference(DateTime.now()).inDays;
    return days <= 0 ? 'فعال (کمتر از یک روز مانده)' : 'فعال ($days روز مانده)';
  }

  Future<bool> approve(String requestId) async {
    if (await Backend.isEnabled()) {
      final id = int.tryParse(requestId);
      if (id == null) return false;
      return _backendAction(() => Backend.approveRequest(id));
    }
    final index = requests.indexWhere((r) => r.id == requestId);
    if (index < 0) return false;
    final request = requests[index];
    requests[index] = request.copyWith(status: RequestStatus.approved, reviewedAt: DateTime.now());
    await _extend(request.userId);
    await _saveRequests();
    await _saveExpiry();
    notifyListeners();
    return true;
  }

  Future<bool> reject(String requestId) async {
    if (await Backend.isEnabled()) {
      final id = int.tryParse(requestId);
      if (id == null) return false;
      return _backendAction(() => Backend.rejectRequest(id));
    }
    final index = requests.indexWhere((r) => r.id == requestId);
    if (index < 0) return false;
    requests[index] = requests[index].copyWith(status: RequestStatus.rejected, reviewedAt: DateTime.now());
    await _saveRequests();
    notifyListeners();
    return true;
  }

  Future<bool> grantMonth(String userId) async {
    if (await Backend.isEnabled()) {
      return _backendAction(() => Backend.grantMonth(userId));
    }
    await _extend(userId);
    await _saveExpiry();
    notifyListeners();
    return true;
  }

  Future<bool> revokeAccess(String userId) async {
    if (await Backend.isEnabled()) {
      return _backendAction(() => Backend.revokeAccess(userId));
    }
    _expiry.remove(userId);
    await _saveExpiry();
    notifyListeners();
    return true;
  }

  Future<void> _extend(String userId) async {
    final now = DateTime.now();
    final current = _expiry[userId];
    final base = (current != null && current.isAfter(now)) ? current : now;
    _expiry[userId] = base.add(const Duration(days: accessDays));
  }

  Future<bool> deleteUser(String userId) async {
    if (await Backend.isEnabled()) {
      final ok = await _backendAction(() => Backend.deleteUser(userId));
      if (ok) {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getString('current_user') == userId) await prefs.remove('current_user');
      }
      return ok;
    }
    users.removeWhere((u) => u.id == userId);
    requests.removeWhere((r) => r.userId == userId);
    _expiry.remove(userId);
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = prefs.getString(_kUsers);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.remove(userId);
          await prefs.setString(_kUsers, jsonEncode(decoded));
        }
      }
    } catch (_) {}
    if (prefs.getString('current_user') == userId) {
      await prefs.remove('current_user');
    }
    await _saveRequests();
    await _saveExpiry();
    notifyListeners();
    return true;
  }

  Future<void> _saveRequests() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kRequests, jsonEncode(requests.map((r) => r.toJson()).toList()));
    } catch (_) {}
  }

  Future<void> _saveExpiry() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = <String, String>{};
      _expiry.forEach((key, value) {
        map[key] = value.toIso8601String();
      });
      await prefs.setString(_kAccess, jsonEncode(map));
    } catch (_) {}
  }
}
