import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../styles/app_styles.dart';
import 'providers.dart';

const _themeModeKey = 'theme_mode';

/// Persisted light/dark/system preference. Stored in the local SQLite mirror so
/// it survives restarts and works offline like the rest of the app.
final themeModeProvider = AsyncNotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

class ThemeModeController extends AsyncNotifier<ThemeMode> {
  @override
  Future<ThemeMode> build() async {
    final database = ref.read(databaseProvider);
    final rows = await database.db.query(
      'app_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_themeModeKey],
      limit: 1,
    );
    if (rows.isEmpty) return ThemeMode.system;
    return switch (rows.first['value'] as String?) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> setMode(ThemeMode mode) async {
    state = AsyncData(mode);
    final database = ref.read(databaseProvider);
    await database.db.insert('app_meta', {
      'key': _themeModeKey,
      'value': mode.name,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// A compact light/dark/system picker used from the account menu.
Future<void> showAppearanceSheet(BuildContext context, WidgetRef ref) async {
  final current = ref.read(themeModeProvider).value ?? ThemeMode.system;
  final selected = await showModalBottomSheet<ThemeMode>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final palette = sheetContext.palette;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Appearance',
                style: sheetContext.text.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Choose how Donify looks on this device.',
                style: TextStyle(color: palette.textLight, fontSize: 13),
              ),
              const SizedBox(height: 12),
              for (final option in const [
                (ThemeMode.system, 'System', 'Follow your device setting'),
                (ThemeMode.light, 'Light', 'Bright surfaces, high clarity'),
                (ThemeMode.dark, 'Dark', 'Easy on the eyes at night'),
              ])
                ListTile(
                  onTap: () => Navigator.of(sheetContext).pop(option.$1),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: current == option.$1
                          ? palette.primarySoft
                          : palette.surfaceAlt,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      switch (option.$1) {
                        ThemeMode.system => Icons.brightness_auto_outlined,
                        ThemeMode.light => Icons.light_mode_outlined,
                        ThemeMode.dark => Icons.dark_mode_outlined,
                      },
                      size: 19,
                      color: current == option.$1
                          ? palette.primary
                          : palette.textLight,
                    ),
                  ),
                  title: Text(
                    option.$2,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(option.$3),
                  trailing: current == option.$1
                      ? Icon(Icons.check_circle, color: palette.primary, size: 20)
                      : null,
                ),
            ],
          ),
        ),
      );
    },
  );
  if (selected != null) {
    await ref.read(themeModeProvider.notifier).setMode(selected);
  }
}
