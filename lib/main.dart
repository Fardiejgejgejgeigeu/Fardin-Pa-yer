import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:google_fonts/google_fonts.dart';

import 'music_player.dart';
import 'theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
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

class FardinPlayerApp extends StatelessWidget {
  final String? initialFile;
  const FardinPlayerApp({super.key, this.initialFile});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'FARDIN PLAYER',
    theme: ThemeData.dark().copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(primary: gold, secondary: gold, surface: panel),
      textTheme: GoogleFonts.vazirmatnTextTheme(ThemeData.dark().textTheme),
      appBarTheme: const AppBarTheme(backgroundColor: bg, elevation: 0, foregroundColor: Colors.white),
      inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: panel, border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: gold))),
    ),
    home: initialFile == null ? const IntroScreen() : InitialMediaRoute(path: initialFile!),
  );
}


class InitialMediaRoute extends StatelessWidget {
  final String path;
  const InitialMediaRoute({super.key, required this.path});
  @override
  Widget build(BuildContext context) {
    final p = path.toLowerCase();
    final audio = ['.mp3','.m4a','.aac','.wav','.flac','.ogg'].any(p.endsWith);
    return audio ? MusicPage(initialPath: path, standalone: true) : VideoPlayerPage(path: path);
  }
}

class IntroScreen extends StatefulWidget { const IntroScreen({super.key}); @override State<IntroScreen> createState()=>_IntroScreenState(); }
class _IntroScreenState extends State<IntroScreen> with SingleTickerProviderStateMixin {
  late AnimationController c;
  @override void initState(){super.initState(); c=AnimationController(vsync:this,duration:const Duration(seconds:5))..forward(); Future.delayed(const Duration(seconds:5),(){if(mounted) Navigator.pushReplacement(context,MaterialPageRoute(builder:(_)=>const WelcomeScreen()));});}
  @override void dispose(){c.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(body:AnimatedBuilder(animation:c,builder:(_,__)=>Container(width:double.infinity,decoration:const BoxDecoration(gradient:RadialGradient(colors:[Color(0xFF29231A),bg],radius:1.1)),child:Stack(alignment:Alignment.center,children:[Positioned(top:90+30*(1-c.value),child:Icon(Icons.bolt,size:90,color:gold.withValues(alpha:.35+c.value*.4))),Column(mainAxisAlignment:MainAxisAlignment.center,children:[Text('FARDIN',style:GoogleFonts.orbitron(fontSize:42,fontWeight:FontWeight.w800,letterSpacing:7,color:gold)),const SizedBox(height:8),Text('PLAYER',style:GoogleFonts.orbitron(fontSize:17,letterSpacing:10,color:Colors.white70)),const SizedBox(height:28),SizedBox(width:130,child:LinearProgressIndicator(value:c.value,color:gold,backgroundColor:Colors.white12))])]))));
}

class WelcomeScreen extends StatelessWidget { const WelcomeScreen({super.key}); @override Widget build(BuildContext context)=>Scaffold(body:SafeArea(child:Padding(padding:const EdgeInsets.all(26),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Spacer(),const Icon(Icons.movie_filter_rounded,color:gold,size:58),const SizedBox(height:22),Text('دنیای سرگرمی،\nبا کیفیتی متفاوت',style:GoogleFonts.vazirmatn(fontSize:31,fontWeight:FontWeight.bold,height:1.5)),const SizedBox(height:12),const Text('فیلم، سریال و موسیقی؛ همه در یک تجربهٔ لوکس و ساده.',style:TextStyle(color:Colors.white60,fontSize:15)),const Spacer(),GoldButton(text:'شروع تجربه',onTap:()=>Navigator.pushReplacement(context,MaterialPageRoute(builder:(_)=>const AuthScreen()))),const SizedBox(height:16),const Center(child:Text('FARDIN PLAYER  •  YOUR ENTERTAINMENT WORLD',style:TextStyle(color:Colors.white30,fontSize:9,letterSpacing:1.2))),const SizedBox(height:16)])))); }

class AuthScreen extends StatefulWidget { const AuthScreen({super.key}); @override State<AuthScreen> createState()=>_AuthScreenState(); }
class _AuthScreenState extends State<AuthScreen>{final name=TextEditingController(); final email=TextEditingController(); final pass=TextEditingController(); bool register=false,hide=true; @override void dispose(){name.dispose();email.dispose();pass.dispose();super.dispose();} Future<void> enter()async{final p=await SharedPreferences.getInstance();await p.setString('display_name',name.text.trim().isEmpty?'کاربر':name.text.trim());if(!mounted)return;Navigator.pushReplacement(context,MaterialPageRoute(builder:(_)=>const MainShell()));}
@override Widget build(BuildContext context)=>Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[const SizedBox(height:24),const Center(child:Icon(Icons.workspace_premium,color:gold,size:55)),const SizedBox(height:18),Text(register?'ساخت حساب کاربری':'خوش آمدید',textAlign:TextAlign.center,style:const TextStyle(fontSize:27,fontWeight:FontWeight.bold)),const SizedBox(height:8),const Text('ورود به تجربهٔ اختصاصی فردین پلیر',textAlign:TextAlign.center,style:TextStyle(color:Colors.white54)),const SizedBox(height:32),if(register)TextField(controller:name,decoration:const InputDecoration(labelText:'نام نمایشی',prefixIcon:Icon(Icons.person_outline))),if(register)const SizedBox(height:14),TextField(controller:email,decoration:const InputDecoration(labelText:'ایمیل یا شماره تلفن',prefixIcon:Icon(Icons.alternate_email))),const SizedBox(height:14),TextField(controller:pass,obscureText:hide,decoration:InputDecoration(labelText:'رمز عبور',prefixIcon:const Icon(Icons.lock_outline),suffixIcon:IconButton(onPressed:()=>setState(()=>hide=!hide),icon:Icon(hide?Icons.visibility:Icons.visibility_off)))),const SizedBox(height:24),GoldButton(text:register?'ثبت‌نام':'ورود',onTap:enter),TextButton(onPressed:()=>setState(()=>register=!register),child:Text(register?'حساب داری؟ وارد شو':'حساب نداری؟ ثبت‌نام کن',style:const TextStyle(color:gold))),const Padding(padding:EdgeInsets.only(top:10),child:Text('نسخهٔ فعلی ورود آزمایشی محلی دارد؛ احراز هویت امن آنلاین در مرحلهٔ اتصال سرور اضافه می‌شود.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white30,fontSize:11)))])))));}

class MainShell extends StatefulWidget {const MainShell({super.key});@override State<MainShell> createState()=>_MainShellState();}
class _MainShellState extends State<MainShell>{int tab=0;final titles=['خانه','فیلم‌ها','سریال‌ها','موسیقی','دسترسی آنلاین'];@override Widget build(BuildContext context){final pages=[HomePage(onTab:(v)=>setState(()=>tab=v)),const LibraryPage(kind:'فیلم‌ها'),const LibraryPage(kind:'سریال‌ها'),const MusicPage(),const AccessPage()];return Scaffold(body:SafeArea(child:IndexedStack(index:tab,children:pages)),bottomNavigationBar:Container(decoration:const BoxDecoration(color:Color(0xF0141519),border:Border(top:BorderSide(color:Colors.white10))),child:NavigationBar(backgroundColor:Colors.transparent,indicatorColor:gold.withValues(alpha:.15),selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const [NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home,color:gold),label:'خانه'),NavigationDestination(icon:Icon(Icons.movie_outlined),label:'فیلم'),NavigationDestination(icon:Icon(Icons.tv_outlined),label:'سریال'),NavigationDestination(icon:Icon(Icons.music_note_outlined),label:'موسیقی'),NavigationDestination(icon:Icon(Icons.lock_open_outlined),label:'آنلاین')])));}}

class HomePage extends StatefulWidget{final ValueChanged<int> onTab;const HomePage({super.key,required this.onTab});@override State<HomePage> createState()=>_HomePageState();}
class _HomePageState extends State<HomePage>{String user='کاربر';@override void initState(){super.initState();SharedPreferences.getInstance().then((p){if(mounted)setState(()=>user=p.getString('display_name')??'کاربر');});} @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.fromLTRB(20,18,20,30),children:[Row(children:[Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('خوش آمدی',style:TextStyle(color:Colors.white54)),Text(user,style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold))]),const Spacer(),const CircleAvatar(backgroundColor:panel,child:Icon(Icons.person,color:gold))]),const SizedBox(height:24),Container(height:190,padding:const EdgeInsets.all(22),decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),gradient:const LinearGradient(colors:[Color(0xFF40301B),Color(0xFF171719),Color(0xFF101115)]),border:Border.all(color:gold.withValues(alpha:.35))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('FARDIN ORIGINAL EXPERIENCE',style:TextStyle(color:gold,fontSize:10,letterSpacing:1.5)),const Spacer(),const Text('سرگرمی را\nبا شکوه تماشا کن',style:TextStyle(fontSize:25,fontWeight:FontWeight.bold,height:1.45)),const Spacer(),Align(alignment:Alignment.centerRight,child:OutlinedButton(onPressed:()=>widget.onTab(1),style:OutlinedButton.styleFrom(foregroundColor:gold,side:const BorderSide(color:gold)),child:const Text('کاوش کتابخانه')))])),const SizedBox(height:26),const SectionTitle('دسترسی سریع'),GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,mainAxisSpacing:12,crossAxisSpacing:12,childAspectRatio:1.8,children:[QuickTile(icon:Icons.movie,color:gold,title:'فیلم‌ها',tap:()=>widget.onTab(1)),QuickTile(icon:Icons.tv,color:Colors.white,title:'سریال‌ها',tap:()=>widget.onTab(2)),QuickTile(icon:Icons.music_note,color:gold,title:'موسیقی',tap:()=>widget.onTab(3)),QuickTile(icon:Icons.cloud_download,color:Colors.white,title:'پخش و دانلود',tap:()=>widget.onTab(4))]),const SizedBox(height:25),const SectionTitle('پخش فایل از دستگاه'),const Text('ویدیو یا موسیقی ذخیره‌شده در موبایل یا کمپیوترت را انتخاب کن.',style:TextStyle(color:Colors.white54)),const SizedBox(height:12),GoldButton(text:'انتخاب فایل رسانه',onTap:()=>pickAndPlay(context))]);}

Future<void> pickAndPlay(BuildContext context)async{final result=await FilePicker.platform.pickFiles(type:FileType.media);if(result==null||result.files.single.path==null)return;final path=result.files.single.path!;final ext=path.toLowerCase();if(['.mp3','.m4a','.aac','.wav','.flac','.ogg'].any(ext.endsWith)){Navigator.push(context,MaterialPageRoute(builder:(_)=>MusicPage(initialPath:path,standalone:true)));}else{Navigator.push(context,MaterialPageRoute(builder:(_)=>VideoPlayerPage(path:path)));}}

class LibraryPage extends StatefulWidget{final String kind;const LibraryPage({super.key,required this.kind});@override State<LibraryPage> createState()=>_LibraryPageState();}
class _LibraryPageState extends State<LibraryPage>{final search=TextEditingController();@override void dispose(){search.dispose();super.dispose();}@override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(20),children:[Text(widget.kind,style:const TextStyle(fontSize:27,fontWeight:FontWeight.bold)),const SizedBox(height:18),TextField(controller:search,decoration:InputDecoration(hintText:'جست‌وجوی نام دقیق ${widget.kind}',prefixIcon:const Icon(Icons.search),suffixIcon:IconButton(onPressed:()=>search.clear(),icon:const Icon(Icons.close)))),const SizedBox(height:22),Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(18)),child:Column(children:[const Icon(Icons.travel_explore,color:gold,size:38),const SizedBox(height:12),const Text('جست‌وجوی جهانی اطلاعات فیلم و سریال',style:TextStyle(fontWeight:FontWeight.bold)),const SizedBox(height:8),const Text('اتصال کاتالوگ جهانی با کلید API و مجوز تجاری ارائه‌دهنده در مرحلهٔ بعد فعال می‌شود. اطلاعات فیلم به‌تنهایی حق پخش یا دانلود ایجاد نمی‌کند.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white54,fontSize:12)),const SizedBox(height:14),GoldButton(text:'انتخاب فایل از دستگاه',onTap:()=>pickAndPlay(context))])),const SizedBox(height:18),const Text('کتابخانهٔ محلی',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:8),const Text('هنوز فایلی به این بخش اضافه نشده است. برای پخش، فایل را از دستگاه انتخاب کن.',style:TextStyle(color:Colors.white54))]);}

class AccessPage extends StatelessWidget{const AccessPage({super.key});@override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(20),children:[const Text('دسترسی آنلاین',style:TextStyle(fontSize:27,fontWeight:FontWeight.bold)),const SizedBox(height:16),const AccessCard(title:'پخش آنلاین',icon:Icons.play_circle_outline),const SizedBox(height:12),const AccessCard(title:'دانلود',icon:Icons.download_rounded),const SizedBox(height:18),Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(18),border:Border.all(color:gold.withValues(alpha:.3))),child:const Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Text('درخواست فعال سازی دسترسی',style:TextStyle(color:gold,fontSize:18,fontWeight:FontWeight.bold)),SizedBox(height:12),Text('برای فعال سازی این بخش با شماره رسمی برنامه ۲۰۰ افغانی پرداخت را انجام دهید\n\nسپس شما میتواند به مدت یک ماه از پخش انلاین و دانلود لذت ببرید\n\nپس از تایید پرداخت دسترسی در مدت سه ساعت فعال می شود.',style:TextStyle(height:1.8)),SizedBox(height:14),Text('شماره رسمی پرداخت: +93798387418',style:TextStyle(color:gold,fontWeight:FontWeight.bold)),SizedBox(height:10),Text('در این نسخه، درخواست و تأیید پرداخت آنلاین هنوز به سرور وصل نیست؛ این صفحه فقط راهنمای پرداخت را نمایش می‌دهد.',style:TextStyle(color:Colors.white38,fontSize:11))]))]);}
class AccessCard extends StatelessWidget{final String title;final IconData icon;const AccessCard({super.key,required this.title,required this.icon});@override Widget build(BuildContext context)=>Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(16)),child:Row(children:[Icon(icon,color:gold,size:28),const SizedBox(width:14),Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),const Spacer(),const Icon(Icons.lock_outline,color:Colors.white38)]));}

class VideoPlayerPage extends StatefulWidget{final String path;const VideoPlayerPage({super.key,required this.path});@override State<VideoPlayerPage> createState()=>_VideoPlayerPageState();}
class _VideoPlayerPageState extends State<VideoPlayerPage>{late VideoPlayerController controller;bool ready=false;@override void initState(){super.initState();controller=VideoPlayerController.file(File(widget.path))..initialize().then((_){if(mounted)setState(()=>ready=true);controller.play();});}@override void dispose(){controller.dispose();super.dispose();}@override Widget build(BuildContext context)=>Scaffold(backgroundColor:Colors.black,appBar:AppBar(title:const Text('FARDIN PLAYER')),body:Center(child:ready?AspectRatio(aspectRatio:controller.value.aspectRatio,child:Stack(alignment:Alignment.bottomCenter,children:[VideoPlayer(controller),VideoProgressIndicator(controller,allowScrubbing:true,padding:const EdgeInsets.all(12)),Center(child:IconButton(iconSize:64,color:gold,icon:Icon(controller.value.isPlaying?Icons.pause_circle:Icons.play_circle),onPressed:()=>setState(()=>controller.value.isPlaying?controller.pause():controller.play())))])):const CircularProgressIndicator(color:gold)));}

class SectionTitle extends StatelessWidget{final String title;const SectionTitle(this.title,{super.key});@override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.only(bottom:12),child:Text(title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)));}
class QuickTile extends StatelessWidget{final IconData icon;final Color color;final String title;final VoidCallback tap;const QuickTile({super.key,required this.icon,required this.color,required this.title,required this.tap});@override Widget build(BuildContext context)=>InkWell(onTap:tap,borderRadius:BorderRadius.circular(16),child:Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(16),border:Border.all(color:Colors.white.withValues(alpha:.05))),child:Row(children:[Icon(icon,color:color),const SizedBox(width:9),Flexible(child:Text(title,style:const TextStyle(fontWeight:FontWeight.w600)))])));}
class GoldButton extends StatelessWidget{final String text;final VoidCallback onTap;const GoldButton({super.key,required this.text,required this.onTap});@override Widget build(BuildContext context)=>SizedBox(height:54,child:ElevatedButton(onPressed:onTap,style:ElevatedButton.styleFrom(backgroundColor:gold,foregroundColor:const Color(0xFF17130B),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16)),textStyle:const TextStyle(fontSize:15,fontWeight:FontWeight.bold)),child:Text(text)));}
