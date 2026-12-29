import 'package:flutter/material.dart';

import 'glass.dart';
import 'library.dart';
import 'theme.dart';
import 'video_page.dart';

String _fmtDateTime(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  final h = d.hour.toString().padLeft(2, '0');
  final min = d.minute.toString().padLeft(2, '0');
  return '${d.year}/$m/$day $h:$min';
}

String _weekdayLabel(int weekday) {
  switch (weekday) {
    case 1:
      return 'د';
    case 2:
      return 'س';
    case 3:
      return 'چ';
    case 4:
      return 'پ';
    case 5:
      return 'ج';
    case 6:
      return 'ش';
    default:
      return 'ی';
  }
}

class WatchStatsPage extends StatefulWidget {
  const WatchStatsPage({super.key});
  @override
  State<WatchStatsPage> createState() => _WatchStatsPageState();
}

class _WatchStatsPageState extends State<WatchStatsPage> {
  final MediaLibrary library = MediaLibrary.instance;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    library.addListener(_changed);
    library.init().then((_) {
      if (mounted) setState(() => loading = false);
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    library.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تاریخچهٔ تماشا و آمار')),
      body: SafeArea(
        child: loading
            ? const Center(child: CircularProgressIndicator(color: gold))
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 34),
                children: [
                  Row(
                    children: [
                      Expanded(child: _StatCard(value: '${library.watchedMoviesCount}', label: 'فیلم‌های دیده‌شده', icon: Icons.movie_rounded)),
                      const SizedBox(width: 10),
                      Expanded(child: _StatCard(value: '${library.watchedSeriesCount}', label: 'سریال‌ها', icon: Icons.tv_rounded)),
                      const SizedBox(width: 10),
                      Expanded(child: _StatCard(value: _hoursValue(), label: _hoursLabel(), icon: Icons.schedule_rounded)),
                    ],
                  ),
                  const SizedBox(height: 18),
                  GlassPanel(
                    radius: 20,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.bar_chart_rounded, color: gold, size: 20),
                            SizedBox(width: 8),
                            Text('زمان تماشا در ۷ روز گذشته', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _weeklyChart(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text('تماشاشده‌های اخیر', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  ..._recentList(),
                ],
              ),
      ),
    );
  }

  String _hoursValue() {
    final total = library.totalWatchedSeconds;
    if (total >= 3600) return (total / 3600).toStringAsFixed(1);
    return '${(total / 60).round()}';
  }

  String _hoursLabel() => library.totalWatchedSeconds >= 3600 ? 'ساعت تماشا' : 'دقیقه تماشا';

  Widget _weeklyChart() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = <DateTime>[];
    for (var i = 6; i >= 0; i--) {
      days.add(today.subtract(Duration(days: i)));
    }
    final values = days.map((d) => library.watchedSecondsOn(d)).toList();
    var maxValue = 0.0;
    for (final v in values) {
      if (v > maxValue) maxValue = v;
    }
    if (maxValue <= 0) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text('هنوز زمانی برای تماشا در این هفته ثبت نشده است.', style: TextStyle(color: Colors.white54, fontSize: 12)),
        ),
      );
    }
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (var i = 0; i < days.length; i++)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (values[i] >= 60) Text('${(values[i] / 60).round()}د', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                const SizedBox(height: 4),
                Container(
                  width: 20,
                  height: values[i] <= 0 ? 4 : 18 + (values[i] / maxValue) * 84,
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: i == days.length - 1
                          ? [gold, gold.withValues(alpha: .55)]
                          : [gold.withValues(alpha: .55), gold.withValues(alpha: .18)],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(_weekdayLabel(days[i].weekday), style: TextStyle(color: i == days.length - 1 ? gold : Colors.white54, fontSize: 11, fontWeight: i == days.length - 1 ? FontWeight.bold : FontWeight.normal)),
              ],
            ),
        ],
      ),
    );
  }

  List<Widget> _recentList() {
    final recent = library.recentlyWatched.take(12).toList();
    if (recent.isEmpty) {
      return const [
        GlassPanel(
          padding: EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(Icons.history_rounded, color: gold, size: 38),
              SizedBox(height: 10),
              Text('هنوز چیزی تماشا نکرده‌ای', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('از کتابخانه یک ویدیو پخش کن تا تاریخچه و آمار تماشایت اینجا نمایش داده شود.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.7)),
            ],
          ),
        ),
      ];
    }
    return [for (final item in recent) _recentRow(item)];
  }

  Widget _recentRow(VideoItem item) {
    final last = item.lastWatchedAt;
    final date = last == null ? null : DateTime.fromMillisecondsSinceEpoch(last);
    final kindLabel = item.kind == MediaKind.series ? 'سریال' : 'فیلم';
    final percent = item.progress > 0.005 ? '${(item.progress * 100).round()}٪' : 'دیده‌شده';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: .05)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VideoPlayerPage(path: item.path))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: gold.withValues(alpha: .12), shape: BoxShape.circle),
                child: Icon(item.kind == MediaKind.series ? Icons.tv_rounded : Icons.movie_rounded, color: gold, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text('$kindLabel${date != null ? ' • ${_fmtDateTime(date)}' : ''}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: item.progress, color: gold, backgroundColor: Colors.white24, minHeight: 4),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(percent, style: const TextStyle(color: gold, fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  const _StatCard({required this.value, required this.label, required this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: gold.withValues(alpha: .55)),
        ),
        child: Column(
          children: [
            Icon(icon, color: gold.withValues(alpha: .8), size: 20),
            const SizedBox(height: 8),
            Text(value, style: const TextStyle(color: gold, fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 10)),
          ],
        ),
      );
}
