import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:shared_preferences/shared_preferences.dart';

import 'access_store.dart';
import 'backend.dart';
import 'download_section.dart';
import 'glass.dart';
import 'intro.dart';
import 'library.dart';
import 'lock_screen.dart';
import 'music_player.dart';
import 'payment_history.dart';
import 'theme.dart';
import 'tmdb.dart';
import 'video_page.dart';
import 'watch_stats.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (Platform.isAndroid || Platform.isIOS) {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.fardin.player.channel.audio',
      androidNotificationChannelName: 'FARDIN PLAYER',
      androidNotificationOngoing: true,
    );
  }
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  runApp(FardinPlayerApp(initialFile: args.isNotEmpty ? args.first : null));
}

class FardinPlayerApp extends StatefulWidget {
  final String? initialFile;
  const FardinPlayerApp({super.key, this.initialFile});
  @override
  State<FardinPlayerApp> createState() => _FardinPlayerAppState();
}

class _FardinPlayerAppState extends State<FardinPlayerApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  bool _wasPaused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      _wasPaused = true;
    } else if (state == AppLifecycleState.resumed && _wasPaused) {
      _wasPaused = false;
      _lockOnResume();
    }
  }

  Future<void> _lockOnResume() async {
    if (AppLock.lockVisible) return;
    if (widget.initialFile != null) return;
    if (!await AppLock.isEnabled()) return;
    if (!mounted || AppLock.lockVisible) return;
    final nav = _navKey.currentState;
    if (nav == null) return;
    nav.push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => AppLockScreen(onUnlocked: () => nav.pop()),
    ));
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        navigatorKey: _navKey,
        title: 'FARDIN PLAYER',
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: bg,
          colorScheme: const ColorScheme.dark(primary: gold, secondary: gold, surface: panel),
          textTheme: GoogleFonts.vazirmatnTextTheme(ThemeData.dark().textTheme),
          appBarTheme: const AppBarTheme(backgroundColor: bg, elevation: 0, foregroundColor: Colors.white),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: panel,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: gold)),
          ),
        ),
        home: widget.initialFile == null ? const IntroScreen() : InitialMediaRoute(path: widget.initialFile!),
      );
}

class InitialMediaRoute extends StatelessWidget {
  final String path;
  const InitialMediaRoute({super.key, required this.path});
  @override
  Widget build(BuildContext context) {
    final p = path.toLowerCase();
    final audio = ['.mp3', '.m4a', '.aac', '.wav', '.flac', '.ogg'].any(p.endsWith);
    return audio ? MusicPage(initialPath: path, standalone: true) : VideoPlayerPage(path: path);
  }
}

class IntroScreen extends StatelessWidget {
  const IntroScreen({super.key});
  @override
  Widget build(BuildContext context) => FardinIntro(
        onFinished: () => _afterIntro(context),
      );
}

Future<void> _afterIntro(BuildContext context) async {
  if (!context.mounted) return;
  final navigator = Navigator.of(context);
  final locked = await AppLock.isEnabled();
  navigator.pushReplacement(MaterialPageRoute(
    builder: (_) => locked
        ? AppLockScreen(
            onUnlocked: () {
              navigator.pushReplacement(MaterialPageRoute(builder: (_) => const WelcomeScreen()));
            },
          )
        : const WelcomeScreen(),
  ));
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(),
                const FardinWordmark(),
                const SizedBox(height: 28),
                Text('دنیای سرگرمی،\nبا کیفیتی متفاوت', style: GoogleFonts.vazirmatn(fontSize: 30, fontWeight: FontWeight.bold, height: 1.5)),
                const SizedBox(height: 12),
                const Text('فیلم، سریال و موسیقی؛ همه در یک تجربهٔ لوکس و ساده.', style: TextStyle(color: Colors.white60, fontSize: 15)),
                const Spacer(),
                GoldButton(text: 'شروع تجربه', onTap: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const AuthScreen()))),
                const SizedBox(height: 16),
                const Center(child: Text('FARDIN PLAYER  •  YOUR ENTERTAINMENT WORLD', style: TextStyle(color: Colors.white30, fontSize: 9, letterSpacing: 1.2))),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      );
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final name = TextEditingController();
  final email = TextEditingController();
  final pass = TextEditingController();
  bool register = false;
  bool hide = true;
  bool busy = false;
  bool backendOn = false;
  String? error;
  String? info;

  @override
  void initState() {
    super.initState();
    Backend.isEnabled().then((v) {
      if (mounted) setState(() => backendOn = v);
    });
  }

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> _submitBackend(String id, String password, SharedPreferences prefs) async {
    if (!id.contains('@')) {
      setState(() {
        busy = false;
        error = 'برای ورود امن آنلاین، ایمیل را کامل وارد کن.';
      });
      return;
    }
    final display = name.text.trim().isEmpty ? id.split('@').first : name.text.trim();
    try {
      if (register) {
        final data = await Backend.signUp(email: id, password: password, name: display);
        if (data['access_token'] == null) {
          if (!mounted) return;
          setState(() {
            busy = false;
            register = false;
            error = null;
            info = 'حساب ساخته شد؛ لینک تأیید ایمیل را باز کن و بعد وارد شو.';
          });
          return;
        }
      } else {
        await Backend.signIn(email: id, password: password);
      }
    } on BackendException catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e.message;
      });
      return;
    }
    final uid = await Backend.userId();
    var finalName = prefs.getString('display_name') ?? '';
    if (register || finalName.isEmpty) finalName = register ? display : id.split('@').first;
    await prefs.setString('display_name', finalName);
    if (uid != null && uid.isNotEmpty) await prefs.setString('current_user', uid);
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const MainShell()));
  }

  Future<void> _submit() async {
    final id = email.text.trim().toLowerCase();
    final password = pass.text;
    if (id.isEmpty || password.length < 4) {
      setState(() => error = 'ایمیل یا شماره تلفن را وارد کن و رمز عبور حداقل ۴ حرف باشد.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      info = null;
    });
    final prefs = await SharedPreferences.getInstance();
    if (await Backend.isEnabled()) {
      await _submitBackend(id, password, prefs);
      return;
    }
    var users = <String, dynamic>{};
    try {
      final raw = prefs.getString('fardin_users_v1');
      if (raw != null) users = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {}
    if (register) {
      if (users.containsKey(id)) {
        setState(() {
          busy = false;
          error = 'این حساب قبلاً ثبت شده است؛ وارد شو.';
        });
        return;
      }
      final display = name.text.trim().isEmpty ? id.split('@').first : name.text.trim();
      users[id] = {'name': display, 'pass': password};
      await prefs.setString('fardin_users_v1', jsonEncode(users));
      await prefs.setString('display_name', display);
      await prefs.setString('current_user', id);
    } else {
      final rawUser = users[id];
      final stored = rawUser is Map ? Map<String, dynamic>.from(rawUser) : null;
      if (stored == null || stored['pass'] != password) {
        setState(() {
          busy = false;
          error = 'حسابی با این مشخصات پیدا نشد. اگر حساب نداری، ثبت‌نام کن.';
        });
        return;
      }
      await prefs.setString('display_name', (stored['name'] ?? 'کاربر').toString());
      await prefs.setString('current_user', id);
    }
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const MainShell()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: GlassPanel(
              radius: 28,
              padding: const EdgeInsets.all(22),
              glow: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 6),
                  const Center(child: FardinWordmark(scale: 0.72)),
                  const SizedBox(height: 18),
                  Text(register ? 'ساخت حساب کاربری' : 'خوش آمدید', textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Text(
                    'فردین پلیر؛ پخش‌کنندهٔ لوکس فیلم، سریال و موسیقی با کتابخانهٔ محلی، ادامهٔ تماشا و بخش موسیقی حرفه‌ای.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.8),
                  ),
                  const SizedBox(height: 24),
                  if (register) ...[
                    TextField(controller: name, decoration: const InputDecoration(labelText: 'نام نمایشی', prefixIcon: Icon(Icons.person_outline))),
                    const SizedBox(height: 12),
                  ],
                  TextField(controller: email, decoration: InputDecoration(labelText: backendOn ? 'ایمیل' : 'ایمیل یا شماره تلفن', prefixIcon: const Icon(Icons.alternate_email))),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pass,
                    obscureText: hide,
                    decoration: InputDecoration(
                      labelText: 'رمز عبور',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(onPressed: () => setState(() => hide = !hide), icon: Icon(hide ? Icons.visibility_outlined : Icons.visibility_off_outlined)),
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 12)),
                    ),
                  if (info != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(info!, textAlign: TextAlign.center, style: const TextStyle(color: gold, fontSize: 12, height: 1.7)),
                    ),
                  const SizedBox(height: 20),
                  GoldButton(text: register ? 'ثبت‌نام' : 'ورود', busy: busy, onTap: _submit),
                  TextButton(
                    onPressed: () => setState(() {
                      register = !register;
                      error = null;
                    }),
                    child: Text(register ? 'حساب داری؟ وارد شو' : 'حساب نداری؟ ثبت‌نام کن', style: const TextStyle(color: gold)),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      backendOn
                          ? 'ورود امن از طریق سرور انجام می‌شود و اطلاعات روی دستگاه هم به‌عنوان حافظهٔ آفلاین نگه داشته می‌شود.'
                          : 'ورود در این نسخه به‌صورت محلی روی همین دستگاه ذخیره می‌شود؛ برای ورود امن آنلاین، بک‌اند را در تنظیمات وارد کن.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white30, fontSize: 10, height: 1.7),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(onTab: (v) => setState(() => tab = v)),
      const LibraryPage(kind: MediaKind.movie),
      const LibraryPage(kind: MediaKind.series),
      const MusicPage(),
      const AccessPage(),
    ];
    return Scaffold(
      extendBody: true,
      body: SafeArea(child: IndexedStack(index: tab, children: pages)),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: GlassPanel(
          radius: 30,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: 'خانه', selected: tab == 0, onTap: () => setState(() => tab = 0)),
              _NavItem(icon: Icons.movie_outlined, activeIcon: Icons.movie_rounded, label: 'فیلم', selected: tab == 1, onTap: () => setState(() => tab = 1)),
              _NavItem(icon: Icons.tv_outlined, activeIcon: Icons.tv_rounded, label: 'سریال', selected: tab == 2, onTap: () => setState(() => tab = 2)),
              _NavItem(icon: Icons.music_note_outlined, activeIcon: Icons.music_note_rounded, label: 'موسیقی', selected: tab == 3, onTap: () => setState(() => tab = 3)),
              _NavItem(icon: Icons.lock_open_outlined, activeIcon: Icons.lock_open_rounded, label: 'آنلاین', selected: tab == 4, onTap: () => setState(() => tab = 4)),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({required this.icon, required this.activeIcon, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: selected ? gold.withValues(alpha: .16) : Colors.transparent,
          border: Border.all(color: selected ? gold.withValues(alpha: .45) : Colors.transparent),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(selected ? activeIcon : icon, color: selected ? gold : Colors.white54, size: 22),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(fontSize: 10, color: selected ? gold : Colors.white54)),
          ],
        ),
      ),
    );
  }
}

Future<void> pickVideos(BuildContext context) async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['mp4', 'mkv', 'avi', 'mov', 'm4v', 'webm', 'wmv', 'flv', '3gp', 'ts', 'mpg', 'mpeg'],
    allowMultiple: true,
  );
  if (result == null) return;
  final paths = result.files.map((f) => f.path).whereType<String>().toList();
  if (paths.isEmpty) return;
  final added = await MediaLibrary.instance.addFiles(paths);
  if (!context.mounted || added.isEmpty) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => VideoPlayerPage(path: added.first.path)));
}

class HomePage extends StatefulWidget {
  final ValueChanged<int> onTab;
  const HomePage({super.key, required this.onTab});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final MediaLibrary library = MediaLibrary.instance;
  final MusicController music = MusicController.instance;
  final TextEditingController search = TextEditingController();
  String user = 'کاربر';
  String query = '';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => user = p.getString('display_name') ?? 'کاربر');
    });
    library.addListener(_onChanged);
    music.addListener(_onChanged);
    library.init();
    music.init();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    library.removeListener(_onChanged);
    music.removeListener(_onChanged);
    search.dispose();
    super.dispose();
  }

  void _openVideo(VideoItem item) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => VideoPlayerPage(path: item.path)));
  }

  Future<void> _playMusic(int index) async {
    await music.playAt(index);
    widget.onTab(3);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
      children: [
        Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('خوش آمدی', style: TextStyle(color: Colors.white54)),
                Text(user, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              ],
            ),
            const Spacer(),
            IconButton(
              tooltip: 'تاریخچه و آمار تماشا',
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WatchStatsPage())),
              icon: const Icon(Icons.bar_chart_rounded, color: gold),
            ),
            IconButton(tooltip: 'تنظیمات', onPressed: () => showTmdbSettings(context), icon: const Icon(Icons.settings_outlined, color: gold)),
            const CircleAvatar(backgroundColor: panel, child: Icon(Icons.person, color: gold)),
          ],
        ),
        const SizedBox(height: 18),
        TextField(
          controller: search,
          onChanged: (v) => setState(() => query = v),
          decoration: InputDecoration(
            hintText: 'جست‌وجوی فیلم، سریال و موسیقی',
            prefixIcon: const Icon(Icons.search, color: gold),
            suffixIcon: query.isEmpty ? null : IconButton(onPressed: () => setState(() { search.clear(); query = ''; }), icon: const Icon(Icons.close, color: Colors.white54)),
          ),
        ),
        const SizedBox(height: 12),
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TmdbSearchPage())),
          child: GlassPanel(
            radius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.travel_explore_rounded, color: gold),
                const SizedBox(width: 10),
                const Expanded(child: Text('جست‌وجوی جهانی فیلم و سریال (TMDB)', style: TextStyle(fontWeight: FontWeight.w600))),
                Icon(Icons.arrow_forward_ios_rounded, size: 13, color: Colors.white.withValues(alpha: .35)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        if (query.trim().isNotEmpty) ..._searchResults() else ..._homeSections(),
      ],
    );
  }

  List<Widget> _searchResults() {
    final q = query.trim().toLowerCase();
    final libResults = library.search(q);
    final musicResults = <int>[];
    for (var i = 0; i < music.tracks.length; i++) {
      final t = music.tracks[i];
      if ('${t.title} ${t.artist}'.toLowerCase().contains(q)) musicResults.add(i);
    }
    return [
      InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TmdbSearchPage(initialQuery: query.trim()))),
        child: GlassPanel(
          radius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.travel_explore_rounded, color: gold),
              const SizedBox(width: 10),
              Expanded(child: Text('جست‌وجوی «${query.trim()}» در TMDB', style: const TextStyle(fontWeight: FontWeight.w600))),
              const Icon(Icons.arrow_forward_ios_rounded, size: 13, color: Colors.white38),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (libResults.isEmpty && musicResults.isEmpty)
        GlassPanel(
          padding: const EdgeInsets.all(20),
          child: const Column(
            children: [
              Icon(Icons.search_off_rounded, color: gold, size: 36),
              SizedBox(height: 10),
              Text('چیزی پیدا نشد', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('نام دیگری را امتحان کن یا فایل‌هایت را به کتابخانه اضافه کن.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12)),
            ],
          ),
        ),
      if (libResults.isNotEmpty) ...[
        SectionTitle('در کتابخانه (${libResults.length})'),
        for (final item in libResults) _VideoTile(item: item, onTap: () => _openVideo(item)),
        const SizedBox(height: 8),
      ],
      if (musicResults.isNotEmpty) ...[
        SectionTitle('در موسیقی (${musicResults.length})'),
        for (final i in musicResults)
          _MusicRow(
            track: music.tracks[i],
            onTap: () => _playMusic(i),
          ),
      ],
    ];
  }

  List<Widget> _homeSections() {
    final continueList = library.continueWatching;
    final movies = library.movies;
    final series = library.series;
    final favourites = library.favourites;
    return [
      GlassPanel(
          glow: true,
          padding: const EdgeInsets.all(22),
          radius: 26,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('FARDIN ORIGINAL EXPERIENCE', style: TextStyle(color: gold, fontSize: 10, letterSpacing: 1.5)),
              const SizedBox(height: 16),
              const FardinWordmark(scale: 0.62),
              const SizedBox(height: 14),
              const Text('سرگرمی را با شکوه تماشا کن', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, height: 1.5)),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: GoldButton(
                      text: 'افزودن ویدیو از دستگاه',
                      onTap: () => pickVideos(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text('فایل‌های محلی‌ات را اضافه کن؛ کتابخانه، ادامهٔ تماشا و علاقه‌مندی‌ها همه اینجا نگه داشته می‌شوند.', style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.7)),
            ],
          ),
        ),
      const SizedBox(height: 24),
      if (continueList.isNotEmpty) ...[
        const SectionTitle('ادامهٔ تماشا'),
        SizedBox(
          height: 208,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: continueList.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) => _PosterCard(item: continueList[i], width: 118, onTap: () => _openVideo(continueList[i])),
          ),
        ),
        const SizedBox(height: 24),
      ],
      SectionTitle('فیلم‌ها'),
      if (movies.isEmpty)
        const _EmptyHint(icon: Icons.movie_outlined, text: 'هنوز فیلمی اضافه نکرده‌ای؛ از دکمهٔ بالا فایل ویدیویی انتخاب کن.')
      else
        SizedBox(
          height: 208,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: movies.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) => _PosterCard(item: movies[i], width: 118, onTap: () => _openVideo(movies[i])),
          ),
        ),
      const SizedBox(height: 24),
      SectionTitle('سریال‌ها'),
      if (series.isEmpty)
        const _EmptyHint(icon: Icons.tv_outlined, text: 'قسمت‌های سریال را اضافه کن؛ نام‌هایی مثل S01E02 خودکار در بخش سریال‌ها قرار می‌گیرند.')
      else
        SizedBox(
          height: 208,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: series.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) => _PosterCard(item: series[i], width: 118, onTap: () => _openVideo(series[i])),
          ),
        ),
      const SizedBox(height: 24),
      SectionTitle('علاقه‌مندی‌ها'),
      if (favourites.isEmpty)
        const _EmptyHint(icon: Icons.star_border_rounded, text: 'در صفحهٔ پخش، ستارهٔ بالای ویدیو را بزن تا فیلم یا سریال محبوبت اینجا نمایش داده شود.')
      else
        SizedBox(
          height: 208,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: favourites.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) => _PosterCard(item: favourites[i], width: 118, onTap: () => _openVideo(favourites[i])),
          ),
        ),
      const SizedBox(height: 24),
      const SectionTitle('موسیقی'),
      if (music.tracks.isEmpty)
        const _EmptyHint(icon: Icons.music_note_rounded, text: 'در بخش موسیقی فایل‌های صوتی‌ات را اضافه کن تا اینجا هم نمایش داده شوند.')
      else
        for (var i = 0; i < music.tracks.length && i < 4; i++)
          _MusicRow(track: music.tracks[i], onTap: () => _playMusic(i)),
      const SizedBox(height: 24),
      const SectionTitle('دسترسی سریع'),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.9,
        children: [
          QuickTile(icon: Icons.movie, color: gold, title: 'فیلم‌ها', tap: () => widget.onTab(1)),
          QuickTile(icon: Icons.tv, color: Colors.white, title: 'سریال‌ها', tap: () => widget.onTab(2)),
          QuickTile(icon: Icons.music_note, color: gold, title: 'موسیقی', tap: () => widget.onTab(3)),
          QuickTile(icon: Icons.cloud_download, color: Colors.white, title: 'پخش و دانلود', tap: () => widget.onTab(4)),
        ],
      ),
    ];
  }
}

class _MusicRow extends StatelessWidget {
  final Track track;
  final VoidCallback onTap;
  const _MusicRow({required this.track, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: .05)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              AlbumArt(track: track, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(track.artist.isEmpty ? 'نام هنرمند ثبت نشده' : track.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                  ],
                ),
              ),
              const Icon(Icons.play_circle_outline_rounded, color: gold),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  const _EmptyHint({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => GlassPanel(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Icon(icon, color: gold.withValues(alpha: .8), size: 30),
            const SizedBox(width: 14),
            Expanded(child: Text(text, style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.7))),
          ],
        ),
      );
}

const _posterGradients = [
  [Color(0xFF3A2A14), Color(0xFF121318)],
  [Color(0xFF142A3A), Color(0xFF0F1116)],
  [Color(0xFF2A1436), Color(0xFF111218)],
  [Color(0xFF143A26), Color(0xFF0F1216)],
];

class _PosterCard extends StatelessWidget {
  final VideoItem item;
  final double width;
  final VoidCallback onTap;
  const _PosterCard({required this.item, required this.width, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = _posterGradients[item.title.hashCode.abs() % _posterGradients.length];
    final kindLabel = item.kind == MediaKind.series ? 'سریال' : 'فیلم';
    final subtitle = item.inProgress && item.remainingMinutes != null ? '$kindLabel • ${item.remainingMinutes} دقیقه مانده' : kindLabel;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: AspectRatio(
              aspectRatio: 2 / 3,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
                  border: Border.all(color: gold.withValues(alpha: .35)),
                ),
                child: Stack(
                  children: [
                    Center(child: Icon(item.kind == MediaKind.series ? Icons.tv_rounded : Icons.movie_rounded, color: gold.withValues(alpha: .55), size: 42)),
                    if (item.favourite) const Positioned(top: 8, right: 8, child: Icon(Icons.star_rounded, color: gold, size: 18)),
                    if (item.inProgress)
                      Positioned(
                        left: 10,
                        right: 10,
                        bottom: 10,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(value: item.progress, color: gold, backgroundColor: Colors.white24, minHeight: 4),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 2),
          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white38, fontSize: 11)),
        ],
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

class _VideoTile extends StatelessWidget {
  final VideoItem item;
  final VoidCallback onTap;
  final VoidCallback? onFavourite;
  final VoidCallback? onRemove;
  const _VideoTile({required this.item, required this.onTap, this.onFavourite, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final colors = _posterGradients[item.title.hashCode.abs() % _posterGradients.length];
    final kindLabel = item.kind == MediaKind.series ? 'سریال' : 'فیلم';
    final size = _formatBytes(item.sizeBytes);
    final meta = [kindLabel, if (size.isNotEmpty) size, if (item.inProgress && item.remainingMinutes != null) '${item.remainingMinutes} دقیقه مانده'].join(' • ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: item.favourite ? gold.withValues(alpha: .4) : Colors.white.withValues(alpha: .05)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 68,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
                  border: Border.all(color: gold.withValues(alpha: .3)),
                ),
                child: Icon(item.kind == MediaKind.series ? Icons.tv_rounded : Icons.movie_rounded, color: gold.withValues(alpha: .6), size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    if (item.inProgress) ...[
                      const SizedBox(height: 6),
                      ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: item.progress, color: gold, backgroundColor: Colors.white24, minHeight: 3)),
                    ],
                  ],
                ),
              ),
              if (onFavourite != null)
                IconButton(
                  tooltip: 'علاقه‌مندی',
                  onPressed: onFavourite,
                  icon: Icon(item.favourite ? Icons.star_rounded : Icons.star_border_rounded, color: item.favourite ? gold : Colors.white38, size: 22),
                ),
              if (onRemove != null)
                IconButton(
                  tooltip: 'حذف از کتابخانه',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close_rounded, color: Colors.white38, size: 20),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class LibraryPage extends StatefulWidget {
  final MediaKind kind;
  const LibraryPage({super.key, required this.kind});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final MediaLibrary library = MediaLibrary.instance;
  final TextEditingController search = TextEditingController();
  String query = '';

  @override
  void initState() {
    super.initState();
    library.addListener(_onChanged);
    library.init();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    library.removeListener(_onChanged);
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.kind == MediaKind.movie ? 'فیلم‌ها' : 'سریال‌ها';
    final q = query.trim().toLowerCase();
    final list = library.byKind(widget.kind).where((i) => q.isEmpty || i.title.toLowerCase().contains(q)).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
      children: [
        Text(title, style: const TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
        const SizedBox(height: 18),
        TextField(
          controller: search,
          onChanged: (v) => setState(() => query = v),
          decoration: InputDecoration(
            hintText: 'جست‌وجو در $title',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: query.isEmpty ? null : IconButton(onPressed: () => setState(() { search.clear(); query = ''; }), icon: const Icon(Icons.close)),
          ),
        ),
        const SizedBox(height: 20),
        GoldButton(text: 'افزودن فایل از دستگاه', onTap: () => pickVideos(context)),
        const SizedBox(height: 22),
        const Text('کتابخانهٔ محلی', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        if (list.isEmpty)
          _EmptyHint(
            icon: widget.kind == MediaKind.movie ? Icons.movie_outlined : Icons.tv_outlined,
            text: query.isEmpty
                ? (widget.kind == MediaKind.movie
                    ? 'هنوز فیلمی اضافه نشده است. فایل‌های ویدیویی‌ات را از دستگاه انتخاب کن.'
                    : 'هنوز سریالی اضافه نشده است. نام فایل‌هایی مثل S01E02 خودکار در این بخش قرار می‌گیرند.')
                : 'چیزی با این نام پیدا نشد.',
          )
        else
          for (final item in list)
            _VideoTile(
              item: item,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VideoPlayerPage(path: item.path))),
              onFavourite: () => library.toggleFavourite(item.path),
              onRemove: () => library.remove(item.path),
            ),
      ],
    );
  }
}

String _accessDate(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}/$m/$day';
}

class AccessPage extends StatefulWidget {
  const AccessPage({super.key});
  @override
  State<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends State<AccessPage> {
  final AccessStore store = AccessStore.instance;
  String? userId;
  String userName = '';
  bool loading = true;
  bool submitting = false;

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
  bool get active => hasUser && store.isActive(userId!);
  DateTime? get expiry => hasUser ? store.expiryOf(userId!) : null;

  AccessRequest? get pendingRequest {
    if (!hasUser) return null;
    for (final r in store.requests) {
      if (r.userId == userId && r.status == RequestStatus.pending) return r;
    }
    return null;
  }

  AccessRequest? get lastRejected {
    if (!hasUser) return null;
    for (final r in store.requests) {
      if (r.userId == userId) return r.status == RequestStatus.rejected ? r : null;
    }
    return null;
  }

  Future<void> _announce() async {
    if (!hasUser || submitting) return;
    setState(() => submitting = true);
    final ok = await store.submitRequest(userId: userId!, userName: userName);
    if (!mounted) return;
    setState(() => submitting = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(store.syncError ?? 'ثبت درخواست انجام نشد.'), backgroundColor: panel),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final expiryDate = expiry;
    final pending = pendingRequest;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
      children: [
        const Text('دسترسی آنلاین', style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        AccessCard(
          title: 'پخش آنلاین',
          icon: Icons.play_circle_outline,
          subtitle: active && expiryDate != null ? 'فعال تا ${_accessDate(expiryDate)}' : 'برای استفاده، دسترسی فعال لازم است',
          locked: !active,
        ),
        const SizedBox(height: 12),
        AccessCard(
          title: 'دانلود',
          icon: Icons.download_rounded,
          subtitle: active ? 'بخش جداگانهٔ دانلود فایل' : 'برای استفاده، دسترسی فعال لازم است',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DownloadsPage())),
        ),
        const SizedBox(height: 18),
        if (loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: Center(child: CircularProgressIndicator(color: gold)),
          )
        else if (active && expiryDate != null)
          _activeCard(expiryDate)
        else if (pending != null)
          _pendingCard(pending)
        else
          _paymentCard(),
        const SizedBox(height: 16),
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PaymentHistoryPage())),
          child: GlassPanel(
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: const Row(
              children: [
                Icon(Icons.receipt_long_rounded, color: gold),
                SizedBox(width: 12),
                Expanded(child: Text('تاریخچهٔ پرداخت و رسیدها', style: TextStyle(fontWeight: FontWeight.w600))),
                Icon(Icons.arrow_forward_ios_rounded, size: 13, color: Colors.white38),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _activeCard(DateTime expiry) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: gold.withValues(alpha: .5))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.verified_rounded, color: gold),
              SizedBox(width: 10),
              Text('دسترسی فعال است', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'هر دو بخش پخش آنلاین و دانلود تا ${_accessDate(expiry)} فعال هستند و بعد از آن منقضی می‌شوند.',
            style: const TextStyle(color: Colors.white70, height: 1.8),
          ),
        ],
      ),
    );
  }

  Widget _pendingCard(AccessRequest request) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: gold.withValues(alpha: .4))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: gold)),
              SizedBox(width: 12),
              Expanded(child: Text('در حال تایید پرداخت دسترسی', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'اعلام پرداخت شما در ${_accessDate(request.createdAt)} ثبت شد. مدیر پرداخت را بررسی می‌کند؛ فقط پس از تأیید، هر دو بخش پخش آنلاین و دانلود برای یک ماه فعال می‌شوند.',
            style: const TextStyle(color: Colors.white70, height: 1.8, fontSize: 13),
          ),
          const SizedBox(height: 10),
          const Text('اعلام پرداخت به‌تنهایی دسترسی نمی‌دهد.', style: TextStyle(color: gold, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _paymentCard() {
    final rejected = lastRejected != null;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: gold.withValues(alpha: .3))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('درخواست فعال سازی دسترسی', style: TextStyle(color: gold, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          const Text(
            'برای فعال سازی این بخش با شماره رسمی برنامه ۲۰۰ افغانی پرداخت را انجام دهید\n\nسپس شما میتواند به مدت یک ماه از پخش انلاین و دانلود لذت ببرید\n\nپس از تایید پرداخت دسترسی در مدت سه ساعت فعال می شود.',
            style: TextStyle(height: 1.8),
          ),
          const SizedBox(height: 14),
          const Text('شماره رسمی پرداخت: +93798387418', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text('مبلغ ۲۰۰ افغانی برای هر دو بخش (پخش آنلاین و دانلود) به مدت یک ماه.', style: TextStyle(color: Colors.white54, fontSize: 12)),
          if (rejected) ...[
            const SizedBox(height: 10),
            const Text('درخواست قبلی شما رد شد؛ اگر پرداخت را انجام داده‌اید دوباره اعلام کنید.', style: TextStyle(color: Color(0xFFFF8A80), fontSize: 12)),
          ],
          const SizedBox(height: 14),
          if (hasUser)
            GoldButton(text: 'اعلام پرداخت', busy: submitting, onTap: _announce)
          else
            const Text('برای ثبت درخواست، اول وارد حساب کاربری شوید.', style: TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 10),
          const Text(
            'اعلام پرداخت به‌تنهایی دسترسی نمی‌دهد؛ مدیر پرداخت را بررسی می‌کند و فقط پس از تأیید، هر دو بخش برای یک ماه فعال می‌شوند.',
            style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.7),
          ),
        ],
      ),
    );
  }
}

class AccessCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool locked;
  const AccessCard({super.key, required this.title, required this.icon, this.subtitle, this.onTap, this.locked = true});
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(16)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Icon(icon, color: gold, size: 28),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(subtitle!, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                        ),
                    ],
                  ),
                ),
                Icon(
                  onTap != null ? Icons.arrow_forward_ios_rounded : (locked ? Icons.lock_outline : Icons.check_circle_outline_rounded),
                  color: onTap != null ? gold : (locked ? Colors.white38 : gold),
                  size: onTap != null ? 14 : 20,
                ),
              ],
            ),
          ),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  final String title;
  const SectionTitle(this.title, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      );
}

class QuickTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback tap;
  const QuickTile({super.key, required this.icon, required this.color, required this.title, required this.tap});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(16),
        child: GlassPanel(
          radius: 16,
          blur: 12,
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 9),
              Flexible(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600))),
            ],
          ),
        ),
      );
}

class GoldButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final bool busy;
  const GoldButton({super.key, required this.text, required this.onTap, this.busy = false});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 54,
        child: ElevatedButton(
          onPressed: busy ? null : onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: gold,
            disabledBackgroundColor: gold.withValues(alpha: .6),
            foregroundColor: const Color(0xFF17130B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          child: busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Color(0xFF17130B)))
              : Text(text),
        ),
      );
}
