import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/params.dart';

class SavedProject {
  final String name;
  final DateTime created;
  final ForgeParams params;
  const SavedProject(this.name, this.created, this.params);

  Map<String, dynamic> toJson() => {
        'name': name,
        'created': created.toIso8601String(),
        'params': params.toJson(),
      };

  static SavedProject? fromJson(dynamic j) {
    if (j is! Map<String, dynamic>) return null;
    final p = j['params'];
    if (p is! Map<String, dynamic>) return null;
    return SavedProject(
      j['name'] is String ? j['name'] as String : 'untitled',
      DateTime.tryParse(j['created'] is String ? j['created'] as String : '') ?? DateTime.now(),
      ForgeParams.fromJson(p),
    );
  }
}

/// Saved projects (settings only) kept on the device. Works on every platform.
class ProjectsStore {
  static const _key = 'forge_projects_v1';

  Future<List<SavedProject>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return list.map(SavedProject.fromJson).whereType<SavedProject>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _write(List<SavedProject> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  Future<void> add(String name, ForgeParams params) async {
    final items = await load();
    items.insert(0, SavedProject(name, DateTime.now(), params));
    await _write(items);
  }

  Future<void> remove(SavedProject project) async {
    final items = await load();
    items.removeWhere((e) => e.created == project.created && e.name == project.name);
    await _write(items);
  }
}
