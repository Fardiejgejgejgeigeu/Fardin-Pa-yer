import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'access_store.dart';
import 'glass.dart';
import 'theme.dart';

String _fmtDateTime(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  final h = d.hour.toString().padLeft(2, '0');
  final min = d.minute.toString().padLeft(2, '0');
  return '${d.year}/$m/$day $h:$min';
}

String _fmtDate(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}/$m/$day';
}

class PaymentHistoryPage extends StatefulWidget {
  const PaymentHistoryPage({super.key});
  @override
  State<PaymentHistoryPage> createState() => _PaymentHistoryPageState();
}

class _PaymentHistoryPageState extends State<PaymentHistoryPage> {
  final AccessStore store = AccessStore.instance;
  String? userId;
  String userName = '';
  bool loading = true;

  @override
  void initState() {
    super.initState();
    store.addListener(_changed);
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    userId = prefs.getString('current_user');
    userName = prefs.getString('display_name') ?? '';
    await store.refresh();
    if (mounted) setState(() => loading = false);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    store.removeListener(_changed);
    super.dispose();
  }

  bool get hasUser => userId != null && userId!.isNotEmpty;

  List<AccessRequest> get myRequests => hasUser ? store.requests.where((r) => r.userId == userId).toList() : const [];

  void _showReceipt(AccessRequest request) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(22),
        child: _ReceiptCard(request: request, userName: userName.isEmpty ? request.userName : userName, onClose: () => Navigator.pop(dialogContext)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final requests = myRequests;
    return Scaffold(
      appBar: AppBar(title: const Text('تاریخچهٔ پرداخت')),
      body: SafeArea(
        child: loading
            ? const Center(child: CircularProgressIndicator(color: gold))
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 34),
                children: [
                  _summaryCard(),
                  const SizedBox(height: 20),
                  const Text('اعلام‌های پرداخت', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  if (!hasUser)
                    const GlassPanel(
                      padding: EdgeInsets.all(18),
                      child: Text('برای دیدن تاریخچهٔ پرداخت، اول وارد حساب کاربری شو.', style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.8)),
                    )
                  else if (requests.isEmpty)
                    const GlassPanel(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Icon(Icons.receipt_long_rounded, color: gold, size: 38),
                          SizedBox(height: 10),
                          Text('هنوز پرداختی اعلام نکرده‌ای', style: TextStyle(fontWeight: FontWeight.bold)),
                          SizedBox(height: 6),
                          Text('بعد از اعلام پرداخت، هر درخواست با مبلغ، تاریخ و وضعیتش اینجا نمایش داده می‌شود.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.7)),
                        ],
                      ),
                    )
                  else
                    for (final r in requests) _requestRow(r),
                ],
              ),
      ),
    );
  }

  Widget _summaryCard() {
    final expiry = hasUser ? store.expiryOf(userId!) : null;
    final active = hasUser && store.isActive(userId!);
    final expired = expiry != null && !expiry.isAfter(DateTime.now());
    final status = active ? 'دسترسی فعال است' : (expired ? 'دسترسی منقضی شده' : 'بدون دسترسی فعال');
    final detail = expiry == null
        ? 'هنوز دسترسی فعالی برای این حساب ثبت نشده است.'
        : active
            ? 'هر دو بخش پخش آنلاین و دانلود تا ${_fmtDate(expiry)} فعال هستند.'
            : 'دسترسی قبلی در ${_fmtDate(expiry)} منقضی شده است؛ برای فعال‌سازی دوباره پرداخت را اعلام کن.';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: gold.withValues(alpha: .55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(active ? Icons.verified_rounded : Icons.lock_outline_rounded, color: gold),
              const SizedBox(width: 10),
              Expanded(child: Text(status, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            ],
          ),
          const SizedBox(height: 8),
          Text(detail, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.8)),
          if (expiry != null) ...[
            const SizedBox(height: 8),
            Text('تاریخ انقضا: ${_fmtDate(expiry)}', style: const TextStyle(color: gold, fontSize: 12, fontWeight: FontWeight.bold)),
          ],
        ],
      ),
    );
  }

  Widget _requestRow(AccessRequest r) {
    final color = _statusColor(r.status);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: .05)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _showReceipt(r),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: gold.withValues(alpha: .12), shape: BoxShape.circle),
                child: const Icon(Icons.receipt_long_rounded, color: gold, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${r.amount} افغانی', style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(_fmtDateTime(r.createdAt), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                  ],
                ),
              ),
              _statusChip(r.status),
              const SizedBox(width: 4),
              const Icon(Icons.arrow_forward_ios_rounded, size: 12, color: Colors.white24),
            ],
          ),
        ),
      ),
    );
  }
}

Color _statusColor(RequestStatus status) {
  switch (status) {
    case RequestStatus.approved:
      return const Color(0xFF8BC8A0);
    case RequestStatus.rejected:
      return const Color(0xFFFF8A80);
    case RequestStatus.pending:
      return gold;
  }
}

String _statusLabel(RequestStatus status) {
  switch (status) {
    case RequestStatus.approved:
      return 'تأیید شده';
    case RequestStatus.rejected:
      return 'رد شده';
    case RequestStatus.pending:
      return 'در انتظار';
  }
}

class _statusChip extends StatelessWidget {
  final RequestStatus status;
  const _statusChip(this.status);

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: .45)),
      ),
      child: Text(_statusLabel(status), style: TextStyle(color: color, fontSize: 11)),
    );
  }
}

class _ReceiptCard extends StatelessWidget {
  final AccessRequest request;
  final String userName;
  final VoidCallback onClose;
  const _ReceiptCard({required this.request, required this.userName, required this.onClose});

  static const _paper = Color(0xFFF5EEDF);
  static const _ink = Color(0xFF2B2416);
  static const _mutedInk = Color(0xFF7B6F58);

  @override
  Widget build(BuildContext context) {
    final stampColor = request.status == RequestStatus.approved
        ? const Color(0xFF1E7A46)
        : request.status == RequestStatus.rejected
            ? const Color(0xFFB23B32)
            : const Color(0xFF9A7A1C);
    return Container(
      decoration: BoxDecoration(
        color: _paper,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .5), blurRadius: 30, offset: const Offset(0, 14))],
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onClose,
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.close_rounded, color: _mutedInk, size: 20),
              ),
            ),
          ),
          const Center(
            child: Text(
              'FARDIN PLAYER',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: 5, color: Color(0xFFB8891F)),
            ),
          ),
          const SizedBox(height: 4),
          const Center(child: Text('رسید پرداخت آنلاین', style: TextStyle(color: _mutedInk, fontSize: 11, letterSpacing: 1))),
          const SizedBox(height: 14),
          const _DashedLine(),
          const SizedBox(height: 14),
          _row('کاربر', userName.isEmpty ? request.userId : userName),
          _row('مبلغ', '${request.amount} افغانی'),
          _row('تاریخ اعلام', _fmtDateTime(request.createdAt)),
          if (request.reviewedAt != null) _row('تاریخ بررسی', _fmtDateTime(request.reviewedAt!)),
          _row('وضعیت', _statusLabel(request.status)),
          const SizedBox(height: 10),
          const _DashedLine(),
          const SizedBox(height: 16),
          Center(
            child: Transform.rotate(
              angle: -0.16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: stampColor.withValues(alpha: .85), width: 3),
                ),
                child: Text(
                  _statusLabel(request.status),
                  style: TextStyle(color: stampColor, fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: 1.5),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Center(child: Text('شمارهٔ رسمی پرداخت: +93798387418', style: TextStyle(color: _mutedInk, fontSize: 10))),
          const SizedBox(height: 3),
          const Center(child: Text('هر دو بخش پخش آنلاین و دانلود • یک ماه', style: TextStyle(color: _mutedInk, fontSize: 10))),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 86, child: Text(label, style: const TextStyle(color: _mutedInk, fontSize: 12))),
            Expanded(
              child: Text(value, style: const TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );
}

class _DashedLine extends StatelessWidget {
  const _DashedLine();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final count = (constraints.maxWidth / 8).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(count < 2 ? 2 : count, (_) => Container(width: 4, height: 1.4, color: const Color(0xFFBFAF8A))),
          );
        },
      );
}
