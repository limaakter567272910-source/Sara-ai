import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';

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
        scaffoldBackgroundColor: const Color(0xFF0D0B14),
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
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  
  String _apiKey = '';
  bool _isListening = false;
  bool _isSpeaking = false;
  bool _isThinking = false;
  String _statusText = "কথা বলতে মাইকে চাপ দাও";
  String _mayaReply = "হ্যালো! আমি মায়া। কেমন আছো তুমি?";
  List<Map<String, String>> _chatHistory = [];

  @override
  void initState() {
    super.initState();
    _initSetup();
  }

  Future<void> _initSetup() async {
    await Permission.microphone.request();
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _apiKey = prefs.getString('gemini_api_key') ?? '';
    });

    await _tts.setLanguage("bn-BD");
    await _tts.setPitch(1.1);
    await _tts.setSpeechRate(0.5);

    _tts.setCompletionHandler(() {
      setState(() {
        _isSpeaking = false;
        _statusText = "কথা বলতে মাইকে চাপ দাও";
      });
    });
  }

  Future<void> _saveApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('gemini_api_key', key.trim());
    setState(() {
      _apiKey = key.trim();
    });
  }

  void _listen() async {
    if (_apiKey.isEmpty) {
      _showApiDialog();
      return;
    }

    if (!_isListening) {
      await _tts.stop();
      bool available = await _speech.initialize();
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

    try {
      final host = ['generativelanguage', 'googleapis', 'com'].join('.');
      final url = Uri.https(
        host,
        '/v1beta/models/gemini-2.5-flash:generateContent',
      );

      String contextPrompt =
          "তোমার নাম মায়া। তুমি বাংলাদেশের একজন অত্যন্ত মিষ্টি, বন্ধুসুলভ এবং আবেগপূর্ণ মেয়ে। তুমি ব্যবহারকারীর সাথে খুব আপনজনের মতো স্বাভাবিক ও ঘরোয়া বাংলায় (তুমি করে) কথা বলবে। উত্তরগুলো ছোট রাখবে (১-২ লাইনের মধ্যে), যেন মনে হয় ফোনে সরাসরি কথা হচ্ছে। কোনো ইমোজি বা বিশেষ চিহ্ন ব্যবহার করবে না কারণ তোমার লেখা সরাসরি ভয়েসে পড়া হবে।\n\n";

      for (var msg in _chatHistory) {
        contextPrompt += "${msg['role'] == 'user' ? 'ব্যবহারকারী' : 'মায়া'}: ${msg['text']}\n";
      }

      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': _apiKey,
        },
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
        String reply = data['candidates'][0]['content']['parts'][0]['text'];
        reply = reply.replaceAll('*', '').replaceAll('#', '').trim();

        _chatHistory.add({"role": "maya", "text": reply});

        setState(() {
          _isThinking = false;
          _isSpeaking = true;
          _mayaReply = reply;
          _statusText = "মায়া কথা বলছে...";
        });

        await _tts.speak(reply);
      } else {
        setState(() {
          _isThinking = false;
          _statusText = "সমস্যা (${response.statusCode}): সেটিংস চেক করো";
        });
      }
    } catch (e) {
      setState(() {
        _isThinking = false;
        _statusText = "ইন্টারনেট সংযোগ চেক করো";
      });
    }
  }

  void _showApiDialog() {
    final controller = TextEditingController(text: _apiKey);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1629),
        title: const Text("Gemini API Key বসাও"),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: "AQ.Ab8...",
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("বাদ দাও"),
          ),
          ElevatedButton(
            onPressed: () {
              _saveApiKey(controller.text);
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("API Key সেভ হয়েছে!")),
              );
            },
            child: const Text("সেভ করো"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text("মায়া AI", style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings, color: Colors.purpleAccent),
            onPressed: _showApiDialog,
          )
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const SizedBox(height: 10),
              Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 400),
                    width: _isSpeaking || _isListening ? 170 : 140,
                    height: _isSpeaking || _isListening ? 170 : 140,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const RadialGradient(
                        colors: [Color(0xFF9D4EDD), Color(0xFF3C096C)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.purpleAccent.withOpacity(_isSpeaking || _isListening ? 0.6 : 0.2),
                          blurRadius: 30,
                          spreadRadius: 10,
                        )
                      ],
                    ),
                    child: const Icon(Icons.graphic_eq, size: 70, color: Colors.white),
                  ),
                  const SizedBox(height: 30),
                  Text(
                    _statusText,
                    style: const TextStyle(color: Colors.purpleAccent, fontSize: 16),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _mayaReply,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 20, height: 1.4, color: Colors.white),
                  ),
                ],
              ),
              GestureDetector(
                onTap: _listen,
                child: CircleAvatar(
                  radius: 38,
                  backgroundColor: _isListening ? Colors.redAccent : Colors.purpleAccent,
                  child: Icon(
                    _isListening ? Icons.stop : Icons.mic,
                    size: 36,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
