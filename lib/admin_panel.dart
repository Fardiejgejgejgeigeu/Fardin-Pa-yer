import 'package:flutter/material.dart';

import 'access_store.dart';
import 'glass.dart';
import 'theme.dart';

String _fmtDate(DateTime d) {
  final y = d.year.toString();
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  final h = d.hour.toString().padLeft(2, '0');
  final min = d.minute.toString().padLeft(2, '0');
  return '$y/$m/$day $h:$min';
}

class AdminPanelPage extends StatefulWidget {
  const AdminPanelPage({super.key});
  @override
  State<AdminPanelPage> createState() => _AdminPanelPageState();
}

class _AdminPanelPageState extends State<AdminPanelPage> {
  final AccessStore store = AccessStore.instance;
  int tab = 0;

  @override
  void initState() {
    super.initState();
    store.addListener(_changed);
    store.refresh();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    store.removeListener(_changed);
    super.dispose();
  }

  Future<void> _run(Future<bool> Function() action) async {
    final ok = await action();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(store.syncError ?? 'انجام نشد؛ اتصال را بررسی کن.'), backgroundColor: panel),
      );
    }
  }

  Future<void> _confirmDelete(AppUser user) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: panel,
        title: const Text('حذف کاربر'),
        content: Text('حساب «${user.name.isEmpty ? user.id : user.name}» و درخواست‌های پرداختش حذف شود؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('لغو', style: TextStyle(color: Colors.white54))),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حذف', style: TextStyle(color: Color(0xFFFF8A80)))),
        ],
      ),
    );
    if (ok == true) await _run(() => store.deleteUser(user.id));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('پنل مدیریت')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 34),
          children: [
            GlassPanel(
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.admin_panel_settings_outlined, color: gold, size: 26),
                      const SizedBox(width: 10),
                      const Text('مدیریت پرداخت‌ها و کاربران', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'کاربران: ${store.users.length} • در انتظار بررسی: ${store.pendingCount} • هر فعال‌سازی هر دو بخش (پخش آنلاین و دانلود) را برای یک ماه فعال می‌کند.',
                    style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.8),
                  ),
                  const SizedBox(height: 6),
                  const Text('اطلاعات فعلاً روی همین دستگاه ذخیره می‌شود؛ همگام‌سازی و تأیید امن بین دستگاه‌ها در آینده اضافه می‌شود.', style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.7)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _TabPill(title: 'درخواست‌های پرداخت', selected: tab == 0, onTap: () => setState(() => tab = 0))),
                const SizedBox(width: 10),
                Expanded(child: _TabPill(title: 'کاربران و انقضا', selected: tab == 1, onTap: () => setState(() => tab = 1))),
              ],
            ),
            const SizedBox(height: 16),
            if (tab == 0) ..._requestsTab() else ..._usersTab(),
          ],
        ),
      ),
    );
  }

  List<Widget> _requestsTab() {
    if (store.requests.isEmpty) {
      return [
        const GlassPanel(
          padding: EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(Icons.payments_outlined, color: gold, size: 38),
              SizedBox(height: 10),
              Text('هنوز درخواست پرداختی ثبت نشده است', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('وقتی کاربر اعلام پرداخت کند، درخواستش اینجا برای تأیید یا رد نمایش داده می‌شود.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.7)),
            ],
          ),
        ),
      ];
    }
    return [
      for (final request in store.requests)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: request.status == RequestStatus.pending ? gold.withValues(alpha: .45) : Colors.white.withValues(alpha: .05)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(request.userName.isEmpty ? request.userId : request.userName, style: const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text(request.userId, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                      ],
                    ),
                  ),
                  _StatusChip(status: request.status),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '${request.amount} افغانی • ${_fmtDate(request.createdAt)}',
                style: const TextStyle(color: gold, fontSize: 12),
              ),
              if (request.note.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(request.note, style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.7)),
              ],
              if (request.status == RequestStatus.pending) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          onPressed: () => _run(() => store.approve(request.id)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: gold,
                            foregroundColor: const Color(0xFF17130B),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                          child: const Text('تأیید و فعال‌سازی یک ماه'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        onPressed: () => _run(() => store.reject(request.id)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFF8A80),
                          side: const BorderSide(color: Color(0xFFFF8A80)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('رد'),
                      ),
                    ),
                  ],
                ),
              ] else if (request.reviewedAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('بررسی شده در ${_fmtDate(request.reviewedAt!)}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _usersTab() {
    if (store.users.isEmpty) {
      return [
        const GlassPanel(
          padding: EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(Icons.people_outline_rounded, color: gold, size: 38),
              SizedBox(height: 10),
              Text('هیچ کاربری ثبت نشده است', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('کاربرانی که در برنامه ثبت‌نام کنند در این بخش برای مدیریت نمایش داده می‌شوند.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.7)),
            ],
          ),
        ),
      ];
    }
    return [
      for (final user in store.users)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: store.isActive(user.id) ? gold.withValues(alpha: .4) : Colors.white.withValues(alpha: .05)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(backgroundColor: panel, child: Icon(Icons.person, color: gold.withValues(alpha: .8), size: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(user.name.isEmpty ? user.id : user.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text(user.id, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                store.expiryOf(user.id) == null ? store.accessLabel(user.id) : '${store.accessLabel(user.id)} • انقضا: ${_fmtDate(store.expiryOf(user.id)!)}',
                style: TextStyle(color: store.isActive(user.id) ? gold : Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _ActionChip(label: 'فعال‌سازی یک ماه', onTap: () => _run(() => store.grantMonth(user.id))),
                  if (store.expiryOf(user.id) != null) _ActionChip(label: 'لغو دسترسی', onTap: () => _run(() => store.revokeAccess(user.id))),
                  _ActionChip(label: 'حذف کاربر', danger: true, onTap: () => _confirmDelete(user)),
                ],
              ),
            ],
          ),
        ),
    ];
  }
}

class _TabPill extends StatelessWidget {
  final String title;
  final bool selected;
  final VoidCallback onTap;
  const _TabPill({required this.title, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? gold.withValues(alpha: .16) : panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? gold.withValues(alpha: .55) : Colors.white.withValues(alpha: .06)),
          ),
          child: Text(title, style: TextStyle(color: selected ? gold : Colors.white54, fontWeight: FontWeight.bold, fontSize: 13)),
        ),
      );
}

class _StatusChip extends StatelessWidget {
  final RequestStatus status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    late final String label;
    late final Color color;
    switch (status) {
      case RequestStatus.pending:
        label = 'در انتظار بررسی';
        color = gold;
        break;
      case RequestStatus.approved:
        label = 'تأیید شده';
        color = const Color(0xFF8BC8A0);
        break;
      case RequestStatus.rejected:
        label = 'رد شده';
        color = const Color(0xFFFF8A80);
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: .45))),
      child: Text(label, style: TextStyle(color: color, fontSize: 11)),
    );
  }
}

class _ActionChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool danger;
  const _ActionChip({required this.label, required this.onTap, this.danger = false});

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFFF8A80) : gold;
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: .6)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        minimumSize: const Size(0, 36),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 12),
      ),
      child: Text(label),
    );
  }
}
