import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class StateDatabase {
  static Database? _database;

  static Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  static Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final pathString = join(dbPath, 'app.db');

    return await openDatabase(
      pathString,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE app_state (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            state_key TEXT NOT NULL UNIQUE,
            state_value TEXT NOT NULL,
            last_updated INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  static Future<void> saveState(String key, String value) async {
    final db = await database;
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.insert(
      'app_state',
      {
        'state_key': key,
        'state_value': value,
        'last_updated': timestamp,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<String?> getState(String key) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'app_state',
      where: 'state_key = ?',
      whereArgs: [key],
    );
    if (maps.isNotEmpty) {
      return maps.first['state_value'] as String;
    }
    return null;
  }

  static Future<void> clearAll() async {
    final db = await database;
    await db.delete('app_state');
  }
}
