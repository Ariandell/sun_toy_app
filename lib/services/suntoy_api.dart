import 'dart:io';
import 'package:http/http.dart' as http;

class SunToyApi {
  static const String _baseUrl = "http://192.168.4.1";
  static const Duration _timeout = Duration(seconds: 5);

  // Перевірка зв'язку
  static Future<bool> checkConnection() async {
    try {
      final res = await http.get(Uri.parse(_baseUrl)).timeout(const Duration(seconds: 2));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> uploadFile(String filePath, String targetName) async {
    try {
      var request = http.MultipartRequest('POST', Uri.parse('$_baseUrl/upload'));
      request.files.add(await http.MultipartFile.fromPath('file', filePath, filename: targetName));
      var res = await request.send().timeout(const Duration(seconds: 30));
      return res.statusCode == 200;
    } catch (e) {
      throw Exception("Upload failed: $e");
    }
  }

  static Future<void> setVolume(int value) async {
    try {
      await http.get(Uri.parse('$_baseUrl/volume?val=$value')).timeout(_timeout);
    } catch (_) {}
  }

  // Керування LED (r, g, b: 0-255)
  static Future<void> setLed(int r, int g, int b) async {
    try {
      await http.get(Uri.parse('$_baseUrl/led?r=$r&g=$g&b=$b')).timeout(_timeout);
    } catch (_) {}
  }

  // Режим Bluetooth колонки
  static Future<bool> enableBtMode() async {
    try {
      final res = await http.post(Uri.parse('$_baseUrl/bt-mode')).timeout(_timeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // OTA Оновлення
  static Future<bool> updateFirmware(String filePath) async {
    try {
      var request = http.MultipartRequest('POST', Uri.parse('$_baseUrl/update'));
      request.files.add(await http.MultipartFile.fromPath('firmware', filePath));
      var res = await request.send().timeout(const Duration(seconds: 60));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<String> rollback() async {
    try {
      final res = await http.get(Uri.parse('$_baseUrl/rollback')).timeout(_timeout);
      return res.statusCode == 200 ? "OK" : "Error: ${res.body}";
    } catch (e) {
      return "Connection error";
    }
  }
}