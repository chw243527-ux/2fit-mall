import 'package:material_ui/material_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../utils/theme.dart';
import '../../utils/constants.dart';
import '../../utils/app_localizations.dart';
import '../../providers/providers.dart';
import '../../services/notification_service.dart';
import '../../services/chat_service.dart';
import '../../services/email_service.dart';
import '../../services/guest_inquiry_storage.dart';
import '../../utils/navigation_helper.dart';
import '../../widgets/overseas_rate_sheet.dart';
import 'guest_inquiry_history_screen.dart';

class ChatMessage {
  final String text;
  final String originalText; // 원문 (번역 전 텍스트)
  final bool isUser;
  final DateTime time;
  final bool isSystem;
  bool showOriginal; // 원문 보기 토글
  final bool showRateSheet; // 해외배송비 요금표 버튼 표시 여부

  ChatMessage({
    required this.text,
    String? originalText,
    required this.isUser,
    required this.time,
    this.isSystem = false,
    this.showOriginal = false,
    this.showRateSheet = false,
  }) : originalText = originalText ?? text;
}

class ChatScreen extends StatefulWidget {
  /// 상품 상세페이지에서 상담을 시작할 때 채팅방에 자동 전송할 첫 메시지입니다.
  final String? initialMessage;

  const ChatScreen({super.key, this.initialMessage});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  // 기존 내부 채팅 코드는 관리자 이전 데이터 호환을 위해 남겨두되 고객 화면에는 노출하지 않습니다.
  static const bool _useKakaoChannelOnly = true;
  static const _guestNameKey = 'guest_inquiry_name';
  static const _guestPhoneKey = 'guest_inquiry_phone';
  static const _guestEmailKey = 'guest_inquiry_email';
  static const _guestAutoCompleteNotice =
      '다음 문의 시 자동으로 입력됩니다. 자동완성 정보는 언제든 삭제할 수 있습니다.';
  static const _guestStorageOptions = AndroidOptions(
    encryptedSharedPreferences: true,
  );
  final FlutterSecureStorage _guestSecureStorage = const FlutterSecureStorage();
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<ChatMessage> _messages = [];
  final bool _isTyping = false;
  // ignore: unused_field
  final bool _showFaq = true;
  bool _faqExpanded = true;
  bool _isChatCompleted = false; // 상담 완료 여부
  bool _initialMessageSent = false;
  bool _isOpeningKakao = false;
  bool _showPassword = false;

  // ── Firestore 실시간 채팅
  String? _roomId;
  // ignore: unused_field
  bool _isLoadingRoom = true;

  AppLocalizations get _loc => context.watch<LanguageProvider>().loc;

  Future<String?> _readGuestValue(String key) async {
    try {
      return await _guestSecureStorage.read(
        key: key,
        aOptions: _guestStorageOptions,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveGuestAutoComplete(
    String name,
    String phone,
    String email,
  ) async {
    try {
      await _guestSecureStorage.write(
        key: _guestNameKey,
        value: name,
        aOptions: _guestStorageOptions,
      );
      await _guestSecureStorage.write(
        key: _guestPhoneKey,
        value: phone,
        aOptions: _guestStorageOptions,
      );
      await _guestSecureStorage.write(
        key: _guestEmailKey,
        value: email,
        aOptions: _guestStorageOptions,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_guestNameKey);
      await prefs.remove(_guestPhoneKey);
      await prefs.remove(_guestEmailKey);
    } catch (_) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_guestNameKey, name);
        await prefs.setString(_guestPhoneKey, phone);
        await prefs.setString(_guestEmailKey, email);
      } catch (_) {}
    }
  }

  Future<void> _clearGuestAutoComplete() async {
    try {
      await _guestSecureStorage.delete(
        key: _guestNameKey,
        aOptions: _guestStorageOptions,
      );
      await _guestSecureStorage.delete(
        key: _guestPhoneKey,
        aOptions: _guestStorageOptions,
      );
      await _guestSecureStorage.delete(
        key: _guestEmailKey,
        aOptions: _guestStorageOptions,
      );
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_guestNameKey);
      await prefs.remove(_guestPhoneKey);
      await prefs.remove(_guestEmailKey);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openKakaoChannel();
      if (!_useKakaoChannelOnly) {
        context.read<LanguageProvider>().triggerTranslation();
        _initFirestoreChat();
      }
    });
  }

  Future<String?> _showGuestInquiryForm() async {
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final emailController = TextEditingController();
    final passwordController = TextEditingController();
    final passwordConfirmController = TextEditingController();
    _showPassword = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      nameController.text =
          await _readGuestValue(_guestNameKey) ??
          prefs.getString(_guestNameKey) ??
          '';
      phoneController.text =
          await _readGuestValue(_guestPhoneKey) ??
          prefs.getString(_guestPhoneKey) ??
          '';
      emailController.text =
          await _readGuestValue(_guestEmailKey) ??
          prefs.getString(_guestEmailKey) ??
          '';
    } catch (_) {
      // 로컬 저장소를 사용할 수 없는 환경에서도 문의는 계속할 수 있습니다.
    }

    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
      scrollable: true,
            title: const Text('문의자 정보 입력'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '* 표시는 필수 입력 항목입니다. 입력한 정보는 이 기기의 보안 저장소에 저장됩니다.',
                      style: TextStyle(fontSize: 12, height: 1.45),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '로그인하지 않은 문의는 답변을 받을 연락처가 필요합니다.',
                      style: TextStyle(fontSize: 13, height: 1.45),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: nameController,
                      autofocus: true,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: '이름 *',
                        hintText: '홍길동',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? '이름을 입력해 주세요.'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: '연락처 *',
                        hintText: '010-1234-5678',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        final phone = value?.trim() ?? '';
                        if (phone.isEmpty) return '연락처를 입력해 주세요.';
                        final normalizedPhone = phone.replaceAll(
                          RegExp(r'[\s-]'),
                          '',
                        );
                        final phonePattern = RegExp(
                          r'^(?:01[016789]\d{7,8}|0[2-9]\d{7,8}|\+82[1-9]\d{7,9})$',
                        );
                        if (!phonePattern.hasMatch(normalizedPhone)) {
                          return '연락처 형식을 확인해 주세요.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: '이메일 (선택)',
                        hintText: '답변 받을 이메일 주소',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        final email = value?.trim() ?? '';
                        if (email.isEmpty) return null;
                        final emailPattern = RegExp(
                          r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$',
                        );
                        final invalidEmail =
                            email.length > 254 ||
                            email.startsWith('.') ||
                            email.endsWith('.') ||
                            email.contains('..') ||
                            !emailPattern.hasMatch(email);
                        if (invalidEmail) return '이메일 형식을 확인해 주세요.';
                        return null;
                      },
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      _guestAutoCompleteNotice,
                      style: TextStyle(fontSize: 11, color: Colors.black54),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: passwordController,
                      obscureText: !_showPassword,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: '문의 내역 조회 비밀번호 *',
                        hintText: '4자 이상 입력해 주세요',
                        border: OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _showPassword ? '비밀번호 숨기기' : '비밀번호 보기',
                          onPressed: () => setDialogState(
                            () => _showPassword = !_showPassword,
                          ),
                          icon: Icon(
                            _showPassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                        ),
                      ),
                      validator: (value) {
                        final password = value ?? '';
                        if (password.length < 4) {
                          return '문의 내역 조회 비밀번호를 4자 이상 입력해 주세요.';
                        }
                        if (password.length > 64) {
                          return '비밀번호는 64자 이하로 입력해 주세요.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: passwordConfirmController,
                      obscureText: !_showPassword,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: '비밀번호 확인 *',
                        hintText: '같은 비밀번호를 다시 입력해 주세요',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        if (value != passwordController.text) {
                          return '비밀번호가 일치하지 않습니다.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      '비밀번호를 잊으면 복구할 수 없습니다. 재설정하려면 저장된 문의 내역을 모두 삭제해야 합니다.',
                      style: TextStyle(fontSize: 11, color: Colors.black54),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: dialogContext,
                          builder: (confirmContext) => AlertDialog(
      scrollable: true,
                            title: const Text('자동완성 정보 초기화'),
                            content: const Text(
                              '저장된 이름·연락처·이메일과 현재 입력값을 모두 삭제할까요?',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(confirmContext, false),
                                child: const Text('취소'),
                              ),
                              FilledButton(
                                onPressed: () =>
                                    Navigator.pop(confirmContext, true),
                                child: const Text('삭제하기'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true) return;
                        await _clearGuestAutoComplete();
                        nameController.clear();
                        phoneController.clear();
                        emailController.clear();
                        passwordController.clear();
                        passwordConfirmController.clear();
                        formKey.currentState?.reset();
                        setDialogState(() {});
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 17),
                      label: const Text('자동완성 정보 초기화'),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(dialogContext);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const GuestInquiryHistoryScreen(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.history_rounded, size: 17),
                      label: const Text('문의 내역 보기'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('취소'),
              ),
              FilledButton.icon(
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  final name = nameController.text.trim();
                  final phone = phoneController.text.trim();
                  final email = emailController.text.trim();
                  final password = passwordController.text;
                  await _saveGuestAutoComplete(name, phone, email);
                  try {
                    await GuestInquiryStorage.add(
                      name: name,
                      phone: phone,
                      email: email,
                      message: widget.initialMessage?.trim().isNotEmpty == true
                          ? widget.initialMessage!.trim()
                          : '일반 판매자 문의',
                      password: password,
                    );
                  } catch (_) {
                    // 문의 내역 저장에 실패해도 카카오채널 문의는 계속 진행합니다.
                  }
                  final contact = [
                    '--- 비회원 문의자 정보 ---',
                    '이름: $name',
                    '연락처: $phone',
                    if (email.isNotEmpty) '이메일: $email',
                  ].join('\n');
                  Navigator.pop(dialogContext, contact);
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: const Text('문의 계속하기'),
              ),
            ],
          ),
        ),
      );
    } finally {
      nameController.dispose();
      phoneController.dispose();
      emailController.dispose();
      passwordController.dispose();
      passwordConfirmController.dispose();
    }
  }

  /// 쇼핑몰 내부 채팅은 사용하지 않고 모든 상담을 카카오채널로 연결합니다.
  /// 상품 상담처럼 전달할 문구가 있으면 카카오채널에 붙여넣을 수 있도록 복사합니다.
  Future<void> _openKakaoChannel() async {
    if (!mounted || _isOpeningKakao) return;
    _isOpeningKakao = true;

    final isLoggedIn = context.read<UserProvider>().isLoggedIn;
    final guestInfo = isLoggedIn ? null : await _showGuestInquiryForm();
    if (!mounted) return;
    if (!isLoggedIn && guestInfo == null) {
      setState(() => _isOpeningKakao = false);
      return;
    }

    final messageParts = <String>[
      if (widget.initialMessage?.trim().isNotEmpty == true)
        widget.initialMessage!.trim(),
      if (guestInfo != null) guestInfo,
    ];
    final initialMessage = messageParts.join('\n\n');
    var opened = false;
    try {
      if (initialMessage.isNotEmpty) {
        await Clipboard.setData(ClipboardData(text: initialMessage));
      }

      final uri = Uri.parse(AppConstants.kakaoChannelUrl);
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!mounted) return;

    setState(() => _isOpeningKakao = false);
    final message = initialMessage.isNotEmpty
        ? opened
              ? '이름·연락처와 상담 내용이 클립보드에 복사되었습니다. '
                    '카카오채널에 붙여넣어 직접 보내주세요.'
              : '이름·연락처와 상담 내용은 클립보드에 복사되었습니다. '
                    '카카오채널을 열어 직접 붙여넣어 보내주세요.'
        : opened
        ? '카카오채널을 열었습니다.'
        : '카카오채널을 열지 못했습니다. 아래 버튼을 눌러 다시 시도해 주세요.';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // Firestore 채팅방 초기화 및 실시간 메시지 수신
  Future<void> _initFirestoreChat() async {
    final user = context.read<UserProvider>().user;
    final firebaseUser = FirebaseAuth.instance.currentUser;
    final userId = firebaseUser?.uid;
    final userName =
        user?.name ?? firebaseUser?.displayName ?? _loc.chatVisitor;
    final lang = _loc.language.code;

    if (userId == null) {
      if (!mounted) return;
      setState(() => _isLoadingRoom = false);
      _initializeChat();
      return;
    }

    try {
      final roomId = await ChatService.getOrCreateRoom(
        userId: userId,
        userName: userName,
        language: lang,
      );
      if (!mounted) return;
      setState(() {
        _roomId = roomId;
        _isLoadingRoom = false;
      });

      // 상세페이지의 단체주문 버튼으로 진입한 경우 상품 정보가 포함된
      // 상담 시작 메시지를 한 번만 자동 전송합니다.
      final initialMessage = widget.initialMessage?.trim();
      if (!_initialMessageSent &&
          initialMessage != null &&
          initialMessage.isNotEmpty) {
        _initialMessageSent = true;
        _sendMessage(initialMessage, _loc);
      }

      // 실시간 메시지 스트림 구독
      ChatService.watchMessages(roomId).listen((firestoreMsgs) {
        if (!mounted) return;
        setState(() {
          _messages.clear();
          // Firestore 메시지가 없으면 환영 메시지 표시
          if (firestoreMsgs.isEmpty) {
            _initializeChat();
            return;
          }
          for (final m in firestoreMsgs) {
            _messages.add(
              ChatMessage(
                text: m.text,
                originalText: m.originalText,
                isUser: m.isUser,
                time: m.time,
                isSystem: m.isSystem,
              ),
            );
          }
        });
        _scrollToBottom();
      });
      // 채팅방 완료 여부 감시
      ChatService.watchRoomCompleted(roomId).listen((completed) {
        if (!mounted) return;
        setState(() => _isChatCompleted = completed);
      });
    } catch (e) {
      // Firestore 저장이 실패하면 로컬 성공처럼 보이지 않도록 서버 채팅을 중단합니다.
      if (!mounted) return;
      setState(() {
        _isLoadingRoom = false;
        _roomId = null;
      });
      _initializeChat();
    }
  }

  void _initializeChat() {
    final loc = _loc;
    final now = DateTime.now();
    setState(() {
      _messages.addAll([
        ChatMessage(
          text: loc.chatWelcome,
          isUser: false,
          time: now.subtract(const Duration(minutes: 2)),
        ),
        ChatMessage(
          text: loc.chatWelcome2,
          isUser: false,
          time: now.subtract(const Duration(minutes: 2)),
        ),
      ]);
    });
  }

  /// FAQ 키 -> 답변 맵 (현재 언어 기준)
  List<Map<String, String>> _getFaqItems(AppLocalizations loc) {
    return [
      {'q': loc.faqOrderStatus, 'a': loc.faqOrderStatusAns, 'icon': '📦'},
      {'q': loc.faqShipping, 'a': loc.faqShippingAns, 'icon': '🚚'},
      {
        'q': loc.faqOverseasShipping,
        'a': loc.faqOverseasShippingAns,
        'icon': '🌏',
      },
      {'q': loc.faqSize, 'a': loc.faqSizeAns, 'icon': '📏'},
      {'q': loc.faqCustomOrder, 'a': loc.faqCustomOrderAns, 'icon': '🎨'},
      {'q': loc.faqReturn, 'a': loc.faqReturnAns, 'icon': '🔄'},
      {'q': loc.faqGroupOrder, 'a': loc.faqGroupOrderAns, 'icon': '👥'},
      {'q': loc.faqEliteAthlete, 'a': '', 'icon': '🏆'},
    ];
  }

  void _sendFaqMessage(
    String questionText,
    String answerText,
    AppLocalizations loc,
  ) {
    if (questionText == loc.faqEliteAthlete) {
      _showEliteDialog(loc);
      return;
    }

    // 해외배송비 FAQ: 채팅 답변 전송 후 요금표 모달도 함께 열기
    final isOverseasShipping = questionText == loc.faqOverseasShipping;

    // ignore: unused_local_variable
    final isKorean = loc.language == AppLanguage.korean;
    String koreanQuestion = _toKoreanFaqQuestion(questionText, loc);
    final user = context.read<UserProvider>().user;
    final userId = user?.id ?? 'guest';
    final userName = user?.name ?? _loc.chatVisitor;
    final displayQuestion = isKorean ? questionText : koreanQuestion;

    if (_roomId != null) {
      // Firestore 전송 + 자동답변
      ChatService.sendMessage(
        roomId: _roomId!,
        text: displayQuestion,
        originalText: questionText,
        senderId: userId,
        senderName: userName,
        isUser: true,
      );
      Future.delayed(const Duration(milliseconds: 800), () {
        if (!mounted || _roomId == null) return;
        ChatService.systemReply(roomId: _roomId!, text: answerText);
      });
    } else {
      _showLoginRequiredMessage();
      return;
    }

    AdminNotificationStore.addChatNotification(
      userName: userName,
      message: isKorean ? questionText : '$questionText ($koreanQuestion)',
      language: loc.language.code,
    );

    // 관리자 알림: 이메일 + 브라우저 알림 + Firestore 서버 트리거 알림톡
    EmailService.sendChatAlert(
      userName: userName,
      message: displayQuestion,
      userId: userId,
    );

    // 해외배송비 FAQ: 답변 표시 후 요금표 모달 열기
    if (isOverseasShipping) {
      Future.delayed(const Duration(milliseconds: 1200), () {
        if (!mounted) return;
        showOverseasRateSheet(context);
      });
    }
  }

  void _sendMessage(String text, AppLocalizations loc) {
    if (text.trim().isEmpty) return;

    // ignore: unused_local_variable
    final isKorean = loc.language == AppLanguage.korean;
    final user = context.read<UserProvider>().user;
    final userId = user?.id ?? 'guest';
    final userName = user?.name ?? _loc.chatVisitor;

    _messageController.clear();

    // Firestore 전송
    if (_roomId != null) {
      ChatService.sendMessage(
        roomId: _roomId!,
        text: text.trim(),
        senderId: userId,
        senderName: userName,
        isUser: true,
      );
      // 자동접수 안내 (첫 메시지에만 1회 발송)
      if (_messages.where((m) => m.isUser).length <= 1) {
        Future.delayed(const Duration(milliseconds: 1000), () {
          if (_roomId == null || !mounted) return;
          final autoReply =
              '${loc.chatAutoReplyMsg}${AppConstants.customerServicePhone}';
          ChatService.systemReply(roomId: _roomId!, text: autoReply);
        });
      }
    } else {
      _showLoginRequiredMessage();
      return;
    }

    AdminNotificationStore.addChatNotification(
      userName: userName,
      message: text.trim(),
      language: loc.language.code,
    );

    // 관리자 알림: 이메일 + 브라우저 알림 + Firestore 서버 트리거 알림톡
    EmailService.sendChatAlert(
      userName: userName,
      message: text.trim(),
      userId: userId,
    );
  }

  void _showLoginRequiredMessage() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(_loc.loginRequired)));
  }

  /// FAQ 질문을 한국어로 변환 (관리자용)
  String _toKoreanFaqQuestion(String localizedQ, AppLocalizations loc) {
    final items = _getFaqItems(const AppLocalizations(AppLanguage.korean));
    final localizedItems = _getFaqItems(loc);
    for (int i = 0; i < localizedItems.length; i++) {
      if (localizedItems[i]['q'] == localizedQ && i < items.length) {
        return items[i]['q'] ?? localizedQ;
      }
    }
    return localizedQ;
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _endConsultation(AppLocalizations loc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
      scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(
              Icons.check_circle_outline_rounded,
              color: AppColors.success,
              size: 22,
            ),
            const SizedBox(width: 8),
            Text(
              context.loc.t('상담 종료', '상담 종료'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        content: Text(
          context.loc.t(
            '상담을 완료로 처리하시겠습니까 종료 후에는 새 채팅을 시작하셔야 합니다',
            '상담을 완료로 처리하시겠습니까?\n종료 후에는 새 채팅을 시작하셔야 합니다.',
          ),
          style: const TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.loc.t('취소', '취소')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.loc.t('종료하기', '종료하기')),
          ),
        ],
      ),
    );
    if (confirmed == true && _roomId != null) {
      await ChatService.completeRoom(_roomId!, completedBy: 'user');
      if (!mounted) return;
      setState(() => _isChatCompleted = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.loc.t('상담이 완료되었습니다 감사합니다', '상담이 완료되었습니다. 감사합니다!'),
          ),
          backgroundColor: AppColors.success,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  void _showEliteDialog(AppLocalizations loc) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
      scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Text('🏆', style: TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
            Text(
              loc.chatEliteTitle,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFFD54F)),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.phone_in_talk_rounded,
                    size: 40,
                    color: Color(0xFFFF6F00),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    AppConstants.eliteAthletePhone,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFFFF6F00),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    loc.chatEliteDesc,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              loc.chatWeekdayHours,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(loc.close),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF6F00),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            icon: const Icon(
              Icons.phone_rounded,
              size: 16,
              color: Colors.white,
            ),
            label: Text(
              loc.chatCallNow,
              style: const TextStyle(color: Colors.white),
            ),
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  void _showCallDialog(AppLocalizations loc) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
      scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(loc.chatPhoneInquiry),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.phone_rounded, size: 48, color: AppColors.success),
            const SizedBox(height: 16),
            const Text(
              AppConstants.customerServicePhone,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              loc.chatWeekdayHours,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(loc.close),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(loc.chatCallNow),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_useKakaoChannelOnly) {
      return _buildKakaoChannelPage(context);
    }

    // ignore: unused_local_variable
    final loc = context.watch<LanguageProvider>().loc;
    final width = MediaQuery.of(context).size.width;
    final isPc = width >= 900; // 태블릿 포함

    return wrapWithPopScope(
      context,
      Consumer<LanguageProvider>(
        builder: (_, lp, __) {
          final loc = lp.loc;
          return Scaffold(
            backgroundColor: const Color(0xFFF4F6FA),
            appBar: AppBar(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              leading: IconButton(
                icon: const Icon(
                  Icons.arrow_back_ios_rounded,
                  size: 18,
                  color: Colors.white,
                ),
                onPressed: () => goBackOrHome(context),
                tooltip: loc.back,
              ),
              title: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.headset_mic_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loc.chatTitle,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: Color(0xFF4CAF50),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            loc.chatOnline,
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                if (!_isChatCompleted && _roomId != null)
                  TextButton(
                    onPressed: () => _endConsultation(loc),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        context.loc.t('상담종료', '상담종료'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                IconButton(
                  icon: const Icon(
                    Icons.phone_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  onPressed: () => _showCallDialog(loc),
                  tooltip: loc.chatPhoneInquiry,
                ),
              ],
            ),
            body: isPc
                // ── PC: 좌측 FAQ 사이드바 + 우측 채팅창
                ? Row(
                    children: [
                      // 좌측 FAQ 사이드바 (320px)
                      Container(
                        width: 320,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(
                            right: BorderSide(color: AppColors.border),
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              color: AppColors.primary,
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.quiz_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    loc.chatQuickTitle,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: ListView(
                                padding: const EdgeInsets.all(12),
                                children: _getFaqItems(loc).map((faq) {
                                  return InkWell(
                                    onTap: () => faq['a']!.isNotEmpty
                                        ? _sendFaqMessage(
                                            faq['q']!,
                                            faq['a']!,
                                            loc,
                                          )
                                        : _showEliteDialog(loc),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF8F9FA),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: AppColors.border,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                            faq['icon']!,
                                            style: const TextStyle(
                                              fontSize: 18,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              faq['q']!,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          const Icon(
                                            Icons.chevron_right_rounded,
                                            size: 16,
                                            color: AppColors.textHint,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                            // 전화 문의 버튼
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: const BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: AppColors.border),
                                ),
                              ),
                              child: OutlinedButton.icon(
                                onPressed: () => _showCallDialog(loc),
                                icon: const Icon(Icons.phone_rounded, size: 16),
                                label: Text(loc.chatPhoneInquiry),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(double.infinity, 40),
                                  side: const BorderSide(
                                    color: AppColors.primary,
                                  ),
                                  foregroundColor: AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // 우측 채팅창
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: _messages.isEmpty
                                  ? const Center(
                                      child: CircularProgressIndicator(
                                        color: AppColors.primary,
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : ListView.builder(
                                      controller: _scrollController,
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        12,
                                        16,
                                        8,
                                      ),
                                      itemCount:
                                          _messages.length +
                                          (_isTyping ? 1 : 0),
                                      itemBuilder: (context, index) {
                                        if (index == _messages.length) {
                                          return _buildTypingIndicator();
                                        }
                                        return _buildMessageBubble(
                                          _messages[index],
                                          loc,
                                        );
                                      },
                                    ),
                            ),
                            _buildInputArea(loc),
                          ],
                        ),
                      ),
                    ],
                  )
                // ── 모바일: 기존 레이아웃
                : Column(
                    children: [
                      _buildFaqPanel(loc),
                      Expanded(
                        child: _messages.isEmpty
                            ? const Center(
                                child: CircularProgressIndicator(
                                  color: AppColors.primary,
                                  strokeWidth: 2,
                                ),
                              )
                            : ListView.builder(
                                controller: _scrollController,
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  8,
                                ),
                                itemCount:
                                    _messages.length + (_isTyping ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index == _messages.length) {
                                    return _buildTypingIndicator();
                                  }
                                  return _buildMessageBubble(
                                    _messages[index],
                                    loc,
                                  );
                                },
                              ),
                      ),
                      _buildInputArea(loc),
                    ],
                  ),
          );
        },
      ),
    );
  }

  // ────────── FAQ 패널 (항상 표시) ──────────
  Widget _buildFaqPanel(AppLocalizations loc) {
    final faqs = _getFaqItems(loc);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(bottom: BorderSide(color: AppColors.border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          // 헤더 (접기/펼치기)
          InkWell(
            onTap: () => setState(() => _faqExpanded = !_faqExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  const Text('💬', style: TextStyle(fontSize: 14)),
                  const SizedBox(width: 6),
                  Text(
                    loc.chatQuickTitle,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    _faqExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          // FAQ 버튼들
          if (_faqExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: faqs.map((faq) {
                  final isElite = faq['q'] == loc.faqEliteAthlete;
                  return GestureDetector(
                    onTap: () => _sendFaqMessage(faq['q']!, faq['a']!, loc),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isElite
                            ? const Color(0xFFFFF3E0)
                            : const Color(0xFFF0F4FF),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isElite
                              ? const Color(0xFFFF9800)
                              : const Color(0xFF7986CB),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            faq['icon']!,
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            faq['q']!,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isElite
                                  ? AppColors.accent
                                  : AppColors.accentStrong,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  // ────────── 메시지 버블 ──────────
  Widget _buildMessageBubble(ChatMessage message, AppLocalizations loc) {
    // ignore: unused_local_variable
    final isKorean = loc.language == AppLanguage.korean;
    final isSystem = message.isSystem;
    // 고객 메시지만 번역 원문 전환을 제공합니다.
    final hasTranslation =
        message.isUser && !isKorean && message.text != message.originalText;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: message.isUser
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: message.isUser
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!message.isUser) ...[
                Container(
                  width: 30,
                  height: 30,
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isSystem
                        ? Icons.auto_awesome_rounded
                        : Icons.support_agent_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment: message.isUser
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        message.isUser ? '고객' : (isSystem ? '자동 안내' : '판매자'),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: message.isUser
                              ? AppColors.primary
                              : (isSystem
                                    ? AppColors.info
                                    : AppColors.textSecondary),
                        ),
                      ),
                    ),
                    Container(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.72,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: message.isUser
                            ? AppColors.primary
                            : (isSystem
                                  ? const Color(0xFFEAF2FF)
                                  : Colors.white),
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(16),
                          topRight: const Radius.circular(16),
                          bottomLeft: message.isUser
                              ? const Radius.circular(16)
                              : const Radius.circular(4),
                          bottomRight: message.isUser
                              ? const Radius.circular(4)
                              : const Radius.circular(16),
                        ),
                        border: message.isUser
                            ? null
                            : Border.all(color: AppColors.border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Text(
                        // 원문 보기가 켜져 있으면 원문, 아니면 현재 표시 텍스트
                        message.showOriginal
                            ? message.originalText
                            : message.text,
                        style: TextStyle(
                          fontSize: 14,
                          color: message.isUser
                              ? Colors.white
                              : AppColors.textPrimary,
                          height: 1.5,
                        ),
                      ),
                    ),
                    // 해외배송비 요금표 보기 버튼
                    if (message.showRateSheet) ...[
                      const SizedBox(height: 6),
                      GestureDetector(
                        onTap: () => showOverseasRateSheet(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.info,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.table_chart_outlined,
                                size: 13,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                loc.t('국가별_요금표_보기', '국가별 요금표 보기'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 2),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 14,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${message.time.hour.toString().padLeft(2, '0')}:${message.time.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.textHint,
                          ),
                        ),
                        // 번역된 메시지의 경우 원문 보기 버튼
                        if (hasTranslation) ...[
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () => setState(
                              () =>
                                  message.showOriginal = !message.showOriginal,
                            ),
                            child: Text(
                              message.showOriginal
                                  ? loc.chatShowOriginal
                                  : loc.chatTranslatedLabel,
                              style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (message.isUser) const SizedBox(width: 4),
            ],
          ),
        ],
      ),
    );
  }

  // ────────── 타이핑 인디케이터 ──────────
  Widget _buildTypingIndicator() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.support_agent_rounded,
              color: Colors.white,
              size: 16,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDot(0),
                const SizedBox(width: 4),
                _buildDot(200),
                const SizedBox(width: 4),
                _buildDot(400),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDot(int delayMs) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 600),
      builder: (_, value, __) {
        return Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: AppColors.textHint.withValues(alpha: 0.3 + (value * 0.7)),
            shape: BoxShape.circle,
          ),
        );
      },
    );
  }

  // ────────── 입력창 ──────────
  Widget _buildInputArea(AppLocalizations loc) {
    // 상담 완료된 경우 완료 메시지 표시
    if (_isChatCompleted) {
      return Container(
        padding: EdgeInsets.only(
          left: 12,
          right: 12,
          top: 12,
          bottom: MediaQuery.of(context).padding.bottom + 12,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: AppColors.success,
              size: 18,
            ),
            const SizedBox(width: 6),
            Text(
              context.loc.t('상담이 완료되었습니다', '상담이 완료되었습니다'),
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.success,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 8,
        bottom: MediaQuery.of(context).padding.bottom + 8,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _messageController,
              decoration: InputDecoration(
                hintText: loc.chatInputHint,
                hintStyle: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textHint,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: const BorderSide(color: AppColors.primary),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                filled: true,
                fillColor: const Color(0xFFF4F6FA),
              ),
              minLines: 1,
              maxLines: 4,
              onSubmitted: (t) => _sendMessage(t, loc),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 42,
            height: 42,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              icon: const Icon(
                Icons.send_rounded,
                color: Colors.white,
                size: 18,
              ),
              onPressed: () => _sendMessage(_messageController.text, loc),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKakaoChannelPage(BuildContext context) {
    final hasCopiedMessage = widget.initialMessage?.trim().isNotEmpty ?? false;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('카카오채널 상담'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => goBackOrHome(context),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFE000),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.chat_bubble_rounded,
                        color: Colors.black,
                        size: 32,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      '모든 상담은 카카오채널에서 진행합니다.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      hasCopiedMessage
                          ? '상담 내용이 클립보드에 복사되었습니다.\n카카오채널에서 붙여넣어 직접 보내주세요.'
                          : '상품 문의, 단체주문, 배송 및 교환·반품 상담을\n카카오채널로 빠르게 문의해 주세요.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        height: 1.6,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _openKakaoChannel,
                        icon: const Icon(Icons.open_in_new_rounded),
                        label: const Text('카카오채널 열기'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFE000),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const GuestInquiryHistoryScreen(),
                        ),
                      ),
                      icon: const Icon(Icons.history_rounded, size: 18),
                      label: const Text('비회원 문의 내역 조회'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────
// AdminChatView: 관리자가 고객 메시지를 한국어로 보는 뷰
// ─────────────────────────────────────────────────────────────────
class AdminChatView extends StatelessWidget {
  final List<ChatMessage> messages;
  const AdminChatView({super.key, required this.messages});

  @override
  Widget build(BuildContext context) {
    // ignore: unused_local_variable
    final loc = context.watch<LanguageProvider>().loc;
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final msg = messages[index];
        // 관리자는 항상 한국어 원문 우선 표시
        final displayText = msg.isUser ? msg.originalText : msg.text;
        return _AdminMsgTile(message: msg, displayText: displayText);
      },
    );
  }
}

class _AdminMsgTile extends StatelessWidget {
  final ChatMessage message;
  final String displayText;

  const _AdminMsgTile({required this.message, required this.displayText});

  @override
  Widget build(BuildContext context) {
    // ignore: unused_local_variable
    final loc = context.watch<LanguageProvider>().loc;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: message.isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!message.isUser)
            const Padding(
              padding: EdgeInsets.only(right: 6, top: 2),
              child: CircleAvatar(
                radius: 14,
                backgroundColor: AppColors.primary,
                child: Icon(
                  Icons.support_agent_rounded,
                  size: 14,
                  color: Colors.white,
                ),
              ),
            ),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: message.isUser ? const Color(0xFFE3F2FD) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message.isUser &&
                      message.originalText != message.text) ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.translate_rounded,
                          size: 12,
                          color: AppColors.info,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          loc.chatOriginalLabel,
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.info,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      displayText,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${loc.chatOriginalText}${message.text}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ] else
                    Text(
                      displayText,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    '${message.time.hour.toString().padLeft(2, '0')}:'
                    '${message.time.minute.toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppColors.textHint,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (message.isUser) const SizedBox(width: 4),
        ],
      ),
    );
  }
}
