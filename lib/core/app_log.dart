import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../features/business_api.dart';
import 'client_analytics.dart';

class AppLog {
  static const _uploadEnabled = bool.fromEnvironment('DIAGNOSTICS_UPLOAD');
  static Database? _db;

  static Future<void> initialize() async {
    final previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      error('flutter_error', details.exception);
      previousFlutter?.call(details);
    };
    final previousPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (exception, stack) {
      error('unhandled_error', exception);
      return previousPlatform?.call(exception, stack) ?? false;
    };
    try {
      _db = await openDatabase(
        'diagnostics.sqlite',
        version: 2,
        onUpgrade: (db, _, _) =>
            db.execute("ALTER TABLE log ADD COLUMN report_id TEXT"),
        onCreate: (db, _) => db.execute(
          'CREATE TABLE log (id INTEGER PRIMARY KEY, time TEXT, level TEXT, name TEXT, detail TEXT, report_id TEXT)',
        ),
      );
    } catch (e) {
      error('diagnostics_open_failed', e);
    }
    ClientAnalytics.start();
    event('app_start');
  }

  static void event(String name, [String detail = '']) {
    _record('event', name, detail);
    unawaited(
      ClientAnalytics.send(name, {
        if (name == 'screen_view') 'route': detail,
        if (name == 'paywall_view') 'entry': detail,
      }),
    );
  }

  static void error(String name, Object error) =>
      _record('error', name, error.runtimeType.toString());

  static void _record(String level, String name, String detail) {
    developer.log(
      '$name $detail',
      name: 'picpic.$level',
      level: level == 'error' ? 1000 : 800,
    );
    final db = _db;
    if (db == null) return;
    unawaited(_persist(db, level, name, detail));
  }

  static Future<void> _persist(
    Database db,
    String level,
    String name,
    String detail,
  ) async {
    try {
      final batch = db.batch();
      batch.insert('log', {
        if (_uploadEnabled) 'report_id': const Uuid().v4(),
        'time': DateTime.now().toUtc().toIso8601String(),
        'level': level,
        'name': name,
        'detail': detail,
      });
      batch.execute(
        'DELETE FROM log WHERE id <= (SELECT id FROM log ORDER BY id DESC LIMIT 1 OFFSET 500)',
      );
      await batch.commit(noResult: true);
    } catch (e) {
      developer.log('diagnostics_write_failed', name: 'picpic.error');
    }
  }

  static BusinessApi? _api;
  static Timer? _timer;
  static bool _uploading = false;

  static void attach(BusinessApi? api) {
    _timer?.cancel();
    _api = _uploadEnabled ? api : null;
    if (_api == null || _db == null) return;
    unawaited(_flush());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _flush());
  }

  static Future<void> _flush() async {
    final db = _db;
    final api = _api;
    if (_uploading || db == null || api == null) return;
    _uploading = true;
    try {
      while (identical(api, _api)) {
        final rows = await db.query(
          'log',
          columns: ['report_id', 'time', 'level', 'name', 'detail'],
          where: 'report_id IS NOT NULL',
          orderBy: 'id',
          limit: 50,
        );
        if (rows.isEmpty) break;
        await api.reportDiagnostics(rows);
        final batch = db.batch();
        for (final row in rows) {
          batch.update(
            'log',
            {'report_id': null},
            where: 'report_id = ?',
            whereArgs: [row['report_id']],
          );
        }
        await batch.commit(noResult: true);
      }
    } catch (_) {
      developer.log('diagnostics_upload_deferred', name: 'picpic.error');
    } finally {
      _uploading = false;
    }
  }

  static Future<List<Map<String, Object?>>> recent() async {
    final db = _db;
    if (db == null) throw StateError('Diagnostics unavailable');
    return db.query('log', orderBy: 'id DESC', limit: 100);
  }
}
