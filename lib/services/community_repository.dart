import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';
import '../models/charger.dart';
import 'http_util.dart';
import 'local_store.dart';

/// Community-added chargers: users submit, the owner reviews and publishes.
///
/// Two implementations share this contract:
///  * [LocalCommunityRepository] — works today, stores everything on the
///    device (owner review happens on the owner's phone).
///  * [FirestoreCommunityRepository] — shared across all users. Switches on
///    automatically when the app is built with
///    `--dart-define=FIREBASE_PROJECT_ID=… --dart-define=FIREBASE_API_KEY=…`
///    (see README → "Connecting Firebase").
abstract class CommunityRepository {
  factory CommunityRepository.create() =>
      AppConfig.hasFirebase ? FirestoreCommunityRepository() : LocalCommunityRepository();

  /// True when submissions reach other users (a backend is connected).
  bool get isShared;
  bool get isOwner;

  /// Local mode only: the owner hasn't chosen a PIN yet.
  bool get ownerNeedsSetup;

  Future<void> init();
  Future<List<Charger>> fetchApproved();
  Future<List<Submission>> fetchMine();
  Future<List<Submission>> fetchPending();
  Future<Submission> submit(Charger c);
  Future<Charger> publish(Charger c);
  Future<void> approve(Submission s);
  Future<void> reject(Submission s);
  Future<void> remove(Charger c);

  /// Local: `secret` is the owner PIN (first use sets it).
  /// Firebase: `id` is the owner email, `secret` the password.
  Future<bool> ownerSignIn(String id, String secret);
  Future<void> ownerSignOut();
}

String newId(String prefix) {
  final r = Random.secure();
  final s = List.generate(10, (_) => 'abcdefghijkmnpqrstuvwxyz23456789'[r.nextInt(32)]).join();
  return '$prefix-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}$s';
}

// ===================================================================== local

class LocalCommunityRepository implements CommunityRepository {
  final _file = JsonFile('community_v1.json');
  SharedPreferences? _prefs;
  List<Charger> _approved = [];
  List<Submission> _subs = [];
  bool _owner = false;

  @override
  bool get isShared => false;
  @override
  bool get isOwner => _owner;
  @override
  bool get ownerNeedsSetup => (_prefs?.getString('ownerPinHash') ?? '').isEmpty;

  @override
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _owner = _prefs?.getBool('ownerSignedIn') ?? false;
    final raw = await _file.read();
    if (raw is Map) {
      _approved = [
        for (final e in (raw['approved'] as List? ?? const [])) Charger.fromJson((e as Map).cast<String, dynamic>()),
      ];
      _subs = [
        for (final e in (raw['submissions'] as List? ?? const [])) Submission.fromJson((e as Map).cast<String, dynamic>()),
      ];
    }
  }

  Future<void> _save() => _file.write({
        'approved': _approved.map((c) => c.toJson()).toList(),
        'submissions': _subs.map((s) => s.toJson()).toList(),
      });

  @override
  Future<List<Charger>> fetchApproved() async => List.of(_approved);
  @override
  Future<List<Submission>> fetchMine() async => List.of(_subs);
  @override
  Future<List<Submission>> fetchPending() async => _subs.where((s) => s.status == SubmissionStatus.pending).toList();

  @override
  Future<Submission> submit(Charger c) async {
    final s = Submission(
      id: newId('sub'),
      charger: c.copyWith(origin: ChargerOrigin.pending),
      submittedAt: DateTime.now(),
      submitter: 'this device',
    );
    _subs = [s, ..._subs];
    await _save();
    return s;
  }

  @override
  Future<Charger> publish(Charger c) async {
    final out = c.copyWith(id: c.id.startsWith('own-') ? c.id : newId('own'), origin: ChargerOrigin.owner);
    _approved = [out, ..._approved.where((a) => a.id != out.id)];
    await _save();
    return out;
  }

  @override
  Future<void> approve(Submission s) async {
    final c = s.charger.copyWith(id: 'com-${s.id}', origin: ChargerOrigin.community);
    _approved = [c, ..._approved.where((a) => a.id != c.id)];
    _subs = [for (final x in _subs) x.id == s.id ? x.copyWith(status: SubmissionStatus.approved) : x];
    await _save();
  }

  @override
  Future<void> reject(Submission s) async {
    _subs = [for (final x in _subs) x.id == s.id ? x.copyWith(status: SubmissionStatus.rejected) : x];
    await _save();
  }

  @override
  Future<void> remove(Charger c) async {
    _approved = _approved.where((a) => a.id != c.id).toList();
    await _save();
  }

  String _hash(String pin) => sha256.convert(utf8.encode('volt-owner:$pin')).toString();

  @override
  Future<bool> ownerSignIn(String id, String secret) async {
    final p = _prefs!;
    final stored = p.getString('ownerPinHash') ?? '';
    if (stored.isEmpty) {
      if (secret.length < 4) return false;
      await p.setString('ownerPinHash', _hash(secret));
    } else if (stored != _hash(secret)) {
      return false;
    }
    _owner = true;
    await p.setBool('ownerSignedIn', true);
    return true;
  }

  @override
  Future<void> ownerSignOut() async {
    _owner = false;
    await _prefs?.setBool('ownerSignedIn', false);
  }
}

// ================================================================= firestore

/// Firestore over its REST API (no native Firebase SDK needed), with
/// Firebase Auth REST: anonymous accounts for users, email/password for the
/// owner. Security rules live in `firebase/firestore.rules`.
class FirestoreCommunityRepository implements CommunityRepository {
  static const _authBase = 'https://identitytoolkit.googleapis.com/v1/accounts';
  String get _db =>
      'https://firestore.googleapis.com/v1/projects/${AppConfig.firebaseProjectId}/databases/(default)/documents';

  SharedPreferences? _prefs;
  String? _idToken;
  String? _refresh;
  String? _uid;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);
  bool _owner = false;

  @override
  bool get isShared => true;
  @override
  bool get isOwner => _owner;
  @override
  bool get ownerNeedsSetup => false;

  @override
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _refresh = _prefs!.getString('fbRefresh');
    _uid = _prefs!.getString('fbUid');
    _owner = _prefs!.getBool('fbOwner') ?? false;
  }

  Future<String> _token() async {
    if (_idToken != null && DateTime.now().isBefore(_expires)) return _idToken!;
    if (_refresh != null) {
      final res = await http.post(
        Uri.parse('https://securetoken.googleapis.com/v1/token?key=${AppConfig.firebaseApiKey}'),
        body: {'grant_type': 'refresh_token', 'refresh_token': _refresh!},
      );
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        _setSession(j['id_token'] as String, j['refresh_token'] as String, j['user_id'] as String, j['expires_in']);
        return _idToken!;
      }
    }
    // First launch: anonymous account so submissions can be tied to a device.
    final j = await _authPost('signUp', {'returnSecureToken': true});
    _setSession(j['idToken'] as String, j['refreshToken'] as String, j['localId'] as String, j['expiresIn']);
    _owner = false;
    await _prefs!.setBool('fbOwner', false);
    return _idToken!;
  }

  void _setSession(String id, String refresh, String uid, Object? expiresIn) {
    _idToken = id;
    _refresh = refresh;
    _uid = uid;
    _expires = DateTime.now().add(Duration(seconds: (int.tryParse('$expiresIn') ?? 3600) - 120));
    _prefs!.setString('fbRefresh', refresh);
    _prefs!.setString('fbUid', uid);
  }

  Future<Map<String, dynamic>> _authPost(String action, Map<String, dynamic> body) async {
    final res = await http.post(
      Uri.parse('$_authBase:$action?key=${AppConfig.firebaseApiKey}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (res.statusCode != 200) throw NetworkException('Sign-in failed (${res.statusCode})');
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<dynamic> _req(String method, String path, {Object? body, bool auth = true}) async {
    final headers = {'Content-Type': 'application/json', if (auth) 'Authorization': 'Bearer ${await _token()}'};
    final uri = Uri.parse(path.startsWith('http') ? path : '$_db/$path');
    final req = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(await req.send()).timeout(const Duration(seconds: 20));
    if (res.statusCode >= 300) throw NetworkException('Server error ${res.statusCode}');
    return res.body.isEmpty ? null : jsonDecode(res.body);
  }

  Map<String, dynamic> _fields(Charger c, {String? status, String? uid}) => {
        'fields': {
          'data': {'stringValue': jsonEncode(c.toJson())},
          if (status != null) 'status': {'stringValue': status},
          if (uid != null) 'uid': {'stringValue': uid},
          'at': {'timestampValue': DateTime.now().toUtc().toIso8601String()},
        },
      };

  Charger _charger(Map<String, dynamic> doc, ChargerOrigin origin) {
    final f = doc['fields'] as Map<String, dynamic>;
    final c = Charger.fromJson(jsonDecode(f['data']['stringValue'] as String) as Map<String, dynamic>);
    return c.copyWith(id: (doc['name'] as String).split('/').last, origin: origin == ChargerOrigin.pending ? origin : c.origin);
  }

  Submission _submission(Map<String, dynamic> doc) {
    final f = doc['fields'] as Map<String, dynamic>;
    return Submission(
      id: (doc['name'] as String).split('/').last,
      charger: _charger(doc, ChargerOrigin.pending),
      submittedAt: DateTime.tryParse(f['at']?['timestampValue'] as String? ?? '') ?? DateTime.now(),
      status: SubmissionStatus.values.firstWhere((s) => s.name == f['status']?['stringValue'], orElse: () => SubmissionStatus.pending),
      submitter: f['uid']?['stringValue'] as String?,
    );
  }

  @override
  Future<List<Charger>> fetchApproved() async {
    final out = <Charger>[];
    String? page;
    do {
      final j = await _req('GET', 'chargers?pageSize=300${page != null ? '&pageToken=$page' : ''}', auth: false) as Map?;
      for (final d in (j?['documents'] as List? ?? const [])) {
        out.add(_charger((d as Map).cast<String, dynamic>(), ChargerOrigin.community));
      }
      page = j?['nextPageToken'] as String?;
    } while (page != null && out.length < 5000);
    return out;
  }

  Future<List<Submission>> _query(List<Map<String, dynamic>> filters) async {
    final res = await _req('POST', '$_db:runQuery', body: {
      'structuredQuery': {
        'from': [
          {'collectionId': 'submissions'},
        ],
        'where': filters.length == 1 ? filters.first : {'compositeFilter': {'op': 'AND', 'filters': filters}},
        'limit': 300,
      },
    }) as List;
    return [
      for (final r in res)
        if ((r as Map)['document'] != null) _submission((r['document'] as Map).cast<String, dynamic>()),
    ];
  }

  Map<String, dynamic> _eq(String field, String value) => {
        'fieldFilter': {'field': {'fieldPath': field}, 'op': 'EQUAL', 'value': {'stringValue': value}},
      };

  @override
  Future<List<Submission>> fetchMine() async {
    await _token();
    return _query([_eq('uid', _uid!)]);
  }

  @override
  Future<List<Submission>> fetchPending() => _query([_eq('status', 'pending')]);

  @override
  Future<Submission> submit(Charger c) async {
    await _token();
    final id = newId('sub');
    final pending = c.copyWith(origin: ChargerOrigin.pending);
    await _req('POST', 'submissions?documentId=$id', body: _fields(pending, status: 'pending', uid: _uid));
    return Submission(id: id, charger: pending, submittedAt: DateTime.now(), submitter: _uid);
  }

  @override
  Future<Charger> publish(Charger c) async {
    final out = c.copyWith(id: c.id.startsWith('own-') ? c.id : newId('own'), origin: ChargerOrigin.owner);
    await _req('PATCH', 'chargers/${out.id}', body: _fields(out));
    return out;
  }

  @override
  Future<void> approve(Submission s) async {
    final c = s.charger.copyWith(id: 'com-${s.id}', origin: ChargerOrigin.community);
    await _req('PATCH', 'chargers/${c.id}', body: _fields(c));
    await _req('PATCH', 'submissions/${s.id}?updateMask.fieldPaths=status', body: {
      'fields': {'status': {'stringValue': 'approved'}},
    });
  }

  @override
  Future<void> reject(Submission s) => _req('PATCH', 'submissions/${s.id}?updateMask.fieldPaths=status', body: {
        'fields': {'status': {'stringValue': 'rejected'}},
      });

  @override
  Future<void> remove(Charger c) => _req('DELETE', 'chargers/${c.id}');

  @override
  Future<bool> ownerSignIn(String id, String secret) async {
    try {
      final j = await _authPost('signInWithPassword', {'email': id, 'password': secret, 'returnSecureToken': true});
      _setSession(j['idToken'] as String, j['refreshToken'] as String, j['localId'] as String, j['expiresIn']);
      _owner = true;
      await _prefs!.setBool('fbOwner', true);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> ownerSignOut() async {
    _idToken = null;
    _refresh = null;
    _owner = false;
    await _prefs!.remove('fbRefresh');
    await _prefs!.setBool('fbOwner', false);
  }
}
