import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:nfc_manager/nfc_manager.dart';
import '../services/suntoy_api.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isLoading = false;

  void _flash() async {
    FilePickerResult? result = await FilePicker.platform.pickFiles();
    if (result == null || result.files.single.path == null) return;

    if (!await _confirm("Оновити прошивку?")) return;

    setState(() => _isLoading = true);
    bool success = await SunToyApi.updateFirmware(result.files.single.path!);
    setState(() => _isLoading = false);
    
    _snack(success ? "Успішно! Перезапуск..." : "Помилка оновлення", !success);
  }

  void _rollback() async {
    if (!await _confirm("Повернути стару версію?")) return;
    String res = await SunToyApi.rollback();
    _snack(res == "OK" ? "Відкат успішний" : res, res != "OK");
  }

  void _scanNfc() async {
    bool avail = await NfcManager.instance.isAvailable();
    if (!avail) { _snack("NFC недоступний", true); return; }
    
    _snack("Піднесіть мітку...", false);
    
    try {
      await NfcManager.instance.startSession(
        pollingOptions: {
          NfcPollingOption.iso14443,
          NfcPollingOption.iso15693,
        },
        onDiscovered: (NfcTag tag) async {
          var id = tag.data.toString().length > 20 
              ? "Data Read OK" 
              : tag.data.toString();
              
          _snack("Мітку знайдено! ($id)", false);
          NfcManager.instance.stopSession();
        },
      );
    } catch (e) {
      _snack("Старт NFC не вдався: $e", true);
    }
  }
  
  Future<bool> _confirm(String title) async {
    return await showDialog(
      context: context, 
      builder: (ctx) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Ні")),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("Так")),
        ],
      )
    ) ?? false;
  }

  void _snack(String t, bool err) {
    if(!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t), 
      backgroundColor: err ? Colors.redAccent : Colors.green,
      duration: const Duration(seconds: 2),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Система")),
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text("ПРОШИВКА", style: TextStyle(color: Colors.grey, fontSize: 12)),
              const SizedBox(height: 10),
              ListTile(
                title: const Text("Оновлення (OTA)"),
                subtitle: const Text("Завантажити .bin файл"),
                leading: const Icon(Icons.system_update, color: Colors.blue),
                onTap: _flash,
              ),
              ListTile(
                title: const Text("Відкат (Rollback)"),
                subtitle: const Text("Повернути попередню версію"),
                leading: const Icon(Icons.history, color: Colors.orange),
                onTap: _rollback,
              ),
              
              const Divider(height: 40),
              const Text("ДІАГНОСТИКА", style: TextStyle(color: Colors.grey, fontSize: 12)),
              const SizedBox(height: 10),
              
              ListTile(
                title: const Text("Діагностика NFC"),
                subtitle: const Text("Перевірити роботу чіпа"),
                leading: const Icon(Icons.nfc, color: Colors.green),
                onTap: _scanNfc,
              ),
            ],
          ),
    );
  }
}