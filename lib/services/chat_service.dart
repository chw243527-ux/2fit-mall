// chat_service.dart - Firestore 기반 채팅 서비스
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

class ChatServiceMessage {
  final String id;
  final String senderId;
  final String senderName;
  // chat_screen 호환 필드
  final String text;
  final String originalText;
  final bool isUser;
  final bool isAdmin;
  final DateTime time;
  final bool isSystem;
  final bool isRead;

  ChatServiceMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.text,
    String? originalText,
    required this.isUser,
    this.isAdmin = false,
    required this.time,
    this.isSystem = false,
    this.isRead = false,
  }) : originalText = originalText ?? text;

  String get message => text;
  DateTime get createdAt => time;

  factory ChatServiceMessage.fromMap(String id, Map<String, dynamic> data) {
    final isAdm = data['isAdmin'] as bool? ?? false;
    final isSys = data['isSystem'] as bool? ?? false;
    final msg = data['message'] as String? ?? data['text'] as String? ?? '';
    return ChatServiceMessage(
      id: id,
      senderId: data['senderId'] as String? ?? '',
      senderName: data['senderName'] as String? ?? '회원',
      text: msg,
      originalText: data['originalText'] as String? ?? msg,
      isUser: !isAdm && !isSys,
      isAdmin: isAdm,
      time: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      isSystem: isSys,
      isRead: data['isRead'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() => {
    'senderId': senderId,
    'senderName': senderName,
    'message': text,
    'text': text,
    'originalText': originalText,
    'isAdmin': isAdmin,
    'isSystem': isSystem,
    'createdAt': FieldValue.serverTimestamp(),
    'isRead': isRead,
  };
}

class ChatRoom {
  final String id;
  final String userId;
  final String userName;
  final String lastMessage;
  final DateTime lastMessageAt;
  final DateTime lastTime;
  final int unreadCount;
  final bool isActive;
  final String language;
  final bool isCompleted;
  final bool isBlocked;
  final bool isGroupOrder;

  ChatRoom({
    required this.id,
    required this.userId,
    required this.userName,
    this.lastMessage = '',
    required this.lastMessageAt,
    DateTime? lastTime,
    this.unreadCount = 0,
    this.isActive = true,
    this.language = 'ko',
    this.isCompleted = false,
    this.isBlocked = false,
    this.isGroupOrder = false,
  }) : lastTime = lastTime ?? lastMessageAt;

  factory ChatRoom.fromMap(String id, Map<String, dynamic> data) {
    final lastMessage = data['lastMessage'] as String? ?? '';
    final lastAt =
        (data['lastMessageAt'] as Timestamp?)?.toDate() ?? DateTime.now();
    return ChatRoom(
      id: id,
      userId: data['userId'] as String? ?? '',
      userName: data['userName'] as String? ?? '회원',
      lastMessage: lastMessage,
      lastMessageAt: lastAt,
      lastTime: lastAt,
      unreadCount: data['unreadCount'] as int? ?? 0,
      isActive: data['isActive'] as bool? ?? true,
      language: data['language'] as String? ?? 'ko',
      isCompleted: data['isCompleted'] as bool? ?? false,
      isBlocked: data['isBlocked'] as bool? ?? false,
      isGroupOrder:
          data['isGroupOrder'] as bool? ??
          lastMessage.startsWith('단체주문 상담을 요청합니다.'),
    );
  }
}

class ChatService {
  static final _db = FirebaseFirestore.instance;

  /// 채팅방 생성 또는 기존 방 반환 (roomId 반환)
  static Future<String> getOrCreateRoom({
    required String userId,
    required String userName,
    String language = 'ko',
  }) async {
    try {
      final roomRef = _db.collection('chat_rooms').doc(userId);
      final doc = await roomRef.get();
      if (!doc.exists) {
        await roomRef.set({
          'userId': userId,
          'userName': userName,
          'lastMessage': '',
          'lastMessageAt': FieldValue.serverTimestamp(),
          'unreadCount': 0,
          'isActive': true,
          'language': language,
          'isGroupOrder': false,
        });
      }
      return userId; // roomId = userId
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      rethrow;
    }
  }

  /// roomId 기반 메시지 스트림
  static Stream<List<ChatServiceMessage>> watchMessages(String roomId) {
    return _db
        .collection('chats')
        .doc(roomId)
        .collection('messages')
        // orderBy 제거 → 인덱스 불필요, 메모리에서 정렬
        .snapshots()
        .map((snap) {
          final msgs = snap.docs
              .map((d) => ChatServiceMessage.fromMap(d.id, d.data()))
              .toList();
          // 메모리에서 시간순 정렬
          msgs.sort((a, b) => a.time.compareTo(b.time));
          return msgs;
        })
        .handleError((e) {
          if (kDebugMode) debugPrint('client_operation_failed');
          return <ChatServiceMessage>[];
        });
  }

  /// 메시지 전송 (roomId 방식)
  static Future<void> sendMessage({
    String? roomId,
    String? userId,
    String? senderId, // chat_screen 호환
    required String senderName,
    String? message,
    String? text, // chat_screen 호환 (text 파라미터)
    bool isAdmin = false,
    bool? isUser, // chat_screen 호환 (isUser → isAdmin 역)
    String? originalText,
  }) async {
    final msg = message ?? text ?? '';
    final admin = isAdmin || (isUser == false);
    final targetId = roomId ?? userId ?? senderId ?? '';
    try {
      final batch = _db.batch();
      final msgRef = _db
          .collection('chats')
          .doc(targetId)
          .collection('messages')
          .doc();
      batch.set(msgRef, {
        'senderId': admin ? 'admin' : targetId,
        'senderName': admin ? 'NEXTR 고객센터' : senderName,
        'message': msg,
        'text': msg,
        'originalText': originalText ?? msg,
        'isAdmin': admin,
        'isSystem': false,
        'createdAt': FieldValue.serverTimestamp(),
        'isRead': false,
      });
      final roomRef = _db.collection('chat_rooms').doc(targetId);
      // 관리자 메시지: unreadCount 0 리셋 (읽음 처리)
      // 사용자 메시지: unreadCount +1 증가
      final Map<String, dynamic> roomUpdate = {
        'userId': targetId,
        'lastMessage': msg,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'isActive': true,
      };
      if (admin) {
        roomUpdate['unreadCount'] = 0; // 관리자가 답변하면 미읽음 초기화
      } else {
        roomUpdate['userName'] = senderName;
        roomUpdate['unreadCount'] = FieldValue.increment(1);
      }
      if (!admin && msg.startsWith('단체주문 상담을 요청합니다.')) {
        roomUpdate['isGroupOrder'] = true;
      }
      batch.set(roomRef, roomUpdate, SetOptions(merge: true));
      await batch.commit();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  /// 관리자 답변 (roomId 방식)
  static Future<void> adminReply({
    String? roomId,
    String? userId,
    String? text,
    String? message,
  }) async {
    final msg = text ?? message ?? '';
    final targetId = roomId ?? userId ?? '';
    await sendMessage(
      roomId: targetId,
      senderName: 'NEXTR 고객센터',
      message: msg,
      isAdmin: true,
    );
  }

  /// 고객 화면에서 표시할 자동 안내 답변. 관리자 권한을 위조하지 않습니다.
  static Future<void> systemReply({
    required String roomId,
    required String text,
  }) async {
    final msg = text.trim();
    if (msg.isEmpty) return;
    await _db.collection('chats').doc(roomId).collection('messages').add({
      'senderId': 'system',
      'senderName': 'NEXTR 고객센터',
      'message': msg,
      'text': msg,
      'originalText': msg,
      'isAdmin': false,
      'isSystem': true,
      'createdAt': FieldValue.serverTimestamp(),
      'isRead': true,
    });
  }

  static Stream<List<ChatRoom>> watchAllRooms() {
    return _db
        .collection('chat_rooms')
        .snapshots()
        .map((snap) {
          final rooms = snap.docs
              .map((d) => ChatRoom.fromMap(d.id, d.data()))
              .toList();
          rooms.sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
          return rooms;
        })
        .handleError((e) {
          if (kDebugMode) debugPrint('client_operation_failed');
          return <ChatRoom>[];
        });
  }

  static Stream<List<ChatRoom>> watchAllChatRooms() => watchAllRooms();

  static Future<void> markAsRead(String userId) async {
    try {
      final snap = await _db
          .collection('chats')
          .doc(userId)
          .collection('messages')
          .where('isRead', isEqualTo: false)
          .where('isAdmin', isEqualTo: false)
          .get();
      final batch = _db.batch();
      for (final doc in snap.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      batch.update(_db.collection('chat_rooms').doc(userId), {
        'unreadCount': 0,
      });
      await batch.commit();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  static Future<void> markMessagesAsRead(String userId) => markAsRead(userId);

  /// 채팅 상담 완료 처리
  static Future<void> completeRoom(
    String roomId, {
    String completedBy = 'user',
  }) async {
    try {
      await _db.collection('chat_rooms').doc(roomId).update({
        'isActive': false,
        'isCompleted': true,
        'completedAt': FieldValue.serverTimestamp(),
        'completedBy': completedBy,
      });
      // 완료 시스템 메시지 추가
      await _db.collection('chats').doc(roomId).collection('messages').add({
        'senderId': 'system',
        'senderName': '시스템',
        'message': completedBy == 'user'
            ? '상담이 종료되었습니다. 감사합니다!'
            : '관리자가 상담을 종료했습니다.',
        'text': completedBy == 'user'
            ? '상담이 종료되었습니다. 감사합니다!'
            : '관리자가 상담을 종료했습니다.',
        'originalText': completedBy == 'user'
            ? '상담이 종료되었습니다. 감사합니다!'
            : '관리자가 상담을 종료했습니다.',
        'isAdmin': false,
        'isSystem': true,
        'createdAt': FieldValue.serverTimestamp(),
        'isRead': true,
      });
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
    }
  }

  /// 채팅방 완료 여부 확인
  static Stream<bool> watchRoomCompleted(String roomId) {
    return _db
        .collection('chat_rooms')
        .doc(roomId)
        .snapshots()
        .map((doc) {
          if (!doc.exists) return false;
          return doc.data()?['isCompleted'] as bool? ?? false;
        })
        .handleError((_) => false);
  }

  static Future<int> getTotalUnreadCount() async {
    try {
      final snap = await _db.collection('chat_rooms').get();
      int total = 0;
      for (final doc in snap.docs) {
        total += (doc.data()['unreadCount'] as int? ?? 0);
      }
      return total;
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      return 0;
    }
  }

  static Stream<int> watchTotalUnreadCount() {
    return _db
        .collection('chat_rooms')
        .snapshots()
        .map((snap) {
          int total = 0;
          for (final doc in snap.docs) {
            total += (doc.data()['unreadCount'] as int? ?? 0);
          }
          return total;
        })
        .handleError((e) => 0);
  }

  /// 채팅방 삭제 (관리자)
  static Future<void> deleteRoom(String roomId) async {
    try {
      // 메시지 일괄 삭제
      final msgs = await _db
          .collection('chats')
          .doc(roomId)
          .collection('messages')
          .get();
      final batch = _db.batch();
      for (final doc in msgs.docs) {
        batch.delete(doc.reference);
      }
      batch.delete(_db.collection('chat_rooms').doc(roomId));
      batch.delete(_db.collection('chats').doc(roomId));
      await batch.commit();
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      rethrow;
    }
  }

  /// 사용자 차단 (채팅방 비활성화)
  static Future<void> blockUser(String roomId) async {
    try {
      await _db.collection('chat_rooms').doc(roomId).update({
        'isBlocked': true,
        'isActive': false,
        'blockedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      rethrow;
    }
  }

  /// 사용자 차단 해제
  static Future<void> unblockUser(String roomId) async {
    try {
      await _db.collection('chat_rooms').doc(roomId).update({
        'isBlocked': false,
        'isActive': true,
        'blockedAt': FieldValue.delete(),
      });
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      rethrow;
    }
  }

  /// 상담 완료 해제 (다시 진행 중으로)
  static Future<void> reopenRoom(String roomId) async {
    try {
      await _db.collection('chat_rooms').doc(roomId).update({
        'isActive': true,
        'isCompleted': false,
        'completedAt': FieldValue.delete(),
        'completedBy': FieldValue.delete(),
      });
    } catch (e) {
      if (kDebugMode) debugPrint('client_operation_failed');
      rethrow;
    }
  }
}

// 타입 앨리어스 (admin_screen 호환성)
typedef ChatRoomModel = ChatRoom;
typedef ChatMessageModel = ChatServiceMessage;
