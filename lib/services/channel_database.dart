import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/saved_channel.dart';

class ChannelDatabase {
  ChannelDatabase._();
  static final ChannelDatabase instance = ChannelDatabase._();
  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final directory = await getApplicationDocumentsDirectory();
    final path = '${directory.path}/chanbox_v1.db';
    _database = await openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE channels (
            youtube_id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            channel_url TEXT NOT NULL,
            image_path TEXT,
            category TEXT NOT NULL DEFAULT 'عام',
            note TEXT NOT NULL DEFAULT '',
            added_at INTEGER NOT NULL,
            is_favorite INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('CREATE INDEX idx_channels_title ON channels(title COLLATE NOCASE)');
        await db.execute('CREATE INDEX idx_channels_added ON channels(added_at DESC)');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE channels ADD COLUMN is_favorite INTEGER NOT NULL DEFAULT 0');
        }
      },
    );
    return _database!;
  }

  Future<List<SavedChannel>> all() async {
    final db = await database;
    final rows = await db.query('channels', orderBy: 'added_at DESC');
    return rows.map(SavedChannel.fromMap).toList();
  }

  Future<bool> contains(String youtubeId) async {
    final db = await database;
    final rows = await db.query('channels', columns: ['youtube_id'], where: 'youtube_id = ?', whereArgs: [youtubeId], limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> insert(SavedChannel channel) async {
    final db = await database;
    await db.insert('channels', channel.toMap(), conflictAlgorithm: ConflictAlgorithm.abort);
  }

  Future<void> update(SavedChannel channel) async {
    final db = await database;
    await db.update('channels', channel.toMap(), where: 'youtube_id = ?', whereArgs: [channel.youtubeId]);
  }

  Future<void> delete(String youtubeId) async {
    final db = await database;
    await db.delete('channels', where: 'youtube_id = ?', whereArgs: [youtubeId]);
  }

  Future<int> mergeBackup(List<SavedChannel> channels) async {
    final db = await database;
    var added = 0;
    await db.transaction((txn) async {
      for (final channel in channels) {
        final found = await txn.query('channels', columns: ['youtube_id'], where: 'youtube_id = ?', whereArgs: [channel.youtubeId], limit: 1);
        if (found.isNotEmpty) continue;
        await txn.insert('channels', channel.toMap());
        added++;
      }
    });
    return added;
  }
}
