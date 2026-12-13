import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'firebase_options.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'status_media_picker.dart';
import 'story_reels_viewer.dart';
import 'external_video_preview.dart';
import 'appearance_page.dart';

import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

const defaultApiBase = String.fromEnvironment(
  'MTAA_API',
  defaultValue: 'http://10.0.6.195:4000',
);
final ValueNotifier<bool> mtaaLightTheme = ValueNotifier<bool>(false);
bool get isMtaaLight => mtaaLightTheme.value;
Color get purple => const Color(0xFF25D366);
Color get ink =>
    isMtaaLight ? const Color(0xFF17212B) : const Color(0xFFE9EDEF);
Color get canvas =>
    isMtaaLight ? const Color(0xFFF4F7F8) : const Color(0xFF0B141A);
Color get brandMint =>
    isMtaaLight ? const Color(0xFFE5F4EC) : const Color(0xFF123B32);
Color get mutedInk =>
    isMtaaLight ? const Color(0xFF667781) : const Color(0xFF8696A0);
Color get panel =>
    isMtaaLight ? const Color(0xFFFFFFFF) : const Color(0xFF111B21);
Color get panelSoft =>
    isMtaaLight ? const Color(0xFFEEF2F4) : const Color(0xFF202C33);
const native = MethodChannel('mtaa/native');
final GlobalKey<NavigatorState> mtaaNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<_StoriesPageState> storiesPageKey =
    GlobalKey<_StoriesPageState>();

class Api {
  static String baseUrl = defaultApiBase;
  static String? token;
  static Map<String, dynamic>? me;
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    baseUrl = (prefs.getString('mtaa_api_base') ?? defaultApiBase).replaceAll(
      RegExp(r'/+$'),
      '',
    );
  }

  static Future<void> setBaseUrl(String value) async {
    final v = value.trim().replaceAll(RegExp(r'/+$'), '');
    final u = Uri.tryParse(v);
    if (u == null ||
        !u.hasScheme ||
        u.host.isEmpty ||
        (u.scheme != 'https' && u.scheme != 'http'))
      throw Exception('Enter a valid http:// or https:// server URL.');
    if (u.path.isNotEmpty && u.path != '/')
      throw Exception(
        'Enter only the server address, without /api or another path.',
      );
    baseUrl = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mtaa_api_base', v);
  }

  static Future<Map<String, dynamic>> request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client
          .openUrl(method, Uri.parse('$baseUrl$path'))
          .timeout(const Duration(seconds: 20));
      req.headers.set('ngrok-skip-browser-warning', 'true');
      if (token != null)
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 20));
      final text = await res.transform(utf8.decoder).join();
      final data = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      if (res.statusCode < 200 || res.statusCode >= 300)
        throw Exception(data['error'] ?? 'Request failed (${res.statusCode}).');
      return data;
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<String, dynamic>> post(String p, Map<String, dynamic> b) =>
      request('POST', p, b);

  static String absolute(String value) =>
      value.startsWith('http') ? value : '$baseUrl$value';

  static Future<Map<String, dynamic>> uploadFile(String path) async {
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/media/upload'),
    );
    req.headers['ngrok-skip-browser-warning'] = 'true';
    if (token != null)
      req.headers[HttpHeaders.authorizationHeader] = 'Bearer $token';
    req.files.add(await http.MultipartFile.fromPath('file', path));
    final streamed = await req.send().timeout(const Duration(minutes: 3));
    final response = await http.Response.fromStream(streamed);
    final data = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300)
      throw Exception(
        data['error'] ?? 'Upload failed (${response.statusCode}).',
      );
    return Map<String, dynamic>.from(data['file'] as Map);
  }

  static Future<Map<String, dynamic>> patch(String p, Map<String, dynamic> b) =>
      request('PATCH', p, b);

  static Future<Map<String, dynamic>> get(String p) => request('GET', p);
  static Future<void> playTone(String category) async {
    final prefs = await SharedPreferences.getInstance();
    if (category == 'message' &&
        !(prefs.getBool('mtaa_conversation_tones') ?? true))
      return;
    final selected = prefs.getString('mtaa_${category}_tone') ?? 'default';
    if (selected != 'off')
      await native.invokeMethod('playTone', {'tone': selected});
  }

  static Future<void> saveSession(Map<String, dynamic> d) async {
    token = d['token'] as String;
    me = Map<String, dynamic>.from(d['user'] as Map);
    await native.invokeMethod('saveSession', {
      'token': token,
      'user': jsonEncode(me),
    });
  }

  static Future<bool> restore() async {
    try {
      final s = await native.invokeMapMethod<String, dynamic>('getSession');
      token = s?['token'] as String?;
      if (token == null) return false;
      final r = await get('/api/me');
      me = Map<String, dynamic>.from(r['user'] as Map);
      return true;
    } catch (_) {
      await logout();
      return false;
    }
  }

  static Future<void> logout() async {
    await PushNotifications.unregisterDevice();
    token = null;
    me = null;
    await native.invokeMethod('clearSession');
  }
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

class PushNotifications {
  static bool _initialized = false;
  static bool _refreshListenerAdded = false;

  static Future<void> initialize() async {
    if (_initialized) return;
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    FirebaseMessaging.onMessage.listen((message) {
      final notification = message.notification;
      final context = mtaaNavigatorKey.currentContext;
      if (notification == null || context == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${notification.title ?? 'MTAA'}: ${notification.body ?? 'You have a new update.'}',
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    });
    _initialized = true;
  }

  static Future<void> registerDevice() async {
    if (!_initialized || Api.token == null) return;
    final messaging = FirebaseMessaging.instance;
    final permission = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (permission.authorizationStatus == AuthorizationStatus.denied) return;
    final token = await messaging.getToken();
    if (token != null) {
      await Api.post('/api/push/register', {
        'token': token,
        'platform': 'android',
      });
    }
    if (!_refreshListenerAdded) {
      messaging.onTokenRefresh.listen((freshToken) async {
        if (Api.token == null) return;
        try {
          await Api.post('/api/push/register', {
            'token': freshToken,
            'platform': 'android',
          });
        } catch (_) {}
      });
      _refreshListenerAdded = true;
    }
  }

  static Future<void> unregisterDevice() async {
    if (!_initialized || Api.token == null) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) {
        await Api.request('DELETE', '/api/push/register', {'token': token});
      }
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final startupPrefs = await SharedPreferences.getInstance();
  mtaaLightTheme.value = startupPrefs.getBool('mtaa_light_theme') ?? false;
  try {
    await PushNotifications.initialize();
  } catch (e) {
    debugPrint('MTAA push initialization failed: $e');
  }
  runApp(const MtaaApp());
}

class MtaaApp extends StatefulWidget {
  const MtaaApp({super.key});
  @override
  State<MtaaApp> createState() => _MtaaAppState();
}

class _MtaaAppState extends State<MtaaApp> {
  bool ready = false, signedIn = false;
  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    await Api.init();
    final prefs = await SharedPreferences.getInstance();
    mtaaLightTheme.value = prefs.getBool('mtaa_light_theme') ?? false;
    final ok = await Api.restore();
    if (ok) {
      try {
        await PushNotifications.registerDevice();
      } catch (_) {}
    }
    if (mounted)
      setState(() {
        signedIn = ok;
        ready = true;
      });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: mtaaLightTheme,
    builder: (context, lightMode, child) {
      final accent = purple;
      final bg = lightMode ? const Color(0xFFF4F7F8) : const Color(0xFF0B141A);
      final surface = lightMode ? Colors.white : const Color(0xFF111B21);
      final soft = lightMode
          ? const Color(0xFFEEF2F4)
          : const Color(0xFF202C33);
      final muted = lightMode
          ? const Color(0xFF667781)
          : const Color(0xFF8696A0);
      final border = lightMode
          ? const Color(0xFFDCE4E8)
          : const Color(0xFF26343B);
      final fg = lightMode ? const Color(0xFF17212B) : const Color(0xFFE9EDEF);
      return MaterialApp(
        navigatorKey: mtaaNavigatorKey,
        debugShowCheckedModeBanner: false,
        title: 'MTAA',
        theme: ThemeData(
          useMaterial3: true,
          brightness: lightMode ? Brightness.light : Brightness.dark,
          scaffoldBackgroundColor: bg,
          colorScheme:
              ColorScheme.fromSeed(
                seedColor: accent,
                brightness: lightMode ? Brightness.light : Brightness.dark,
                surface: surface,
              ).copyWith(
                onSurface: fg,
                onSurfaceVariant: muted,
                primary: accent,
                onPrimary: const Color(0xFF062B1B),
              ),
          fontFamily: 'MtaaSans',
          splashFactory: InkSparkle.splashFactory,
          appBarTheme: AppBarTheme(
            backgroundColor: bg,
            foregroundColor: fg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
          ),
          navigationBarTheme: NavigationBarThemeData(
            backgroundColor: surface,
            indicatorColor: accent.withValues(alpha: .18),
            elevation: 10,
            height: 72,
            labelTextStyle: WidgetStateProperty.resolveWith(
              (states) => TextStyle(
                fontSize: 11,
                fontWeight: states.contains(WidgetState.selected)
                    ? FontWeight.w800
                    : FontWeight.w500,
                color: states.contains(WidgetState.selected) ? accent : muted,
              ),
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: soft,
            hintStyle: TextStyle(color: muted, fontSize: 14),
            prefixIconColor: muted,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 17,
              vertical: 17,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(17),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(17),
              borderSide: BorderSide(color: border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(17),
              borderSide: BorderSide(color: accent, width: 1.5),
            ),
          ),
          cardTheme: CardThemeData(
            color: surface,
            elevation: 0,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: border),
            ),
          ),
          textTheme: ThemeData(
            brightness: lightMode ? Brightness.light : Brightness.dark,
          ).textTheme.apply(bodyColor: fg, displayColor: fg),
          iconTheme: IconThemeData(color: muted),
          dividerColor: border,
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: const Color(0xFF062B1B),
              minimumSize: const Size(0, 54),
              elevation: 0,
              textStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(17),
              ),
            ),
          ),
        ),
        home: !ready
            ? const Splash()
            : signedIn
            ? Home(onLogout: () => setState(() => signedIn = false))
            : AuthPage(onSignedIn: () => setState(() => signedIn = true)),
      );
    },
  );
}

class Splash extends StatefulWidget {
  const Splash({super.key});

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    final background = light
        ? const Color(0xFFF4F7F8)
        : const Color(0xFF123B32);
    final foreground = light ? const Color(0xFF17212B) : Colors.white;
    final secondary = light ? const Color(0xFF667781) : const Color(0xFFD5E9DF);

    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) => Opacity(
                  opacity: 0.88 + (_controller.value * 0.12),
                  child: Transform.scale(
                    scale: 0.96 + (_controller.value * 0.04),
                    child: child,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 116,
                      height: 116,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF25D366), Color(0xFF0F9D58)],
                        ),
                        borderRadius: BorderRadius.circular(34),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF25D366)
                                .withValues(alpha: 0.25),
                            blurRadius: 32,
                            spreadRadius: 2,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          const Icon(
                            Icons.forum_rounded,
                            color: Color(0xFF062B1B),
                            size: 72,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 25),
                    Text(
                      'MTAA',
                      style: TextStyle(
                        color: foreground,
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Stay connected with your people.',
                      style: TextStyle(
                        color: secondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 30,
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: light ? const Color(0xFF159B57) : Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AuthPage extends StatefulWidget {
  final VoidCallback onSignedIn;
  const AuthPage({super.key, required this.onSignedIn});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  bool register = false, busy = false, otpStage = false;
  String challenge = '', destination = '';
  final name = TextEditingController(),
      phone = TextEditingController(),
      email = TextEditingController(),
      identifier = TextEditingController(),
      phoneCode = TextEditingController(),
      emailCode = TextEditingController(),
      loginCode = TextEditingController();
  @override
  void dispose() {
    for (final c in [
      name,
      phone,
      email,
      identifier,
      phoneCode,
      emailCode,
      loginCode,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void msg(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  Future<void> run(Future<void> Function() f) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await f();
    } catch (e) {
      msg(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> startRegister() => run(() async {
    final n = name.text.trim(),
        p = normalizePhone(phone.text),
        e = email.text.trim().toLowerCase();
    if (n.length < 2 ||
        !RegExp(r'^\+?[1-9]\d{7,14}$').hasMatch(p) ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e))
      throw Exception('Enter your full name, valid phone number and email.');
    final r = await Api.post('/api/auth/register', {
      'fullName': n,
      'phone': p,
      'email': e,
    });
    challenge = r['challengeId'];
    setState(() => otpStage = true);
    msg('Verification code sent to your email.');
  });
  Future<void> startLogin() => run(() async {
    final id = identifier.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(id))
      throw Exception('Enter your registered email address.');
    final r = await Api.post('/api/auth/login', {'email': id});
    challenge = r['challengeId'];
    destination = id;
    setState(() => otpStage = true);
    msg('Verification code sent to your email.');
  });
  Future<void> verify() => run(() async {
    final r = register
        ? await Api.post('/api/auth/register/verify', {
            'challengeId': challenge,
            'code': emailCode.text.trim(),
          })
        : await Api.post('/api/auth/login/verify', {
            'challengeId': challenge,
            'code': loginCode.text.trim(),
          });
    await Api.saveSession(r);
    try {
      await PushNotifications.registerDevice();
    } catch (e) {
      debugPrint('MTAA push registration failed: $e');
    }
    widget.onSignedIn();
  });
  Widget field(
    String label,
    TextEditingController c,
    String hint,
    IconData icon, {
    TextInputType keyboard = TextInputType.text,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 7, left: 2),
          child: Text(
            label,
            style: TextStyle(fontWeight: FontWeight.w700, color: ink),
          ),
        ),
        TextField(
          controller: c,
          keyboardType: keyboard,
          decoration: InputDecoration(hintText: hint, prefixIcon: Icon(icon)),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext c) => Scaffold(
    body: Stack(
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0B141A), Color(0xFF101B22), Color(0xFF0B141A)],
            ),
          ),
        ),
        Positioned(
          top: -95,
          right: -75,
          child: Container(
            width: 230,
            height: 230,
            decoration: BoxDecoration(
              color: const Color(0xFF123B32).withValues(alpha: .65),
              shape: BoxShape.circle,
            ),
          ),
        ),
        Positioned(
          bottom: -100,
          left: -80,
          child: Container(
            width: 230,
            height: 230,
            decoration: BoxDecoration(
              color: const Color(0xFF123B32).withValues(alpha: .55),
              shape: BoxShape.circle,
            ),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12, top: 6),
                  child: IconButton.filledTonal(
                    tooltip: 'Server connection',
                    onPressed: () => Navigator.push(
                      c,
                      MaterialPageRoute(
                        builder: (_) => const ApiSettingsPage(),
                      ),
                    ),
                    icon: const Icon(Icons.tune_rounded),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 650),
                        curve: Curves.easeOutCubic,
                        builder: (context, value, child) => Opacity(
                          opacity: value,
                          child: Transform.translate(
                            offset: Offset(0, 22 * (1 - value)),
                            child: child,
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(23, 27, 23, 22),
                          decoration: BoxDecoration(
                            color: panel,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: const Color(0xFF26343B),
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: .28),
                                blurRadius: 35,
                                offset: const Offset(0, 18),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 260),
                                transitionBuilder: (child, animation) =>
                                    FadeTransition(
                                      opacity: animation,
                                      child: SlideTransition(
                                        position: Tween(
                                          begin: const Offset(0, .12),
                                          end: Offset.zero,
                                        ).animate(animation),
                                        child: child,
                                      ),
                                    ),
                                child: Text(
                                  otpStage
                                      ? 'Verify your account'
                                      : register
                                      ? 'Join MTAA'
                                      : 'Welcome to MTAA',
                                  key: ValueKey('$otpStage-$register'),
                                  style: TextStyle(
                                    fontSize: 29,
                                    height: 1.15,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -.7,
                                    color: ink,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                otpStage
                                    ? (register
                                          ? 'Enter the code sent to your email.'
                                          : 'Enter the code sent to $destination.')
                                    : register
                                    ? 'A better way to stay close to the people who matter.'
                                    : 'Sign in and stay connected with your people.',
                                style: TextStyle(
                                  color: mutedInk,
                                  fontSize: 14,
                                  height: 1.5,
                                ),
                              ),
                              const SizedBox(height: 27),
                              if (!otpStage) ...[
                                if (register) ...[
                                  field(
                                    'Full name',
                                    name,
                                    'Your full name',
                                    Icons.person_outline_rounded,
                                  ),
                                  field(
                                    'Phone number',
                                    phone,
                                    '+254 7XX XXX XXX',
                                    Icons.phone_iphone_rounded,
                                    keyboard: TextInputType.phone,
                                  ),
                                  field(
                                    'Email address',
                                    email,
                                    'you@example.com',
                                    Icons.mail_outline_rounded,
                                    keyboard: TextInputType.emailAddress,
                                  ),
                                ] else
                                  field(
                                    'Email address',
                                    identifier,
                                    'you@example.com',
                                    Icons.alternate_email_rounded,
                                    keyboard: TextInputType.emailAddress,
                                  ),
                              ],
                              if (otpStage) ...[
                                if (register)
                                  field(
                                    'Email verification code',
                                    emailCode,
                                    'Enter the 6-digit code',
                                    Icons.mark_email_read_outlined,
                                    keyboard: TextInputType.number,
                                  )
                                else
                                  field(
                                    'Verification code',
                                    loginCode,
                                    '6-digit code',
                                    Icons.lock_outline_rounded,
                                    keyboard: TextInputType.number,
                                  ),
                              ],
                              const SizedBox(height: 5),
                              SizedBox(
                                width: double.infinity,
                                height: 56,
                                child: FilledButton(
                                  onPressed: busy
                                      ? null
                                      : otpStage
                                      ? verify
                                      : register
                                      ? startRegister
                                      : startLogin,
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 180),
                                    child: busy
                                        ? const SizedBox(
                                            key: ValueKey('busy'),
                                            width: 21,
                                            height: 21,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : Row(
                                            key: ValueKey(
                                              '$otpStage-$register-button',
                                            ),
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Text(
                                                otpStage
                                                    ? 'Verify and continue'
                                                    : register
                                                    ? 'Create account'
                                                    : 'Continue',
                                              ),
                                              const SizedBox(width: 9),
                                              const Icon(
                                                Icons.arrow_forward_rounded,
                                                size: 19,
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Center(
                                child: TextButton(
                                  onPressed: () => setState(() {
                                    if (otpStage) {
                                      otpStage = false;
                                    } else {
                                      register = !register;
                                    }
                                  }),
                                  child: Text(
                                    otpStage
                                        ? 'Back'
                                        : register
                                        ? 'Already have an account? Sign in'
                                        : 'New to MTAA? Create account',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 2),
                              const Center(
                                child: Text(
                                  'PRIVATE • SIMPLE • CONNECTED',
                                  style: TextStyle(
                                    fontSize: 9,
                                    letterSpacing: 1.4,
                                    color: Color(0xFF9AABAA),
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

String normalizePhone(String input) {
  var p = input.replaceAll(RegExp(r'[^0-9+]'), '');
  if (p.startsWith('00')) p = '+${p.substring(2)}';
  if (p.startsWith('0') && p.length == 10) p = '+254${p.substring(1)}';
  if (p.startsWith('254')) p = '+$p';
  if (RegExp(r'^[17][0-9]{8}$').hasMatch(p)) p = '+254$p';
  return p;
}

class MtaaContact {
  final int id;
  final String name, phone;
  final String? avatarUrl;
  const MtaaContact(this.id, this.name, this.phone, {this.avatarUrl});
}

class Home extends StatefulWidget {
  final VoidCallback onLogout;
  const Home({super.key, required this.onLogout});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String? avatarUrl;
  int tab = 0;
  bool loading = false;
  String? error;
  List<MtaaContact> contacts = [];
  final search = TextEditingController();
  io.Socket? callSocket;
  @override
  void initState() {
    super.initState();
    _loadHomeProfile();
    callSocket = io.io(
      Api.baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': Api.token})
          .build(),
    );
    callSocket!.on('call:incoming', (data) => _incomingCall(data));
    callSocket!.on('message:new', (_) => Api.playTone('message'));
    callSocket!.on('group:message', (_) => Api.playTone('group'));
    callSocket!.on('story:new', (_) => Api.playTone('status'));
    callSocket!.connect();
  }

  Future<void> _loadHomeProfile() async {
    try {
      final result = await Api.get('/api/profile');
      final profile = Map<String, dynamic>.from(result['profile'] as Map);
      if (mounted)
        setState(() => avatarUrl = profile['avatar_url']?.toString());
    } catch (_) {}
  }

  Future<void> _openProfile() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MtaaProfilePage()),
    );
    await _loadHomeProfile();
  }

  Future<void> _incomingCall(dynamic data) async {
    if (data is! Map) return;
    final ctx = mtaaNavigatorKey.currentContext;
    if (ctx == null) return;
    final id = data['callId'].toString();
    Api.playTone('call');
    final accept = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (dialog) => AlertDialog(
        title: Text(
          'Incoming ${data['mediaType'] == 'video' ? 'video' : 'voice'} call',
        ),
        content: Text('${data['name'] ?? 'MTAA contact'} is calling you.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Decline'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Answer'),
          ),
        ],
      ),
    );
    if (accept == true) {
      callSocket?.emit('call:accept', {'callId': id});
      mtaaNavigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => CallPage(
            peerId: (data['from'] as num).toInt(),
            peerName: data['name'].toString(),
            mediaType: data['mediaType'].toString(),
            incoming: true,
            callId: id,
          ),
        ),
      );
    } else {
      callSocket?.emit('call:end', {'callId': id});
    }
  }

  @override
  void dispose() {
    callSocket?.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> loadContacts() async {
    setState(() {
      loading = true;
      error = null;
      contacts = <MtaaContact>[];
    });
    try {
      final raw = await native.invokeListMethod<dynamic>('getContacts') ?? [];
      final byPhone = <String, Map<String, String>>{};
      for (final item in raw) {
        final m = Map<String, String>.from(item as Map);
        final n = normalizePhone(m['phone'] ?? '');
        if (n.isNotEmpty)
          byPhone.putIfAbsent(n, () => {'name': m['name'] ?? '', 'phone': n});
      }
      if (byPhone.isEmpty) {
        if (mounted) setState(() => contacts = []);
        return;
      }
      final r = await Api.post('/api/contacts/match', {
        'phones': byPhone.keys.toList(),
      });
      final found = <MtaaContact>[];
      for (final row in r['matches'] as List) {
        final m = Map<String, dynamic>.from(row as Map);
        final p = normalizePhone(m['phone'].toString());
        final local = byPhone[p];
        if (local != null) {
          final nm = local['name']!.trim();
          found.add(
            MtaaContact(
              (m['id'] as num).toInt(),
              nm.isEmpty ? m['full_name'].toString() : nm,
              p,
              avatarUrl: m['avatar_url']?.toString(),
            ),
          );
        }
      }
      found.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      if (mounted) setState(() => contacts = found);
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    const titles = ['Chats', 'Calls', 'Updates', 'Tools'];
    final userName = (Api.me?['full_name'] ?? Api.me?['name'] ?? 'there')
        .toString()
        .trim()
        .split(' ')
        .first;
    Widget page;
    if (tab == 3) {
      page = SettingsPage(
        onLogout: widget.onLogout,
        contacts: contacts,
        onRefreshContacts: loadContacts,
      );
    } else if (tab == 2) {
      page = StoriesPage(key: storiesPageKey);
    } else if (tab == 1) {
      page = const CallsPage();
    } else {
      final filtered = contacts
          .where(
            (x) => x.name.toLowerCase().contains(search.text.toLowerCase()),
          )
          .toList();
      page = Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Good day, $userName',
                            style: TextStyle(
                              color: mutedInk,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Stay connected.',
                            style: TextStyle(
                              color: ink,
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    InkWell(
                      onTap: _openProfile,
                      borderRadius: BorderRadius.circular(30),
                      child: CircleAvatar(
                        radius: 25,
                        backgroundColor: brandMint,
                        backgroundImage:
                            avatarUrl != null && avatarUrl!.isNotEmpty
                            ? NetworkImage(Api.absolute(avatarUrl!))
                            : null,
                        child: avatarUrl == null || avatarUrl!.isEmpty
                            ? Icon(Icons.person_rounded, color: purple)
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Search your saved MTAA contacts',
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(26),
                      child: Text(error!, textAlign: TextAlign.center),
                    ),
                  )
                : contacts.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 104,
                            height: 104,
                            decoration: BoxDecoration(
                              color: brandMint,
                              borderRadius: BorderRadius.circular(32),
                            ),
                            child: Icon(
                              Icons.people_alt_rounded,
                              color: purple,
                              size: 48,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'Your conversations start here',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 9),
                          Text(
                            'Find people already saved in your phone who are using MTAA. Your contacts stay in control.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: mutedInk, height: 1.5),
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: loadContacts,
                            icon: const Icon(Icons.person_search_rounded),
                            label: const Text('Find my contacts'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final x = filtered[i];
                      return TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: Duration(
                          milliseconds: 260 + (i.clamp(0, 8) * 35),
                        ),
                        curve: Curves.easeOutCubic,
                        builder: (context, value, child) => Opacity(
                          opacity: value,
                          child: Transform.translate(
                            offset: Offset(0, 12 * (1 - value)),
                            child: child,
                          ),
                        ),
                        child: Material(
                          color: panel,
                          borderRadius: BorderRadius.circular(19),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(19),
                            onTap: () => Navigator.push(
                              c,
                              MaterialPageRoute(
                                builder: (_) => ChatPage(contact: x),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 25,
                                    backgroundColor: brandMint,
                                    backgroundImage:
                                        x.avatarUrl != null &&
                                            x.avatarUrl!.isNotEmpty
                                        ? NetworkImage(
                                            Api.absolute(x.avatarUrl!),
                                          )
                                        : null,
                                    child:
                                        x.avatarUrl == null ||
                                            x.avatarUrl!.isEmpty
                                        ? Text(
                                            x.name.isEmpty
                                                ? '?'
                                                : x.name[0].toUpperCase(),
                                            style: TextStyle(
                                              color: purple,
                                              fontWeight: FontWeight.w900,
                                              fontSize: 18,
                                            ),
                                          )
                                        : null,
                                  ),
                                  const SizedBox(width: 13),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          x.name,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: ink,
                                            fontSize: 14,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          x.phone,
                                          style: TextStyle(
                                            color: mutedInk,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    color: Color(0xFF9AAEAD),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 66,
        title: Text(
          titles[tab],
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w800,
            color: ink,
            letterSpacing: -.4,
          ),
        ),
        actions: [
          if (tab == 0 || tab == 2)
            IconButton(
              tooltip: 'Search',
              onPressed: () {
                if (tab == 0) loadContacts();
              },
              icon: const Icon(Icons.search_rounded),
            ),
          if (tab == 0)
            IconButton(
              tooltip: 'Find contacts',
              onPressed: loadContacts,
              icon: const Icon(Icons.person_add_alt_1_rounded),
            ),
          if (tab == 2)
            IconButton(
              tooltip: 'More updates',
              onPressed: () => showModalBottomSheet(
                context: c,
                backgroundColor: panel,
                builder: (_) => const SafeArea(
                  child: ListTile(
                    title: Text('Status privacy'),
                    subtitle: Text('Choose who can see your updates.'),
                  ),
                ),
              ),
              icon: const Icon(Icons.more_vert_rounded),
            ),
          if (tab == 3)
            IconButton(
              tooltip: 'Search settings',
              onPressed: () {},
              icon: const Icon(Icons.search_rounded),
            ),
          const SizedBox(width: 5),
        ],
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, .025),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: KeyedSubtree(key: ValueKey(tab), child: page),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) {
          setState(() => tab = i);
          if (i == 3 && contacts.isEmpty) loadContacts();
        },
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline_rounded),
            selectedIcon: Icon(Icons.chat_bubble_rounded),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Icon(Icons.call_outlined),
            selectedIcon: Icon(Icons.call_rounded),
            label: 'Calls',
          ),
          NavigationDestination(
            icon: Icon(Icons.circle_outlined),
            selectedIcon: Icon(Icons.circle, color: purple),
            label: 'Updates',
          ),
          NavigationDestination(
            icon: Icon(Icons.storefront_outlined),
            selectedIcon: Icon(Icons.storefront_rounded),
            label: 'Tools',
          ),
        ],
      ),
      floatingActionButton: tab == 2
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.small(
                  heroTag: 'mtaa-status-text',
                  onPressed: () => storiesPageKey.currentState?.addSocialLink(),
                  backgroundColor: panelSoft,
                  foregroundColor: ink,
                  child: const Icon(Icons.edit_rounded),
                ),
                const SizedBox(height: 12),
                FloatingActionButton(
                  heroTag: 'mtaa-status-camera',
                  onPressed: () =>
                      storiesPageKey.currentState?.addMediaStatus(),
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF062B1B),
                  child: const Icon(Icons.add_a_photo_rounded),
                ),
              ],
            )
          : tab == 0 && contacts.isNotEmpty
          ? FloatingActionButton(
              onPressed: loadContacts,
              backgroundColor: purple,
              foregroundColor: const Color(0xFF062B1B),
              elevation: 3,
              child: const Icon(Icons.sync_rounded),
            )
          : null,
    );
  }
}

class AudioMessageTile extends StatefulWidget {
  final String url, label;
  const AudioMessageTile({super.key, required this.url, required this.label});
  @override
  State<AudioMessageTile> createState() => _AudioMessageTileState();
}

class _AudioMessageTileState extends State<AudioMessageTile> {
  final AudioPlayer player = AudioPlayer();
  bool playing = false;
  StreamSubscription<PlayerState>? subscription;
  @override
  void initState() {
    super.initState();
    subscription = player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => playing = s == PlayerState.playing);
    });
  }

  String stamp(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> toggle() async {
    if (playing) {
      await player.pause();
    } else {
      await player.play(UrlSource(widget.url));
    }
  }

  @override
  void dispose() {
    subscription?.cancel();
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 238,
    child: Row(
      children: [
        IconButton.filled(
          onPressed: toggle,
          style: IconButton.styleFrom(
            backgroundColor: purple,
            foregroundColor: Colors.white,
          ),
          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
              StreamBuilder<Duration>(
                stream: player.onDurationChanged,
                builder: (context, durationSnapshot) {
                  final duration = durationSnapshot.data ?? Duration.zero;
                  return StreamBuilder<Duration>(
                    stream: player.onPositionChanged,
                    builder: (context, positionSnapshot) {
                      final position = positionSnapshot.data ?? Duration.zero;
                      final max = duration.inMilliseconds.toDouble();
                      final value = max <= 0
                          ? 0.0
                          : position.inMilliseconds
                                .clamp(0, duration.inMilliseconds)
                                .toDouble();
                      return Column(
                        children: [
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 10,
                              ),
                            ),
                            child: Slider(
                              min: 0,
                              max: max <= 0 ? 1 : max,
                              value: max <= 0 ? 0 : value,
                              onChanged: max <= 0
                                  ? null
                                  : (v) => player.seek(
                                      Duration(milliseconds: v.round()),
                                    ),
                              activeColor: purple,
                              inactiveColor: const Color(0xFFD8E7E3),
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                stamp(position),
                                style: TextStyle(fontSize: 10, color: mutedInk),
                              ),
                              Text(
                                stamp(duration),
                                style: TextStyle(fontSize: 10, color: mutedInk),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class CallPage extends StatefulWidget {
  final int peerId;
  final String peerName, mediaType;
  final bool incoming;
  final String? callId;
  const CallPage({
    super.key,
    required this.peerId,
    required this.peerName,
    required this.mediaType,
    this.incoming = false,
    this.callId,
  });
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  io.Socket? socket;
  RTCPeerConnection? peer;
  MediaStream? localStream;
  final localRenderer = RTCVideoRenderer();
  final remoteRenderer = RTCVideoRenderer();
  final List<dynamic> pendingSignals = [];
  final List<RTCIceCandidate> pendingCandidates = [];
  String? activeCallId;
  String status = 'ConnectingÃ¢â‚¬Â¦';
  bool micEnabled = true,
      cameraEnabled = true,
      speakerEnabled = true,
      starting = false,
      ended = false;
  bool get video => widget.mediaType == 'video';

  @override
  void initState() {
    super.initState();
    activeCallId = widget.callId;
    _connect();
  }

  Future<void> _connect() async {
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    socket = io.io(
      Api.baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': Api.token})
          .build(),
    );
    socket!.onConnect((_) {
      if (widget.incoming) {
        setState(() => status = 'Connecting callÃ¢â‚¬Â¦');
        _startPeer(false);
      } else {
        socket!.emit('call:invite', {
          'to': widget.peerId,
          'mediaType': widget.mediaType,
        });
        setState(() => status = 'CallingÃ¢â‚¬Â¦');
      }
    });
    socket!.on('call:ringing', (d) {
      if (mounted && d is Map)
        setState(() {
          activeCallId = d['callId'].toString();
          status = 'RingingÃ¢â‚¬Â¦';
        });
    });
    socket!.on('call:accepted', (d) {
      if (!widget.incoming &&
          d is Map &&
          d['callId'].toString() == activeCallId)
        _startPeer(true);
    });
    socket!.on('call:signal', (d) {
      if (d is Map && d['callId'].toString() == activeCallId)
        _handleSignal(d['signal']);
    });
    socket!.on('call:ended', (d) {
      if (d is Map && d['callId'].toString() == activeCallId) _remoteEnded();
    });
    socket!.on('call:error', (d) {
      if (mounted)
        setState(
          () => status = d is Map
              ? (d['message'] ?? 'Call failed').toString()
              : 'Call failed',
        );
    });
    socket!.connect();
  }

  Future<void> _startPeer(bool makeOffer) async {
    if (starting || peer != null || ended) return;
    starting = true;
    try {
      setState(
        () => status = 'Preparing ${video ? 'video' : 'voice'} callÃ¢â‚¬Â¦',
      );
      localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': video
            ? {'facingMode': 'user', 'width': 640, 'height': 480}
            : false,
      });
      final pc = await createPeerConnection({
        'iceServers': [
          {'urls': 'stun:stun.l.google.com:19302'},
        ],
        'sdpSemantics': 'unified-plan',
      });
      peer = pc;
      for (final track in localStream!.getTracks()) {
        await pc.addTrack(track, localStream!);
      }
      pc.onIceCandidate = (candidate) {
        if (candidate.candidate != null && activeCallId != null) {
          socket?.emit('call:signal', {
            'callId': activeCallId,
            'signal': {
              'candidate': candidate.candidate,
              'sdpMid': candidate.sdpMid,
              'sdpMLineIndex': candidate.sdpMLineIndex,
            },
          });
        }
      };
      pc.onTrack = (event) {
        if (event.streams.isNotEmpty && mounted) {
          setState(() {
            remoteRenderer.srcObject = event.streams.first;
            status = 'Connected';
          });
        }
      };
      pc.onConnectionState = (state) {
        if (mounted)
          setState(
            () => status =
                state == RTCPeerConnectionState.RTCPeerConnectionStateConnected
                ? 'Connected'
                : state.toString().split('.').last,
          );
      };
      if (mounted)
        setState(() {
          localRenderer.srcObject = localStream;
          status = 'Waiting for the other personÃ¢â‚¬Â¦';
        });
      if (makeOffer) {
        final offer = await pc.createOffer();
        await pc.setLocalDescription(offer);
        socket?.emit('call:signal', {
          'callId': activeCallId,
          'signal': {'type': offer.type, 'sdp': offer.sdp},
        });
      }
      final queued = List<dynamic>.from(pendingSignals);
      pendingSignals.clear();
      for (final signal in queued) {
        await _handleSignal(signal);
      }
    } catch (e) {
      if (mounted)
        setState(() => status = 'Call setup failed: ${e.toString()}');
    } finally {
      starting = false;
    }
  }

  Future<void> _handleSignal(dynamic signal) async {
    if (signal is! Map || ended) return;
    if (peer == null) {
      pendingSignals.add(signal);
      if (widget.incoming) await _startPeer(false);
      return;
    }
    try {
      if (signal['type'] == 'offer') {
        await peer!.setRemoteDescription(
          RTCSessionDescription(signal['sdp']?.toString(), 'offer'),
        );
        await _flushCandidates();
        final answer = await peer!.createAnswer();
        await peer!.setLocalDescription(answer);
        socket?.emit('call:signal', {
          'callId': activeCallId,
          'signal': {'type': answer.type, 'sdp': answer.sdp},
        });
      } else if (signal['type'] == 'answer') {
        await peer!.setRemoteDescription(
          RTCSessionDescription(signal['sdp']?.toString(), 'answer'),
        );
        await _flushCandidates();
      } else if (signal['candidate'] != null) {
        final candidate = RTCIceCandidate(
          signal['candidate'].toString(),
          signal['sdpMid']?.toString(),
          (signal['sdpMLineIndex'] as num?)?.toInt(),
        );
        final remote = await peer!.getRemoteDescription();
        if (remote == null) {
          pendingCandidates.add(candidate);
        } else {
          await peer!.addCandidate(candidate);
        }
      }
    } catch (e) {
      if (mounted)
        setState(() => status = 'Call connection issue: ${e.toString()}');
    }
  }

  Future<void> _flushCandidates() async {
    if (peer == null) return;
    final queued = List<RTCIceCandidate>.from(pendingCandidates);
    pendingCandidates.clear();
    for (final candidate in queued) {
      await peer!.addCandidate(candidate);
    }
  }

  Future<void> toggleMic() async {
    final next = !micEnabled;
    for (final track in localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = next;
    }
    if (mounted) setState(() => micEnabled = next);
  }

  Future<void> toggleCamera() async {
    final next = !cameraEnabled;
    for (final track in localStream?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = next;
    }
    if (mounted) setState(() => cameraEnabled = next);
  }

  Future<void> toggleSpeaker() async {
    final next = !speakerEnabled;
    await Helper.setSpeakerphoneOn(next);
    if (mounted) setState(() => speakerEnabled = next);
  }

  Future<void> _cleanup() async {
    ended = true;
    try {
      for (final t in localStream?.getTracks() ?? <MediaStreamTrack>[]) {
        await t.stop();
      }
      await localStream?.dispose();
      await peer?.close();
      await peer?.dispose();
    } catch (_) {}
    localRenderer.srcObject = null;
    remoteRenderer.srcObject = null;
    await localRenderer.dispose();
    await remoteRenderer.dispose();
    socket?.dispose();
  }

  Future<void> _remoteEnded() async {
    if (ended) return;
    if (mounted) setState(() => status = 'Call ended');
    await _cleanup();
    if (mounted && Navigator.canPop(context)) Navigator.pop(context);
  }

  Future<void> hangUp() async {
    if (!ended && activeCallId != null)
      socket?.emit('call:end', {'callId': activeCallId});
    await _cleanup();
    if (mounted && Navigator.canPop(context)) Navigator.pop(context);
  }

  @override
  void dispose() {
    if (!ended && activeCallId != null)
      socket?.emit('call:end', {'callId': activeCallId});
    _cleanup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.peerName),
          Text(status, style: TextStyle(fontSize: 12, color: Colors.white70)),
        ],
      ),
    ),
    body: Stack(
      children: [
        if (video)
          Positioned.fill(
            child: RTCVideoView(
              remoteRenderer,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            ),
          )
        else
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 54,
                  backgroundColor: purple,
                  child: Text(
                    widget.peerName.isEmpty
                        ? '?'
                        : widget.peerName[0].toUpperCase(),
                    style: TextStyle(fontSize: 42, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  widget.peerName,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(status, style: TextStyle(color: Colors.white70)),
              ],
            ),
          ),
        if (video)
          Positioned(
            right: 16,
            top: 16,
            width: 112,
            height: 160,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: RTCVideoView(
                localRenderer,
                mirror: true,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
            ),
          ),
        Positioned(
          bottom: 28,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              FloatingActionButton.small(
                heroTag: 'mic',
                backgroundColor: micEnabled ? Colors.white24 : Colors.red,
                onPressed: toggleMic,
                child: Icon(
                  micEnabled ? Icons.mic : Icons.mic_off,
                  color: Colors.white,
                ),
              ),
              if (video)
                FloatingActionButton.small(
                  heroTag: 'camera',
                  backgroundColor: cameraEnabled ? Colors.white24 : Colors.red,
                  onPressed: toggleCamera,
                  child: Icon(
                    cameraEnabled ? Icons.videocam : Icons.videocam_off,
                    color: Colors.white,
                  ),
                ),
              FloatingActionButton.small(
                heroTag: 'speaker',
                backgroundColor: Colors.white24,
                onPressed: toggleSpeaker,
                child: Icon(
                  speakerEnabled ? Icons.volume_up : Icons.hearing,
                  color: Colors.white,
                ),
              ),
              FloatingActionButton(
                heroTag: 'hangup',
                backgroundColor: Colors.red,
                onPressed: hangUp,
                child: const Icon(Icons.call_end, color: Colors.white),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class CallsPage extends StatefulWidget {
  const CallsPage({super.key});
  @override
  State<CallsPage> createState() => _CallsPageState();
}

class _CallsPageState extends State<CallsPage> {
  List<dynamic> calls = [];
  bool loading = true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await Api.get('/api/calls');
      if (mounted) setState(() => calls = r['calls'] as List);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => loading
      ? const Center(child: CircularProgressIndicator())
      : calls.isEmpty
      ? const Center(
          child: Text('Your voice and video call history will appear here.'),
        )
      : RefreshIndicator(
          onRefresh: load,
          child: ListView.builder(
            itemCount: calls.length,
            itemBuilder: (context, i) {
              final c = Map<String, dynamic>.from(calls[i] as Map);
              final video = c['media_type'] == 'video';
              final missed = c['status'] == 'missed';
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: brandMint,
                  child: Icon(
                    video ? Icons.videocam_outlined : Icons.call_outlined,
                    color: missed ? Colors.red : purple,
                  ),
                ),
                title: Text(c['contact_name']?.toString() ?? 'MTAA contact'),
                subtitle: Text('${c['status']} • ${c['started_at']}'),
                trailing: Icon(
                  missed ? Icons.call_missed_outgoing : Icons.call_made,
                  color: missed ? Colors.red : Colors.green,
                ),
              );
            },
          ),
        );
}

class StoriesPage extends StatefulWidget {
  const StoriesPage({super.key});
  @override
  State<StoriesPage> createState() => _StoriesPageState();
}

class _StoriesPageState extends State<StoriesPage> {
  List<dynamic> stories = [];
  bool loading = true, posting = false;
  String feed = 'following';
  io.Socket? socket;
  @override
  void initState() {
    super.initState();
    load();
    socket = io.io(
      Api.baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': Api.token})
          .build(),
    );
    socket!.on('story:new', (_) => load());
    socket!.connect();
  }

  @override
  void dispose() {
    socket?.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = await Api.get('/api/stories?feed=$feed&limit=30');
      if (mounted) setState(() => stories = r['stories'] as List);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<Map<String, dynamic>?> chooseAudience() async {
    List<dynamic> contacts = [];
    String? contactsError;
    try {
      final raw = await native.invokeListMethod<dynamic>('getContacts') ?? [];
      final phones = <String>{};
      for (final item in raw) {
        final entry = Map<String, String>.from(item as Map);
        final phone = normalizePhone(entry['phone'] ?? '');
        if (phone.isNotEmpty) phones.add(phone);
      }
      if (phones.isNotEmpty) {
        await Api.post('/api/contacts/match', {'phones': phones.toList()});
      }
      final result = await Api.get('/api/story-audience');
      contacts = result['contacts'] as List? ?? [];
      if (contacts.isEmpty) contactsError = 'No MTAA users were found in your saved phone contacts. Sync contacts or save an MTAA user first.';
    } catch (e) {
      contactsError = e.toString().replaceFirst('Exception: ', '');
    }
    String privacy = 'contacts';
    final selected = <int>{};
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          backgroundColor: panel,
          title: Text('Who can see this status?', style: TextStyle(color: ink)),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RadioListTile<String>(
                    value: 'contacts',
                    groupValue: privacy,
                    onChanged: (v) => refresh(() => privacy = v!),
                    title: Text('My contacts', style: TextStyle(color: ink)),
                    subtitle: Text(
                      'People saved in your MTAA contacts',
                      style: TextStyle(color: mutedInk),
                    ),
                  ),
                  RadioListTile<String>(
                    value: 'public',
                    groupValue: privacy,
                    onChanged: (v) => refresh(() => privacy = v!),
                    title: Text('Public', style: TextStyle(color: ink)),
                    subtitle: Text(
                      'Anyone on MTAA can discover it',
                      style: TextStyle(color: mutedInk),
                    ),
                  ),
                  RadioListTile<String>(
                    value: 'selected',
                    groupValue: privacy,
                    onChanged: (v) => refresh(() => privacy = v!),
                    title: Text(
                      'Only share with…',
                      style: TextStyle(color: ink),
                    ),
                  ),
                  RadioListTile<String>(
                    value: 'contacts_except',
                    groupValue: privacy,
                    onChanged: (v) => refresh(() => privacy = v!),
                    title: Text(
                      'My contacts except…',
                      style: TextStyle(color: ink),
                    ),
                  ),
                  if (privacy == 'selected' ||
                      privacy == 'contacts_except') ...[
                    Divider(color: mutedInk),
                    if (contacts.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          contactsError ?? 'No matched contacts found. Sync your phone contacts first.',
                          style: TextStyle(color: mutedInk),
                        ),
                      ),
                    for (final person in contacts)
                      CheckboxListTile(
                        dense: true,
                        value: selected.contains((person['id'] as num).toInt()),
                        onChanged: (v) => refresh(() {
                          final id = (person['id'] as num).toInt();
                          if (v == true)
                            selected.add(id);
                          else
                            selected.remove(id);
                        }),
                        title: Text(
                          person['full_name'].toString(),
                          style: TextStyle(color: ink),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if ((privacy == 'selected' || privacy == 'contacts_except') &&
                    selected.isEmpty) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('Select at least one contact.'),
                    ),
                  );
                  return;
                }
                Navigator.pop(ctx, {
                  'privacy': privacy,
                  'audienceIds': selected.toList(),
                });
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> addMediaStatus() async {
    final selection = await MtaaStatusMediaPicker.show(context);
    if (selection == null || !mounted) return;
    final audience = await chooseAudience();
    if (audience == null || !mounted) return;
    if (selection.text != null) {
      setState(() => posting = true);
      try {
        await Api.post('/api/stories', {
          'mediaUrl': '',
          'mediaType': 'text',
          'caption': selection.text!,
          ...audience,
        });
        await load();
      } catch (e) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceFirst('Exception: ', '')),
            ),
          );
      } finally {
        if (mounted) setState(() => posting = false);
      }
      return;
    }
    final picked = selection.file!;
    final caption = TextEditingController();
    final isVideo =
        picked.path.toLowerCase().endsWith('.mp4') ||
        picked.path.toLowerCase().endsWith('.mov');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Preview your status'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: isVideo
                  ? Container(
                      height: 160,
                      color: panelSoft,
                      child: const Icon(Icons.play_circle_fill, size: 56),
                    )
                  : Image.file(
                      File(picked!.path),
                      height: 160,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: caption,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Write a caption (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Share status'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      caption.dispose();
      return;
    }
    setState(() => posting = true);
    try {
      final file = await Api.uploadFile(picked.path);
      final mime = file['mimeType'].toString();
      final type = mime.startsWith('video/') ? 'video' : 'image';
      await Api.post('/api/stories', {
        'mediaUrl': file['url'],
        'mediaType': type,
        'caption': caption.text.trim(),
        ...audience,
      });
      await load();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      caption.dispose();
      if (mounted) setState(() => posting = false);
    }
  }

  Future<void> addSocialLink() async {
    final link = TextEditingController();
    final caption = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Share a YouTube or TikTok video'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: link,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Video link',
                hintText: 'Paste YouTube or TikTok URL',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: caption,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Caption (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Share link'),
          ),
        ],
      ),
    );
    if (ok != true) {
      link.dispose();
      caption.dispose();
      return;
    }
    final u = Uri.tryParse(link.text.trim());
    final host = u?.host.toLowerCase() ?? '';
    final type =
        (host == 'youtube.com' ||
            host == 'www.youtube.com' ||
            host == 'youtu.be')
        ? 'youtube'
        : (host == 'tiktok.com' ||
              host == 'www.tiktok.com' ||
              host == 'vm.tiktok.com')
        ? 'tiktok'
        : '';
    if (type.isEmpty || u?.hasScheme != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Paste a valid YouTube or TikTok video link.'),
        ),
      );
      link.dispose();
      caption.dispose();
      return;
    }
    final audience = await chooseAudience();
    if (audience == null || !mounted) {
      link.dispose();
      caption.dispose();
      return;
    }
    setState(() => posting = true);
    try {
      await Api.post('/api/stories', {
        'mediaUrl': '',
        'mediaType': type,
        'externalUrl': u.toString(),
        'caption': caption.text.trim(),
        ...audience,
      });
      await load();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      link.dispose();
      caption.dispose();
      if (mounted) setState(() => posting = false);
    }
  }

  Future<void> openComments(dynamic story) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => StoryCommentsSheet(storyId: (story['id'] as num).toInt()),
    );
    await load();
  }

  Future<void> react(dynamic story) async {
    try {
      await Api.post('/api/stories/${story['id']}/like', {
        'reaction': 'Ã¢ÂÂ¤Ã¯Â¸Â',
      });
      await load();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    }
  }

  Future<void> toggleFollow(dynamic story) async {
    final id = story['user_id'];
    final following = story['followed'] == true || story['followed'] == 1;
    try {
      if (following) {
        await Api.request('DELETE', '/api/users/$id/follow');
      } else {
        await Api.post('/api/users/$id/follow', {});
      }
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              following ? 'Unfollowed account.' : 'Following account.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    }
  }

  Future<void> reshare(dynamic story) async {
    final audience = await chooseAudience();
    if (audience == null || !mounted) return;
    try {
      await Api.post('/api/stories/${story['id']}/reshare', audience);
      await load();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Status reshared with your audience.')),
        );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    }
  }

  void openReels(int index) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StoryReelsViewer(stories: stories, initialIndex: index),
      ),
    );
  }

  List<Map<String, dynamic>> get peopleWithStories {
    final grouped = <String, Map<String, dynamic>>{};
    for (var i = 0; i < stories.length; i++) {
      final story = Map<String, dynamic>.from(stories[i] as Map);
      final key = story['user_id'].toString();
      if (!grouped.containsKey(key)) {
        grouped[key] = {'story': story, 'index': i, 'items': <dynamic>[]};
      }
      (grouped[key]!['items'] as List).add(story);
    }
    return grouped.values.toList();
  }

  Widget _statusInitial(Map<String, dynamic> story, bool mine) {
    final name = (story['full_name'] ?? '').toString().trim();
    return Container(
      color: panelSoft,
      alignment: Alignment.center,
      child: Text(
        mine ? 'Y' : (name.isEmpty ? '?' : name[0].toUpperCase()),
        style: TextStyle(color: ink, fontSize: 21, fontWeight: FontWeight.w800),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Status',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                      Icon(
                        Icons.lock_outline_rounded,
                        color: mutedInk,
                        size: 19,
                      ),
                    ],
                  ),
                  Text(
                    'Your status disappears after 24 hours.',
                    style: TextStyle(color: mutedInk, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox.shrink(),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
        child: Container(
          decoration: BoxDecoration(
            color: panel,
            borderRadius: BorderRadius.circular(16),
          ),
          child: ListTile(
            leading: Stack(
              children: [
                CircleAvatar(
                  radius: 27,
                  backgroundColor: panelSoft,
                  child: Icon(
                    Icons.person_outline_rounded,
                    color: mutedInk,
                    size: 29,
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    decoration: BoxDecoration(
                      color: purple,
                      shape: BoxShape.circle,
                    ),
                    padding: const EdgeInsets.all(2),
                    child: const Icon(
                      Icons.add,
                      color: Color(0xFF062B1B),
                      size: 15,
                    ),
                  ),
                ),
              ],
            ),
            title: Text(
              'My status',
              style: TextStyle(color: ink, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              stories.any(
                    (s) => s['user_id'].toString() == Api.me!['id'].toString(),
                  )
                  ? 'Your latest update • expires after 24 hours'
                  : 'Tap to add a status update',
              style: TextStyle(color: mutedInk, fontSize: 12),
            ),
            onTap: posting ? null : addMediaStatus,
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: feed == 'following'
                    ? null
                    : () {
                        setState(() {
                          feed = 'following';
                          loading = true;
                        });
                        load();
                      },
                icon: const Icon(Icons.people_alt_outlined, size: 17),
                label: const Text('Following'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: feed == 'discover'
                    ? null
                    : () {
                        setState(() {
                          feed = 'discover';
                          loading = true;
                        });
                        load();
                      },
                icon: const Icon(Icons.explore_outlined, size: 17),
                label: const Text('Discover'),
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            feed == 'discover'
                ? 'Recommended public updates'
                : 'Recent updates',
            style: TextStyle(
              color: mutedInk,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      if (posting) const LinearProgressIndicator(),
      Expanded(
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : stories.isEmpty
            ? const Center(
                child: Text(
                  'No updates yet. Share a photo, video or social video link.',
                ),
              )
            : RefreshIndicator(
                onRefresh: load,
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: peopleWithStories.length,
                  itemBuilder: (context, i) {
                    final group = peopleWithStories[i];
                    final st = Map<String, dynamic>.from(group['story'] as Map);
                    final personStories = group['items'] as List;
                    final storyIndex = group['index'] as int;
                    final mine =
                        st['user_id'].toString() == Api.me!['id'].toString();
                    final type = st['media_type'].toString();
                    final avatarUrl = st['avatar_url']?.toString();
                    final viewed = st['viewed'] == true || st['viewed'] == 1;
                    final name = mine
                        ? 'Your status'
                        : st['full_name'].toString();
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(40),
                        onTap: () => openReels(storyIndex),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 8,
                            horizontal: 4,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 62,
                                height: 62,
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: viewed
                                        ? mutedInk.withValues(alpha: .55)
                                        : purple,
                                    width: 2.5,
                                  ),
                                ),
                                child: ClipOval(
                                  child:
                                      avatarUrl != null && avatarUrl.isNotEmpty
                                      ? Image.network(
                                          Api.absolute(avatarUrl),
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              _statusInitial(st, mine),
                                        )
                                      : _statusInitial(st, mine),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
      ),
    ],
  );
}

class StoryCommentsSheet extends StatefulWidget {
  final int storyId;
  const StoryCommentsSheet({super.key, required this.storyId});
  @override
  State<StoryCommentsSheet> createState() => _StoryCommentsSheetState();
}

class _StoryCommentsSheetState extends State<StoryCommentsSheet> {
  final controller = TextEditingController();
  List<dynamic> comments = [];
  bool loading = true, sending = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = await Api.get('/api/stories/${widget.storyId}/comments');
      if (mounted)
        setState(() {
          comments = r['comments'] as List;
          loading = false;
        });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> send() async {
    final body = controller.text.trim();
    if (body.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      await Api.post('/api/stories/${widget.storyId}/comments', {'body': body});
      controller.clear();
      await load();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .72,
        child: Column(
          children: [
            const SizedBox(height: 14),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: mutedInk,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Public comments',
                style: TextStyle(
                  color: ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : comments.isEmpty
                  ? Center(
                      child: Text(
                        "Be the first to comment.",
                        style: TextStyle(color: mutedInk),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: comments.length,
                      itemBuilder: (context, i) {
                        final c = Map<String, dynamic>.from(comments[i] as Map);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: brandMint,
                            child: Text(
                              c['full_name'].toString().isEmpty
                                  ? '?'
                                  : c['full_name'].toString()[0].toUpperCase(),
                              style: TextStyle(color: purple),
                            ),
                          ),
                          title: Text(
                            c['full_name'].toString(),
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            c['body'].toString(),
                            style: TextStyle(color: ink),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                        hintText: 'Write a public comment',
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: sending ? null : send,
                    icon: sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class GroupsPage extends StatefulWidget {
  final List<MtaaContact> contacts;
  final Future<void> Function() onRefreshContacts;
  const GroupsPage({
    super.key,
    required this.contacts,
    required this.onRefreshContacts,
  });
  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends State<GroupsPage> {
  List<dynamic> groups = [];
  bool loading = true, creating = false;
  String? error;
  io.Socket? socket;
  @override
  void initState() {
    super.initState();
    load();
    socket = io.io(
      Api.baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': Api.token})
          .build(),
    );
    socket!.on('groups:changed', (_) => load());
    socket!.connect();
  }

  @override
  void dispose() {
    socket?.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = await Api.get('/api/groups');
      if (mounted)
        setState(() {
          groups = r['groups'] as List;
          error = null;
        });
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> createGroup() async {
    if (widget.contacts.isEmpty) await widget.onRefreshContacts();
    if (!mounted) return;
    final name = TextEditingController();
    final selected = <int>{};
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Create a group'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  onChanged: (_) => refresh(() {}),
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Group name',
                    hintText: 'e.g. Campus friends',
                  ),
                ),
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Add saved MTAA contacts'),
                ),
                const SizedBox(height: 4),
                Flexible(
                  child: widget.contacts.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'No matched saved contacts found. Refresh your contacts first.',
                          ),
                        )
                      : ListView(
                          shrinkWrap: true,
                          children: widget.contacts
                              .map(
                                (c) => CheckboxListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  value: selected.contains(c.id),
                                  title: Text(c.name),
                                  subtitle: Text(c.phone),
                                  onChanged: (v) => refresh(() {
                                    if (v == true) {
                                      selected.add(c.id);
                                    } else {
                                      selected.remove(c.id);
                                    }
                                  }),
                                ),
                              )
                              .toList(),
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selected.isEmpty || name.text.trim().length < 2
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || selected.isEmpty || name.text.trim().length < 2) {
      name.dispose();
      return;
    }
    setState(() => creating = true);
    try {
      await Api.post('/api/groups', {
        'name': name.text.trim(),
        'memberIds': selected.toList(),
      });
      await load();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      name.dispose();
      if (mounted) setState(() => creating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : error != null
        ? Center(child: Text(error!, textAlign: TextAlign.center))
        : groups.isEmpty
        ? const Center(
            child: Text(
              'Create a group and chat with several saved MTAA contacts together.',
            ),
          )
        : RefreshIndicator(
            onRefresh: load,
            child: ListView.builder(
              itemCount: groups.length,
              itemBuilder: (context, index) {
                final g = Map<String, dynamic>.from(groups[index] as Map);
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: brandMint,
                    child: Icon(Icons.groups, color: purple),
                  ),
                  title: Text(
                    g['name'].toString(),
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    (g['last_message'] ?? 'No messages yet').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(
                    '${g['member_count']} members',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => GroupChatPage(group: g)),
                  ),
                );
              },
            ),
          ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: creating ? null : createGroup,
      backgroundColor: purple,
      icon: creating
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Icons.group_add, color: Colors.white),
      label: const Text('New group', style: TextStyle(color: Colors.white)),
    ),
  );
}

class GroupChatPage extends StatefulWidget {
  final Map<String, dynamic> group;
  const GroupChatPage({super.key, required this.group});
  @override
  State<GroupChatPage> createState() => _GroupChatPageState();
}

class _GroupChatPageState extends State<GroupChatPage> {
  final input = TextEditingController();
  final scroll = ScrollController();
  List<dynamic> messages = [];
  io.Socket? socket;
  bool loading = true, sending = false;
  @override
  void initState() {
    super.initState();
    load();
    socket = io.io(
      Api.baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': Api.token})
          .build(),
    );
    socket!.on(
      'connect',
      (_) => socket!.emit('groups:join', {'id': widget.group['id']}),
    );
    socket!.on('group:message', (data) {
      if (!mounted ||
          data is! Map ||
          data['group_id'].toString() != widget.group['id'].toString())
        return;
      if (!messages.any(
        (x) => (x as Map)['id'].toString() == data['id'].toString(),
      ))
        setState(() => messages.add(Map<String, dynamic>.from(data)));
    });
    socket!.connect();
  }

  Future<void> load() async {
    try {
      final r = await Api.get('/api/groups/${widget.group['id']}/messages');
      if (mounted)
        setState(() => messages = (r['messages'] as List).reversed.toList());
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> send() async {
    final body = input.text.trim();
    if (body.isEmpty || sending) return;
    setState(() => sending = true);
    try {
      final r = await Api.post('/api/groups/${widget.group['id']}/messages', {
        'body': body,
      });
      final m = Map<String, dynamic>.from(r['message']);
      if (mounted) {
        if (!messages.any(
          (x) => (x as Map)['id'].toString() == m['id'].toString(),
        ))
          setState(() => messages.add(m));
        input.clear();
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  void dispose() {
    socket?.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.group['name'].toString()),
          Text(
            '${widget.group['member_count']} members',
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    ),
    backgroundColor: const Color(0xFFF2F8F6),
    body: Column(
      children: [
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  controller: scroll,
                  padding: const EdgeInsets.all(14),
                  itemCount: messages.length,
                  itemBuilder: (context, i) {
                    final m = Map<String, dynamic>.from(messages[i] as Map);
                    final mine =
                        (m['sender_id'] as num).toInt() ==
                        (Api.me!['id'] as num).toInt();
                    return Align(
                      alignment: mine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 9),
                        padding: const EdgeInsets.all(12),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * .8,
                        ),
                        decoration: BoxDecoration(
                          color: mine ? const Color(0xFFDDF2ED) : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!mine)
                              Text(
                                m['full_name'].toString(),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: purple,
                                ),
                              ),
                            Text(
                              m['body'].toString(),
                              style: TextStyle(color: ink),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(9, 9, 9, 9),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFE7EFEC))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: input,
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      hintText: 'Message the group',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: sending ? null : send,
                  style: IconButton.styleFrom(backgroundColor: purple),
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class ApiSettingsPage extends StatefulWidget {
  const ApiSettingsPage({super.key});
  @override
  State<ApiSettingsPage> createState() => _ApiSettingsPageState();
}

class _ApiSettingsPageState extends State<ApiSettingsPage> {
  late final TextEditingController url;
  bool saving = false;
  String? status;
  @override
  void initState() {
    super.initState();
    url = TextEditingController(text: Api.baseUrl);
  }

  @override
  void dispose() {
    url.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() => saving = true);
    try {
      await Api.setBaseUrl(url.text);
      if (mounted)
        setState(
          () => status = 'Server address saved. Reopen the app or sign in again if you changed servers.',
        );
    } catch (e) {
      if (mounted)
        setState(() => status = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('Server connection')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Connect to MTAA backend',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: ink,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Paste the HTTPS ngrok forwarding address supplied by the person hosting MTAA. Do not add /api at the end.',
          style: TextStyle(color: Colors.grey),
        ),
        const SizedBox(height: 22),
        TextField(
          controller: url,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.link),
            hintText: 'https://your-address.ngrok-free.app',
            labelText: 'Backend URL',
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: saving ? null : save,
            style: FilledButton.styleFrom(backgroundColor: purple),
            child: saving
                ? const CircularProgressIndicator(color: Colors.white)
                : const Text('Save server address'),
          ),
        ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              status!,
              style: TextStyle(
                color: status!.startsWith('Server address saved')
                    ? Colors.green
                    : Colors.red,
              ),
            ),
          ),
        const SizedBox(height: 22),
        const Text(
          'Current server',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        SelectableText(Api.baseUrl, style: TextStyle(color: ink)),
      ],
    ),
  );
}

class NotificationSettingsPage extends StatelessWidget {
  const NotificationSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: canvas,
    appBar: AppBar(
      backgroundColor: canvas,
      foregroundColor: ink,
      elevation: 0,
      title: const Text('Notifications'),
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: const [SoundPreferences()],
    ),
  );
}

class SoundPreferences extends StatefulWidget {
  const SoundPreferences({super.key});
  @override
  State<SoundPreferences> createState() => _SoundPreferencesState();
}

class _SoundPreferencesState extends State<SoundPreferences> {
  final Map<String, String> tones = {};
  final Map<String, bool> switches = {};
  static const toneTypes = [
    'message',
    'group',
    'call',
    'status',
    'notification',
  ];
  static const switchTypes = [
    'conversation_tones',
    'reminders',
    'high_priority',
    'reaction_notifications',
    'group_high_priority',
    'group_reactions',
    'status_high_priority',
    'status_reactions',
  ];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      for (final k in toneTypes) {
        tones[k] = p.getString('mtaa_${k}_tone') ?? 'default';
      }
      for (final k in switchTypes) {
        switches[k] = p.getBool('mtaa_${k}') ?? true;
      }
    });
  }

  Future<void> saveTone(String key, String value) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('mtaa_${key}_tone', value);
    if (mounted) setState(() => tones[key] = value);
  }

  Future<void> saveSwitch(String key, bool value) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('mtaa_${key}', value);
    if (mounted) setState(() => switches[key] = value);
  }

  Widget section(String title) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(
      title.toUpperCase(),
      style: TextStyle(
        color: mutedInk,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
    ),
  );

  Widget toggle(String key, String title, String subtitle) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    activeColor: purple,
    title: Text(title, style: TextStyle(color: ink, fontSize: 15)),
    subtitle: Text(subtitle, style: TextStyle(color: mutedInk, fontSize: 12)),
    value: switches[key] ?? true,
    onChanged: (v) => saveSwitch(key, v),
  );

  Widget soundRow(String key, String label, {bool call = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label, style: TextStyle(color: ink)),
          subtitle: Text(
            tones[key] == 'off'
                ? 'Silent'
                : (tones[key] ?? 'default') == 'default'
                ? 'Default'
                : tones[key] == 'classic'
                ? 'Classic themes'
                : 'Nature',
            style: TextStyle(color: mutedInk),
          ),
          trailing: Icon(Icons.chevron_right, color: mutedInk),
          onTap: () async {
            final selected = await showModalBottomSheet<String>(
              context: context,
              backgroundColor: panel,
              builder: (ctx) => SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      title: Text(
                        'Notification tone',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    for (final item in const [
                      ('default', 'Default'),
                      ('classic', 'Classic themes'),
                      ('nature', 'Nature'),
                      ('off', 'Silent'),
                    ])
                      RadioListTile<String>(
                        value: item.$1,
                        groupValue: tones[key] ?? 'default',
                        activeColor: purple,
                        title: Text(item.$2, style: TextStyle(color: ink)),
                        onChanged: (v) => Navigator.pop(ctx, v),
                      ),
                  ],
                ),
              ),
            );
            if (selected != null) await saveTone(key, selected);
          },
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      section('General'),
      toggle(
        'conversation_tones',
        'Conversation tones',
        'Play sounds for incoming and outgoing messages.',
      ),
      toggle(
        'reminders',
        'Reminders',
        'Remind me about messages, calls and status updates I have not seen.',
      ),
      section('Messages'),
      soundRow('message', 'Notification tone'),
      toggle(
        'high_priority',
        'Use high priority notifications',
        'Show message previews at the top of the screen.',
      ),
      toggle(
        'reaction_notifications',
        'Reaction notifications',
        'Notify me when someone reacts to my messages.',
      ),
      section('Groups'),
      soundRow('group', 'Notification tone'),
      toggle(
        'group_high_priority',
        'Use high priority notifications',
        'Show group message previews at the top of the screen.',
      ),
      toggle(
        'group_reactions',
        'Reaction notifications',
        'Notify me about reactions in groups.',
      ),
      section('Calls'),
      soundRow('call', 'Ringtone', call: true),
      section('Status'),
      soundRow('status', 'Notification tone'),
      toggle(
        'status_high_priority',
        'Use high priority notifications',
        'Show status notifications at the top of the screen.',
      ),
      toggle(
        'status_reactions',
        'Reactions',
        'Notify me when someone likes my status.',
      ),
    ],
  );
}

class ChatPage extends StatefulWidget {
  final MtaaContact contact;
  const ChatPage({super.key, required this.contact});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final input = TextEditingController();
  final AudioRecorder recorder = AudioRecorder();
  bool recordingVoice = false;
  List<dynamic> messages = [];
  bool loading = true, sending = false, peerTyping = false;
  String? error;
  io.Socket? socket;
  @override
  void initState() {
    super.initState();
    refresh();
    connectLive();
  }

  void connectLive() {
    socket = io.io(
      Api.baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': Api.token})
          .build(),
    );
    socket!.onConnect((_) {});
    socket!.onConnectError((e) {
      if (mounted)
        setState(
          () => error =
              'Live connection unavailable. Messages can still be sent.',
        );
    });
    socket!.on('message:new', (data) {
      if (!mounted || data is! Map) return;
      final m = Map<String, dynamic>.from(data);
      final meId = (Api.me!['id'] as num).toInt();
      final from = (m['sender_id'] as num).toInt();
      final to = (m['recipient_id'] as num).toInt();
      if ((from == widget.contact.id && to == meId) ||
          (from == meId && to == widget.contact.id)) {
        if (!messages.any((x) => (x as Map)['id'] == m['id']))
          setState(() => messages.add(m));
      }
    });
    socket!.on('typing', (data) {
      if (!mounted || data is! Map) return;
      if (data['from'].toString() == widget.contact.id.toString())
        setState(() => peerTyping = data['active'] == true);
    });
    socket!.on('message:updated', (data) {
      if (!mounted || data is! Map) return;
      final m = Map<String, dynamic>.from(data);
      setState(() {
        final i = messages.indexWhere(
          (x) => (x as Map)['id'].toString() == m['id'].toString(),
        );
        if (i >= 0)
          messages[i] = {
            ...Map<String, dynamic>.from(messages[i] as Map),
            ...m,
          };
      });
    });
    socket!.on('message:read', (data) {
      if (!mounted || data is! Map || data['ids'] is! List) return;
      final ids = (data['ids'] as List).map((x) => x.toString()).toSet();
      setState(() {
        for (var i = 0; i < messages.length; i++) {
          final m = Map<String, dynamic>.from(messages[i] as Map);
          if (ids.contains(m['id'].toString())) {
            m['read_at'] = DateTime.now().toIso8601String();
            messages[i] = m;
          }
        }
      });
    });
    socket!.on('message:deleted', (data) {
      if (!mounted || data is! Map) return;
      final id = data['id'].toString();
      setState(() {
        final i = messages.indexWhere((x) => (x as Map)['id'].toString() == id);
        if (i >= 0)
          messages[i] = {
            ...Map<String, dynamic>.from(messages[i] as Map),
            'body': '',
            'deleted_at':
                data['deleted_at'] ?? DateTime.now().toIso8601String(),
          };
      });
    });
    socket!.connect();
  }

  @override
  void dispose() {
    socket?.dispose();
    recorder.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> toggleVoiceRecording() async {
    try {
      if (!recordingVoice) {
        if (!await recorder.hasPermission())
          throw Exception(
            'Microphone permission is required to record a voice message.',
          );
        final dir = await getTemporaryDirectory();
        final path =
            '${dir.path}/mtaa_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await recorder.start(
          const RecordConfig(
            encoder: AudioEncoder.aacLc,
            bitRate: 64000,
            sampleRate: 44100,
          ),
          path: path,
        );
        if (mounted) setState(() => recordingVoice = true);
      } else {
        final path = await recorder.stop();
        if (mounted) setState(() => recordingVoice = false);
        if (path == null) return;
        setState(() => sending = true);
        final uploaded = await Api.uploadFile(path);
        final result = await Api.post('/api/messages', {
          'recipientId': widget.contact.id,
          'body': '',
          'mediaUrl': uploaded['url'],
          'mediaType': uploaded['mimeType'],
          'fileName': 'Voice message.m4a',
        });
        if (mounted) setState(() => messages.add(result['message']));
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      if (recordingVoice) {
        await recorder.cancel();
        if (mounted) setState(() => recordingVoice = false);
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> refresh() async {
    try {
      final r = await Api.get('/api/messages/${widget.contact.id}');
      if (mounted) setState(() => messages = r['messages'] as List);
      await Api.post('/api/messages/${widget.contact.id}/read', {});
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> send() async {
    final body = input.text.trim();
    if (body.isEmpty || sending) return;
    setState(() => sending = true);
    socket?.emit('typing:stop', {'to': widget.contact.id});
    try {
      final r = await Api.post('/api/messages', {
        'recipientId': widget.contact.id,
        'body': body,
      });
      if (mounted) {
        final m = r['message'];
        if (!messages.any((x) => (x as Map)['id'] == m['id']))
          setState(() => messages.add(m));
        input.clear();
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<bool> requestGalleryAccess() async {
    if (!Platform.isAndroid && !Platform.isIOS) return true;
    final permissions = await [Permission.photos, Permission.videos].request();
    final photo = permissions[Permission.photos];
    final video = permissions[Permission.videos];
    final allowed =
        (photo?.isGranted ?? false) ||
        (photo?.isLimited ?? false) ||
        (video?.isGranted ?? false) ||
        (video?.isLimited ?? false);
    if (allowed) return true;
    if (!mounted) return false;
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.photo_library_outlined, color: purple, size: 34),
        title: const Text('Allow photo and video access'),
        content: const Text(
          'MTAA needs permission to access the photos and videos you choose to share. You can allow access to selected items or your full gallery in system settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
    if (openSettings == true) await openAppSettings();
    return false;
  }

  Future<void> chooseAttachment() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose photo or video'),
              onTap: () => Navigator.pop(ctx, 'media'),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file),
              title: const Text('Document or other file'),
              onTap: () => Navigator.pop(ctx, 'file'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    try {
      String? path;
      String fileName = '';
      if (action == 'camera') {
        if (!(await Permission.camera.request()).isGranted) return;
        final f = await ImagePicker().pickImage(
          source: ImageSource.camera,
          imageQuality: 85,
        );
        if (f == null) return;
        path = f.path;
        fileName = f.name;
      } else if (action == 'media') {
        final accessGranted = await requestGalleryAccess();
        if (!accessGranted || !mounted) return;
        final f = await ImagePicker().pickMedia();
        if (f == null) return;
        path = f.path;
        fileName = f.name;
      } else {
        final result = await FilePicker.pickFile();
        if (result == null || result.path == null) return;
        path = result.path;
        fileName = result.name;
      }
      final uploadPath = path;
      if (uploadPath == null) return;
      setState(() => sending = true);
      final uploaded = await Api.uploadFile(uploadPath);
      final result = await Api.post('/api/messages', {
        'recipientId': widget.contact.id,
        'body': '',
        'mediaUrl': uploaded['url'],
        'mediaType': uploaded['mimeType'],
        'fileName': fileName,
      });
      if (mounted) setState(() => messages.add(result['message']));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> messageActions(Map<String, dynamic> m) async {
    if (m['deleted_at'] != null ||
        (m['sender_id'] as num).toInt() != (Api.me!['id'] as num).toInt())
      return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit message'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('Delete message'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'edit') {
      final ctrl = TextEditingController(text: m['body'].toString());
      final next = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Edit message'),
          content: TextField(
            controller: ctrl,
            maxLines: 5,
            maxLength: 5000,
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      ctrl.dispose();
      if (next == null || next.isEmpty || next == m['body']) return;
      try {
        final r = await Api.request('PATCH', '/api/messages/${m['id']}', {
          'body': next,
        });
        final updated = Map<String, dynamic>.from(r['message']);
        if (mounted)
          setState(
            () =>
                messages[messages.indexWhere(
                  (x) => (x as Map)['id'].toString() == m['id'].toString(),
                )] = {
                  ...m,
                  ...updated,
                },
          );
      } catch (e) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceFirst('Exception: ', '')),
            ),
          );
      }
    } else {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete message?'),
          content: const Text('This removes the message for both people.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
      );
      if (yes != true) return;
      try {
        await Api.request('DELETE', '/api/messages/${m['id']}');
        if (mounted)
          setState(
            () =>
                messages[messages.indexWhere(
                  (x) => (x as Map)['id'].toString() == m['id'].toString(),
                )] = {
                  ...m,
                  'body': '',
                  'deleted_at': DateTime.now().toIso8601String(),
                },
          );
      } catch (e) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceFirst('Exception: ', '')),
            ),
          );
      }
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      toolbarHeight: 76,
      backgroundColor: canvas,
      surfaceTintColor: Colors.transparent,
      titleSpacing: 0,
      title: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: brandMint,
            child: Text(
              widget.contact.name.isEmpty
                  ? '?'
                  : widget.contact.name[0].toUpperCase(),
              style: TextStyle(color: purple, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  widget.contact.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  peerTyping ? 'typingÃ¢â‚¬Â¦' : 'MTAA contact',
                  style: TextStyle(
                    fontSize: 11,
                    color: mutedInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Voice call',
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => CallPage(
                peerId: widget.contact.id,
                peerName: widget.contact.name,
                mediaType: 'audio',
              ),
            ),
          ),
          icon: const Icon(Icons.call_outlined),
        ),
        IconButton(
          tooltip: 'Video call',
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => CallPage(
                peerId: widget.contact.id,
                peerName: widget.contact.name,
                mediaType: 'video',
              ),
            ),
          ),
          icon: const Icon(Icons.videocam_outlined),
        ),
        IconButton(onPressed: refresh, icon: const Icon(Icons.refresh)),
      ],
    ),
    backgroundColor: const Color(0xFFF2F8F6),
    body: Column(
      children: [
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null && messages.isEmpty
              ? Center(child: Text(error!))
              : ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: messages.length,
                  itemBuilder: (c, i) {
                    final m = Map<String, dynamic>.from(messages[i] as Map);
                    final mine =
                        (m['sender_id'] as num).toInt() ==
                        (Api.me!['id'] as num).toInt();
                    return GestureDetector(
                      onLongPress: mine && m['deleted_at'] == null
                          ? () => messageActions(m)
                          : null,
                      child: Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 9),
                          padding: const EdgeInsets.all(12),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(c).width * .78,
                          ),
                          decoration: BoxDecoration(
                            color: mine
                                ? const Color(0xFFDDF2ED)
                                : Colors.white,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(19),
                              topRight: const Radius.circular(19),
                              bottomLeft: Radius.circular(mine ? 19 : 5),
                              bottomRight: Radius.circular(mine ? 5 : 19),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF173B35)
                                    .withValues(alpha: .045),
                                blurRadius: 12,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (m['deleted_at'] != null)
                                Text(
                                  'This message was deleted',
                                  style: TextStyle(
                                    color: ink,
                                    fontStyle: FontStyle.italic,
                                  ),
                                )
                              else ...[
                                if (m['media_url'] != null &&
                                    (m['media_type'] ?? '')
                                        .toString()
                                        .startsWith('image/'))
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.network(
                                      Api.absolute(m['media_url'].toString()),
                                      width: 220,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const Icon(
                                        Icons.broken_image_outlined,
                                      ),
                                    ),
                                  )
                                else if (m['media_url'] != null &&
                                    (m['media_type'] ?? '')
                                        .toString()
                                        .startsWith('audio/'))
                                  AudioMessageTile(
                                    url: Api.absolute(
                                      m['media_url'].toString(),
                                    ),
                                    label: (m['file_name'] ?? 'Voice message')
                                        .toString(),
                                  )
                                else if (m['media_url'] != null)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        (m['media_type'] ?? '')
                                                .toString()
                                                .startsWith('video/')
                                            ? Icons.play_circle_outline
                                            : (m['media_type'] ?? '')
                                                  .toString()
                                                  .startsWith('audio/')
                                            ? Icons.audiotrack
                                            : Icons.insert_drive_file_outlined,
                                        color: purple,
                                        size: 30,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          (m['file_name'] ?? 'Attachment')
                                              .toString(),
                                          style: TextStyle(color: ink),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                if (m['body'].toString().isNotEmpty)
                                  Text(
                                    m['body'].toString(),
                                    style: TextStyle(color: ink),
                                  ),
                              ],
                              if (m['edited_at'] != null &&
                                  m['deleted_at'] == null)
                                const Text(
                                  'edited',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Colors.grey,
                                  ),
                                ),
                              if (mine && m['deleted_at'] == null)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      ' ',
                                      style: TextStyle(fontSize: 10),
                                    ),
                                    Icon(
                                      m['read_at'] != null
                                          ? Icons.done_all
                                          : Icons.done,
                                      size: 14,
                                      color: m['read_at'] != null
                                          ? Colors.blue
                                          : Colors.grey,
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(9, 9, 9, 9),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFE7EFEC))),
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed: sending ? null : toggleVoiceRecording,
                  tooltip: recordingVoice
                      ? 'Stop and send voice message'
                      : 'Record voice message',
                  icon: Icon(
                    recordingVoice ? Icons.stop_circle : Icons.mic_none,
                    color: recordingVoice ? Colors.red : purple,
                  ),
                ),
                IconButton(
                  onPressed: sending ? null : chooseAttachment,
                  tooltip: 'Attach media or file',
                  icon: Icon(Icons.add_circle_outline, color: purple),
                ),
                Expanded(
                  child: TextField(
                    controller: input,
                    minLines: 1,
                    maxLines: 4,
                    onChanged: (v) {
                      if (v.trim().isNotEmpty) {
                        socket?.emit('typing:start', {'to': widget.contact.id});
                      } else {
                        socket?.emit('typing:stop', {'to': widget.contact.id});
                      }
                    },
                    decoration: const InputDecoration(
                      hintText: 'Write a message',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: sending ? null : send,
                  style: IconButton.styleFrom(backgroundColor: purple),
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class SettingsPage extends StatelessWidget {
  final VoidCallback onLogout;
  final List<MtaaContact> contacts;
  final Future<void> Function() onRefreshContacts;
  const SettingsPage({
    super.key,
    required this.onLogout,
    required this.contacts,
    required this.onRefreshContacts,
  });

  @override
  Widget build(BuildContext context) {
    final user = Api.me ?? {};
    final name = (user['full_name'] ?? user['name'] ?? 'MTAA member')
        .toString();
    final handle = (user['username'] ?? user['email'] ?? '@mtaa-member')
        .toString();
    final rows = <(IconData, String, String, VoidCallback)>[
      (
        Icons.person_outline_rounded,
        'Profile',
        'Name, about, username, phone and links',
        () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MtaaProfilePage()),
        ),
      ),
      (
        Icons.workspace_premium_outlined,
        'Subscriptions',
        'Explore premium benefits',
        () => _info(
          context,
          'Subscriptions',
          'Premium features will appear here.',
        ),
      ),
      (
        Icons.devices_outlined,
        'Linked devices',
        'Use MTAA on other devices',
        () => _info(
          context,
          'Linked devices',
          'Securely link another device when multi-device support is enabled.',
        ),
      ),
      (
        Icons.key_outlined,
        'Account',
        'Security notifications, change number',
        () => _info(context, 'Account', 'Manage account and sign-in security.'),
      ),
      (
        Icons.lock_outline_rounded,
        'Privacy',
        'Blocked accounts, disappearing messages',
        () => _info(
          context,
          'Privacy',
          'Manage who can contact you and view your updates.',
        ),
      ),
      (
        Icons.people_outline_rounded,
        'Lists',
        'Manage people and groups',
        () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => GroupsPage(
              contacts: contacts,
              onRefreshContacts: onRefreshContacts,
            ),
          ),
        ),
      ),
      (
        Icons.chat_bubble_outline_rounded,
        'Chats',
        'Theme, wallpapers, chat history',
        () => _info(context, 'Chats', 'Chat appearance and history settings.'),
      ),
      (
        Icons.campaign_outlined,
        'Boost status',
        'Promote your public updates',
        () => _info(
          context,
          'Boost status',
          'Status promotion is coming soon. Boosted posts will be clearly labelled.',
        ),
      ),
      (
        Icons.campaign_rounded,
        'Broadcast',
        'Send an update to multiple contacts',
        () => _info(
          context,
          'Broadcast',
          'Broadcast lists are coming soon. You will be able to send one message to selected contacts.',
        ),
      ),
      (
        Icons.palette_outlined,
        'Appearance',
        'Choose app themes and icons',
        () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AppearancePage()),
        ),
      ),
      (
        Icons.event_outlined,
        'Events',
        'View and manage events',
        () => _info(context, 'Events', 'Your events will appear here.'),
      ),
      (
        Icons.notifications_none_rounded,
        'Notifications',
        'Message, group & call tones',
        () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const NotificationSettingsPage()),
        ),
      ),
      (
        Icons.data_usage_outlined,
        'Storage and data',
        'Network usage, auto-download',
        () => _info(
          context,
          'Storage and data',
          'Manage media and network usage.',
        ),
      ),
      (
        Icons.link_rounded,
        'Server connection',
        'Connect to your MTAA server',
        () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ApiSettingsPage()),
        ),
      ),
    ];
    return Scaffold(
      backgroundColor: canvas,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: panel,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 29,
                  backgroundColor: brandMint,
                  backgroundImage:
                      (user['avatar_url'] != null &&
                          user['avatar_url'].toString().trim().isNotEmpty)
                      ? NetworkImage(
                          Api.absolute(user['avatar_url'].toString()),
                        )
                      : null,
                  child:
                      (user['avatar_url'] == null ||
                          user['avatar_url'].toString().trim().isEmpty)
                      ? Text(
                          name.isEmpty ? '?' : name[0].toUpperCase(),
                          style: TextStyle(
                            color: purple,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(Icons.verified_rounded, color: purple, size: 17),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        handle.startsWith('@') ? handle : '@$handle',
                        style: TextStyle(color: mutedInk, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => _info(
                    context,
                    'Your QR code',
                    'Your MTAA profile QR code will appear here.',
                  ),
                  icon: Icon(Icons.qr_code_2_rounded, color: ink),
                ),
                IconButton(
                  onPressed: () => _info(
                    context,
                    'Add account',
                    'Account switching will be available here.',
                  ),
                  icon: Icon(Icons.add_circle_outline_rounded, color: ink),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final row in rows)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 2,
              ),
              leading: Icon(row.$1, color: const Color(0xFFB6C4C9), size: 23),
              title: Text(
                row.$2,
                style: TextStyle(
                  color: ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                row.$3,
                style: TextStyle(color: mutedInk, fontSize: 11),
              ),
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: mutedInk,
                size: 20,
              ),
              onTap: row.$4,
            ),
          const Divider(color: Color(0xFF26343B), height: 26),
          ListTile(
            leading: const Icon(Icons.logout_rounded, color: Color(0xFFE57373)),
            title: const Text(
              'Log out',
              style: TextStyle(
                color: Color(0xFFE57373),
                fontWeight: FontWeight.w700,
              ),
            ),
            onTap: () async {
              await Api.logout();
              onLogout();
            },
          ),
          Center(
            child: Text(
              'MTAA • PRIVATE. SIMPLE. CONNECTED.',
              style: TextStyle(
                color: mutedInk,
                fontSize: 9,
                letterSpacing: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static void _info(BuildContext context, String title, String message) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: Text(title, style: TextStyle(color: ink)),
        content: Text(message, style: TextStyle(color: mutedInk)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}

class MtaaProfilePage extends StatefulWidget {
  const MtaaProfilePage({super.key});
  @override
  State<MtaaProfilePage> createState() => _MtaaProfilePageState();
}

class _MtaaProfilePageState extends State<MtaaProfilePage> {
  final Map<String, String> values = {
    'Name': 'MTAA member',
    'About': '',
    'Username': '',
    'Phone': '',
    'Links': '',
  };
  String? photoPath, avatarUrl;
  bool loading = true, saving = false;
  @override
  void initState() {
    super.initState();
    loadProfile();
  }

  Future<void> loadProfile() async {
    try {
      final r = await Api.get('/api/profile');
      final u = Map<String, dynamic>.from(r['profile'] as Map);
      if (!mounted) return;
      setState(() {
        values.addAll({
          'Name': (u['full_name'] ?? 'MTAA member').toString(),
          'About': (u['about'] ?? '').toString(),
          'Username': (u['username'] ?? '').toString(),
          'Phone': (u['phone'] ?? '').toString(),
          'Links': (u['links'] ?? '').toString(),
        });
        avatarUrl = u['avatar_url']?.toString();
        Api.me = {...?Api.me, ...u};
        loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => loading = false);
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not load profile: ${e.toString().replaceFirst('Exception: ', '')}',
            ),
          ),
        );
    }
  }

  Future<void> saveProfile({String? avatar}) async {
    if (mounted) setState(() => saving = true);
    try {
      final r = await Api.patch('/api/profile', {
        'fullName': values['Name'],
        'about': values['About'],
        'username': values['Username'],
        'links': values['Links'],
        if (avatar != null) 'avatarUrl': avatar,
      });
      final u = Map<String, dynamic>.from(r['profile'] as Map);
      Api.me = {...?Api.me, ...u};
      if (mounted)
        setState(() {
          avatarUrl = u['avatar_url']?.toString();
          saving = false;
        });
    } catch (e) {
      if (mounted) setState(() => saving = false);
      rethrow;
    }
  }

  Future<void> edit(String label) async {
    final c = TextEditingController(text: values[label] ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: Text('Edit $label', style: TextStyle(color: ink)),
        content: TextField(
          controller: c,
          autofocus: true,
          style: TextStyle(color: ink),
          decoration: InputDecoration(
            hintText: label == 'About'
                ? 'Write something about yourself'
                : label == 'Username'
                ? 'Choose a username'
                : 'Enter $label',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null) return;
    final old = values[label];
    setState(() {
      values[label] = result;
      saving = true;
    });
    try {
      await Api.patch('/api/profile', {
        if (label == 'Name') 'fullName': result,
        if (label == 'About') 'about': result,
        if (label == 'Username') 'username': result,
        if (label == 'Links') 'links': result,
      });
      if (label == 'Name' && Api.me != null) Api.me!['full_name'] = result;
    } catch (e) {
      if (mounted) setState(() => values[label] = old ?? '');
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> changePhoto() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: panel,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.camera_alt_outlined, color: ink),
              title: Text('Take photo', style: TextStyle(color: ink)),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: ink),
              title: Text('Choose from gallery', style: TextStyle(color: ink)),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    if (choice == 'camera') {
      if (!(await Permission.camera.request()).isGranted) return;
    } else {
      final permission = await Permission.photos.request();
      if (!permission.isGranted && !permission.isLimited) return;
    }
    final file = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      imageQuality: 82,
      maxWidth: 900,
    );
    if (file == null || !mounted) return;
    final preview = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: Text('Preview profile photo', style: TextStyle(color: ink)),
        content: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.file(File(file.path), height: 220, fit: BoxFit.cover),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Use photo'),
          ),
        ],
      ),
    );
    if (preview != true) return;
    setState(() {
      photoPath = file.path;
      saving = true;
    });
    try {
      final uploaded = await Api.uploadFile(file.path);
      await saveProfile(avatar: uploaded['url'].toString());
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile photo saved to your account.')),
        );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Photo upload failed: ${e.toString().replaceFirst('Exception: ', '')}',
            ),
          ),
        );
    } finally {
      if (mounted)
        setState(() {
          photoPath = null;
          saving = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = <(IconData, String, String)>[
      (Icons.person_outline_rounded, 'Name', values['Name'] ?? ''),
      (
        Icons.info_outline_rounded,
        'About',
        (values['About'] ?? '').isEmpty ? 'Set About' : (values['About'] ?? ''),
      ),
      (
        Icons.alternate_email_rounded,
        'Username',
        (values['Username'] ?? '').isEmpty
            ? 'Create username'
            : '@${values['Username']}',
      ),
      (Icons.phone_outlined, 'Phone', values['Phone'] ?? ''),
      (
        Icons.link_rounded,
        'Links',
        (values['Links'] ?? '').isEmpty ? 'Add links' : (values['Links'] ?? ''),
      ),
    ];
    return Scaffold(
      backgroundColor: canvas,
      appBar: AppBar(
        backgroundColor: canvas,
        foregroundColor: ink,
        elevation: 0,
        title: const Text(
          'Profile',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
        children: [
          Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 67,
                  backgroundColor: panelSoft,
                  backgroundImage: photoPath != null
                      ? FileImage(File(photoPath!))
                      : (avatarUrl != null && avatarUrl!.isNotEmpty
                            ? NetworkImage(Api.absolute(avatarUrl!))
                                  as ImageProvider
                            : null),
                  child:
                      photoPath == null &&
                          (avatarUrl == null || avatarUrl!.isEmpty)
                      ? Icon(Icons.person_rounded, color: mutedInk, size: 68)
                      : null,
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Material(
                    color: purple,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: changePhoto,
                      child: const Padding(
                        padding: EdgeInsets.all(11),
                        child: Icon(
                          Icons.camera_alt_rounded,
                          color: Color(0xFF062B1B),
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 34),
          for (final row in rows)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 9,
              ),
              leading: Icon(row.$1, color: ink, size: 24),
              title: Text(
                row.$2,
                style: TextStyle(color: mutedInk, fontSize: 12),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  row.$3,
                  style: TextStyle(
                    color:
                        (row.$2 == 'About' || row.$2 == 'Username') &&
                            (values[row.$2] ?? '').isEmpty
                        ? purple
                        : ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              trailing: Icon(Icons.edit_outlined, color: mutedInk, size: 18),
              onTap: row.$2 == 'Phone' ? null : () => edit(row.$2),
            ),
          if (loading || saving)
            Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator(color: purple)),
            ),
        ],
      ),
    );
  }
}
