import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  static const requestAmount = 200;
  static const accessDays = 30;

  final List<AppUser> users = [];
  final List<AccessRequest> requests = [];
  final Map<String, DateTime> _expiry = {};
  Future<void>? _initFuture;

  Future<void> init() => _initFuture ??= refresh();

  Future<void> refresh() async {
    final prefs = await SharedPreferences.getInstance();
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

  Future<AccessRequest?> submitRequest({required String userId, required String userName}) async {
    if (userId.isEmpty) return null;
    if (hasPendingRequest(userId)) return null;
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
    return request;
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

  Future<void> approve(String requestId) async {
    final index = requests.indexWhere((r) => r.id == requestId);
    if (index < 0) return;
    final request = requests[index];
    requests[index] = request.copyWith(status: RequestStatus.approved, reviewedAt: DateTime.now());
    await _extend(request.userId);
    await _saveRequests();
    await _saveExpiry();
    notifyListeners();
  }

  Future<void> reject(String requestId) async {
    final index = requests.indexWhere((r) => r.id == requestId);
    if (index < 0) return;
    requests[index] = requests[index].copyWith(status: RequestStatus.rejected, reviewedAt: DateTime.now());
    await _saveRequests();
    notifyListeners();
  }

  Future<void> grantMonth(String userId) async {
    await _extend(userId);
    await _saveExpiry();
    notifyListeners();
  }

  Future<void> revokeAccess(String userId) async {
    _expiry.remove(userId);
    await _saveExpiry();
    notifyListeners();
  }

  Future<void> _extend(String userId) async {
    final now = DateTime.now();
    final current = _expiry[userId];
    final base = (current != null && current.isAfter(now)) ? current : now;
    _expiry[userId] = base.add(const Duration(days: accessDays));
  }

  Future<void> deleteUser(String userId) async {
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
