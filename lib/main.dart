import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const MayaApp());

class MayaApp extends StatelessWidget {
  const MayaApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'মায়া AI',
      theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: const Color(0xFF0A0812)),
      home: const MayaHomeScreen(),
    );
  }
}

class MayaHomeScreen extends StatefulWidget {
  const MayaHomeScreen({super.key});
  @override
  State<MayaHomeScreen> createState() => _MayaHomeScreenState();
}

class _MayaHomeScreenState extends State<MayaHomeScreen> with SingleTickerProviderStateMixin {
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  late AnimationController _animController;

  String _apiKey = '';
  bool _isListening = false;
  bool _isSpeaking = false;
  String _statusText = "কথা বলতে মাইকে চাপ দাও";
  String _mayaReply = "হ্যালো! আমি মায়া। বলো, আজ তোমার কী কাজ করে দেব?";
  final List<Map<String, String>> _chatHistory = [];

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
    _initSetup();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _initSetup() async {
    await Permission.microphone.request();
    final prefs = await SharedPreferences.getInstance();
    setState(() => _apiKey = prefs.getString('gemini_api_key') ?? '');
    await _tts.setLanguage("bn-BD");
    await _tts.setPitch(1.1);
    await _tts.setSpeechRate(0.5);
    _tts.setCompletionHandler(() {
      if (mounted) setState(() { _isSpeaking = false; _statusText = "কথা বলতে মাইকে চাপ দাও"; });
    });
  }

  Future<void> _saveApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('gemini_api_key', key.trim());
    setState(() => _apiKey = key.trim());
  }

  Future<void> _runAction(String type, String val) async {
    Uri? url;
    final q = Uri.encodeComponent(val);
    if (type == 'YT') {
      final host = ['www', 'youtube', 'com'].join('.');
      url = Uri.parse('https://$host/results?search_query=$q');
    } else if (type == 'SEARCH') {
      final host = ['www', 'google', 'com'].join('.');
      url = Uri.parse('https://$host/search?q=$q');
    } else if (type == 'WA') {
      final host = ['wa', 'me'].join('.');
      url = Uri.parse('https://$host/?text=$q');
    } else if (type == 'CALL') {
      url = Uri.parse('tel:$val');
    }
    if (url != null) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  void _listen() async {
    if (_apiKey.isEmpty) { _showApiDialog(); return; }
    if (!(await Permission.microphone.request()).isGranted) return;
    if (!_isListening) {
      await _tts.stop();
      if (await _speech.initialize()) {
        setState(() { _isListening = true; _isSpeaking = false; _statusText = "শুনছি... বলো"; });
        _speech.listen(
          localeId: 'bn_BD',
          onResult: (v) {
            if (v.finalResult) { setState(() => _isListening = false); _askMaya(v.recognizedWords); }
          },
        );
      }
    } else {
      setState(() => _isListening = false);
      _speech.stop();
    }
  }

  Future<void> _askMaya(String userText) async {
    if (userText.trim().isEmpty) return;
    setState(() => _statusText = "মায়া ভাবছে...");
    _chatHistory.add({"role": "user", "text": userText});
    if (_chatHistory.length > 8) _chatHistory.removeAt(0);

    String prompt = "তোমার নাম মায়া। তুমি মিষ্টি ও বুদ্ধিমান বাংলাভাষী সহকারী। ঘরোয়া বাংলায় ছোট উত্তর দেবে (১-২ লাইনে), কোনো ইমোজি বা চিহ্ন (*, #) দেবে না। কমান্ড: ইউটিউবে গান চালাতে বললে শেষে লিখবে [YT: গানের নাম], গুগলে সার্চ করতে বললে [SEARCH: বিষয়], হোয়াটসঅ্যাপে মেসেজ পাঠাতে বললে [WA: মেসেজ], কল দিতে বললে [CALL: নম্বর]।\n";
    for (var m in _chatHistory) {
      prompt += "${m['role']}: ${m['text']}\n";
    }

    final apiHost = ['generativelanguage', 'googleapis', 'com'].join('.');
    for (String model in ['gemini-2.5-flash-lite', 'gemini-2.5-flash', 'gemini-2.0-flash']) {
      try {
        final isLegacy = _apiKey.startsWith('AIza');
        final baseUrl = 'https://$apiHost/v1beta/models/$model:generateContent';
        final url = isLegacy ? Uri.parse('$baseUrl?key=$_apiKey') : Uri.parse(baseUrl);
        final headers = {'Content-Type': 'application/json', if (!isLegacy) 'x-goog-api-key': _apiKey};
        final res = await http.post(url, headers: headers, body: jsonEncode({"contents": [{"parts": [{"text": prompt}]}]}));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final candidates = data['candidates'] as List;
          final parts = candidates.first['content']['parts'] as List;
          String reply = parts.first['text'];
          reply = reply.replaceAll('*', '').replaceAll('#', '').trim();
          String? act, payload;
          final match = RegExp(r'\[(YT|SEARCH|WA|CALL):\s*(.*?)\]').firstMatch(reply);
          if (match != null) {
            act = match.group(1);
            payload = match.group(2);
            reply = reply.replaceAll(RegExp(r'\[(YT|SEARCH|WA|CALL):\s*(.*?)\]'), '').trim();
          }
          _chatHistory.add({"role": "maya", "text": reply});
          setState(() { _isSpeaking = true; _mayaReply = reply; _statusText = "মায়া কথা বলছে..."; });
          await _tts.speak(reply);
          if (act != null && payload != null) {
            await Future.delayed(const Duration(seconds: 2));
            await _runAction(act, payload);
          }
          return;
        }
      } catch (_) {}
    }
    setState(() => _statusText = "সমস্যা হয়েছে, সেটিংস বা নেট চেক করো");
  }

  void _showApiDialog() {
    final c = TextEditingController(text: _apiKey);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1629),
        title: const Text("Gemini API Key বসাও"),
        content: TextField(controller: c, decoration: const InputDecoration(border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("বাদ")),
          ElevatedButton(onPressed: () { _saveApiKey(c.text); Navigator.pop(ctx); }, child: const Text("সেভ")),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text("মায়া AI"),
        actions: [IconButton(icon: const Icon(Icons.settings, color: Colors.purpleAccent), onPressed: _showApiDialog)],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 6,
            child: Center(
              child: AnimatedBuilder(
                animation: _animController,
                builder: (context, child) {
                  final pulse = (_isSpeaking || _isListening)
                      ? 1.0 + 0.12 * math.sin(_animController.value * 2 * math.pi * 3)
                      : 1.0 + 0.03 * math.sin(_animController.value * 2 * math.pi);
                  return Transform.scale(
                    scale: pulse,
                    child: Container(
                      width: 210,
                      height: 210,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: _isListening
                              ? [Colors.cyanAccent, Colors.blue.shade900, Colors.transparent]
                              : [Colors.purpleAccent, Colors.deepPurple.shade900, Colors.transparent],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: (_isListening ? Colors.cyanAccent : Colors.purpleAccent).withOpacity(0.5),
                            blurRadius: 50,
                            spreadRadius: 15,
                          )
                        ],
                      ),
                      child: Center(
                        child: Container(
                          width: 150,
                          height: 150,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF161124),
                            border: Border.all(color: Colors.purpleAccent.withOpacity(0.6), width: 2),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(width: 14, height: 18, decoration: BoxDecoration(color: Colors.cyanAccent, borderRadius: BorderRadius.circular(10))),
                                  const SizedBox(width: 28),
                                  Container(width: 14, height: 18, decoration: BoxDecoration(color: Colors.cyanAccent, borderRadius: BorderRadius.circular(10))),
                                ],
                              ),
                              const SizedBox(height: 18),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
