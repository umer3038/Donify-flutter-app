import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'remote_api.dart';

/// Firestore implementation of [RemoteApi].
///
/// Layout:
/// Root collections named by [collectionNames] (for example
/// `donify_ngo_requests/<entityId>`).
///
/// Each document contains the complete SQLite row, an ISO-8601 `updated_at`
/// (last-write-wins), `entity_id`, `deleted_at` (tombstone) and a
/// `server_updated_at` field for auditing clock skew.
class FirestoreRemoteApi implements RemoteApi {
  FirestoreRemoteApi({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const List<String> entityOrder = [
    'user',
    'user_directory',
    'ngo',
    'ngo_request',
    'schedule',
    'donation',
    'auto_rule',
    'match',
    'notification',
    'audit_log',
    'cooldown',
    'matching_config',
  ];

  /// Firestore collection for each entity type. Plural names keep the
  /// console readable and match `firestore.rules`.
  static const Map<String, String> collectionNames = {
    'user': 'donify_users',
    'user_directory': 'donify_user_directory',
    'ngo': 'donify_ngos',
    'ngo_request': 'donify_ngo_requests',
    'donation': 'donify_donations',
    'schedule': 'donify_schedules',
    'auto_rule': 'donify_auto_rules',
    'match': 'donify_matches',
    'notification': 'donify_notifications',
    'audit_log': 'donify_audit_logs',
    'cooldown': 'donify_cooldowns',
    'matching_config': 'donify_matching_config',
  };

  @override
  bool get isConfigured => true;

  /// Firestore rules require a signed-in user, so writes wait for sign-in.
  @override
  bool get isReady => FirebaseAuth.instance.currentUser != null;

  @override
  String? get currentUserId => FirebaseAuth.instance.currentUser?.uid;

  @override
  Stream<bool> get readyChanges =>
      FirebaseAuth.instance.authStateChanges().map((user) => user != null);

  CollectionReference<Map<String, dynamic>> _collection(String entityType) =>
      _firestore.collection(
        collectionNames[entityType] ?? 'donify_$entityType',
      );

  DocumentReference<Map<String, dynamic>> _doc(
    String entityType,
    String entityId,
  ) => _collection(entityType).doc(_safeId(entityId));

  static String _safeId(String id) => id.replaceAll('/', '_');

  /// Firestore compares `updated_at` as text, so every new document uses the
  /// same UTC form. A local ISO string and a UTC string would not sort the same
  /// way, and an incremental pull could then skip a row.
  static String _utcIso(Object? value) {
    final parsed = DateTime.tryParse('${value ?? ''}');
    return (parsed ?? DateTime.now()).toUtc().toIso8601String();
  }

  @override
  Future<void> push(SyncOperation operation) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final doc = _doc(operation.entityType, operation.entityId);
    if (operation.isDelete) {
      await doc.set({
        'entity_id': operation.entityId,
        'updated_at': now,
        'deleted_at': now,
        'server_updated_at': FieldValue.serverTimestamp(),
      });
      return;
    }
    final payload = <String, Object?>{
      ...operation.payload,
      'entity_id': operation.entityId,
      'updated_at': _utcIso(
        operation.payload['updated_at'] ?? operation.createdAt,
      ),
      'deleted_at': null,
      'server_updated_at': FieldValue.serverTimestamp(),
    };
    await doc.set(payload);
  }

  @override
  Future<List<Map<String, Object?>>> pull({
    required String entityType,
    DateTime? since,
    bool allUsers = true,
    String? ownUserId,
  }) async {
    // Firestore rules only allow a non-administrator to read their own profile
    // document, so never query the whole users collection for them. The own
    // document is fetched in full every pass and merged by last-write-wins.
    if (entityType == 'user' && !allUsers) {
      return _pullOwnProfile(ownUserId);
    }
    Query<Map<String, dynamic>> query = _collection(entityType);
    if (since != null) {
      query = query.where(
        'updated_at',
        isGreaterThan: since.toUtc().toIso8601String(),
      );
    }
    final snapshot = await query.get();
    return [
      for (final doc in snapshot.docs)
        {...doc.data(), 'entity_id': doc.id, 'entity_type': entityType},
    ];
  }

  Future<List<Map<String, Object?>>> _pullOwnProfile(String? ownUserId) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const [];
    final documentId = (ownUserId == null || ownUserId.isEmpty)
        ? uid
        : ownUserId;
    final snapshot = await _doc('user', documentId).get();
    var data = snapshot.data();
    var resolvedId = documentId;
    if (data == null && documentId != uid) {
      // Offline-created accounts linked later can also exist under the Firebase
      // uid; accept whichever document the server holds.
      final fallback = await _doc('user', uid).get();
      data = fallback.data();
      resolvedId = fallback.id;
    }
    if (data == null) {
      try {
        // A legacy profile keeps its local id and is linked through
        // `firebase_uid`; the rules allow this exact lookup once linked.
        final linked = await _collection('user')
            .where('firebase_uid', isEqualTo: uid)
            .limit(1)
            .get();
        if (linked.docs.isNotEmpty) {
          data = linked.docs.first.data();
          resolvedId = linked.docs.first.id;
        }
      } catch (_) {
        // Unlinked legacy profiles may stay unreadable by rule; the local
        // mirror remains the source of truth on this device.
      }
    }
    if (data == null) return const [];
    return [
      {...data, 'entity_id': resolvedId, 'entity_type': 'user'},
    ];
  }

  @override
  Future<Map<String, Object?>?> fetch({
    required String entityType,
    required String entityId,
  }) async {
    final snapshot = await _doc(entityType, entityId).get();
    final data = snapshot.data();
    if (data == null) return null;
    return {...data, 'entity_id': entityId, 'entity_type': entityType};
  }

  @override
  Future<Map<String, Object?>?> fetchWhere({
    required String entityType,
    required String field,
    required Object? value,
  }) async {
    final snapshot = await _collection(entityType)
        .where(field, isEqualTo: value)
        .limit(1)
        .get();
    if (snapshot.docs.isEmpty) return null;
    final doc = snapshot.docs.first;
    return {...doc.data(), 'entity_id': doc.id, 'entity_type': entityType};
  }

  @override
  Stream<RemoteChange> watchChanges({bool allUsers = true, String? ownUserId}) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (!allUsers && uid == null) return const Stream<RemoteChange>.empty();
    late final StreamController<RemoteChange> controller;
    final subscriptions = <StreamSubscription<dynamic>>[];

    void emitOwnProfile(DocumentSnapshot<Map<String, dynamic>> snapshot) {
      final data = snapshot.data();
      if (data == null || controller.isClosed) return;
      final deletedAt = data['deleted_at'];
      controller.add(
        RemoteChange(
          entityType: 'user',
          entityId: '${data['entity_id'] ?? snapshot.id}',
          data: Map<String, Object?>.from(data),
          updatedAt: DateTime.tryParse(
            '${deletedAt ?? data['updated_at'] ?? ''}',
          )?.toLocal(),
          deleted: deletedAt != null,
        ),
      );
    }

    void emit(String entityType, QuerySnapshot<Map<String, dynamic>> snapshot) {
      for (final change in snapshot.docChanges) {
        if (change.doc.metadata.hasPendingWrites) continue;
        final data = change.doc.data() ?? const <String, dynamic>{};
        final deletedAt = data['deleted_at'];
        final deleted =
            change.type == DocumentChangeType.removed || deletedAt != null;
        final updatedAt = DateTime.tryParse(
          '${deletedAt ?? data['updated_at'] ?? ''}',
        );
        controller.add(
          RemoteChange(
            entityType: entityType,
            entityId: '${data['entity_id'] ?? change.doc.id}',
            data: Map<String, Object?>.from(data),
            updatedAt: updatedAt?.toLocal(),
            deleted: deleted,
          ),
        );
      }
    }

    controller = StreamController<RemoteChange>(
      onListen: () {
        for (final entityType in entityOrder) {
          // Only the users collection is restricted by the security rules.
          // Every other collection stays live for all signed-in members; a
          // non-administrator listens to just their own profile document.
          if (entityType == 'user' && !allUsers) {
            final documentId = (ownUserId == null || ownUserId.isEmpty)
                ? uid!
                : ownUserId;
            subscriptions.add(
              _doc('user', documentId).snapshots().listen(
                emitOwnProfile,
                onError: (Object error, StackTrace stack) {
                  if (!controller.isClosed) {
                    controller.addError(error, stack);
                  }
                },
              ),
            );
            continue;
          }
          subscriptions.add(
            _collection(entityType).snapshots().listen(
              (snapshot) => emit(entityType, snapshot),
              onError: (Object error, StackTrace stack) {
                if (!controller.isClosed) {
                  controller.addError(error, stack);
                }
              },
            ),
          );
        }
      },
      onCancel: () async {
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
      },
    );
    return controller.stream;
  }

  @override
  Future<bool> claimAdministratorBootstrap() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;

    final doc = _firestore.collection('donify_meta').doc('bootstrap');
    // A Firestore call made immediately after `createUserWithEmailAndPassword`
    // can be rejected until the new auth token propagates, so retry briefly.
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        final existing = await doc.get();
        if (existing.exists) {
          return existing.data()?['admin_uid'] == user.uid;
        }
        // `create` is only permitted while the document does not exist, so two
        // devices racing for the first administrator cannot both win.
        await doc.set({
          'admin_uid': user.uid,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
        return true;
      } on FirebaseException catch (error) {
        if (error.code != 'permission-denied' &&
            error.code != 'unavailable' &&
            error.code != 'deadline-exceeded') {
          return false;
        }
      } catch (_) {
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }

    // The write may have succeeded even if the response was lost. Re-read once
    // so a legitimate owner can retry without being locked out.
    try {
      final after = await doc.get();
      return after.data()?['admin_uid'] == user.uid;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> administratorExists() async {
    try {
      // The bootstrap document is readable without a session so a new device
      // can tell that the workspace is already claimed before signing in.
      final doc = await _firestore
          .collection('donify_meta')
          .doc('bootstrap')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      final uid = doc.data()?['admin_uid'];
      return doc.exists && uid is String && uid.isNotEmpty;
    } catch (_) {
      // A network or rules failure must not block the local first-run flow.
      return false;
    }
  }

  @override
  Future<void> close() async {}
}
