import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../peer/services/hub_she_mind.dart';
import '../service_locator.dart';
import '../services/logger_service.dart';

/// 惜宝的长期记忆。正文存在主机上。
class SheMemoryScreen extends StatefulWidget {
  const SheMemoryScreen({super.key});

  @override
  State<SheMemoryScreen> createState() => _SheMemoryScreenState();
}

class _SheMemoryScreenState extends State<SheMemoryScreen> {
  final _controller = TextEditingController();
  var _loading = true;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final text = await getIt<HubSheMind>().longTermMemory();
      if (!mounted) return;
      setState(() {
        _controller.text = text;
        _loading = false;
      });
    } catch (error) {
      LoggerService()
          .warning('load she memory failed: $error', tag: 'SheMemory');
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLocalizations.of(context).sheMemory_loadFailed)),
      );
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await getIt<HubSheMind>().saveLongTermMemory(_controller.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).sheMemory_saved)),
      );
    } catch (error) {
      LoggerService()
          .warning('save she memory failed: $error', tag: 'SheMemory');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLocalizations.of(context).sheMemory_saveFailed)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).sheMemory_title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _controller,
                maxLines: null,
                expands: true,
                decoration: InputDecoration(
                  alignLabelWithHint: true,
                  labelText: AppLocalizations.of(context).sheMemory_label,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
      floatingActionButton: _loading
          ? null
          : FloatingActionButton.extended(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save),
              label: Text(AppLocalizations.of(context).common_save),
            ),
    );
  }
}
