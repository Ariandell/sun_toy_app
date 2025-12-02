import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import '../services/suntoy_api.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  // Logic
  late AudioRecorder _recorder;
  late AudioPlayer _player;
  late AnimationController _animController;
  late Animation<double> _scaleAnim;
  Timer? _connectionTimer;
  Timer? _recordTimer;

  // State
  String? _voicePath;
  String? _mixedPath;
  bool _isRecording = false;
  bool _isPlaying = false;
  bool _isProcessing = false;
  bool _isConnected = false;
  int _recordDuration = 0;
  
  // Settings
  double _volume = 14.0;
  
  // --- МІКШЕР ---
  double _bgMusicVolume = 0.2; 
  double _voiceVolume = 1.0;   
  int _selectedBgIndex = 0;

  final List<Map<String, String>> _backgrounds = [
    {'name': 'Тиша', 'file': 'none', 'icon': 'prohibit'},
    {'name': 'Диво', 'file': 'magic.mp3', 'icon': 'auto_awesome'},
    {'name': 'Пригоди', 'file': 'adventure.mp3', 'icon': 'explore'},
    {'name': 'Вечір', 'file': 'evening.mp3', 'icon': 'bedtime'},
    {'name': 'Хитрюга', 'file': 'sneaky.mp3', 'icon': 'pets'},
  ];

  @override
  void initState() {
    super.initState();
    _recorder = AudioRecorder();
    _player = AudioPlayer();
    
    // Слухаємо завершення треку один раз при старті
    _player.onPlayerComplete.listen((_) {
      if(mounted) setState(() => _isPlaying = false);
    });
    
    _animController = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1000)
    )..repeat(reverse: true);
    
    _scaleAnim = Tween<double>(begin: 1.0, end: 1.1).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut)
    );
    
    _initPermissions();
    _startConnectionCheck();
  }

  void _startConnectionCheck() {
    _connectionTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      bool status = await SunToyApi.checkConnection();
      if (mounted && status != _isConnected) {
        setState(() => _isConnected = status);
      }
    });
  }

  Future<void> _initPermissions() async {
    await [Permission.microphone, Permission.storage].request();
  }

  @override
  void dispose() {
    _recorder.dispose();
    _player.dispose();
    _animController.dispose();
    _connectionTimer?.cancel();
    _recordTimer?.cancel();
    super.dispose();
  }

  String _formatTimer(int totalSeconds) {
    int m = totalSeconds ~/ 60;
    int s = totalSeconds % 60;
    return "${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}";
  }

  // --- LOGIC ---

  Future<void> _toggleRec() async {
    if (_isRecording) {
      // STOP
      _recordTimer?.cancel();
      final path = await _recorder.stop();
      setState(() { 
        _isRecording = false; 
        _voicePath = path; 
        _mixedPath = path; 
      });
      _mixAudio(); 
    } else {
      // START
      await _player.stop(); 
      setState(() {
        _isPlaying = false;
        _recordDuration = 0;
      });

      if (await Permission.microphone.isGranted) {
        final dir = await getApplicationDocumentsDirectory();
        final path = '${dir.path}/raw_voice.wav';
        await _recorder.start(const RecordConfig(encoder: AudioEncoder.wav), path: path);
        setState(() { 
          _isRecording = true; 
          _voicePath = null; 
          _mixedPath = null; 
        });
        _recordTimer = Timer.periodic(const Duration(seconds: 1), (t) => setState(() => _recordDuration++));
      } else {
        _snack("Потрібен доступ до мікрофону", true);
      }
    }
  }

  Future<void> _mixAudio() async {
    if (_voicePath == null) return;
    
    setState(() => _isProcessing = true);
    
    try {
      final dir = await getApplicationDocumentsDirectory();
      final outPath = '${dir.path}/mixed_out.wav';
      String voiceVolStr = _voiceVolume.toStringAsFixed(1);
      
      // Сценарій 1: Тільки голос
      if (_selectedBgIndex == 0) {
        String cmd = "-y -i \"$_voicePath\" -filter:a \"volume=$voiceVolStr\" \"$outPath\"";
        
        await FFmpegKit.execute(cmd).then((session) async {
          if (ReturnCode.isSuccess(await session.getReturnCode())) {
            setState(() => _mixedPath = outPath);
          } else {
            setState(() => _mixedPath = _voicePath); 
          }
        });
        
      } else {
        // Сценарій 2: Голос + Музика
        final bgFile = _backgrounds[_selectedBgIndex]['file']!;
        final bgPath = '${dir.path}/temp_bg.mp3';
        
        ByteData data = await rootBundle.load("assets/audio/$bgFile");
        List<int> bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        await File(bgPath).writeAsBytes(bytes);

        String musicVolStr = _bgMusicVolume.toStringAsFixed(2);
        
        String cmd = "-y -i \"$_voicePath\" -stream_loop -1 -i \"$bgPath\" "
            "-filter_complex \"[0:a]volume=$voiceVolStr[v];[1:a]volume=$musicVolStr[m];[v][m]amix=inputs=2:duration=first\" "
            "\"$outPath\"";

        await FFmpegKit.execute(cmd).then((session) async {
          if (ReturnCode.isSuccess(await session.getReturnCode())) {
            setState(() => _mixedPath = outPath);
          } else {
            _snack("Помилка обробки", true);
            setState(() => _mixedPath = _voicePath);
          }
        });
      }
    } catch (e) {
      setState(() => _mixedPath = _voicePath);
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  // === ВИПРАВЛЕНО ТУТ: ЛОГІКА PLAY / STOP ===
  Future<void> _playMixed() async {
    if (_mixedPath == null) return;

    if (_isPlaying) {
      // Якщо грає - зупиняємо
      await _player.stop();
      setState(() => _isPlaying = false);
    } else {
      // Якщо стоїть - граємо
      setState(() => _isPlaying = true);
      await _player.setSourceDeviceFile(_mixedPath!);
      await _player.resume();
    }
  }

  Future<void> _upload() async {
    if (_mixedPath == null) return;
    if (!_isConnected) {
      _snack("Немає з'єднання з SunToy", true);
      return;
    }
    
    // Перед завантаженням зупиняємо плеєр на телефоні
    if (_isPlaying) {
      await _player.stop();
      setState(() => _isPlaying = false);
    }
    
    setState(() => _isProcessing = true);
    try {
      bool success = await SunToyApi.uploadFile(_mixedPath!, 'custom_story.wav');
      if (success) _snack("Файл успішно передано", false);
      else _snack("Помилка передачі", true);
    } catch (e) {
      _snack("Помилка: $e", true);
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  // --- UI HELPERS ---

  void _showLedControl() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Container(
        height: 200,
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Text("Підсвітка", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _colorBtn(Colors.red, 255, 0, 0),
                _colorBtn(Colors.green, 0, 255, 0),
                _colorBtn(Colors.blue, 0, 0, 255),
                _colorBtn(Colors.amber, 255, 100, 0),
                _colorBtn(Colors.purple, 128, 0, 128),
                _colorBtn(Colors.white, 255, 255, 255, icon: Icons.lightbulb_outline, isDarkIcon: true),
                _colorBtn(Colors.black, 0, 0, 0, icon: Icons.power_settings_new),
              ],
            )
          ],
        ),
      )
    );
  }

  Widget _colorBtn(Color c, int r, int g, int b, {IconData? icon, bool isDarkIcon = false}) {
    return GestureDetector(
      onTap: () => SunToyApi.setLed(r, g, b),
      child: Container(
        width: 40, height: 40,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.grey, width: 1)),
        child: icon != null ? Icon(icon, color: isDarkIcon ? Colors.black : Colors.white, size: 20) : null,
      ),
    );
  }

  void _snack(String t, bool err) {
    if(!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t), backgroundColor: err ? Colors.redAccent : Colors.green, duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.primaryColor;

    return Scaffold(
      appBar: AppBar(
        title: const Text("SunToy Controller"),
        actions: [
          IconButton(
            icon: Icon(Icons.bluetooth_audio, color: _isConnected ? primary : Colors.grey),
            onPressed: () async {
              if (await SunToyApi.enableBtMode()) _snack("Режим Bluetooth активний", false);
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          )
        ],
      ),
      body: Column(
        children: [
          // STATUS
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 6),
            color: _isConnected ? Colors.green.withValues(alpha: 0.1) : Colors.red.withValues(alpha: 0.1),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.circle, size: 10, color: _isConnected ? Colors.green : Colors.red),
                const SizedBox(width: 8),
                Text(_isConnected ? "Connected" : "Disconnected", 
                  style: TextStyle(color: _isConnected ? Colors.green : Colors.red, fontWeight: FontWeight.bold)),
              ],
            ),
          ),

          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 30),
                  
                  // RECORD BUTTON
                  GestureDetector(
                    onTap: _toggleRec,
                    child: AnimatedBuilder(
                      animation: _scaleAnim,
                      builder: (ctx, child) => Transform.scale(
                        scale: _isRecording ? _scaleAnim.value : 1.0,
                        child: Container(
                          width: 160, height: 160,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _isRecording ? Colors.redAccent : primary,
                            boxShadow: [BoxShadow(color: (_isRecording ? Colors.red : primary).withValues(alpha:0.3), blurRadius: 20, spreadRadius: 2)]
                          ),
                          child: Icon(_isRecording ? Icons.stop_rounded : Icons.mic_rounded, size: 70, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                  
                  const SizedBox(height: 20),
                  Text(_isRecording ? _formatTimer(_recordDuration) : (_voicePath == null ? "Натисни для запису" : "Готово"), 
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),

                  const SizedBox(height: 30),

                  // ACTIONS & MIXER
                  if (_voicePath != null && !_isRecording) ...[
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Center(child: Text("НАЛАШТУВАННЯ ЗАПИСУ", style: TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.bold))),
                          const SizedBox(height: 15),
                          
                          // 1. Music Selection
                          SizedBox(
                            height: 70,
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              itemCount: _backgrounds.length,
                              itemBuilder: (ctx, i) {
                                bool sel = i == _selectedBgIndex;
                                var iconName = _backgrounds[i]['icon']!;
                                IconData iconData = Icons.music_note;
                                if(iconName == 'prohibit') iconData = Icons.not_interested;
                                if(iconName == 'auto_awesome') iconData = Icons.auto_awesome;
                                if(iconName == 'explore') iconData = Icons.explore;
                                if(iconName == 'bedtime') iconData = Icons.bedtime;
                                if(iconName == 'pets') iconData = Icons.pets;

                                return GestureDetector(
                                  onTap: () { setState(() => _selectedBgIndex = i); _mixAudio(); },
                                  child: Container(
                                    margin: const EdgeInsets.only(right: 15),
                                    width: 60,
                                    decoration: BoxDecoration(
                                      color: sel ? primary.withValues(alpha:0.2) : Colors.transparent,
                                      borderRadius: BorderRadius.circular(15),
                                      border: Border.all(color: sel ? primary : Colors.grey.withValues(alpha:0.3)),
                                    ),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(iconData, color: sel ? primary : Colors.grey, size: 24),
                                        const SizedBox(height: 4),
                                        Text(_backgrounds[i]['name']!, style: TextStyle(fontSize: 10, color: sel ? primary : Colors.grey))
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          
                          const SizedBox(height: 20),
                          
                          // 2. Sliders
                          Row(
                            children: [
                              const Icon(Icons.mic, size: 18, color: Colors.grey),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Slider(
                                  value: _voiceVolume, min: 0.5, max: 3.0, divisions: 25,
                                  activeColor: primary,
                                  label: "${(_voiceVolume*100).toInt()}%",
                                  onChanged: (v) => setState(() => _voiceVolume = v),
                                  onChangeEnd: (v) => _mixAudio(),
                                ),
                              ),
                              Text("Голос", style: TextStyle(fontSize: 12, color: primary)),
                            ],
                          ),
                          
                          if (_selectedBgIndex != 0)
                            Row(
                              children: [
                                const Icon(Icons.music_note, size: 18, color: Colors.grey),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Slider(
                                    value: _bgMusicVolume, min: 0.05, max: 1.0, divisions: 19,
                                    activeColor: theme.colorScheme.secondary,
                                    label: "${(_bgMusicVolume*100).toInt()}%",
                                    onChanged: (v) => setState(() => _bgMusicVolume = v),
                                    onChangeEnd: (v) => _mixAudio(),
                                  ),
                                ),
                                Text("Музика", style: TextStyle(fontSize: 12, color: theme.colorScheme.secondary)),
                              ],
                            ),

                          const Divider(height: 30),

                          // 3. ACTIONS
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              IconButton.filledTonal(
                                icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow, size: 32),
                                onPressed: _playMixed,
                              ),
                              FloatingActionButton.extended(
                                onPressed: _isProcessing ? null : _upload,
                                label: Text(_isProcessing ? "ОБРОБКА..." : "ВІДПРАВИТИ"),
                                icon: const Icon(Icons.send_rounded),
                                backgroundColor: primary,
                                foregroundColor: Colors.black,
                                elevation: 0,
                              )
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // BOTTOM: TOY CONTROLS
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha:0.1), blurRadius: 10, offset: const Offset(0, -5))]
            ),
            child: Row(
              children: [
                IconButton(icon: const Icon(Icons.light_mode), onPressed: _showLedControl),
                const SizedBox(width: 10),
                const Icon(Icons.volume_down, size: 20, color: Colors.grey),
                Expanded(
                  child: Slider(
                    value: _volume, min: 0, max: 21,
                    activeColor: Colors.grey,
                    onChanged: (v) {
                      setState(() => _volume = v);
                      SunToyApi.setVolume(v.toInt());
                    },
                  ),
                ),
                const Icon(Icons.speaker, size: 20, color: Colors.grey),
              ],
            ),
          )
        ],
      ),
    );
  }
}