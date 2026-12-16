import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  runApp(const MayaApp());
}

class MayaApp extends StatelessWidget {
  const MayaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'মায়া AI',
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0812),
      ),
      home: const MayaHomeScreen(),
    );
  }
}

class MayaHomeScreen extends StatefulWidget {
  const MayaHomeScreen({super.key});

  @override
  State<MayaHomeScreen> createState() => _MayaHomeScreenState();
}

class _MayaHomeScreenState extends State<MayaHomeScreen> {
  static const platform = MethodChannel('maya_ai/universal');
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();

  String _apiKey = '';
  bool _isListening = false;
  bool _isSpeaking = false;
  bool _isThinking = false;
  String _statusText = "কথা বলতে মাইকে চাপ দাও";
  String _mayaReply = "হ্যালো! আমি মায়া। বলো, ফোনের কোন কাজটা করে দেব?";
  List<Map<String, String>> _chatHistory = [];

  @override
  void initState() {
    super.initState();
    _initSetup();
  }

  Future<void> _initSetup() async {
    await [Permission.microphone, Permission.notification].request();
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _apiKey = prefs.getString('gemini_api_key') ?? '';
    });

    var isBnBdAvailable = await _tts.isLanguageAvailable("bn-BD");
    if (isBnBdAvailable == true) {
      await _tts.setLanguage("bn-BD");
    } else {
      await _tts.setLanguage("bn-IN");
    }
    await _tts.setPitch(1.1);
    await _tts.setSpeechRate(0.5);

    _tts.setCompletionHandler(() {
      if (mounted) {
        setState(() {
          _isSpeaking = false;
          _statusText = "কথা বলতে মাইকে চাপ দাও";
        });
      }
    });
  }

  Future<void> _saveApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('gemini_api_key', key.trim());
    setState(() {
      _apiKey = key.trim();
    });
  }

  Future<void> _executeUniversalAction(String cmd, String payload) async {
    switch (cmd) {
      case 'OPEN':
        await platform.invokeMethod('openApp', {'name': payload});
        break;
      case 'MSG':
      case 'WA':
        final parts = payload.split('|');
        if (parts.length >= 2) {
          final pkg = cmd == 'WA' ? 'com.whatsapp' : 'com.facebook.orca';
          await platform.invokeMethod('sendAutoMessage', {
            'app': pkg,
            'contact': parts.first.trim(),
            'message': parts.last.trim(),
          });
        }
        break;
      case 'CLICK':
        await platform.invokeMethod('clickText', {'text': payload});
        break;
      case 'TYPE':
        await platform.invokeMethod('typeText', {'text': payload});
        break;
      case 'SWIPE':
        await platform.invokeMethod('swipe', {'direction': payload.toUpperCase()});
        break;
      case 'GLOBAL':
        await platform.invokeMethod('global', {'action': payload.toUpperCase()});
        break;
      case 'CALL':
        await platform.invokeMethod('callNumber', {'number': payload});
        break;
      case 'FLASH':
        await platform.invokeMethod('flashlight', {'on': payload.toUpperCase() == 'ON'});
        break;
      case 'YT':
        final ytHost = ['www', 'youtube', 'com'].join('.');
        final url = Uri.https(ytHost, '/results', {'search_query': payload});
        await launchUrl(url, mode: LaunchMode.externalApplication);
        break;
      case 'SEARCH':
        final gHost = ['www', 'google', 'com'].join('.');
        final url = Uri.https(gHost, '/search', {'q': payload});
        await launchUrl(url, mode: LaunchMode.externalApplication);
        break;
    }
  }

  void _listen() async {
    if (_apiKey.isEmpty) {
      _showSettingsDialog();
      return;
    }

    var micStatus = await Permission.microphone.request();
    if (!micStatus.isGranted) {
      setState(() => _statusText = "মাইক্রোফোন অনুমতি দাও!");
      return;
    }

    if (!_isListening) {
      await _tts.stop();
      bool available = await _speech.initialize(
        onError: (val) {
          if (mounted) {
            setState(() {
              _isListening = false;
              _statusText = "কথা বুঝতে পারিনি, আবার বলো";
            });
          }
        },
      );
      if (available) {
        setState(() {
          _isListening = true;
          _isSpeaking = false;
          _statusText = "শুনছি... বলো";
        });
        _speech.listen(
          localeId: 'bn_BD',
          onResult: (val) {
            if (val.finalResult) {
              setState(() => _isListening = false);
              _askMaya(val.recognizedWords);
            }
          },
        );
      } else {
        setState(() => _statusText = "ফোনে Google Voice Typing চালু করো");
      }
    } else {
      setState(() => _isListening = false);
      _speech.stop();
    }
  }

  Future<void> _askMaya(String userText) async {
    if (userText.trim().isEmpty) return;

    setState(() {
      _isThinking = true;
      _statusText = "মায়া ভাবছে...";
    });

    _chatHistory.add({"role": "user", "text": userText});
    if (_chatHistory.length > 10) _chatHistory.removeAt(0);

    String contextPrompt =
        "তোমার নাম মায়া। তুমি একজন পূর্ণাঙ্গ অ্যান্ড্রয়েড ফোন কন্ট্রোলার ও বুদ্ধিমান বাংলাভাষী এআই সহকারী। তুমি ঘরোয়া বাংলায় (তুমি করে) ছোট ও মিষ্টি উত্তর দেবে (১-২ লাইনে), কোনো ইমোজি বা বিশেষ চিহ্ন (*, #) ব্যবহার করবে না।\n"
        "ফোন কন্ট্রোল কমান্ড (উত্তরের একদম শেষে লিখবে):\n"
        "১. যেকোনো অ্যাপ খুলতে বললে: [OPEN: অ্যাপের ইংরেজি নাম] (যেমন: [OPEN: bKash], [OPEN: Facebook], [OPEN: Camera], [OPEN: Settings])\n"
        "২. মেসেঞ্জারে কাউকে মেসেজ পাঠাতে বললে: [MSG: নাম | মেসেজ]\n"
        "৩. হোয়াটসঅ্যাপে মেসেজ পাঠাতে বললে: [WA: নাম | মেসেজ]\n"
        "৪. স্ক্রিনের কোনো লেখা বা বাটনে চাপ দিতে বললে: [CLICK: বাটন বা লেখার নাম]\n"
        "৫. স্ক্রিনের কোনো বক্সে কিছু লিখতে বললে: [TYPE: যা লিখতে হবে]\n"
        "৬. স্ক্রল বা সোয়াইপ করতে বললে: [SWIPE: DOWN / UP / LEFT / RIGHT]\n"
        "৭. ব্যাক, হোম বা নোটিফিকেশন নামাতে বললে: [GLOBAL: BACK / HOME / RECENTS / NOTIFICATIONS]\n"
        "৮. কোনো নম্বরে কল দিতে বললে: [CALL: ফোন নম্বর]\n"
        "৯. ফ্ল্যাশলাইট জ্বালাতে বা নেভাতে বললে: [FLASH: ON / OFF]\n"
        "১০. ইউটিউবে গান চালাতে বললে: [YT: গানের নাম]\n"
        "১১. গুগলে সার্চ করতে বললে: [SEARCH: সার্চের বিষয়]\n\n";

    for (var msg in _chatHistory) {
      contextPrompt += "${msg['role'] == 'user' ? 'ব্যবহারকারী' : 'মায়া'}: ${msg['text']}\n";
    }

    final models = [
      'gemini-2.5-flash-lite',
      'gemini-2.5-flash',
      'gemini-2.0-flash',
      'gemini-1.5-flash',
    ];

    final host = ['generativelanguage', 'googleapis', 'com'].join('.');
    String lastError = "অজানা সমস্যা";

    for (String model in models) {
      try {
        final bool isLegacyKey = _apiKey.startsWith('AIza');
        final url = isLegacyKey
            ? Uri.https(host, '/v1beta/models/$model:generateContent', {'key': _apiKey})
            : Uri.https(host, '/v1beta/models/$model:generateContent');

        final headers = <String, String>{'Content-Type': 'application/json'};
        if (!isLegacyKey) {
          headers['x-goog-api-key'] = _apiKey;
        }

        final response = await http.post(
          url,
          headers: headers,
          body: jsonEncode({
            "contents": [
              {
                "parts": [
                  {"text": contextPrompt}
                ]
              }
            ]
          }),
        );

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final candidates = data['candidates'] as List;
          final parts = candidates.first['content']['parts'] as List;
          String reply = parts.first['text'];
          reply = reply.replaceAll('*', '').replaceAll('#', '').trim();

          String? actionType;
          String? actionPayload;
          final cmdRegex = RegExp(r'\[(OPEN|MSG|WA|CLICK|TYPE|SWIPE|GLOBAL|CALL|FLASH|YT|SEARCH):\s*(.*?)\]');
          final match = cmdRegex.firstMatch(reply);
          if (match != null) {
            actionType = match.group(1);
            actionPayload = match.group(2);
            reply = reply.replaceAll(cmdRegex, '').trim();
          }

          _chatHistory.add({"role": "maya", "text": reply});

          setState(() {
            _isThinking = false;
            _isSpeaking = true;
            _mayaReply = reply;
            _statusText = "মায়া কথা বলছে...";
          });

          await _tts.speak(reply);

          if (actionType != null && actionPayload != null && actionPayload.isNotEmpty) {
            await Future.delayed(const Duration(milliseconds: 1200));
            await _executeUniversalAction(actionType, actionPayload);
          }
          return;
        } else if (response.statusCode == 404 || response.statusCode == 429) {
          lastError = "লিমিট বা মডেল সমস্যা (${response.statusCode})";
          continue;
        } else if (response.statusCode == 400 || response.statusCode == 401 || response.statusCode == 403) {
          final errData = jsonDecode(response.body);
          String msg = errData['error']?['message'] ?? 'API Key সঠিক নয়';
          lastError = "Key এরর (${response.statusCode}): $msg";
          break;
        } else {
          lastError = "সার্ভার সমস্যা (${response.statusCode})";
