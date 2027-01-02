// Firebase Cloud Functions - NEXTR
const { onDocumentCreated, onDocumentUpdated } = require('firebase-functions/v2/firestore');
const { onRequest } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret, defineString } = require('firebase-functions/params');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { getStorage } = require('firebase-admin/storage');
const crypto = require('crypto');
const {
  normalizePhone: nextrNormalizedPhone,
  phonesMatch: nextrPhonesMatch,
  maskedEmail: nextrMaskedEmail,
  maskedPhone: nextrMaskedPhone,
  createOrderId: createNextrOrderId,
  isEligibleOrder: isEligibleNextrOrder,
  isMatchingPaymentLink: isMatchingNextrPaymentLink,
  rateLimitDecision,
  buildAuditLog: buildNextrOrderLinkAudit,
  operationId: nextrOperationId,
  summarizeTossCancellation,
} = require('./nextr_order_link_security');
const {
  calculateExchangeReturnShipping,
  isExchangeReturnEligible,
  buildRefundSettlement,
} = require('./exchange_shipping_policy');
const { createExchangeRepository } = require('./exchange_repository');
const {
  createTossClient,
  prepareExchangeShippingPayment,
  confirmExchangeShippingPayment,
  refundExchangeReturn,
} = require('./exchange_payment_handlers');
// Custom Token 서명 계정을 명시해 Functions 기본 계정 선택 불일치를 방지합니다.
const FIREBASE_TOKEN_SIGNER = 'firebase-adminsdk-fbsvc@fit-mall.iam.gserviceaccount.com';
initializeApp({ serviceAccountId: FIREBASE_TOKEN_SIGNER });
const db = getFirestore();

const ADMIN_TOKENS_DOC = 'admin_config/fcm_tokens';
// Secret Manager values are available only to server-side Functions.
const SOLAPI_API_KEY = defineSecret('SOLAPI_API_KEY');
const SOLAPI_API_SECRET = defineSecret('SOLAPI_API_SECRET');
const SOLAPI_SENDER_PHONE = '01074409990';
// 단체주문 접수 알림톡 템플릿은 카카오 검수 승인 후 Secret/환경설정으로 등록합니다.
const KAKAO_GROUP_ORDER_TEMPLATE_ID = defineString('KAKAO_GROUP_ORDER_TEMPLATE_ID', { default: '' });
// 첨부된 NEXTR 최종안 템플릿은 카카오 검수 승인 후 각각 연결합니다.
// 승인 전에는 빈 값으로 두어 미승인 템플릿으로 고객에게 발송하지 않습니다.
const KAKAO_REGULAR_ORDER_RECEIVED_TEMPLATE_ID = defineString('KAKAO_REGULAR_ORDER_RECEIVED_TEMPLATE_ID', { default: '' });
const KAKAO_REGULAR_PAYMENT_COMPLETE_TEMPLATE_ID = defineString('KAKAO_REGULAR_PAYMENT_COMPLETE_TEMPLATE_ID', { default: '' });
const KAKAO_BANK_DEPOSIT_GUIDE_TEMPLATE_ID = defineString('KAKAO_BANK_DEPOSIT_GUIDE_TEMPLATE_ID', { default: '' });
const KAKAO_BANK_DEPOSIT_COMPLETE_TEMPLATE_ID = defineString('KAKAO_BANK_DEPOSIT_COMPLETE_TEMPLATE_ID', { default: '' });
const KAKAO_BANK_DEPOSIT_EXPIRED_TEMPLATE_ID = defineString('KAKAO_BANK_DEPOSIT_EXPIRED_TEMPLATE_ID', { default: '' });
const KAKAO_REGULAR_PREPARING_TEMPLATE_ID = defineString('KAKAO_REGULAR_PREPARING_TEMPLATE_ID', { default: '' });
const KAKAO_REGULAR_SHIPPED_TEMPLATE_ID = defineString('KAKAO_REGULAR_SHIPPED_TEMPLATE_ID', { default: '' });
const KAKAO_REGULAR_DELIVERED_TEMPLATE_ID = defineString('KAKAO_REGULAR_DELIVERED_TEMPLATE_ID', { default: '' });
const KAKAO_REGULAR_CANCELLED_TEMPLATE_ID = defineString('KAKAO_REGULAR_CANCELLED_TEMPLATE_ID', { default: '' });
const KAKAO_REGULAR_REFUNDED_TEMPLATE_ID = defineString('KAKAO_REGULAR_REFUNDED_TEMPLATE_ID', { default: '' });
const KAKAO_GROUP_CONSULTING_TEMPLATE_ID = defineString('KAKAO_GROUP_CONSULTING_TEMPLATE_ID', { default: '' });
const KAKAO_GROUP_PAYMENT_GUIDE_TEMPLATE_ID = defineString('KAKAO_GROUP_PAYMENT_GUIDE_TEMPLATE_ID', { default: '' });
const KAKAO_GROUP_PAYMENT_LINK_EXPIRED_TEMPLATE_ID = defineString('KAKAO_GROUP_PAYMENT_LINK_EXPIRED_TEMPLATE_ID', { default: '' });
const KAKAO_GROUP_PAYMENT_COMPLETE_TEMPLATE_ID = defineString('KAKAO_GROUP_PAYMENT_COMPLETE_TEMPLATE_ID', { default: '' });
const KAKAO_GROUP_DESIGN_CONFIRMATION_TEMPLATE_ID = defineString('KAKAO_GROUP_DESIGN_CONFIRMATION_TEMPLATE_ID', { default: '' });
const KAKAO_GROUP_DESIGN_REVISION_TEMPLATE_ID = defineString('KAKAO_GROUP_DESIGN_REVISION_TEMPLATE_ID', { default: '' });
const KAKAO_GROUP_PRODUCTION_TEMPLATE_ID = defineString('KAKAO_GROUP_PRODUCTION_TEMPLATE_ID', { default: '' });
const KAKAO_GROUP_SHIPPED_TEMPLATE_ID = defineString('KAKAO_GROUP_SHIPPED_TEMPLATE_ID', { default: '' });
const KAKAO_GROUP_DELIVERED_TEMPLATE_ID = defineString('KAKAO_GROUP_DELIVERED_TEMPLATE_ID', { default: '' });
const KAKAO_CUSTOMER_CHAT_REPLY_NEW_TEMPLATE_ID = defineString('KAKAO_CUSTOMER_CHAT_REPLY_NEW_TEMPLATE_ID', { default: '' });
const KAKAO_CUSTOMER_CHAT_ALERT_TEMPLATE_ID = defineString('KAKAO_CUSTOMER_CHAT_ALERT_TEMPLATE_ID', { default: '' });
const NEXTR_PUBLIC_MYPAGE_URL = 'https://nextr.co.kr/#/mypage';
const NEXTR_PUBLIC_HOME_URL = 'https://nextr.co.kr/';
const NEXTR_KAKAO_CHAT_URL = 'http://pf.kakao.com/_MQxjXX/chat';
// 1년 독점 만료 7일 전 알림톡 템플릿은 카카오 검수 승인 후 등록합니다.
// 템플릿이 아직 없으면 앱 알림과 이메일을 먼저 발송합니다.
const KAKAO_EXCLUSIVE_RENEWAL_TEMPLATE_ID = defineString('KAKAO_EXCLUSIVE_RENEWAL_TEMPLATE_ID', { default: 'KA01TP260902045837018eSUqvyeROrY' });
// 이메일 발송은 Resend API를 사용하며 API 키는 Firebase Secret Manager에서만 읽습니다.
const RESEND_API_KEY = defineSecret('RESEND_API_KEY');
const SLACK_DEAD_LETTER_WEBHOOK_URL = defineSecret('SLACK_DEAD_LETTER_WEBHOOK_URL');
const RESEND_FROM_EMAIL = defineString('RESEND_FROM_EMAIL', {
  default: 'NEXTR <no-reply@nextr.co.kr>',
});
// 토스 결제 비밀키는 Firebase Secret Manager에만 저장합니다.
const TOSS_SECRET_KEY = defineSecret('TOSS_SECRET_KEY');
// 카카오 알림톡 식별자는 비밀키가 아니지만, 클라이언트에 노출하지 않고 서버에서만 관리합니다.
const KAKAO_CHANNEL_ID = 'KA01PF2606170642574857w8Hjn9Czz4';
const KAKAO_ADMIN_NEW_ORDER_TEMPLATE_ID = 'KA01TP26121703242247276OVefhu4Fi';
// 주문 취소 알림톡은 카카오 검수 승인 후 환경설정에 등록합니다.
// 미등록 상태에서는 안전하게 SMS로 대체 발송합니다.
const KAKAO_CANCEL_TEMPLATE_ID = defineString('KAKAO_CANCEL_TEMPLATE_ID', { default: '' });
const KAKAO_CHAT_ALERT_TEMPLATE_ID = 'KA01TP260620035956868dCYREOJSYWF';
const KAKAO_CUSTOMER_CHAT_REPLY_TEMPLATE_ID = 'KA01TP260828143138157dXaG933iQOm';
// 관리자 알림 수신번호. 현재 등록된 SOLAPI 발신번호를 관리자 번호로 사용합니다.
const SOLAPI_ADMIN_PHONE = SOLAPI_SENDER_PHONE;
const NAVER_CLIENT_ID = 'RTeQb5TSs920qoowhcra';
const NAVER_CLIENT_SECRET = defineSecret('NAVER_CLIENT_SECRET');
// Kakao Web authorize 흐름의 authorization code 교환용 비밀값입니다.
const KAKAO_REST_API_KEY = defineSecret('KAKAO_REST_API_KEY');
const KAKAO_CLIENT_SECRET = defineSecret('KAKAO_CLIENT_SECRET');
const NAVER_ALLOWED_REDIRECTS = new Set([
  'https://nextr.co.kr/naver_callback',
  'https://nextr.co.kr/naver_callback.html',
  'https://fit-mall.web.app/naver_callback',
  'https://fit-mall.web.app/naver_callback.html',
  'http://localhost:5000/naver_callback',
  'http://localhost:5000/naver_callback.html',
]);

// Firebase에 남아 있는 기존 HTTPS 엔드포인트와의 배포 호환성을 유지합니다.
// 실제 디자인 알림 처리는 아래 onDesignRevisionChangedNotification 트리거가 담당합니다.
exports.onDesignRevisionChanged = onRequest(
  { region: 'asia-northeast3' },
  async (_req, res) => {
    res.status(410).json({
      error: 'This endpoint is deprecated',
      code: 'design-revision-endpoint-deprecated',
    });
  },
);

// 백그라운드 로그에는 원시 오류 객체·메시지를 남기지 않고 제한된 코드만 기록합니다.
function _errorCode(error, fallback = 'unknown-error') {
  const candidate = error?.code || error?.name;
  return typeof candidate === 'string' && /^[A-Za-z0-9._-]{1,120}$/.test(candidate)
    ? candidate
    : fallback;
}

// Toss 동기화에서는 원시 오류 메시지를 로그에 남기지 않고,
// 알려진 검증 실패만 안전한 코드로 분류합니다.
function _tossReconciliationErrorCode(error) {
  const existing = _errorCode(error, '');
  if (existing && existing !== 'Error') return existing;
  const message = String(error?.message || '');
  if (message.includes('order ID does not match')) return 'toss-order-id-mismatch';
  if (message.includes('amount does not match')) return 'toss-amount-mismatch';
  if (message.includes('Shop order not found')) return 'shop-order-not-found';
  return 'toss-cancellation-reconciliation-failed';
}

async function _recordRecoveryFailure(ref, kind, error) {
  const code = _errorCode(error, `${kind}-failed`);
  const snap = await ref.get().catch(() => null);
  const current = Number(snap?.data()?.recoveryAttempts || 0);
  const attempts = current + 1;
  await ref.set({
    recoveryAttempts: attempts,
    lastRecoveryAttemptAt: FieldValue.serverTimestamp(),
    lastRecoveryError: code,
    requiresManualReview: attempts >= 5,
  }, { merge: true }).catch(() => {});
  if (attempts === 5) {
    await db.collection('admin_notifications').doc(`recovery_${ref.id}`).set({
      id: `recovery_${ref.id}`,
      type: 'payment_recovery_manual_review',
      title: '결제 복구 수동 확인 필요',
      body: `${kind} 복구가 5회 실패했습니다. 주문 ${ref.id}를 확인해 주세요.`,
      orderId: ref.id,
      errorCode: code,
      isRead: false,
      createdAt: FieldValue.serverTimestamp(),
    }, { merge: true }).catch(() => {});
  }
}

// ══════════════════════════════════════════════════════
// 1) 새 주문 접수 알림 (기존)
// ══════════════════════════════════════════════════════
exports.onNewOrder = onDocumentCreated(
  {
    document: 'orders/{orderId}',
    secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET, RESEND_API_KEY],
  },
  async (event) => {
  const data = event.data?.data();
  if (!data) return;
  try {
    // 관리자 FCM 토큰이 없어도 고객용 단체주문 알림은 독립적으로 처리합니다.
    await _sendGroupOrderReceiptNotifications({
      orderId: event.params.orderId,
      data,
    });
    await _sendRegularOrderReceiptNotification({
      orderId: event.params.orderId,
      data,
    });
    await _sendAdminNewOrderNotifications({
      orderId: event.params.orderId,
      data,
    });
    const tokens = await _getAdminTokens();
    if (tokens.length > 0) {
      const amount = data.totalAmount ? `${_fmt(data.totalAmount)}원` : '';
      await _sendMulticast(tokens, {
        title: '🛒 새 주문 접수',
        body: `${data.userName || '고객'}님 주문${amount ? ' ' + amount : ''}`,
        data: { type: 'new_order', orderId: event.params.orderId },
      });
    }

    const lowStockAlerts = await _detectLowStockAlerts(data.items || []);
    if (lowStockAlerts.length > 0 && tokens.length > 0) {
      for (const alert of lowStockAlerts) {
        await _sendMulticast(tokens, {
          title: alert.outOfStock ? '⚠️ 옵션 품절 알림' : '⚠️ 옵션 재고 부족',
          body: alert.body,
          data: {
            type: 'low_stock',
            productId: alert.productId,
            size: alert.size,
            color: alert.color,
            stock: String(alert.stock),
          },
        });
      }
    }
  } catch (e) { console.error('onNewOrder error', { code: _errorCode(e, 'new-order-handler-failed') }); }
});

function _nextrOrderTemplateContext(orderId, order) {
  const items = Array.isArray(order.items) ? order.items : [];
  const itemSummary = (items.length
    ? `${items[0].productName || '상품'}${items.length > 1 ? ` 외 ${items.length - 1}건` : ''}`
    : '상품').slice(0, 160);
  const quantity = items.reduce((sum, item) => sum + Number(item.quantity || 0), 0);
  const trackingNumber = String(order.trackingNumber || order.invoiceNumber || '').slice(0, 80);
  const courier = String(order.courierName || order.deliveryCompany || '한진택배').slice(0, 60);
  return {
    '#{고객명}': String(order.userName || '고객').slice(0, 80),
    '#{주문번호}': String(orderId).slice(0, 80),
    '#{주문상품}': itemSummary,
    '#{상품명}': itemSummary,
    '#{주문수량}': String(quantity),
    '#{결제금액}': Number(order.totalAmount || 0).toLocaleString('ko-KR'),
    '#{결제방법}': String(order.paymentMethod || '-').slice(0, 40),
    '#{취소금액}': Number(order.refundAmount ?? order.totalAmount ?? 0).toLocaleString('ko-KR'),
    '#{취소사유}': String(order.cancelReason || '고객 요청').slice(0, 120),
    '#{환불금액}': Number(order.refundAmount ?? 0).toLocaleString('ko-KR'),
    '#{환불사유}': String(order.cancelReason || '주문 취소').slice(0, 120),
    '#{택배사}': courier,
    '#{운송장번호}': trackingNumber || '-',
    '#{배송조회URL}': `${NEXTR_PUBLIC_MYPAGE_URL}`,
    '#{주문내역URL}': NEXTR_PUBLIC_MYPAGE_URL,
    '#{카카오채널URL}': NEXTR_KAKAO_CHAT_URL,
    '#{쇼핑몰URL}': NEXTR_PUBLIC_HOME_URL,
    '#{결제링크}': String(order.paymentLinkUrl || order.paymentUrl || NEXTR_PUBLIC_MYPAGE_URL).slice(0, 500),
    '#{은행명}': String(order.virtualAccount?.bankName || order.bankName || '-').slice(0, 60),
    '#{계좌번호}': String(order.virtualAccount?.accountNumber || order.accountNumber || '-').slice(0, 80),
    '#{예금주}': String(order.virtualAccount?.customerName || order.accountHolder || 'NEXTR').slice(0, 60),
    '#{입금기한}': _formatKstTime(order.expiresAt?.toDate?.() || new Date()),
  };
}

async function _sendExpiredBankTransferNotifications({ orderId, order }) {
  const markerRef = db.collection('orders').doc(orderId)
    .collection('notification_deliveries').doc('bank_transfer_expired');
  const now = Date.now();
  const maxAttempts = 5;
  const backoffMs = [15, 30, 60, 120, 240].map((minutes) => minutes * 60 * 1000);
  const claim = await db.runTransaction(async (tx) => {
    const snap = await tx.get(markerRef);
    const marker = snap.data() || {};
    const claimedAtMs = Number(marker.claimedAtMs || 0);
    const nextRetryAtMs = Number(marker.nextRetryAtMs || 0);
    if (marker.status === 'sent' || marker.status === 'dead_letter'
      || (marker.status === 'failed' && nextRetryAtMs > now)
      || (marker.status === 'processing' && now - claimedAtMs < 10 * 60 * 1000)) return null;
    const attempts = Number(marker.attempts || 0) + 1;
    tx.set(markerRef, {
      status: 'processing',
      claimedAtMs: now,
      attempts,
      orderId,
      notificationType: 'bank_transfer_expired',
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return { ...marker, attempts };
  });
  if (!claim) return;

  const phone = String(order.ordererPhone || order.userPhone || '').replace(/[^0-9+]/g, '');
  const email = String(order.userEmail || '').trim().toLowerCase();
  const name = String(order.userName || '고객').slice(0, 80);
  const orderNumber = String(orderId).slice(0, 80);
  const results = { ...(claim.results || {}) };

  const templateId = KAKAO_BANK_DEPOSIT_EXPIRED_TEMPLATE_ID.value().trim();
  if (results.alimtalk !== 'sent' && templateId && /^\+?[0-9]{8,15}$/.test(phone)) {
    try {
      const result = await _sendSolapiAlimtalk({
        phone,
        templateId,
        variables: _nextrOrderTemplateContext(orderId, order),
      });
      results.alimtalk = result.ok ? 'sent' : `failed_${result.statusCode}`;
    } catch (error) {
      results.alimtalk = 'failed';
      console.error('bank-transfer expiration alimtalk failed', {
        orderId,
        code: _errorCode(error, 'bank-transfer-expiration-alimtalk-failed'),
      });
    }
  } else {
    results.alimtalk = templateId ? 'skipped_invalid_phone' : 'skipped_template_not_configured';
  }

  if (results.email !== 'sent' && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    try {
      const result = await _sendCancellationEmail({
        to: email, name, orderId, reason: '입금 기한 만료',
        refundAmount: 0, refundShippingFee: 0, noRefund: true,
        noRefundReason: '결제 전 주문이 만료되어 자동 취소되었습니다.',
        eventCouponNotRestored: false,
        items: Array.isArray(order.items) ? order.items : [],
      });
      results.email = result.ok ? 'sent' : `failed_${result.statusCode}`;
    } catch (error) {
      results.email = 'failed';
      console.error('bank-transfer expiration email failed', {
        orderId,
        code: _errorCode(error, 'bank-transfer-expiration-email-failed'),
      });
    }
  } else {
    results.email = email ? 'skipped_invalid_email' : 'skipped_no_email';
  }

  const delivered = Object.values(results).some((status) => status === 'sent');
  const retryableFailure = Object.values(results).some((status) => String(status).startsWith('failed'));
  const attempts = Number(claim.attempts || 1);
  const deadLetter = retryableFailure && attempts >= maxAttempts;
  const nextRetryAtMs = retryableFailure && !deadLetter
    ? now + backoffMs[Math.min(attempts - 1, backoffMs.length - 1)]
    : null;
  await markerRef.set({
    status: deadLetter ? 'dead_letter' : (retryableFailure ? 'failed' : (delivered ? 'sent' : 'failed')),
    results,
    nextRetryAtMs,
    ...(deadLetter ? { deadLetterAtMs: now } : {}),
    deadLetterReason: deadLetter ? 'notification-retry-limit-exceeded' : FieldValue.delete(),
    updatedAt: FieldValue.serverTimestamp(),
  }, { merge: true });
}

async function _sendConfiguredNextrOrderAlimtalk({ orderId, before, after }) {
  const isGroup = String(after.orderType || '') === 'group';
  const paidNow = after.paymentStatus === 'paid' && before.paymentStatus !== 'paid';
  const expiredNow = after.paymentStatus === 'expired' && before.paymentStatus !== 'expired';
  let templateParam = null;
  if (expiredNow) {
    templateParam = isGroup
      ? KAKAO_GROUP_PAYMENT_LINK_EXPIRED_TEMPLATE_ID
      : KAKAO_BANK_DEPOSIT_EXPIRED_TEMPLATE_ID;
  } else if (paidNow) {
    templateParam = isGroup
      ? KAKAO_GROUP_PAYMENT_COMPLETE_TEMPLATE_ID
      : (before.paymentStatus === 'awaiting_deposit' ? KAKAO_BANK_DEPOSIT_COMPLETE_TEMPLATE_ID : KAKAO_REGULAR_PAYMENT_COMPLETE_TEMPLATE_ID);
  } else if (isGroup && after.status === 'design_review' && before.status !== 'design_review') {
    templateParam = KAKAO_GROUP_DESIGN_CONFIRMATION_TEMPLATE_ID;
  } else if (isGroup && ['processing', 'production'].includes(String(after.status))) {
    templateParam = KAKAO_GROUP_PRODUCTION_TEMPLATE_ID;
  } else if (!isGroup && after.status === 'processing') {
    templateParam = KAKAO_REGULAR_PREPARING_TEMPLATE_ID;
  } else if (after.status === 'shipped') {
    templateParam = isGroup ? KAKAO_GROUP_SHIPPED_TEMPLATE_ID : KAKAO_REGULAR_SHIPPED_TEMPLATE_ID;
  } else if (after.status === 'delivered') {
    templateParam = isGroup ? KAKAO_GROUP_DELIVERED_TEMPLATE_ID : KAKAO_REGULAR_DELIVERED_TEMPLATE_ID;
  } else if (after.status === 'cancelled') {
    templateParam = KAKAO_REGULAR_CANCELLED_TEMPLATE_ID;
  } else if (after.status === 'refunded') {
    templateParam = KAKAO_REGULAR_REFUNDED_TEMPLATE_ID;
  }
  if (!templateParam) return null;
  const templateId = templateParam.value().trim();
  if (!templateId) return null;
  const phone = String(after.ordererPhone || after.userPhone || '').replace(/[^0-9+]/g, '');
  if (!/^\+?[0-9]{8,15}$/.test(phone)) return null;
  return _sendSolapiAlimtalk({
    phone,
    templateId,
    variables: _nextrOrderTemplateContext(orderId, after),
  });
}

// ══════════════════════════════════════════════════════
// 2) 주문 상태 변경 알림 (기존)
// ══════════════════════════════════════════════════════
exports.onOrderStatusChanged = onDocumentUpdated(
  { document: 'orders/{orderId}', secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET, RESEND_API_KEY] },
  async (event) => {
  const before = event.data?.before?.data();
  const after  = event.data?.after?.data();
  if (!before || !after) return;
  if (before.status === after.status) return;
  try {
    const expiredBankTransferNow = after.paymentStatus === 'expired'
      && before.paymentStatus !== 'expired'
      && String(after.orderType || '') !== 'group';
    const auditId = `status_${event.params.orderId}_${String(after.updatedAt?.seconds || Date.now())}_${String(after.status || 'unknown')}`.slice(0, 240);
    await db.collection('admin_audit_logs').doc(auditId).set({
      id: auditId,
      action: 'order_status_changed',
      orderId: event.params.orderId,
      before: { status: before.status || null, paymentStatus: before.paymentStatus || null },
      after: { status: after.status || null, paymentStatus: after.paymentStatus || null },
      reason: String(after.cancelReason || after.adminMemo || '').slice(0, 300),
      source: 'firestore_order_trigger',
      createdAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    if (expiredBankTransferNow) {
      try {
        await _sendExpiredBankTransferNotifications({ orderId: event.params.orderId, order: after });
      } catch (notificationError) {
        console.error('bank-transfer expiration notification failed', {
          orderId: event.params.orderId,
          code: _errorCode(notificationError, 'bank-transfer-expiration-notification-failed'),
        });
      }
      return;
    }
    const userId = after.userId || '';
    if (!userId) return;
    const notifRef = db.collection('notifications').doc();
    const inAppBody = after.status === 'cancelled' || after.status === 'refunded'
      ? `취소 사유: ${String(after.cancelReason || '고객 요청').slice(0, 120)}\n환불 금액: ${Number(after.refundAmount ?? 0).toLocaleString()}원\n배송비 환불: ${Number(after.refundShippingFee ?? 0).toLocaleString()}원${after.noRefundReason ? `\n${String(after.noRefundReason).slice(0, 160)}` : ''}`
      : `주문이 "${after.status}" 상태로 변경되었습니다`;
    await notifRef.set({
      id: notifRef.id,
      userId,
      title: '📦 주문 상태 변경',
      body: inAppBody,
      type: 'order_status',
      orderId: event.params.orderId,
      isRead: false,
      createdAt: FieldValue.serverTimestamp(),
    });
    const userSnap = await db.collection('users').doc(userId).get();
    const fcmToken = String(userSnap.data()?.fcmToken || '').trim();
    const statusLabel = {
      pending: '주문 대기', confirmed: '주문 완료', processing: '배송 준비',
      shipped: '배송 중', delivered: '배송 완료', purchaseConfirmed: '구매 확정',
      cancelled: '주문 취소', refunded: '환불 완료',
    }[after.status] || after.status || '변경됨';
    if (fcmToken) {
      try {
        await getMessaging().send({
          token: fcmToken,
          notification: {
            title: 'NEXTR 주문 상태 변경',
            body: `주문이 ${statusLabel} 상태로 변경되었습니다.`,
          },
          data: {
            type: 'order_status',
            orderId: event.params.orderId,
            status: String(after.status || ''),
            notificationId: notifRef.id,
          },
        });
      } catch (pushError) {
        console.error('order status FCM delivery failed', {
          orderId: event.params.orderId,
          code: _errorCode(pushError, 'fcm-delivery-failed'),
        });
      }
    }
    let configuredAlimtalkSent = false;
    try {
      const configuredResult = await _sendConfiguredNextrOrderAlimtalk({
        orderId: event.params.orderId,
        before,
        after,
      });
      configuredAlimtalkSent = configuredResult?.ok === true;
    } catch (configuredError) {
      console.error('configured NEXTR order alimtalk failed', {
        orderId: event.params.orderId,
        code: _errorCode(configuredError, 'configured-order-alimtalk-failed'),
      });
    }
    // 결제 완료·배송·취소는 FCM 권한이 없어도 전화번호로 안내합니다.
    if (!configuredAlimtalkSent
      && ['confirmed', 'shipped', 'delivered', 'cancelled', 'refunded'].includes(after.status)
      && !(after.orderType === 'group' && after.status === 'confirmed')) {
      // 주문 시 입력한 주문자 전화번호로만 발송합니다.
      // ordererPhone은 신규 주문의 명시 필드이며 userPhone은 기존 주문 호환용입니다.
      const phone = String(after.ordererPhone || after.userPhone || '').replace(/[^0-9+]/g, '');
      if (/^\+?[0-9]{8,15}$/.test(phone)) {
        const itemSummary = Array.isArray(after.items) && after.items.length
          ? `${after.items[0].productName || '상품'}${after.items.length > 1 ? ` 외 ${after.items.length - 1}건` : ''}`
          : '상품';
        const orderNumber = String(event.params.orderId).slice(0, 80);
        const name = String(after.userName || '고객').slice(0, 80);
        let text = `[NEXTR] ${name}님 주문 상태가 ${statusLabel}(으)로 변경되었습니다. 주문번호: ${orderNumber}`;
        if (after.status === 'confirmed') {
          text += ` 상품: ${itemSummary}, 결제금액: ${Number(after.totalAmount || 0).toLocaleString()}원`;
        } else if (after.status === 'cancelled' || after.status === 'refunded') {
          const refundAmount = Number(after.refundAmount ?? 0).toLocaleString();
          const refundShippingFee = Number(after.refundShippingFee ?? 0).toLocaleString();
          text += ` 상세 사유: ${String(after.cancelReason || '고객 요청').slice(0, 120)}. 환불금액 ${refundAmount}원`;
          text += `, 배송비 환불 ${refundShippingFee}원.`;
          text += after.noRefundReason
            ? ` ${String(after.noRefundReason).slice(0, 160)}`
            : ' 결제수단에 따라 3~5영업일 내 반영됩니다.';
        }
        try {
          if (after.status === 'confirmed') {
            const alimtalk = await _sendSolapiAlimtalk({
              phone,
              templateId: KAKAO_REGULAR_PAYMENT_COMPLETE_TEMPLATE_ID.value().trim(),
              variables: {
                '#{고객명}': name,
                '#{주문번호}': orderNumber,
                '#{상품명}': itemSummary.slice(0, 100),
                '#{결제금액}': Number(after.totalAmount || 0).toLocaleString(),
                '#{결제수단}': String(after.paymentMethod || '-').slice(0, 40),
                '#{배송주소}': String(after.userAddress || after.deliveryAddress || '-').slice(0, 200),
              },
            });
            if (!alimtalk.ok) await _sendSolapiSms(phone, text);
          } else if (after.status === 'cancelled' || after.status === 'refunded') {
            const templateId = KAKAO_CANCEL_TEMPLATE_ID.value().trim();
            if (templateId) {
              const alimtalk = await _sendSolapiAlimtalk({
                phone,
                templateId,
                variables: {
                  '#{고객명}': name,
                  '#{주문번호}': orderNumber,
                  '#{취소사유}': String(after.cancelReason || '고객 요청').slice(0, 120),
                  '#{환불금액}': Number(after.refundAmount ?? 0).toLocaleString(),
                  '#{배송비환불}': Number(after.refundShippingFee ?? 0).toLocaleString(),
                  '#{환불안내}': after.noRefundReason
                    ? String(after.noRefundReason).slice(0, 160)
                    : '결제수단에 따라 3~5영업일 내 반영됩니다.',
                },
              });
              if (!alimtalk.ok) await _sendSolapiSms(phone, text);
            } else {
              await _sendSolapiSms(phone, text);
            }
          } else {
            await _sendSolapiSms(phone, text);
          }
        } catch (deliveryError) {
          console.error('order status customer notification failed', {
            orderId: event.params.orderId,
            code: _errorCode(deliveryError, 'customer-notification-failed'),
          });
        }
      }
    }
    if (after.status === 'cancelled' || after.status === 'refunded') {
      const email = String(after.userEmail || '').trim().toLowerCase();
      if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        try {
          const emailResult = await _sendCancellationEmail({
            to: email,
            name: String(after.userName || '고객').slice(0, 80),
            orderId: event.params.orderId,
            reason: String(after.cancelReason || '고객 요청').slice(0, 200),
            refundAmount: Number(after.refundAmount ?? 0),
            refundShippingFee: Number(after.refundShippingFee || 0),
            noRefund: after.noRefund === true || after.refundStatus === 'no_refund',
            noRefundReason: String(after.noRefundReason || '').slice(0, 160),
            eventCouponNotRestored: after.eventCouponNotRestored === true,
            items: Array.isArray(after.items) ? after.items : [],
          });
          if (!emailResult.ok) console.warn('cancellation email delivery rejected', { orderId: event.params.orderId });
        } catch (emailError) {
          console.error('cancellation email delivery failed', { code: _errorCode(emailError, 'cancellation-email-failed') });
        }
      }
    }
  } catch (e) { console.error('onOrderStatusChanged error', { code: _errorCode(e, 'order-status-handler-failed') }); }
  },
);

// ══════════════════════════════════════════════════════
// 2-1) 디자인 수정 요청·디자인 확인 알림
// ══════════════════════════════════════════════════════
// 기존 운영 HTTPS 함수 onDesignRevisionChanged와 이름이 겹치지 않도록
// Firestore 백그라운드 알림 트리거는 별도 이름으로 배포합니다.
exports.onDesignRevisionChangedNotification = onDocumentUpdated(
  { document: 'orders/{orderId}' },
  async (event) => {
    const before = event.data?.before?.data();
    const after = event.data?.after?.data();
    if (!before || !after) return;
    const beforeRequest = before.designRevisionRequest || {};
    const afterRequest = after.designRevisionRequest || {};
    const beforeKey = `${beforeRequest.requestedAt || ''}:${beforeRequest.status || ''}`;
    const afterKey = `${afterRequest.requestedAt || ''}:${afterRequest.status || ''}`;
    if (beforeKey === afterKey || !afterRequest.status) return;

    const userId = String(after.userId || '').trim();
    if (!userId) return;
    const status = String(afterRequest.status).toLowerCase();
    const isRequest = status === 'pending';
    const isConfirmation = ['responded', 'approved', 'confirmed', 'completed'].includes(status);
    if (!isRequest && !isConfirmation) return;

    const title = isRequest ? '디자인 수정 요청이 접수되었습니다' : '디자인 확인이 필요합니다';
    const body = isRequest
      ? '관리자가 디자인 수정 요청을 확인하고 있습니다.'
      : '관리자가 디자인 시안을 반영했습니다. 주문 상세에서 확인해 주세요.';
    const notificationRef = db.collection('notifications').doc();
    try {
      await notificationRef.set({
        id: notificationRef.id,
        userId,
        title,
        body,
        type: isRequest ? 'design_revision_request' : 'design_confirmation',
        orderId: event.params.orderId,
        revisionStatus: status,
        isRead: false,
        createdAt: FieldValue.serverTimestamp(),
      });
      const userSnap = await db.collection('users').doc(userId).get();
      const token = String(userSnap.data()?.fcmToken || '').trim();
      if (token) {
        await getMessaging().send({
          token,
          notification: { title: `NEXTR ${title}`, body },
          data: {
            type: isRequest ? 'design_revision_request' : 'design_confirmation',
            orderId: String(event.params.orderId),
            notificationId: notificationRef.id,
          },
        });
      }
      if (isRequest && after.orderType === 'group') {
        const templateId = KAKAO_GROUP_DESIGN_REVISION_TEMPLATE_ID.value().trim();
        const phone = String(after.ordererPhone || after.userPhone || '').replace(/[^0-9+]/g, '');
        if (templateId && /^\+?[0-9]{8,15}$/.test(phone)) {
          const variables = _nextrOrderTemplateContext(event.params.orderId, after);
          variables['#{수정횟수}'] = String(afterRequest.count || afterRequest.revisionCount || after.designRevisionCount || 1);
          variables['#{남은수정횟수}'] = String(Math.max(0, 2 - Number(variables['#{수정횟수}'] || 0)));
          await _sendSolapiAlimtalk({ phone, templateId, variables });
        }
      }
    } catch (error) {
      console.error('design notification failed', {
        code: _errorCode(error, isRequest ? 'design-revision-notification-failed' : 'design-confirmation-notification-failed'),
      });
    }
  },
);

// ══════════════════════════════════════════════════════
// 3) FCM 큐 처리 (기존)
// ══════════════════════════════════════════════════════
exports.processFcmQueue = onDocumentCreated('fcm_queue/{docId}', async (event) => {
  const data = event.data?.data();
  if (!data) return;
  try {
    const { token, title, body, type } = data;
    if (!token) return;
    await getMessaging().send({
      token,
      notification: { title: title || '알림', body: body || '' },
      data: { type: type || 'general' },
    });
    await event.data.ref.delete();
  } catch (e) { console.error('processFcmQueue error', { code: _errorCode(e, 'fcm-queue-processing-failed') }); }
});

// ══════════════════════════════════════════════════════
// 4) 프로모션 알림 (기존)
// ══════════════════════════════════════════════════════
exports.sendPromoNotification = onRequest(async (req, res) => {
  if (req.method !== 'POST') { res.status(405).send('Method Not Allowed'); return; }
  if (!(await requireAdmin(req, res))) return;
  try {
    const { title, body, targetGrade } = req.body;
    if (!title) { res.status(400).json({ error: 'title required' }); return; }
    await db.collection('broadcast_notifications').add({
      title, body: body || '', targetGrade: targetGrade || 'all',
      createdAt: FieldValue.serverTimestamp(),
    });
    res.json({ success: true });
  } catch (e) {
    console.error('sendPromoNotification error', { code: _errorCode(e, 'promo-notification-failed') });
    res.status(500).json({ error: 'Notification could not be sent' });
  }
});

// ══════════════════════════════════════════════════════
// 5) 테스트 알림 (기존)
// ══════════════════════════════════════════════════════
exports.sendTestNotification = onRequest(
  { cors: ['https://nextr.co.kr', 'https://fit-mall.web.app', 'http://localhost:5000'], minInstances: 1 },
  async (req, res) => {
  if (req.method !== 'POST') { res.status(405).send('Method Not Allowed'); return; }
  if (!(await requireAdmin(req, res))) return;
  try {
    const { token, title, body } = req.body;
    if (!token) { res.status(400).json({ error: 'token required' }); return; }
    const notificationTitle = title || '테스트 알림';
    const notificationBody = body || '알림이 정상 작동합니다!';
    const startedAt = Date.now();
    const sentAt = new Date().toISOString();
    await getMessaging().send({
      token,
      notification: { title: notificationTitle, body: notificationBody },
      // 웹 FCM이 모바일·PC Service Worker에 표시 정보를 명시적으로 전달하도록 합니다.
      data: {
        title: notificationTitle,
        body: notificationBody,
        type: 'test',
        sentAt,
      },
      webpush: {
        headers: { Urgency: 'high' },
        notification: {
          title: notificationTitle,
          body: notificationBody,
          icon: 'https://nextr.co.kr/icons/Icon-192.png',
          badge: 'https://nextr.co.kr/icons/Icon-192.png',
          tag: 'nextr-test-notification',
        },
        fcmOptions: { link: 'https://nextr.co.kr/' },
      },
    });
    res.json({ success: true, sentAt, serverDurationMs: Date.now() - startedAt });
    } catch (e) {
      console.error('sendTestNotification error', { code: _errorCode(e, 'test-notification-failed') });
      res.status(500).json({ error: 'Test notification could not be sent' });
    }
  }
);

// ══════════════════════════════════════════════════════
// 6) 🆕 새 채팅 문의 → 관리자 FCM 푸시 알림
// ══════════════════════════════════════════════════════
exports.onNewChatMessage = onDocumentCreated(
  { document: 'chats/{roomId}/messages/{messageId}', secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET] },
  async (event) => {
    const data = event.data?.data();
    if (!data) return;
    if (data.isAdmin === true || data.isSystem === true) return; // 관리자·자동 답변 제외

    const senderName = data.senderName || '고객';
    const message    = data.message || data.text || '';
    if (!message.trim()) return;

    // 고객 메시지 원문과 이름은 개인정보가 포함될 수 있으므로 로그에 남기지 않습니다.
    console.log('New chat message received', {
      roomId: event.params.roomId,
      messageLength: message.length,
    });

    try {
      const tokens = await _getAdminTokens();
      if (tokens.length === 0) {
        console.log('관리자 토큰 없음 - 알림톡은 계속 발송합니다');
      } else {
        const msgShort = message.length > 60 ? message.substring(0, 60) + '...' : message;
        await _sendMulticast(tokens, {
          title: `💬 ${senderName}님의 채팅 문의`,
          body: msgShort,
          data: {
            type: 'chat',
            roomId: event.params.roomId,
            click_action: 'https://nextr.co.kr/#/admin?tab=chat',
          },
        });
      }
    } catch (e) { console.error('onNewChatMessage FCM error', { code: _errorCode(e, 'chat-fcm-delivery-failed') }); }

    // 채팅 문서가 저장된 뒤 서버에서 알림톡을 발송합니다.
    // 클라이언트의 FirebaseAuth 상태나 브라우저 캐시에 의존하지 않습니다.
    try {
      const result = await _sendSolapiAlimtalk({
        phone: SOLAPI_ADMIN_PHONE,
        templateId: KAKAO_CHAT_ALERT_TEMPLATE_ID,
        variables: {
          '#{고객명}': String(senderName).slice(0, 80),
          '#{시간}': _formatKstTime(new Date()),
          '#{주문번호}': '최근 주문 없음',
          '#{메시지}': message.trim().slice(0, 500),
        },
      });
      console.log(`채팅 알림톡 처리 결과: ${result.ok ? 'accepted' : 'rejected'} (${result.statusCode})`);
    } catch (e) { console.error('onNewChatMessage Alimtalk error', { code: _errorCode(e, 'chat-alimtalk-delivery-failed') }); }
  }
);

// ══════════════════════════════════════════════════════
// 7) 관리자 답변 → 해당 고객에게만 알림톡
// ══════════════════════════════════════════════════════
exports.onAdminChatReply = onDocumentCreated(
  { document: 'chats/{roomId}/messages/{messageId}', secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET] },
  async (event) => {
    const data = event.data?.data();
    if (!data || data.isAdmin !== true || data.isSystem === true) return;

    const message = String(data.message || data.text || '').trim();
    if (!message) return;

    try {
      const roomId = event.params.roomId;
      const roomSnap = await db.collection('chat_rooms').doc(roomId).get();
      const room = roomSnap.data() || {};
      const userId = String(room.userId || roomId || '').trim();
      if (!userId) {
        console.warn('관리자 답변 고객 식별 실패:', roomId);
        return;
      }

      const userSnap = await db.collection('users').doc(userId).get();
      const user = userSnap.data() || {};
      const phone = String(user.phone || user.phoneNumber || '').replace(/[^0-9+]/g, '');
      if (!/^\+?[0-9]{8,15}$/.test(phone)) {
        console.warn('고객 전화번호 없음 또는 형식 오류:', userId);
        return;
      }

      const result = await _sendSolapiAlimtalk({
        phone,
        templateId: KAKAO_CUSTOMER_CHAT_REPLY_TEMPLATE_ID,
        variables: { '#{답변내용}': message.slice(0, 500) },
      });
      console.log(`고객 답변 알림톡 처리 결과: ${result.ok ? 'accepted' : 'rejected'} (${result.statusCode})`);
    } catch (e) {
      console.error('onAdminChatReply Alimtalk error', { code: _errorCode(e, 'admin-chat-alimtalk-failed') });
    }
  }
);

// ══════════════════════════════════════════════════════
// 8) 🆕 관리자 FCM 토큰 자동 등록
// ══════════════════════════════════════════════════════
exports.registerAdminToken = onDocumentCreated(
  'admin_fcm_tokens/{docId}',
  async (event) => {
    const data = event.data?.data();
    if (!data?.token) return;
    const newToken = data.token;
    try {
      const tokensDoc = await db.doc(ADMIN_TOKENS_DOC).get();
      let tokens = tokensDoc.data()?.tokens || [];
      tokens = tokens.filter(t => t !== newToken);
      tokens.push(newToken);
      if (tokens.length > 10) tokens = tokens.slice(-10);
      await db.doc(ADMIN_TOKENS_DOC).set({ tokens, updatedAt: new Date() });
      console.log(`✅ 관리자 토큰 저장 완료 (총 ${tokens.length}개)`);
      await event.data.ref.delete();
    } catch (e) { console.error('registerAdminToken error', { code: _errorCode(e, 'admin-token-registration-failed') }); }
  }
);

// ══════════════════════════════════════════════════════
// 8) 포인트 1년 만료 처리 및 사전 안내
// 매일 새벽 실행: 만료 포인트를 소멸하고 30일 이내 만료 예정분을 알립니다.
// ══════════════════════════════════════════════════════
exports.expireUserPointsDaily = onSchedule('every day 03:10', async () => {
  const now = new Date();
  const noticeUntil = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);
  const usersSnap = await db.collection('users').get();
  let expiredCount = 0;
  let noticeCount = 0;

  for (const userDoc of usersSnap.docs) {
    const userRef = userDoc.ref;
    const historyRef = userRef.collection('point_history');
    // 기존 이력에는 expiresAt이 없을 수 있으므로 최근 이력을 읽어
    // 적립일 + 1년을 만료일로 보정한 뒤 서버에서 함께 처리합니다.
    const pendingSnap = await historyRef
      .orderBy('createdAt', 'desc')
      .limit(200)
      .get();

    for (const sourceDoc of pendingSnap.docs) {
      const source = sourceDoc.data();
      const amount = Number(source.amount || 0);
      const action = source.action || 'earn';
      const createdAt = source.createdAt?.toDate?.();
      const expiresAt = source.expiresAt?.toDate?.() ||
        (createdAt ? new Date(createdAt.getTime() + 365 * 24 * 60 * 60 * 1000) : null);
      if (amount <= 0 || !expiresAt || (action !== 'earn' && action !== 'admin')) continue;

      const daysLeft = Math.ceil((expiresAt.getTime() - now.getTime()) / 86400000);
      if (daysLeft >= 0 && daysLeft <= 30) {
        const noticeRef = historyRef.doc(`expiry_notice_${sourceDoc.id}`);
        const noticeSnap = await noticeRef.get();
        if (!noticeSnap.exists) {
          await db.collection('notifications').add({
            userId: userDoc.id,
            title: '포인트 소멸 예정 안내',
            body: `${amount.toLocaleString('ko-KR')}P가 ${expiresAt.getFullYear()}.${expiresAt.getMonth() + 1}.${expiresAt.getDate()}에 소멸 예정입니다.`,
            type: 'point_expiry',
            isRead: false,
            createdAt: FieldValue.serverTimestamp(),
          });
          await noticeRef.set({ action: 'expiry_notice', sourceId: sourceDoc.id, createdAt: FieldValue.serverTimestamp() });
          noticeCount++;
        }
      }

      if (expiresAt <= now) {
        const expireRef = historyRef.doc(`expire_${sourceDoc.id}`);
        await db.runTransaction(async (tx) => {
          if ((await tx.get(expireRef)).exists) return;
          const latestUser = await tx.get(userRef);
          const balance = Number(latestUser.data()?.points || 0);
          const expireAmount = Math.max(0, Math.min(balance, amount));
          if (expireAmount <= 0) return;
          tx.update(userRef, { points: balance - expireAmount });
          tx.set(expireRef, {
            action: 'expire',
            amount: -expireAmount,
            desc: `${expiresAt.getFullYear()}.${expiresAt.getMonth() + 1}.${expiresAt.getDate()} 적립 포인트 기간 만료 소멸`,
            orderId: source.orderId || null,
            createdAt: FieldValue.serverTimestamp(),
          });
          expiredCount++;
        });
      }
    }
  }
  console.log(`Point expiry completed: expired=${expiredCount}, notices=${noticeCount}`);
});

// ══════════════════════════════════════════════════════
// HTTP 관리자 인증
// ══════════════════════════════════════════════════════
// 관리자 계정의 Custom Claim을 복구할 수 있는 단일 소유자 이메일입니다.
// 실제 권한 부여는 서버에서 검증된 Firebase ID 토큰과 이메일 인증 상태를 함께 확인합니다.
const OWNER_ADMIN_EMAIL = 'chw243527@gmail.com';

// 직원 추가·해제는 Firestore isAdmin 필드만 바꾸면 Rules와 실제 토큰이
// 불일치하므로, 관리자 전용 서버 함수에서 Custom Claim도 함께 갱신합니다.
exports.setStaffAdminClaim = onRequest({
  cors: ['https://nextr.co.kr', 'https://fit-mall.web.app', 'http://localhost:5000'],
}, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Method Not Allowed' });
    return;
  }
  if (!(await requireAdmin(req, res))) return;
  if (req.adminEmail !== OWNER_ADMIN_EMAIL) {
    res.status(403).json({ error: 'Owner administrator required' });
    return;
  }
  if (!(await enforceRateLimit(req, res, `staff-claim:${req.adminUid}`, { limit: 20, windowMs: 60 * 60 * 1000 }))) return;
  try {
    const targetUid = String(req.body?.targetUid || '').trim();
    const grant = req.body?.grant === true;
    const currentUid = String(req.adminUid || '').trim();
    if (!targetUid || targetUid === currentUid) {
      res.status(400).json({ error: 'Invalid target user' });
      return;
    }
    const target = await getAuth().getUser(targetUid);
    const currentClaims = { ...(target.customClaims || {}) };
    if (grant) {
      currentClaims.admin = true;
    } else {
      delete currentClaims.admin;
      delete currentClaims.isAdmin;
    }
    await getAuth().setCustomUserClaims(targetUid, currentClaims);
    const profileRef = db.collection('users').doc(targetUid);
    await profileRef.update({
      isAdmin: grant,
      ...(grant && req.body?.staffRole
        ? { staffRole: String(req.body.staffRole).trim().slice(0, 50) }
        : { staffRole: FieldValue.delete() }),
      staffRoleUpdatedAt: FieldValue.serverTimestamp(),
    });
    await db.collection('access_logs').add({
      action: grant ? 'staff_admin_granted' : 'staff_admin_revoked',
      adminId: req.adminUid,
      targetUid,
      createdAt: FieldValue.serverTimestamp(),
    });
    res.json({ success: true, grant, targetUid });
  } catch (e) {
    console.error('setStaffAdminClaim error', { code: _errorCode(e, 'staff-admin-claim-failed') });
    res.status(404).json({ error: 'Target user not found or claim update failed' });
  }
});

exports.ensureOwnerAdminClaim = onRequest(async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Method Not Allowed' });
    return;
  }
  const header = req.get('authorization') || '';
  const match = header.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    res.status(401).json({ error: 'Missing Firebase ID token' });
    return;
  }
  try {
    const decoded = await getAuth().verifyIdToken(match[1]);
    if (decoded.email !== OWNER_ADMIN_EMAIL || decoded.email_verified !== true) {
      res.status(403).json({ error: 'Owner account required' });
      return;
    }
    if (!(await enforceRateLimit(req, res, `owner-claim:${decoded.uid}`, { limit: 5, windowMs: 15 * 60 * 1000 }))) return;
    const email = String(decoded.email || '').trim().toLowerCase();
    const account = await getAuth().getUser(decoded.uid);
    await getAuth().setCustomUserClaims(decoded.uid, {
      ...(account.customClaims || {}),
      admin: true,
    });
    res.json({ success: true });
  } catch (e) {
    console.error('ensureOwnerAdminClaim error', { code: _errorCode(e, 'owner-admin-claim-failed') });
    res.status(401).json({ error: 'Unable to verify administrator account' });
  }
});

async function requireAdmin(req, res) {
  const header = req.get('authorization') || '';
  const match = header.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    res.status(401).json({ error: 'Missing Firebase ID token' });
    return false;
  }

  try {
    const decoded = await getAuth().verifyIdToken(match[1]);
    const isAdmin = decoded.admin === true;
    if (!isAdmin) {
      res.status(403).json({ error: 'Admin access required' });
      return false;
    }
    req.adminUid = decoded.uid;
    req.adminEmail = String(decoded.email || '').trim().toLowerCase();
    return true;
  } catch (error) {
    console.error('HTTP admin authentication failed', { code: _errorCode(error, 'admin-authentication-failed') });
    res.status(401).json({ error: 'Invalid or expired Firebase ID token' });
    return false;
  }
}

// ══════════════════════════════════════════════════════
// 8) 서버 전용 Naver OAuth
// ══════════════════════════════════════════════════════
exports.startNaverOAuth = onRequest(
  { secrets: [NAVER_CLIENT_SECRET], cors: [
    'https://nextr.co.kr',
    'https://fit-mall.web.app',
    'http://localhost:5000',
  ] },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).json({ error: 'Method Not Allowed' });
      return;
    }
    const redirectUri = String(req.body?.redirectUri || '');
    if (!NAVER_ALLOWED_REDIRECTS.has(redirectUri)) {
      res.status(400).json({ error: 'Invalid redirect URI' });
      return;
    }
    const nonce = crypto.randomBytes(24).toString('base64url');
    const issuedAt = Date.now().toString();
    const payload = `${issuedAt}.${nonce}.${redirectUri}`;
    const signature = crypto
      .createHmac('sha256', NAVER_CLIENT_SECRET.value())
      .update(payload)
      .digest('base64url');
    const state = `${issuedAt}.${nonce}.${signature}`;
    const params = new URLSearchParams({
      response_type: 'code',
      client_id: NAVER_CLIENT_ID,
      redirect_uri: redirectUri,
      state,
    });
    res.json({
      authorizeUrl: `https://nid.naver.com/oauth2.0/authorize?${params}`,
      state,
    });
  }
);

exports.exchangeNaverCode = onRequest(
  { secrets: [NAVER_CLIENT_SECRET], cors: [
    'https://nextr.co.kr',
    'https://fit-mall.web.app',
    'http://localhost:5000',
  ] },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).json({ error: 'Method Not Allowed' });
      return;
    }
    if (!(await enforceRateLimit(req, res, 'naver-token-exchange', { limit: 20, windowMs: 15 * 60 * 1000 }))) return;
    const code = String(req.body?.code || '');
    const state = String(req.body?.state || '');
    const redirectUri = String(req.body?.redirectUri || '');
    if (!code || !state || !NAVER_ALLOWED_REDIRECTS.has(redirectUri)) {
      res.status(400).json({ error: 'code, state, and redirectUri are required' });
      return;
    }
    try {
      const stateParts = state.split('.');
      if (stateParts.length !== 3) throw new Error('Invalid state');
      const [issuedAt, nonce, signature] = stateParts;
      const issuedMs = Number(issuedAt);
      if (!Number.isFinite(issuedMs) || Date.now() - issuedMs > 10 * 60 * 1000) {
        throw new Error('Expired state');
      }
      const payload = `${issuedAt}.${nonce}.${redirectUri}`;
      const expected = crypto
        .createHmac('sha256', NAVER_CLIENT_SECRET.value())
        .update(payload)
        .digest('base64url');
      if (signature.length !== expected.length ||
          !crypto.timingSafeEqual(Buffer.from(signature), Buffer.from(expected))) {
        throw new Error('Invalid state signature');
      }

      const tokenParams = new URLSearchParams({
        grant_type: 'authorization_code',
        client_id: NAVER_CLIENT_ID,
        client_secret: NAVER_CLIENT_SECRET.value(),
        code,
        state,
      });
      const tokenResponse = await fetch(
        `https://nid.naver.com/oauth2.0/token?${tokenParams}`,
        { headers: { Accept: 'application/json' } }
      );
      const token = await tokenResponse.json();
      if (!tokenResponse.ok || !token.access_token) {
        console.error('Naver token exchange failed', { status: tokenResponse.status, code: String(token.error || 'token-exchange-failed').slice(0, 80) });
        res.status(401).json({ error: 'Naver authorization failed' });
        return;
      }

      const profileResponse = await fetch('https://openapi.naver.com/v1/nid/me', {
        headers: { Authorization: `Bearer ${token.access_token}` },
      });
      const profile = await profileResponse.json();
      const naver = profile?.response;
      if (!profileResponse.ok || !naver?.id) {
        res.status(401).json({ error: 'Naver profile lookup failed' });
        return;
      }

      const email = String(naver.email || `${naver.id}@naver.com`).toLowerCase();
      const name = String(naver.name || '네이버 사용자').slice(0, 100);
      const photoUrl = String(naver.profile_image || '').slice(0, 2000);
      const user = await _getOrCreateNaverUser({
        naverId: String(naver.id), email, name, photoUrl,
      });
      const customToken = await getAuth().createCustomToken(user.uid, {
        provider: 'naver',
        naverId: String(naver.id),
      });
      res.json({ customToken });
    } catch (error) {
      console.error('exchangeNaverCode error', { code: _errorCode(error, 'naver-token-exchange-failed') });
      res.status(500).json({ error: 'Naver login failed' });
    }
  }
);

// Kakao OAuth access token을 서버에서 검증하고 provider Custom Claim을 포함한
// Firebase Custom Token을 발급합니다. 클라이언트가 provider claim을 직접 만들 수 없게 합니다.
exports.exchangeKakaoToken = onRequest(
  {
    serviceAccount: '187081765755-compute@developer.gserviceaccount.com',
    cors: [
    'https://nextr.co.kr',
    'https://fit-mall.web.app',
    'http://localhost:5000',
  ] },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).json({ error: 'Method Not Allowed' });
      return;
    }
    if (!(await enforceRateLimit(req, res, 'kakao-token-exchange', { limit: 20, windowMs: 15 * 60 * 1000 }))) return;
    const accessToken = String(req.body?.accessToken || '');
    if (!accessToken || accessToken.length > 4096) {
      res.status(400).json({ error: 'Kakao access token is required' });
      return;
    }
    let stage = 'profile-request';
    try {
      const profileResponse = await fetch('https://kapi.kakao.com/v2/user/me', {
        headers: { Authorization: `Bearer ${accessToken}` },
      });
      const profile = await profileResponse.json();
      const kakaoId = String(profile?.id || '');
      if (!profileResponse.ok || !kakaoId) {
        res.status(401).json({ error: 'Kakao authorization failed' });
        return;
      }
      const account = profile.kakao_account || {};
      const properties = profile.properties || {};
      const email = String(account.email || `${kakaoId}@kakao.com`).toLowerCase();
      const name = String(properties.nickname || '카카오 사용자').slice(0, 100);
      const photoUrl = String(properties.profile_image || '').slice(0, 2000);
      let user;
      stage = 'firebase-user-lookup';
      try {
        user = await getAuth().getUserByEmail(email);
      } catch (error) {
        if (error.code !== 'auth/user-not-found') throw error;
        stage = 'firebase-user-create';
        user = await getAuth().createUser({ email, displayName: name, photoURL: photoUrl || undefined });
      }
      stage = 'firebase-custom-token';
      const customToken = await getAuth().createCustomToken(user.uid, {
        provider: 'kakao',
        kakaoId,
      });
      res.json({ customToken, email, name, photoUrl, kakaoId });
    } catch (error) {
      console.error('exchangeKakaoToken error', {
        stage,
        code: _errorCode(error, 'kakao-token-exchange-failed'),
      });
      res.status(500).json({
        error: 'Kakao login failed',
        code: _errorCode(error, 'kakao-token-exchange-failed'),
        stage,
      });
    }
  }
);

// iPhone Safari용 Kakao authorize 리디렉션의 authorization code를
// 서버에서 access token으로 교환합니다. REST API 키와 client secret은
// 브라우저에 노출하지 않고 Firebase Secret Manager에서만 읽습니다.
exports.exchangeKakaoCode = onRequest(
  {
    secrets: [KAKAO_REST_API_KEY, KAKAO_CLIENT_SECRET],
    cors: [
      'https://nextr.co.kr',
      'https://fit-mall.web.app',
      'http://localhost:5000',
    ],
  },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).json({ error: 'Method Not Allowed' });
      return;
    }
    if (!(await enforceRateLimit(req, res, 'kakao-code-exchange', { limit: 10, windowMs: 15 * 60 * 1000 }))) return;
    const code = String(req.body?.code || '');
    const redirectUri = String(req.body?.redirectUri || '');
    const allowedRedirects = new Set([
      'https://nextr.co.kr/kakao_callback.html',
      'https://fit-mall.web.app/kakao_callback.html',
      'http://localhost:5000/kakao_callback.html',
    ]);
    if (!code || code.length > 2048 || !allowedRedirects.has(redirectUri)) {
      res.status(400).json({ error: 'Invalid Kakao authorization request' });
      return;
    }
    try {
      const tokenParams = {
        grant_type: 'authorization_code',
        client_id: KAKAO_REST_API_KEY.value().trim(),
        redirect_uri: redirectUri,
        code: code.trim(),
        client_secret: KAKAO_CLIENT_SECRET.value().trim(),
      };
      const tokenBody = Object.entries(tokenParams)
        .map(([key, value]) => `${encodeURIComponent(key)}=${encodeURIComponent(value)}`)
        .join('&');
      const tokenResponse = await fetch('https://kauth.kakao.com/oauth/token', {
        method: 'POST',
        headers: {
          Accept: 'application/json',
          'Content-Type': 'application/x-www-form-urlencoded;charset=utf-8',
        },
        body: tokenBody,
      });
      const token = await tokenResponse.json();
      if (!tokenResponse.ok || !token.access_token) {
        console.error('Kakao authorization code exchange rejected', {
          httpStatus: tokenResponse.status,
          error: String(token.error || ''),
          errorDescription: String(token.error_description || ''),
          errorCode: String(token.error_code || ''),
          redirectUri,
        });
        // 원시 응답·자격증명은 노출하지 않고 Kakao의 제한된 오류 코드만
        // callback 진단에 사용할 수 있도록 반환합니다.
        res.status(401).json({
          error: 'Kakao authorization code exchange failed',
          code: String(token.error || token.error_code || 'token_exchange_failed').slice(0, 80),
          kakaoErrorCode: String(token.error_code || '').slice(0, 80),
          kakaoErrorDescription: String(token.error_description || '').slice(0, 160),
        });
        return;
      }
      const profileResponse = await fetch('https://kapi.kakao.com/v2/user/me', {
        headers: { Authorization: `Bearer ${token.access_token}` },
      });
      const profile = await profileResponse.json();
      const kakaoId = String(profile?.id || '');
      if (!profileResponse.ok || !kakaoId) {
        res.status(401).json({ error: 'Kakao user lookup failed' });
        return;
      }
      const account = profile.kakao_account || {};
      const properties = profile.properties || {};
      res.json({
        accessToken: String(token.access_token),
        kakaoId,
        email: String(account.email || `${kakaoId}@kakao.com`).toLowerCase(),
        name: String(account.profile?.nickname || properties.nickname || '카카오 사용자').slice(0, 100),
        photoUrl: String(account.profile?.profile_image_url || properties.profile_image || '').slice(0, 2000),
      });
    } catch (error) {
      console.error('exchangeKakaoCode error', { code: _errorCode(error, 'kakao-code-exchange-failed') });
      res.status(500).json({ error: 'Kakao login failed' });
    }
  }
);

// ══════════════════════════════════════════════════════
// 9) 서버 전용 SOLAPI 알림 발송
// ══════════════════════════════════════════════════════
const ALLOWED_ORDER_NOTIFICATION_KINDS = new Set([
  'order_confirmed', 'shipped', 'delivered', 'cancelled',
]);

async function requireSignedIn(req, res, { checkRevoked = false } = {}) {
  const header = req.get('authorization') || '';
  const match = header.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    res.status(401).json({ error: 'Missing Firebase ID token' });
    return null;
  }
  try {
    return await getAuth().verifyIdToken(match[1], checkRevoked);
  } catch (error) {
    console.error('HTTP authentication failed', { code: _errorCode(error, 'authentication-failed') });
    res.status(401).json({ error: 'Invalid or expired Firebase ID token' });
    return null;
  }
}

// Authenticated endpoints still need abuse controls. The raw IP is never stored;
// only a one-way hash is used as part of the rate-limit document ID.
async function enforceRateLimit(req, res, key, { limit, windowMs }) {
  // Cloud Functions/Google Front End가 정규화한 req.ip만 사용합니다.
  // 클라이언트가 임의로 보낼 수 있는 x-forwarded-for는 신뢰하지 않습니다.
  const ip = req.ip || 'unknown';
  const bucketKey = crypto.createHash('sha256')
    .update(`${key}:${ip}`)
    .digest('hex');
  const ref = db.collection('_rate_limits').doc(bucketKey);
  const now = Date.now();
  let allowed = false;
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.data() || {};
    const decision = rateLimitDecision({
      now,
      startedAt: Number(data.startedAt || 0),
      count: Number(data.count || 0),
      limit,
      windowMs,
    });
    if (decision.allowed) {
      const update = {
        startedAt: decision.startedAt,
        count: decision.count,
      };
      if (decision.reset) {
        tx.set(ref, { ...update, expiresAt: new Date(now + windowMs) });
      } else {
        tx.update(ref, update);
      }
      allowed = true;
    }
  });
  if (!allowed) {
    res.status(429).json({ error: 'Too many requests. Please try again later.' });
  }
  return allowed;
}

// ══════════════════════════════════════════════════════
// 9) 본인 계정 삭제 (인증 사용자 전용)
// - 고객의 직접 확인 + Firebase ID 토큰 검증을 거칩니다.
// - 주문·결제 등 보존이 필요한 기록은 개인식별정보만 익명화합니다.
// - 나머지 계정 데이터, 채팅, 알림, 리뷰, 저장 파일은 제거합니다.
// ══════════════════════════════════════════════════════
exports.deleteMyAccount = onRequest(
  { cors: ['https://nextr.co.kr', 'https://fit-mall.web.app', 'http://localhost:5000'] },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).json({ error: 'Method Not Allowed' });
      return;
    }

    // 무단 호출을 막기 위해 취소·폐기된 토큰도 거부합니다.
    const decoded = await requireSignedIn(req, res, { checkRevoked: true });
    if (!decoded) return;
    if (req.body?.confirmAccountDeletion !== true) {
      res.status(400).json({ error: 'Explicit account deletion confirmation is required' });
      return;
    }
    const reason = String(req.body?.reason || '').trim();
    const detail = String(req.body?.detail || '').trim().slice(0, 300);
    if (!reason || reason.length > 80) {
      res.status(400).json({ error: 'A valid account deletion reason is required.', code: 'reason-required' });
      return;
    }

    // 오래된 로그인 토큰만으로 실행되는 실수·탈취 위험을 줄입니다.
    const authTimeMs = Number(decoded.auth_time || 0) * 1000;
    const maxAuthAgeMs = 15 * 60 * 1000;
    if (!authTimeMs || Date.now() - authTimeMs > maxAuthAgeMs) {
      res.status(401).json({
        error: 'Recent sign-in required',
        code: 'recent-login-required',
      });
      return;
    }

    const uid = decoded.uid;
    try {
      const userDoc = await db.collection('users').doc(uid).get();
      if (decoded.admin === true) {
        res.status(403).json({
          error: 'Administrator accounts must be deleted through an owner-approved process.',
          code: 'admin-account-protected',
        });
        return;
      }

      const summary = await _removeAccountData(uid, decoded.email || '');
      // 탈퇴 사유는 개인 식별자 없이 서비스 개선용 통계 자료로만 보관합니다.
      await db.collection('account_deletion_feedback').add({
        reason,
        detail,
        createdAt: FieldValue.serverTimestamp(),
      });
      // 데이터 처리에 성공한 뒤 인증 계정을 마지막에 삭제합니다.
      await getAuth().deleteUser(uid);
      console.log('Account deletion completed:', { summary });
      res.status(200).json({ success: true, summary });
    } catch (error) {
      // 이메일·전화번호·주문 내용 등 개인정보는 오류 로그에 남기지 않습니다.
      console.error('deleteMyAccount failed:', {
        code: error?.code || 'unknown',
      });
      res.status(500).json({
        error: 'Account deletion could not be completed. Please try again or contact support.',
      });
    }
  }
);

async function _removeAccountData(uid, email) {
  const summary = {
    deleted: {},
    anonymizedOrders: 0,
    anonymizedRequests: 0,
  };

  // 1) 보존 의무가 있을 수 있는 주문 기록은 거래 증빙만 남기고 개인식별정보를 제거합니다.
  const orderSnapshot = await db.collection('orders').where('userId', '==', uid).get();
  const orderIds = orderSnapshot.docs.map((doc) => doc.id);
  await _anonymizeDocuments(orderSnapshot.docs, {
    userId: '',
    userName: '탈퇴회원',
    userEmail: '',
    userPhone: '',
    userAddress: '',
    recipientName: '',
    recipientPhone: '',
    shippingAddress: '',
    deletedUser: true,
    anonymizedAt: FieldValue.serverTimestamp(),
  });
  summary.anonymizedOrders = orderSnapshot.size;

  // 주문을 표시하는 관리자 알림에서도 고객 이름을 지웁니다.
  for (const orderIdChunk of _chunk(orderIds, 30)) {
    const notifications = await db.collection('admin_notifications')
      .where('orderId', 'in', orderIdChunk).get();
    await _anonymizeDocuments(notifications.docs, {
      customerName: '탈퇴회원',
      body: '탈퇴회원의 주문 기록',
      anonymizedAt: FieldValue.serverTimestamp(),
    });
  }

  // 2) 공개 리뷰·리뷰 이미지·고객 상담은 삭제합니다.
  const reviewSnapshot = await db.collection('reviews').where('userId', '==', uid).get();
  const productIds = [...new Set(reviewSnapshot.docs
    .map((doc) => String(doc.data().productId || ''))
    .filter(Boolean))];
  for (const reviewDoc of reviewSnapshot.docs) {
    await _deleteStoragePrefix(`reviews/${reviewDoc.id}/`);
  }
  summary.deleted.reviews = await _deleteDocumentRefs(reviewSnapshot.docs);
  await _refreshProductReviewStats(productIds);

  await _recursiveDeleteDocument(db.collection('chats').doc(uid));
  await db.collection('chat_rooms').doc(uid).delete().catch(() => {});
  summary.deleted.chat = 1;

  // 3) 즉시 삭제할 개인 설정·알림·신청·동의 이력입니다.
  summary.deleted.notifications = await _deleteQuery(
    db.collection('notifications').where('userId', '==', uid)
  );
  summary.deleted.restockAlerts = await _deleteQuery(
    db.collection('restock_alerts').where('userId', '==', uid)
  );
  summary.deleted.privacyRequests = await _deleteQuery(
    db.collection('privacy_requests').where('userId', '==', uid)
  );
  summary.deleted.consentHistory = await _deleteQuery(
    db.collection('consent_history').where('userId', '==', uid)
  );

  // 교환·반품·디자인 요청은 주문 증빙을 위해 남길 수 있으므로 식별 정보만 익명화합니다.
  for (const collectionName of ['exchange_requests', 'design_requests']) {
    const snapshot = await db.collection(collectionName).where('userId', '==', uid).get();
    await _anonymizeDocuments(snapshot.docs, {
      userId: '',
      userName: '탈퇴회원',
      userEmail: '',
      userPhone: '',
      userAddress: '',
      customerName: '탈퇴회원',
      customerEmail: '',
      customerPhone: '',
      address: '',
      deletedUser: true,
      anonymizedAt: FieldValue.serverTimestamp(),
    });
    summary.anonymizedRequests += snapshot.size;
  }

  // 사용자 문서의 하위 컬렉션(포인트 이력 포함)과 별도 사용자 트리를 정리합니다.
  await _recursiveDeleteDocument(db.collection('user_coupons').doc(uid));
  await _recursiveDeleteDocument(db.collection('size_profiles').doc(uid));
  await db.collection('fcmTokens').doc(uid).delete().catch(() => {});
  await _recursiveDeleteDocument(db.collection('users').doc(uid));
  summary.deleted.userData = 1;

  // 발송되지 않은 이메일에 남은 주소도 제거합니다. 이메일이 없는 소셜 계정은 건너뜁니다.
  if (email) {
    summary.deleted.queuedEmails = await _deleteQuery(
      db.collection('email_queue').where('params.to_email', '==', email)
    );
  }

  return summary;
}

async function _deleteQuery(query) {
  const snapshot = await query.get();
  return _deleteDocumentRefs(snapshot.docs);
}

async function _deleteDocumentRefs(docs) {
  let deleted = 0;
  for (const docsChunk of _chunk(docs, 400)) {
    const batch = db.batch();
    for (const doc of docsChunk) batch.delete(doc.ref);
    await batch.commit();
    deleted += docsChunk.length;
  }
  return deleted;
}

async function _anonymizeDocuments(docs, values) {
  for (const docsChunk of _chunk(docs, 400)) {
    const batch = db.batch();
    for (const doc of docsChunk) batch.set(doc.ref, values, { merge: true });
    await batch.commit();
  }
}

async function _recursiveDeleteDocument(docRef) {
  const snapshot = await docRef.get();
  if (snapshot.exists) await db.recursiveDelete(docRef);
}

async function _deleteStoragePrefix(prefix) {
  try {
    await getStorage().bucket().deleteFiles({ prefix, force: true });
  } catch (error) {
    // 저장 파일이 없는 경우 등은 탈퇴 전체를 막지 않습니다.
    if (error?.code !== 404) console.warn('Storage cleanup skipped:', { prefix, code: error?.code });
  }
}

async function _refreshProductReviewStats(productIds) {
  for (const productId of productIds) {
    const snapshot = await db.collection('reviews').where('productId', '==', productId).get();
    const ratings = snapshot.docs
      .map((doc) => Number(doc.data().rating || 0))
      .filter((rating) => Number.isFinite(rating) && rating > 0);
    const rating = ratings.length
      ? Number((ratings.reduce((sum, value) => sum + value, 0) / ratings.length).toFixed(1))
      : 0;
    await db.collection('products').doc(productId).set({
      rating,
      reviewCount: ratings.length,
    }, { merge: true });
  }
}

function _chunk(items, size) {
  const chunks = [];
  for (let i = 0; i < items.length; i += size) chunks.push(items.slice(i, i + size));
  return chunks;
}

// ══════════════════════════════════════════════════════
// 10) 안전한 결제 의도 생성·승인·주문 확정
// - 금액·상품명·배송비·쿠폰·포인트는 클라이언트 값이 아닌 서버 데이터로 계산합니다.
// - 카드/간편결제는 토스 승인 성공 후에만 orders 문서를 생성합니다.
// ══════════════════════════════════════════════════════
const PAYMENT_CORS = ['https://nextr.co.kr', 'https://fit-mall.web.app', 'http://localhost:5000'];
const PAYMENT_INTENT_TTL_MS = 30 * 60 * 1000;
const BANK_TRANSFER_TTL_MS = 24 * 60 * 60 * 1000;
const SHIPPING_FREE_THRESHOLD = 300000;
const DEFAULT_SHIPPING_FEE = 4000;

const EXCHANGE_SELF_FAULT_REASONS = new Set([
  '색상, 사이즈를 바꾸고 싶어요',
  '다른 이유가 있어요',
]);

// 교환·반품 신청은 클라이언트가 금액/귀책/지역을 정하지 못하도록
// 주문 원본과 사유를 서버에서 재검증한 뒤 Admin SDK로만 생성합니다.
exports.submitExchangeReturnRequest = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Method Not Allowed' });
    return;
  }
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  if (!(await enforceRateLimit(req, res, `exchange-return:${decoded.uid}`, { limit: 5, windowMs: 10 * 60 * 1000 }))) return;

  try {
    const body = req.body || {};
    const orderId = String(body.orderId || '').trim().slice(0, 120);
    const type = String(body.type || '').trim();
    const reason = String(body.reason || '').trim().slice(0, 200);
    const detail = String(body.detail || '').trim().slice(0, 3000);
    const imageUrls = Array.isArray(body.imageUrls)
      ? body.imageUrls.filter((url) => typeof url === 'string').map((url) => url.slice(0, 2000)).slice(0, 10)
      : [];
    if (!orderId || !['return', 'exchange'].includes(type) || !reason) {
      res.status(400).json({ error: '교환·반품 신청 정보가 올바르지 않습니다.' });
      return;
    }
    const orderRef = db.collection('orders').doc(orderId);
    const orderSnap = await orderRef.get();
    if (!orderSnap.exists || orderSnap.data()?.userId !== decoded.uid) {
      res.status(403).json({ error: '이 주문에 대한 신청 권한이 없습니다.' });
      return;
    }
    const order = orderSnap.data() || {};
    const eligibility = isExchangeReturnEligible(order);
    if (!eligibility.eligible) {
      res.status(409).json({ error: '현재 교환·반품을 신청할 수 없는 주문입니다.', code: eligibility.reason });
      return;
    }
    const sellerFault = !EXCHANGE_SELF_FAULT_REASONS.has(reason);
    const originalItem = Array.isArray(order.items) ? order.items[0] || {} : {};
    if (type === 'exchange' && body.exchangeProductId
        && String(body.exchangeProductId) !== String(originalItem.productId || '')) {
      res.status(400).json({ error: '동일 상품의 옵션만 교환할 수 있습니다.' });
      return;
    }
    const shipping = calculateExchangeReturnShipping({
      address: order.userAddress || order.deliveryAddress || order.shippingAddress || '',
      sellerFault,
    });
    const settlement = type === 'return'
      ? buildRefundSettlement({ order, shipping })
      : { refundAmount: 0, refundShippingFee: 0, refundStatus: 'not_applicable' };
    const active = await db.collection('exchange_requests')
      .where('orderId', '==', orderId)
      .where('userId', '==', decoded.uid)
      .where('status', 'in', ['pending', 'pending_payment', 'approved'])
      .limit(1)
      .get();
    if (!active.empty) {
      res.status(409).json({ error: '이미 처리 중인 교환·반품 신청이 있습니다.' });
      return;
    }
    const requestRef = db.collection('exchange_requests').doc();
    const requestData = {
      orderId,
      userId: decoded.uid,
      userName: String(order.userName || '').slice(0, 100),
      type,
      isReturn: type === 'return',
      reason,
      detail,
      imageUrls,
      pickupMethod: body.pickupMethod === 'already_sent' ? 'already_sent' : 'pickup',
      returnTrackingNumber: String(body.returnTrackingNumber || '').slice(0, 80),
      returnTrackingCompany: String(body.returnTrackingCompany || '').slice(0, 60),
      exchangeSize: type === 'exchange' ? String(body.exchangeSize || '').slice(0, 40) : null,
      exchangeColor: type === 'exchange' ? String(body.exchangeColor || '').slice(0, 80) : null,
      exchangeProductId: type === 'exchange' ? String(body.exchangeProductId || '').slice(0, 120) : null,
      exchangeProductName: type === 'exchange' ? String(originalItem.productName || '').slice(0, 200) : null,
      // 아래 금액·귀책·지역 값은 body에서 읽지 않고 서버 계산값만 저장합니다.
      isSellerFault: sellerFault,
      shippingBySelf: !sellerFault,
      shippingFee: shipping.fee,
      shippingFeePayer: shipping.payer,
      shippingRegion: shipping.region,
      payMethod: !sellerFault ? String(body.payMethod || '').slice(0, 20) : '',
      shippingPaymentStatus: !sellerFault ? 'unpaid' : 'not_required',
      status: !sellerFault ? 'pending_payment' : 'pending',
      ...settlement,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    await requestRef.create(requestData);
    res.status(200).json({
      success: true,
      requestId: requestRef.id,
      status: requestData.status,
      shippingFee: shipping.fee,
      shippingRegion: shipping.region,
      requiresShippingPayment: !sellerFault,
    });
  } catch (error) {
    console.error('submitExchangeReturnRequest failed', { code: _errorCode(error, 'exchange-request-failed') });
    res.status(400).json({ error: '교환·반품 신청을 처리하지 못했습니다.' });
  }
});

// 고객 귀책 교환·반품 배송비 결제 준비는 서버 계산값과 Firestore Transaction만 사용합니다.
exports.prepareExchangeShippingPayment = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  if (!(await enforceRateLimit(req, res, `exchange-shipping-prepare:${decoded.uid}`, { limit: 8, windowMs: 15 * 60 * 1000 }))) return;
  try {
    await prepareExchangeShippingPayment({ body: req.body, user: decoded, repo: createExchangeRepository(db), res });
  } catch (error) {
    console.error('prepareExchangeShippingPayment failed', { code: _errorCode(error, 'exchange-shipping-prepare-failed') });
    res.status(Number(error?.status) >= 400 && Number(error?.status) < 500 ? Number(error.status) : 400)
      .json({ error: '교환·반품 배송비 결제를 준비하지 못했습니다.', code: _errorCode(error, 'exchange-shipping-prepare-failed') });
  }
});

// Toss 승인 결과는 서버에서 검증하고, 승인 후에만 배송비 결제 상태를 paid로 바꿉니다.
exports.confirmExchangeShippingPayment = onRequest({ secrets: [TOSS_SECRET_KEY], cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  const requestId = String(req.body?.requestId || '').trim().slice(0, 150);
  if (!(await enforceRateLimit(req, res, `exchange-shipping-confirm:${decoded.uid}:${requestId}`, { limit: 8, windowMs: 15 * 60 * 1000 }))) return;
  try {
    await confirmExchangeShippingPayment({ body: req.body, user: decoded, repo: createExchangeRepository(db), toss: createTossClient(), res });
  } catch (error) {
    console.error('confirmExchangeShippingPayment failed', { code: _errorCode(error, 'exchange-shipping-confirm-failed') });
    res.status(Number(error?.status) >= 400 && Number(error?.status) < 500 ? Number(error.status) : 400)
      .json({ error: '교환·반품 배송비 결제를 승인하지 못했습니다.', code: _errorCode(error, 'exchange-shipping-confirm-failed') });
  }
});

// 반품 환불은 관리자만 호출할 수 있으며 환불 금액은 exchange_requests의 서버 계산값만 사용합니다.
exports.refundExchangeReturn = onRequest({ secrets: [TOSS_SECRET_KEY], cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  const requestId = String(req.body?.requestId || '').trim().slice(0, 150);
  if (!(await enforceRateLimit(req, res, `exchange-refund:${decoded.uid}:${requestId}`, { limit: 8, windowMs: 15 * 60 * 1000 }))) return;
  try {
    await refundExchangeReturn({ body: req.body, user: decoded, repo: createExchangeRepository(db), toss: createTossClient(), res });
  } catch (error) {
    console.error('refundExchangeReturn failed', { code: _errorCode(error, 'exchange-refund-failed') });
    res.status(Number(error?.status) >= 400 && Number(error?.status) < 500 ? Number(error.status) : 400)
      .json({ error: '반품 환불을 처리하지 못했습니다.', code: _errorCode(error, 'exchange-refund-failed') });
  }
});

// 신규 회원 가입 혜택: 사용자 본인만 호출할 수 있고,
// 포인트 이력과 고정 쿠폰 문서를 멱등 키로 사용해 재호출에도 중복 지급하지 않습니다.
exports.claimWelcomeBonus = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Method Not Allowed' });
    return;
  }
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  if (!(await enforceRateLimit(req, res, `welcome:${decoded.uid}`, { limit: 3, windowMs: 24 * 60 * 60 * 1000 }))) return;

  try {
    const userRef = db.collection('users').doc(decoded.uid);
    const bonusRef = userRef.collection('point_history').doc('welcome_bonus');
    const couponRef = db.collection('user_coupons').doc(decoded.uid)
      .collection('coupons').doc('welcome_3000');
    let pointsGranted = false;
    let couponGranted = false;

    await db.runTransaction(async (tx) => {
      const bonusSnap = await tx.get(bonusRef);
      const couponSnap = await tx.get(couponRef);
      const userSnap = await tx.get(userRef);
      if (!userSnap.exists) throw new Error('User profile not found');

      if (!bonusSnap.exists) {
        const currentPoints = Number(userSnap.data()?.points || 0);
        tx.update(userRef, { points: currentPoints + 1000 });
        tx.set(bonusRef, {
          action: 'admin',
          amount: 1000,
          desc: '회원가입 축하 포인트',
          createdAt: FieldValue.serverTimestamp(),
          expiresAt: new Date(Date.now() + 365 * 24 * 60 * 60 * 1000),
        });
        pointsGranted = true;
      }

      if (!couponSnap.exists) {
        tx.set(couponRef, {
          couponId: 'welcome_3000',
          code: 'WELCOME3000',
          name: '신규회원 3,000원 할인 쿠폰',
          type: 'fixed',
          value: 3000,
          minOrderAmount: 60000,
          isUsed: false,
          isReserved: false,
          isStackable: true,
          isDownloadable: false,
          downloadCount: 0,
          expiresAt: new Date(Date.now() + 30 * 24 * 60 * 60 * 1000),
          createdAt: FieldValue.serverTimestamp(),
        });
        couponGranted = true;
      }
    });

    res.json({ success: true, pointsGranted, couponGranted, amount: pointsGranted ? 1000 : 0 });
  } catch (error) {
    console.error('claimWelcomeBonus failed:', { code: error?.code || 'welcome-benefit-failed' });
    res.status(400).json({ error: 'Welcome benefits could not be processed' });
  }
});

exports.createSecureOrder = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  // 결제 요청은 ID 토큰의 서명·발급자·대상 검증을 수행합니다.
  // checkRevoked=true는 Firebase Auth REST 호출을 추가로 요구해
  // 런타임 OAuth 토큰 오류로 결제창 진입 전 요청이 막힐 수 있습니다.
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  if (!(await enforceRateLimit(req, res, `create-order:${decoded.uid}`, { limit: 10, windowMs: 10 * 60 * 1000 }))) return;
  try {
    const isAnonymous = decoded.firebase?.sign_in_provider === 'anonymous';
    const rawPayload = _readCheckoutPayload(req.body);
    const payload = isAnonymous
      ? { ...rawPayload, couponIds: [], couponId: '', usedPoints: 0 }
      : rawPayload;
    if (isAnonymous) {
      const guestRef = db.collection('users').doc(decoded.uid);
      const guestSnap = await guestRef.get();
      if (!guestSnap.exists) {
        await guestRef.set({
          id: decoded.uid,
          name: payload.customerName || '비회원',
          email: payload.customerEmail || '',
          phone: payload.customerPhone || '',
          isAdmin: false,
          isGuest: true,
          grade: 'guest',
          points: 0,
          wishlist: [],
          createdAt: FieldValue.serverTimestamp(),
        });
      }
    }
    const prepared = await _prepareOrderFromServerData(decoded.uid, payload);
    if (prepared.isBankTransfer) {
      await _finalizeBankTransferOrder(decoded.uid, prepared);
      res.status(200).json({ success: true, orderId: prepared.orderId, amount: prepared.order.totalAmount, bankTransfer: true });
      return;
    }
    await db.runTransaction(async (tx) => {
      const userRef = db.collection('users').doc(decoded.uid);
      const user = await tx.get(userRef);
      if (!user.exists) throw new Error('User profile unavailable');
      await _reserveBenefits(tx, decoded.uid, prepared, prepared.orderId, user.data() || {});
      tx.set(db.collection('payment_intents').doc(prepared.orderId), {
        userId: decoded.uid,
        status: 'pending',
        amount: prepared.order.totalAmount,
        order: prepared.order,
        couponId: prepared.couponId || null,
        couponIds: prepared.couponIds,
        usedPoints: prepared.usedPoints,
        expiresAt: new Date(Date.now() + PAYMENT_INTENT_TTL_MS),
        createdAt: FieldValue.serverTimestamp(),
      });
    });
    res.status(200).json({ success: true, orderId: prepared.orderId, amount: prepared.order.totalAmount, orderName: prepared.orderName });
  } catch (error) {
    console.error('createSecureOrder failed:', { code: error?.code || 'checkout-preparation-failed' });
    res.status(400).json({ error: _safeCheckoutError(error) });
  }
});

// 상담완료된 기존 주문을 새 주문으로 만들지 않고, 주문번호 그대로 Toss 결제창에 연결합니다.
exports.prepareNextrConsultationPayment = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  const orderId = String(req.body?.orderId || '').trim().slice(0, 120);
  if (!orderId) { res.status(400).json({ error: '주문번호가 필요합니다.' }); return; }
  if (!(await enforceRateLimit(req, res, `prepare-consultation:${decoded.uid}:${orderId}`, { limit: 8, windowMs: 15 * 60 * 1000 }))) return;
  try {
    const orderRef = db.collection('orders').doc(orderId);
    const orderSnap = await orderRef.get();
    const order = orderSnap.data() || {};
    if (!orderSnap.exists || order.userId !== decoded.uid) {
      res.status(403).json({ error: '이 주문의 결제 권한이 없습니다.' }); return;
    }
    if (order.orderType !== 'group' || !Array.isArray(order.items) ||
        !order.items.length || order.items.some((item) => !isNextrConsultationPaymentProduct({
          category: item?.customOptions?.productCategory || item?.category,
          name: item?.productName || item?.name,
        }))) {
      res.status(409).json({ error: '싱글렛·라운드티 상담 주문만 결제할 수 있습니다.' }); return;
    }
    if (order.customOptions?.consultationStatus !== 'completed' || order.paymentStatus === 'paid'
        || ['cancelled', 'refunded'].includes(String(order.status || ''))) {
      res.status(409).json({ error: '현재 결제할 수 없는 주문입니다.' }); return;
    }
    const amount = Math.floor(Number(order.totalAmount || 0));
    if (!Number.isSafeInteger(amount) || amount < 100) {
      res.status(400).json({ error: '주문 결제금액이 올바르지 않습니다.' }); return;
    }
    const intentRef = db.collection('payment_intents').doc(orderId);
    const existingIntent = await intentRef.get();
    const existing = existingIntent.data() || {};
    if (existing.status === 'confirmed') {
      res.status(409).json({ error: '이미 결제가 완료된 주문입니다.' }); return;
    }
    if (existing.status === 'approving' || existing.status === 'recovery_required') {
      res.status(409).json({ error: '결제 상태를 확인하는 중입니다. 잠시 후 주문내역을 확인해 주세요.' }); return;
    }
    const orderName = String(order.items?.[0]?.productName || '상담 주문').slice(0, 100);
    await intentRef.set({
      userId: decoded.uid,
      status: 'pending',
      amount,
      order,
      consultationOrder: true,
      expiresAt: new Date(Date.now() + PAYMENT_INTENT_TTL_MS),
      createdAt: existing.createdAt || FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    res.json({ success: true, orderId, orderName, amount });
  } catch (error) {
    console.error('prepareNextrConsultationPayment failed:', { code: _errorCode(error, 'consultation-payment-preparation-failed') });
    res.status(400).json({ error: '결제를 준비하지 못했습니다.' });
  }
});

exports.confirmSecurePayment = onRequest({ secrets: [TOSS_SECRET_KEY], cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  // 결제 승인도 기본 ID 토큰 검증만 사용해 런타임 OAuth 의존성을 피합니다.
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  const orderId = String(req.body?.orderId || '').trim().slice(0, 120);
  if (!(await enforceRateLimit(req, res, `confirm-payment:${decoded.uid}:${orderId}`, { limit: 8, windowMs: 15 * 60 * 1000 }))) return;
  const paymentKey = String(req.body?.paymentKey || '').trim();
  const amount = Number(req.body?.amount);
  if (!paymentKey || !orderId || !Number.isSafeInteger(amount) || amount <= 0) {
    res.status(400).json({ error: 'Invalid payment confirmation request' }); return;
  }
  let tossApproved = false;
  let intentRef;
  try {
    intentRef = db.collection('payment_intents').doc(orderId);
    const intentSnap = await intentRef.get();
    const intent = intentSnap.data();
    if (!intentSnap.exists || intent.userId !== decoded.uid) {
      res.status(403).json({ error: 'Payment request is unavailable' }); return;
    }
    // 결제 성공 리디렉션이 새로고침·중복 호출된 경우 이미 확정된 주문을
    // 오류로 처리하지 않고 성공으로 반환합니다. 결제키와 금액은 계속 대조합니다.
    if (intent.status === 'confirmed') {
      if (intent.paymentKey && intent.paymentKey !== paymentKey) {
        res.status(409).json({ error: 'Payment key does not match the payment request' }); return;
      }
      if (intent.amount !== amount) {
        res.status(400).json({ error: 'Payment amount does not match the secure order' }); return;
      }
      res.status(200).json({ success: true, orderId, paymentKey, method: intent.paymentMethod || '' }); return;
    }
    if (!['pending', 'approving'].includes(intent.status)) {
      res.status(403).json({ error: 'Payment request is unavailable' }); return;
    }
    if (intent.paymentKey && intent.paymentKey !== paymentKey) {
      res.status(409).json({ error: 'Payment key does not match the payment request' }); return;
    }
    const intentExpiresAt = intent.expiresAt?.toDate?.().getTime();
    if (!Number.isFinite(intentExpiresAt)
        || intentExpiresAt < Date.now()
        || intent.amount !== amount) {
      res.status(400).json({ error: 'Payment request is expired or does not match the secure order' }); return;
    }
    await intentRef.update({
      status: 'approving',
      paymentKey,
      approvalStartedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    const secret = TOSS_SECRET_KEY.value();
    if (!secret) { res.status(503).json({ error: 'Payment service is not configured' }); return; }
    const tossResponse = await fetch('https://api.tosspayments.com/v1/payments/confirm', {
      method: 'POST',
      headers: {
        Authorization: `Basic ${Buffer.from(`${secret}:`).toString('base64')}`,
        'Content-Type': 'application/json',
        'Idempotency-Key': `confirm-${orderId}`,
      },
      body: JSON.stringify({ paymentKey, orderId, amount: intent.amount }),
    });
    const toss = await tossResponse.json();
    if (!tossResponse.ok || toss.orderId !== orderId || Number(toss.totalAmount) !== intent.amount) {
      console.warn('Toss payment confirmation rejected:', { status: tossResponse.status, code: toss?.code || 'unknown' });
      await intentRef.update({ status: 'pending', paymentKey: FieldValue.delete(), lastApprovalError: String(toss?.code || 'approval-rejected').slice(0, 120), updatedAt: FieldValue.serverTimestamp() }).catch(() => {});
      res.status(400).json({ error: 'Payment approval failed' }); return;
    }
    tossApproved = true;
    console.info('confirmSecurePayment toss approved; finalizing order', {
      uid: decoded.uid,
      orderId,
      amount: intent.amount,
    });
    await db.runTransaction(async (tx) => {
      const latest = await tx.get(intentRef);
      const latestData = latest.data();
      if (!latest.exists || latestData.userId !== decoded.uid) throw new Error('Payment request unavailable');
      if (latestData.status === 'confirmed') return;
      // 승인 요청 직전에 status를 approving으로 바꾸므로, 같은 요청의
      // 트랜잭션에서는 pending과 approving 모두 정상 상태입니다.
      if (!['pending', 'approving'].includes(latestData.status)) {
        throw new Error('Payment request unavailable');
      }
      const orderRef = db.collection('orders').doc(orderId);
      const existingOrder = await tx.get(orderRef);
      if (existingOrder.exists && latestData.consultationOrder === true) {
        const currentOrder = existingOrder.data() || {};
        tx.update(orderRef, {
          status: 'design_review',
          paymentStatus: 'paid',
          paymentKey,
          paymentMethod: toss.method || '카드 결제',
          paidAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
          customOptions: {
            ...(currentOrder.customOptions || {}),
            consultationStatus: 'design_review',
            consultationPaymentPending: false,
          },
        });
      } else if (!existingOrder.exists) {
        await _reserveOrderStock(tx, latestData.order);
        tx.set(orderRef, {
          ..._withInitialGroupConsultationStatus(latestData.order),
          status: _orderNeedsAutomaticDesignReview(latestData.order)
            ? 'design_review'
            : 'confirmed',
          paymentStatus: 'paid',
          stockReserved: true,
          paymentKey,
          paymentMethod: toss.method || latestData.order.paymentMethod,
          // 가상계좌 DEPOSIT_CALLBACK의 secret과 대조하기 위해 승인 시 저장합니다.
          tossPaymentSecret: typeof toss.secret === 'string' ? toss.secret : null,
          paidAt: FieldValue.serverTimestamp(),
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
      await _commitReservedBenefits(tx, decoded.uid, latestData, orderId);
      tx.update(intentRef, { status: 'confirmed', paymentKey, confirmedAt: FieldValue.serverTimestamp() });
    });
    console.info('confirmSecurePayment order finalized', {
      uid: decoded.uid,
      orderId,
      paymentMethod: toss.method || '',
    });
    res.status(200).json({ success: true, orderId, paymentKey, method: toss.method || '' });
  } catch (error) {
    console.error('confirmSecurePayment failed:', { code: error?.code || 'payment-confirmation-failed' });
    if (tossApproved && intentRef) {
      await intentRef.update({
        status: 'recovery_required',
        recoveryReason: 'Toss approved but order finalization failed',
        recoveryError: _errorCode(error, 'payment-finalization-failed'),
        recoveryAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      }).catch(() => {});
      res.status(202).json({ success: false, recoveryRequired: true, error: '결제는 승인되었으며 주문을 확인 중입니다.' });
      return;
    }
    if (intentRef) await intentRef.update({ status: 'pending', updatedAt: FieldValue.serverTimestamp() }).catch(() => {});
    res.status(400).json({ error: 'Payment could not be finalized. Please contact support if payment was completed.' });
  }
});

// 인증된 현금영수증 발급
// 결제키로 주문을 조회해 현재 로그인 사용자의 결제인지 확인한 뒤 토스에 요청합니다.
exports.issueCashReceiptSecure = onRequest({ secrets: [TOSS_SECRET_KEY], cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  if (!(await enforceRateLimit(req, res, `cash-receipt:${decoded.uid}`, { limit: 5, windowMs: 60 * 60 * 1000 }))) return;
  const paymentKey = String(req.body?.paymentKey || '').trim().slice(0, 200);
  const identity = String(req.body?.customerIdentityNumber || '').replace(/[^0-9]/g, '');
  const type = String(req.body?.type || '').trim();
  const taxFreeAmount = Number(req.body?.taxFreeAmount || 0);
  if (!paymentKey || !['소득공제', '지출증빙'].includes(type)
      || !/^([0-9]{10}|[0-9]{11}|[0-9]{13})$/.test(identity)
      || !Number.isSafeInteger(taxFreeAmount) || taxFreeAmount < 0) {
    res.status(400).json({ error: 'Invalid cash receipt request' }); return;
  }
  try {
    const orderSnap = await db.collection('orders').where('paymentKey', '==', paymentKey).limit(1).get();
    const orderDoc = orderSnap.docs[0];
    const order = orderDoc?.data();
    if (!orderDoc || !order || order.userId !== decoded.uid || order.paymentStatus !== 'paid') {
      res.status(403).json({ error: 'Payment does not belong to the signed-in user' }); return;
    }
    const secret = TOSS_SECRET_KEY.value();
    if (!secret) { res.status(503).json({ error: 'Payment service is not configured' }); return; }
    const tossResponse = await fetch(
      `https://api.tosspayments.com/v1/payments/${encodeURIComponent(paymentKey)}/cash-receipts`,
      {
        method: 'POST',
        headers: {
          Authorization: `Basic ${Buffer.from(`${secret}:`).toString('base64')}`,
          'Content-Type': 'application/json',
          'Idempotency-Key': `cash-receipt-${orderDoc.id}-${type}`,
        },
        body: JSON.stringify({
          customerIdentityNumber: identity,
          type,
          ...(taxFreeAmount > 0 ? { taxFreeAmount } : {}),
        }),
      },
    );
    const toss = await tossResponse.json().catch(() => ({}));
    if (tossResponse.ok || toss.code === 'ALREADY_REGISTERED_CASH_RECEIPT') {
      res.status(200).json({
        success: true,
        alreadyIssued: toss.code === 'ALREADY_REGISTERED_CASH_RECEIPT',
        receiptKey: toss.receiptKey || null,
        orderId: toss.orderId || orderDoc.id,
      });
      return;
    }
    console.warn('Cash receipt request rejected:', { status: tossResponse.status, code: toss.code || 'unknown' });
    res.status(400).json({ error: 'Cash receipt issuance failed' });
  } catch (error) {
    console.error('issueCashReceiptSecure failed:', { code: error?.code || 'cash-receipt-failed' });
    res.status(400).json({ error: 'Cash receipt issuance failed' });
  }
});

// 토스 가상계좌 입금 완료 웹훅
// 입금 이벤트를 받으면 주문번호·secret·결제금액·결제상태를 모두 확인한 뒤 확정합니다.
exports.tossVirtualAccountWebhook = onRequest(
  { secrets: [TOSS_SECRET_KEY] },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).send('Method Not Allowed');
      return;
    }
    const payload = req.body && typeof req.body === 'object' ? req.body : {};
    const eventType = String(payload.eventType || '').trim();
    const data = payload.data && typeof payload.data === 'object' ? payload.data : payload;
    const orderId = String(data.orderId || '').trim();
    const callbackSecret = String(data.secret || '').trim();
    const status = String(data.status || '').trim().toUpperCase();

    if (eventType && eventType !== 'DEPOSIT_CALLBACK') {
      res.status(400).send('Unsupported event');
      return;
    }
    if (!orderId || !callbackSecret || !status) {
      res.status(400).send('Invalid webhook payload');
      return;
    }

    try {
      const orderRef = db.collection('orders').doc(orderId);
      const orderSnap = await orderRef.get();
      if (!orderSnap.exists) {
        // 토스 재전송 대상으로 남기기 위해 404를 반환합니다.
        res.status(404).send('Order not found');
        return;
      }
      const order = orderSnap.data() || {};
      const storedSecret = String(order.tossPaymentSecret || '').trim();
      const sameLength = storedSecret.length === callbackSecret.length;
      const secretMatches = sameLength && crypto.timingSafeEqual(
        Buffer.from(storedSecret), Buffer.from(callbackSecret),
      );
      if (!storedSecret || !secretMatches) {
        console.error('Toss webhook secret mismatch', { orderId, status });
        res.status(401).send('Invalid webhook secret');
        return;
      }

      if (status === 'CANCELED' || status === 'CANCELLED') {
        await db.runTransaction(async (tx) => {
          const latest = await tx.get(orderRef);
          const latestData = latest.data() || {};
          if (!latest.exists || latestData.paymentStatus === 'paid') return;
          tx.update(orderRef, {
            paymentStatus: 'cancelled',
            status: latestData.status === 'pending' ? 'cancelled' : latestData.status,
            updatedAt: FieldValue.serverTimestamp(),
          });
        });
        res.status(200).send('OK');
        return;
      }

      if (status !== 'DONE') {
        // WAITING_FOR_DEPOSIT 등은 아직 결제완료가 아니므로 확정하지 않습니다.
        res.status(200).send('OK');
        return;
      }

      const secretKey = TOSS_SECRET_KEY.value();
      const authHeader = `Basic ${Buffer.from(`${secretKey}:`).toString('base64')}`;
      const tossResponse = await fetch(
        `https://api.tosspayments.com/v1/payments/orders/${encodeURIComponent(orderId)}`,
        { headers: { Authorization: authHeader, 'Content-Type': 'application/json' } },
      );
      const tossPayment = await tossResponse.json().catch(() => ({}));
      if (!tossResponse.ok || tossPayment.status !== 'DONE'
          || Number(tossPayment.totalAmount) !== Number(order.totalAmount)) {
        console.error('Toss webhook payment verification failed', {
          orderId,
          httpStatus: tossResponse.status,
          tossStatus: tossPayment.status,
        });
        res.status(400).send('Payment verification failed');
        return;
      }

      await db.runTransaction(async (tx) => {
        const latest = await tx.get(orderRef);
        const latestData = latest.data() || {};
        if (!latest.exists || latestData.paymentStatus === 'paid') return;
        tx.update(orderRef, {
          status: _orderNeedsAutomaticDesignReview(latestData)
            ? 'design_review'
            : 'confirmed',
          paymentStatus: 'paid',
          paymentKey: tossPayment.paymentKey || latestData.paymentKey || null,
          paymentMethod: tossPayment.method || latestData.paymentMethod || '무통장입금',
          paidAt: latestData.paidAt || FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      });
      res.status(200).send('OK');
    } catch (error) {
      console.error('tossVirtualAccountWebhook failed', { code: _errorCode(error, 'virtual-account-webhook-failed') });
      res.status(500).send('Webhook processing failed');
    }
  },
);

exports.cancelSecurePayment = onRequest({ secrets: [TOSS_SECRET_KEY], cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  if (!(await enforceRateLimit(req, res, `cancel-payment:${decoded.uid}`, { limit: 20, windowMs: 60 * 60 * 1000 }))) return;
  const rawOrderId = String(req.body?.orderId || '').trim().slice(0, 120);
  // 일부 클라이언트가 prefix를 소문자로 전달하므로 문서 ID 형식으로 정규화합니다.
  const orderId = rawOrderId.replace(/^ord-/i, 'ORD-').replace(/^grp-/i, 'GRP-');
  const cancelReason = String(req.body?.cancelReason || '고객 요청').trim().slice(0, 200);
  const cancelType = req.body?.cancelType === 'company_fault'
    ? 'company_fault'
    : 'customer_change';
  let cancelOrderRef;
  let tossRefundCompleted = false;
  let pendingRefundDetails;
  try {
    let orderRef = db.collection('orders').doc(orderId);
    cancelOrderRef = orderRef;
    let orderSnap = await orderRef.get();
    if (!orderSnap.exists && rawOrderId !== orderId) {
      const legacyRef = db.collection('orders').doc(rawOrderId);
      const legacySnap = await legacyRef.get();
      if (legacySnap.exists) {
        orderRef = legacyRef;
        cancelOrderRef = orderRef;
        orderSnap = legacySnap;
      }
    }
    if (!orderSnap.exists) {
      const byOrderField = await db.collection('orders')
        .where('id', 'in', [rawOrderId, orderId].filter((value, index, values) =>
          values.indexOf(value) === index))
        .limit(1)
        .get();
      if (!byOrderField.empty && byOrderField.docs[0].data()?.userId === decoded.uid) {
        orderRef = byOrderField.docs[0].ref;
        cancelOrderRef = orderRef;
        orderSnap = byOrderField.docs[0];
      }
    }
    const order = orderSnap.data() || {};

    if (orderSnap.exists && order.userId !== decoded.uid) {
      res.status(403).json({ error: 'You do not have permission to cancel this order' });
      return;
    }
    if (orderSnap.exists && order.userId === decoded.uid) {
      if (['cancelled', 'refunded'].includes(order.status) || order.paymentStatus === 'refunded') {
        res.status(200).json({ success: true, alreadyCancelled: true });
        return;
      }
      // 디자인 수정중부터는 디자인 제작이 시작되므로 모든 단체주문 취소를 차단합니다.
      const consultationStatus = order.customOptions?.consultationStatus;
      const cancellableStatuses = ['pending', 'confirmed'];
      const isConsultationProductOrder = Array.isArray(order.items) && order.items.some((item) => {
        const category = String(item?.customOptions?.productCategory || item?.category || '').toLowerCase();
        const name = String(item?.productName || item?.name || '').toLowerCase();
        return category.includes('싱글렛') || category.includes('라운드티') ||
          name.includes('싱글렛') || name.includes('라운드티');
      });
      const consultationCompletedForOtherProduct =
        !isConsultationProductOrder && consultationStatus === 'completed';
      const consultationProductInProduction =
        isConsultationProductOrder && ['processing', 'production'].includes(String(order.status));
      if (!cancellableStatuses.includes(order.status) ||
          consultationCompletedForOtherProduct ||
          consultationProductInProduction) {
        res.status(409).json({ error: 'This order can no longer be cancelled' });
        return;
      }

      // 무통장입금은 Toss 결제키가 없으므로 주문 상태와 예약 혜택만 취소합니다.
      if (!order.paymentKey) {
        const bankTotalAmount = Math.max(0, Math.floor(Number(order.totalAmount || 0)));
        const bankShippingFee = Math.max(0, Math.floor(Number(order.shippingFee || 0)));
        const bankRefundAmount = cancelType === 'company_fault'
          ? bankTotalAmount
          : Math.max(0, bankTotalAmount - bankShippingFee);
        const bankNoRefund = bankRefundAmount <= 0;
        const bankNoRefundReason = cancelType === 'customer_change'
          ? '단순 변심 환불액이 배송비 차감 후 0원입니다.'
          : '쿠폰·포인트 적용으로 환불 금액이 0원입니다.';
        let benefitRestore = { restoredCouponIds: [], eventCouponIds: [] };
        await db.runTransaction(async (tx) => {
          const latest = await tx.get(orderRef);
          const latestOrder = latest.data() || {};
          if (!latest.exists || latestOrder.userId !== decoded.uid) throw new Error('Order unavailable');
          await _restoreOrderStock(tx, orderRef, latestOrder);
          benefitRestore = await _restoreCommittedBenefits(
            tx, decoded.uid, orderId, latestOrder,
          );
          tx.update(orderRef, {
            status: 'cancelled',
            paymentStatus: 'cancelled',
            refundStatus: bankNoRefund ? 'no_refund' : 'not_applicable',
            cancelType,
            refundShippingFee: cancelType === 'company_fault' ? bankShippingFee : 0,
            refundAmount: bankRefundAmount,
            refundTotalAmount: bankRefundAmount,
            noRefund: bankNoRefund,
            noRefundReason: bankNoRefund
              ? bankNoRefundReason
              : FieldValue.delete(),
            restoredCouponIds: benefitRestore.restoredCouponIds,
            eventCouponNotRestored: benefitRestore.eventCouponIds.length > 0,
            eventCouponIds: benefitRestore.eventCouponIds,
            couponRestoreNotice: benefitRestore.eventCouponIds.length > 0
              ? '이벤트성 쿠폰은 주문 취소 후 복구되지 않습니다.'
              : FieldValue.delete(),
            cancelReason,
            cancelledAt: FieldValue.serverTimestamp(),
            updatedAt: FieldValue.serverTimestamp(),
          });
        });
        res.status(200).json({
          success: true,
          orderId,
          paymentStatus: 'cancelled',
          noRefund: bankNoRefund,
          noRefundNotice: bankNoRefund
            ? `주문은 취소되었지만 ${bankNoRefundReason}`
            : null,
          couponNotice: benefitRestore.eventCouponIds.length > 0
            ? '이벤트성 쿠폰은 주문 취소 후 복구되지 않습니다.'
            : null,
        });
        return;
      }

      // Toss에서 이미 전액·부분 취소된 결제는 취소 API를 다시 호출하지 않습니다.
      // 먼저 현재 결제 상태를 조회하고, 이미 취소된 경우 주문만 멱등적으로 동기화합니다.
      const existingToss = await _fetchTossPayment(order.paymentKey);
      const existingCancellation = summarizeTossCancellation(existingToss);
      if (existingCancellation) {
        await _reconcileTossCancellation(orderRef, order, existingToss);
        res.status(200).json({
          success: true,
          orderId,
          alreadyCancelled: true,
          paymentStatus: existingCancellation.fullyCanceled ? 'refunded' : 'partially_refunded',
        });
        return;
      }

      const shippingFee = Math.max(0, Math.floor(Number(order.shippingFee || 0)));
      const totalAmount = Math.max(0, Math.floor(Number(order.totalAmount || 0)));
      const refundShippingFee = cancelType === 'company_fault' ? shippingFee : 0;
      const refundAmount = cancelType === 'company_fault'
        ? totalAmount
        : Math.max(0, totalAmount - shippingFee);
      const cancelAmount = refundAmount < totalAmount ? refundAmount : null;
      pendingRefundDetails = {
        refundAmount,
        refundShippingFee,
        refundTotalAmount: refundAmount,
      };
      // 쿠폰·포인트·배송비 차감으로 실제 환불액이 0원이면 Toss에 0원 취소를
      // 요청하지 않고 주문 취소만 처리합니다. 회사 귀책도 동일하게 적용합니다.
      const noRefundDueToShipping = refundAmount <= 0;
      const noRefundReason = cancelType === 'customer_change'
        ? '단순 변심 환불액이 배송비 차감 후 0원입니다.'
        : '쿠폰·포인트 적용으로 환불 금액이 0원입니다.';
      if (!noRefundDueToShipping) {
        const secret = TOSS_SECRET_KEY.value();
        if (!secret) throw new Error('Payment service is not configured');
        const tossResponse = await fetch(
          `https://api.tosspayments.com/v1/payments/${encodeURIComponent(order.paymentKey)}/cancel`,
          {
            method: 'POST',
            headers: {
              Authorization: `Basic ${Buffer.from(`${secret}:`).toString('base64')}`,
              'Content-Type': 'application/json',
            },
            body: JSON.stringify({
              cancelReason,
              ...(cancelAmount !== null ? { cancelAmount } : {}),
            }),
          },
        );
        const toss = await tossResponse.json().catch(() => ({}));
        if (!tossResponse.ok || !['CANCELED', 'PARTIAL_CANCELED'].includes(toss.status)) {
          console.warn('Toss cancellation rejected', { orderId, status: tossResponse.status, code: toss.code });
          res.status(400).json({ error: toss.message || 'Payment cancellation was rejected' });
          return;
        }
        tossRefundCompleted = true;
      }

      // 단순 변심은 상품 금액만 환불하고 배송비는 환불하지 않습니다.
      // 회사 측 귀책은 전체 결제 금액을 환불합니다.

      let benefitRestore = { restoredCouponIds: [], eventCouponIds: [] };
      await db.runTransaction(async (tx) => {
        const latest = await tx.get(orderRef);
        const latestOrder = latest.data() || {};
        if (!latest.exists || latestOrder.userId !== decoded.uid) throw new Error('Order unavailable');
        if (['cancelled', 'refunded'].includes(latestOrder.status) || latestOrder.paymentStatus === 'refunded') return;
        await _restoreOrderStock(tx, orderRef, latestOrder);
        benefitRestore = await _restoreCommittedBenefits(
          tx, decoded.uid, orderId, latestOrder,
        );
        tx.update(orderRef, {
          status: 'cancelled',
          paymentStatus: noRefundDueToShipping
            ? 'cancelled_no_refund'
            : (cancelAmount === null ? 'refunded' : 'partially_refunded'),
          refundStatus: noRefundDueToShipping
            ? 'no_refund'
            : (cancelAmount === null ? 'completed' : 'partial_completed'),
          cancelType,
          refundAmount,
          refundShippingFee,
          refundTotalAmount: refundAmount,
          noRefund: noRefundDueToShipping,
          noRefundReason: noRefundDueToShipping
            ? noRefundReason
            : FieldValue.delete(),
          restoredCouponIds: benefitRestore.restoredCouponIds,
          eventCouponNotRestored: benefitRestore.eventCouponIds.length > 0,
          eventCouponIds: benefitRestore.eventCouponIds,
          couponRestoreNotice: benefitRestore.eventCouponIds.length > 0
            ? '이벤트성 쿠폰은 주문 취소 후 복구되지 않습니다.'
            : FieldValue.delete(),
          cancelReason,
          cancelledAt: FieldValue.serverTimestamp(),
          refundedAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      });
      res.status(200).json({
        success: true,
        orderId,
        paymentStatus: noRefundDueToShipping
          ? 'cancelled_no_refund'
          : (cancelAmount === null ? 'refunded' : 'partially_refunded'),
        noRefund: noRefundDueToShipping,
        refundAmount,
        refundShippingFee,
        refundTotalAmount: refundAmount,
        noRefundNotice: noRefundDueToShipping
          ? `주문은 취소되었지만 ${noRefundReason}`
          : null,
        couponNotice: benefitRestore.eventCouponIds.length > 0
          ? '이벤트성 쿠폰은 주문 취소 후 복구되지 않습니다.'
          : null,
      });
      return;
    }

    // 주문번호 형식인데 주문이 없으면 성공으로 오판하지 않습니다.
    if (/^(ord|grp)-/i.test(rawOrderId)) {
      res.status(404).json({ error: 'Order not found' });
      return;
    }
    // 결제 전 이탈/실패는 기존처럼 결제 의도만 해제합니다.
    await _releasePaymentIntent(decoded.uid, orderId);
    res.status(200).json({ success: true });
  } catch (error) {
    if (tossRefundCompleted && cancelOrderRef) {
      await cancelOrderRef.set({
        status: 'cancelled',
        paymentStatus: 'refund_pending',
        refundStatus: 'pending',
        refundFinalizationRequired: true,
        ...(pendingRefundDetails || {}),
        cancelReason,
        cancelType,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true }).catch(() => {});
      console.error('cancelSecurePayment finalization pending after Toss refund', {
        orderId,
        code: _errorCode(error, 'cancel-finalization-pending'),
      });
      // Toss 취소가 이미 성공했으므로 클라이언트에 결제 취소 실패로
      // 표시하지 않습니다. reconciliation 배치가 주문 후처리를 재시도합니다.
      res.status(200).json({
        success: true,
        orderId,
        paymentStatus: 'refund_pending',
        refundPending: true,
        refundFinalizationRequired: true,
        notice: '결제 취소는 완료되었으며 주문 상태를 정리하는 중입니다.',
      });
      return;
    }
    console.error('cancelSecurePayment failed', { orderId, code: _errorCode(error, 'cancel-failed') });
    res.status(400).json({ error: 'Payment cancellation could not be processed' });
  }
});

// 결제 실패 리디렉션은 토스 승인이 실제로 완료됐을 수 있으므로
// cancelSecurePayment를 호출하지 않습니다. 미승인 의도만 안전하게 해제하고,
// 승인된 결제는 reconciliation 대상이라는 응답을 반환합니다.
exports.releaseFailedPaymentIntent = onRequest({ secrets: [TOSS_SECRET_KEY], cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  if (!(await enforceRateLimit(req, res, `release-failed-payment:${decoded.uid}`, { limit: 20, windowMs: 60 * 60 * 1000 }))) return;
  const orderId = String(req.body?.orderId || '').trim().slice(0, 120);
  if (!orderId) { res.status(400).json({ error: 'Invalid order ID' }); return; }
  try {
    const orderRef = db.collection('orders').doc(orderId);
    const orderSnap = await orderRef.get();
    const order = orderSnap.data() || {};
    if (orderSnap.exists && order.userId !== decoded.uid) {
      res.status(403).json({ error: 'You do not have permission to release this payment' });
      return;
    }
    if (orderSnap.exists && ['paid', 'partially_refunded', 'refund_pending', 'refunded'].includes(order.paymentStatus)) {
      res.status(200).json({ success: false, recoveryRequired: true, orderId });
      return;
    }

    const intentRef = db.collection('payment_intents').doc(orderId);
    const intentSnap = await intentRef.get();
    const intent = intentSnap.data() || {};
    if (!intentSnap.exists || intent.userId !== decoded.uid) {
      res.status(200).json({ success: true, released: false, orderId });
      return;
    }

    if (intent.paymentKey) {
      const toss = await _fetchTossPayment(intent.paymentKey);
      if (toss.status === 'DONE') {
        if (!orderSnap.exists) await _finalizeRecoveredPayment(orderId, intent, toss);
        res.status(200).json({ success: false, recoveryRequired: true, orderId });
        return;
      }
      if (!['CANCELED', 'ABORTED', 'EXPIRED'].includes(toss.status)) {
        res.status(200).json({ success: false, recoveryRequired: true, orderId });
        return;
      }
    }

    await _releasePaymentIntent(decoded.uid, orderId, true);
    res.status(200).json({ success: true, released: true, orderId });
  } catch (error) {
    console.error('releaseFailedPaymentIntent failed', { orderId, code: _errorCode(error, 'failed-payment-release-error') });
    res.status(400).json({ error: 'Failed payment recovery could not be processed' });
  }
});

async function _finalizePendingRefund(orderRef) {
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(orderRef);
    const order = snap.data() || {};
    if (!snap.exists || order.refundFinalizationRequired !== true) return;
    const uid = String(order.userId || '').trim();
    if (!uid) throw new Error('refund-owner-missing');
    await _restoreOrderStock(tx, orderRef, order);
    const benefitRestore = await _restoreCommittedBenefits(tx, uid, orderRef.id, order);
    const totalAmount = Math.max(0, Math.floor(Number(order.totalAmount || 0)));
    const refundAmount = Math.max(0, Math.floor(Number(order.refundAmount || 0)));
    const fullyRefunded = refundAmount >= totalAmount;
    tx.update(orderRef, {
      status: 'cancelled',
      paymentStatus: fullyRefunded ? 'refunded' : 'partially_refunded',
      refundStatus: fullyRefunded ? 'completed' : 'partial_completed',
      noRefund: false,
      refundFinalizationRequired: false,
      restoredCouponIds: benefitRestore.restoredCouponIds,
      eventCouponNotRestored: benefitRestore.eventCouponIds.length > 0,
      eventCouponIds: benefitRestore.eventCouponIds,
      couponRestoreNotice: benefitRestore.eventCouponIds.length > 0
        ? '이벤트성 쿠폰은 주문 취소 후 복구되지 않습니다.'
        : FieldValue.delete(),
      refundedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
}

exports.reconcilePendingRefunds = onSchedule('every 10 minutes', async () => {
  const snapshot = await db.collection('orders')
    .where('refundFinalizationRequired', '==', true)
    .limit(50)
    .get();
  for (const doc of snapshot.docs) {
    try {
      await _finalizePendingRefund(doc.ref);
    } catch (error) {
      await _recordRecoveryFailure(doc.ref, 'refund-finalization', error);
      console.error('reconcilePendingRefunds failed', {
        orderId: doc.id,
        code: _errorCode(error, 'refund-finalization-failed'),
      });
    }
  }
});

function _isEventCoupon(coupon) {
  return coupon?.isEvent === true
    || coupon?.eventCoupon === true
    || coupon?.couponType === 'event'
    || coupon?.category === 'event';
}

async function _restoreCommittedBenefits(tx, uid, orderId, order) {
  // 일부 레거시 단체주문은 userId가 비어 있을 수 있습니다.
  // 결제 취소·환불 상태 반영을 사용자 혜택 복원 실패로 막지 않습니다.
  if (!String(uid || '').trim()) return { restoredCouponIds: [], eventCouponIds: [] };
  const refundRef = db.collection('users').doc(uid).collection('point_history').doc(nextrOperationId('refund', orderId));
  const refundSnap = await tx.get(refundRef);
  if (refundSnap.exists) return { restoredCouponIds: [], eventCouponIds: [] };

  const usedPoints = Math.max(0, Number(order.usedPoints || 0));
  if (usedPoints > 0) {
    const userRef = db.collection('users').doc(uid);
    const userSnap = await tx.get(userRef);
    const balance = Math.floor(Number(userSnap.data()?.points || 0));
    // 탈퇴·마이그레이션 등으로 사용자 문서가 없더라도 결제 취소 전체가
    // 실패하지 않도록 병합 저장합니다. 포인트 이력은 아래 멱등 문서로 남깁니다.
    tx.set(userRef, { points: balance + usedPoints }, { merge: true });
    tx.set(refundRef, {
      action: 'refund', amount: usedPoints, desc: `주문 ${orderId} 취소 포인트 복구`,
      orderId, createdAt: FieldValue.serverTimestamp(),
    });
  }

  const couponIds = Array.isArray(order.couponIds)
    ? order.couponIds
    : (order.couponId ? [order.couponId] : []);
  const couponRefs = couponIds.map((couponId) =>
    db.collection('user_coupons').doc(uid).collection('coupons').doc(couponId));
  const couponSnaps = [];
  for (const couponRef of couponRefs) couponSnaps.push(await tx.get(couponRef));
  const restoredCouponIds = [];
  const eventCouponIds = [];
  for (let i = 0; i < couponIds.length; i += 1) {
    const couponId = couponIds[i];
    if (_isEventCoupon(couponSnaps[i].data() || {})) {
      eventCouponIds.push(couponId);
      continue;
    }
    restoredCouponIds.push(couponId);
    // 쿠폰이 관리자 정리·마이그레이션으로 이미 삭제된 경우에도
    // Toss 환불 자체를 실패시키지 않도록 문서를 병합 복원합니다.
    tx.set(couponRefs[i], {
      isUsed: false,
      isReserved: false,
      usedOrderId: FieldValue.delete(),
      usedAt: FieldValue.delete(),
      reservedOrderId: FieldValue.delete(),
      reservedAt: FieldValue.delete(),
    }, { merge: true });
  }
  return { restoredCouponIds, eventCouponIds };
}

// 결제 승인 시 차감한 기성품 재고를 주문 취소 시 한 번만 복원합니다.
// 단체주문은 재고를 예약하지 않으므로 대상에서 제외합니다.
async function _restoreOrderStock(tx, orderRef, order) {
  // 단체주문은 기성품 재고를 예약하지 않으므로, 취소 동기화에서
  // 불필요한 상품 조회·트랜잭션 쓰기를 수행하지 않습니다.
  if (order?.orderType === 'group' || !order?.stockReserved || order.stockRestoredAt) return;
  const demand = new Map();
  for (const row of Array.isArray(order.items) ? order.items : []) {
    const options = row?.customOptions || {};
    if (order.orderType === 'group' || options.orderType === 'group') continue;
    const productId = String(row?.productId || row?.id || '').trim();
    const size = String(row?.selectedSize || row?.size || '').trim();
    const color = String(row?.selectedColor || row?.color || '').trim();
    const quantity = Number(row?.quantity || row?.qty || 0);
    if (!productId || !size || !color || !Number.isInteger(quantity) || quantity <= 0) continue;
    const key = `${productId}\u0000${size}\u0000${color}`;
    demand.set(key, (demand.get(key) || 0) + quantity);
  }
  const byProduct = new Map();
  for (const [key, quantity] of demand) {
    const [productId, size, color] = key.split('\u0000');
    if (!byProduct.has(productId)) byProduct.set(productId, []);
    byProduct.get(productId).push({ size, color, quantity });
  }
  const snapshots = new Map();
  for (const productId of byProduct.keys()) {
    const ref = db.collection('products').doc(productId);
    snapshots.set(productId, { ref, snap: await tx.get(ref) });
  }
  for (const [productId, entries] of byProduct) {
    const { ref, snap } = snapshots.get(productId);
    if (!snap.exists) continue;
    const data = snap.data() || {};
    if (!data.stockData || typeof data.stockData !== 'object') continue;
    const next = JSON.parse(JSON.stringify(data.stockData));
    for (const { size, color, quantity } of entries) {
      if (!next[size] || typeof next[size] !== 'object') next[size] = {};
      next[size][color] = Number(next[size][color] || 0) + quantity;
    }
    const stockCount = Object.values(next).reduce((sum, colors) =>
      sum + Object.values(colors || {}).reduce((inner, value) => inner + Number(value || 0), 0), 0);
    const soldOutSizes = Object.entries(next)
      .filter(([, colors]) => Object.values(colors || {}).every((value) => Number(value || 0) <= 0))
      .map(([size]) => size);
    tx.update(ref, { stockData: next, stockCount, soldOutSizes, updatedAt: FieldValue.serverTimestamp() });
  }
  tx.update(orderRef, { stockRestoredAt: FieldValue.serverTimestamp() });
}

async function _fetchTossPayment(paymentKey) {
  const secret = TOSS_SECRET_KEY.value();
  if (!secret || !paymentKey) throw new Error('Payment service is not configured');
  const response = await fetch(`https://api.tosspayments.com/v1/payments/${encodeURIComponent(paymentKey)}`, {
    headers: { Authorization: `Basic ${Buffer.from(`${secret}:`).toString('base64')}` },
  });
  const data = await response.json();
  if (!response.ok) {
    const error = new Error(`Toss payment lookup failed: ${response.status}`);
    error.code = `toss-payment-lookup-http-${response.status}`;
    throw error;
  }
  return data;
}

async function _fetchTossPaymentByOrderId(orderId) {
  const secret = TOSS_SECRET_KEY.value();
  if (!secret || !orderId) throw new Error('Payment service is not configured');
  const response = await fetch(
    `https://api.tosspayments.com/v1/payments/orders/${encodeURIComponent(orderId)}`,
    { headers: { Authorization: `Basic ${Buffer.from(`${secret}:`).toString('base64')}` } },
  );
  const data = await response.json();
  if (!response.ok) {
    const error = new Error(`Toss order lookup failed: ${response.status}`);
    error.code = `toss-order-lookup-http-${response.status}`;
    throw error;
  }
  return data;
}

async function _reconcileTossCancellation(orderRef, order, toss) {
  const cancellation = summarizeTossCancellation(toss);
  if (!cancellation) return false;
  if (String(toss.orderId || '').trim() !== orderRef.id) {
    throw new Error('Toss payment order ID does not match the shop order');
  }
  if (cancellation.totalAmount !== Math.max(0, Math.floor(Number(order.totalAmount || 0)))) {
    throw new Error('Toss payment amount does not match the shop order');
  }

  const cancelReason = String(
    toss.cancels?.[toss.cancels.length - 1]?.cancelReason || '토스페이먼츠 결제 취소',
  ).slice(0, 200);
  await db.runTransaction(async (tx) => {
    const latest = await tx.get(orderRef);
    const latestOrder = latest.data() || {};
    if (!latest.exists) throw new Error('Shop order not found');

    const common = {
      paymentKey: toss.paymentKey || latestOrder.paymentKey || null,
      tossStatus: cancellation.status,
      tossLastReconciledAt: FieldValue.serverTimestamp(),
      tossCancellationSource: 'toss-reconciliation',
      tossCancellationReason: cancelReason,
      refundAmount: cancellation.refundedAmount,
      refundTotalAmount: cancellation.refundedAmount,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (!cancellation.fullyCanceled) {
      tx.update(orderRef, {
        ...common,
        paymentStatus: 'partially_refunded',
        refundStatus: 'partial_completed',
      });
      return;
    }

    // 재고·혜택 복원 함수는 marker와 멱등 문서로 중복 복원을 방지합니다.
    await _restoreOrderStock(tx, orderRef, latestOrder);
    const benefitRestore = await _restoreCommittedBenefits(
      tx,
      String(latestOrder.userId || '').trim(),
      orderRef.id,
      latestOrder,
    );
    tx.update(orderRef, {
      ...common,
      status: 'cancelled',
      paymentStatus: 'refunded',
      refundStatus: 'completed',
      cancelReason,
      cancelType: 'toss_dashboard',
      noRefund: false,
      restoredCouponIds: benefitRestore.restoredCouponIds,
      eventCouponNotRestored: benefitRestore.eventCouponIds.length > 0,
      eventCouponIds: benefitRestore.eventCouponIds,
      cancelledAt: FieldValue.serverTimestamp(),
      refundedAt: FieldValue.serverTimestamp(),
    });
  });
  return true;
}

async function _finalizeRecoveredPayment(intentId, intent, toss) {
  if (!intent || toss?.orderId !== intentId || Number(toss.totalAmount) !== Number(intent.amount)) {
    throw new Error('Recovered payment does not match secure intent');
  }
  const intentRef = db.collection('payment_intents').doc(intentId);
  await db.runTransaction(async (tx) => {
    const latest = await tx.get(intentRef);
    const latestData = latest.data() || {};
    if (!latest.exists || latestData.status === 'confirmed') return;
    if (!['recovery_required', 'approving'].includes(latestData.status)) throw new Error('Intent is not recoverable');
    const orderRef = db.collection('orders').doc(intentId);
    const existingOrder = await tx.get(orderRef);
    if (!existingOrder.exists) {
      await _reserveOrderStock(tx, latestData.order);
      tx.set(orderRef, {
        ..._withInitialGroupConsultationStatus(latestData.order),
        status: _orderNeedsAutomaticDesignReview(latestData.order)
          ? 'design_review'
          : 'confirmed',
        paymentStatus: 'paid',
        stockReserved: true,
        paymentKey: latestData.paymentKey,
        paymentMethod: toss.method || latestData.order?.paymentMethod,
        tossPaymentSecret: typeof toss.secret === 'string' ? toss.secret : null,
        paidAt: FieldValue.serverTimestamp(),
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    await _commitReservedBenefits(tx, latestData.userId, latestData, intentId);
    tx.update(intentRef, {
      status: 'confirmed',
      tossStatus: toss.status || 'DONE',
      recoveredAt: FieldValue.serverTimestamp(),
      confirmedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
}

exports.reconcilePaymentIntents = onSchedule({ schedule: 'every 10 minutes', secrets: [TOSS_SECRET_KEY] }, async () => {
  const snapshot = await db.collection('payment_intents')
    .where('status', 'in', ['recovery_required', 'approving'])
    .limit(50).get();
  for (const doc of snapshot.docs) {
    const intent = doc.data() || {};
    try {
      if (!intent.paymentKey) continue;
      const toss = await _fetchTossPayment(intent.paymentKey);
      if (toss.status === 'DONE') {
        await _finalizeRecoveredPayment(doc.id, intent, toss);
      } else if (['CANCELED', 'ABORTED', 'EXPIRED'].includes(toss.status)) {
        await _releasePaymentIntent(intent.userId, doc.id, true);
      } else {
        await doc.ref.update({ tossStatus: toss.status || 'UNKNOWN', lastReconciledAt: FieldValue.serverTimestamp() });
      }
    } catch (error) {
      await doc.ref.update({ lastReconcileError: _errorCode(error, 'payment-reconciliation-failed'), lastReconciledAt: FieldValue.serverTimestamp() }).catch(() => {});
      await _recordRecoveryFailure(doc.ref, 'payment-reconciliation', error);
      console.error('reconcilePaymentIntents failed', {
        intentId: doc.id,
        code: _errorCode(error, 'payment-reconciliation-failed'),
      });
    }
  }
});

// 토스 대시보드에서 직접 취소·부분취소한 결제를 주기적으로 조회해
// 쇼핑몰 주문 상태·재고·쿠폰·포인트와 동기화합니다.
exports.reconcileTossCanceledOrders = onSchedule(
  { schedule: 'every 15 minutes', secrets: [TOSS_SECRET_KEY] },
  async () => {
    const snapshot = await db.collection('orders')
      .where('paymentStatus', 'in', ['paid', 'partially_refunded', 'refund_pending'])
      .limit(100)
      .get();
    let checked = 0;
    let synchronized = 0;
    for (const doc of snapshot.docs) {
      const order = doc.data() || {};
      try {
        const paymentKey = String(order.paymentKey || '').trim();
        const toss = paymentKey
          ? await _fetchTossPayment(paymentKey)
          : await _fetchTossPaymentByOrderId(doc.id);
        checked += 1;
        const cancellation = summarizeTossCancellation(toss);
        if (!cancellation) {
          await doc.ref.update({
            tossStatus: String(toss.status || 'UNKNOWN').slice(0, 40),
            tossLastReconciledAt: FieldValue.serverTimestamp(),
          });
          continue;
        }
        if (await _reconcileTossCancellation(doc.ref, order, toss)) synchronized += 1;
      } catch (error) {
        await doc.ref.update({
          tossLastReconciledAt: FieldValue.serverTimestamp(),
          tossReconciliationError: _tossReconciliationErrorCode(error),
        }).catch(() => {});
        console.error('reconcileTossCanceledOrders failed', {
          orderId: doc.id,
          code: _tossReconciliationErrorCode(error),
        });
      }
    }
    console.log(`reconcileTossCanceledOrders: checked=${checked}, synchronized=${synchronized}`);
  },
);

exports.getPaymentReconciliation = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  if (!(await requireAdmin(req, res))) return;
  const orderId = String(req.body?.orderId || '').trim().slice(0, 120);
  if (!orderId) { res.status(400).json({ error: 'orderId is required' }); return; }
  const [intentSnap, orderSnap] = await Promise.all([
    db.collection('payment_intents').doc(orderId).get(),
    db.collection('orders').doc(orderId).get(),
  ]);
  const intent = intentSnap.data() || {};
  const order = orderSnap.data() || {};
  res.json({
    orderId,
    intentStatus: intent.status || null,
    orderStatus: order.status || null,
    paymentStatus: order.paymentStatus || null,
    amount: Number(intent.amount || order.totalAmount || 0),
    paymentKey: intent.paymentKey || order.paymentKey || null,
    tossStatus: intent.tossStatus || null,
    recoveryRequired: intent.status === 'recovery_required',
    lastReconcileError: intent.lastReconcileError || null,
  });
});

exports.cleanupExpiredPaymentIntents = onSchedule('every 15 minutes', async () => {
  const now = new Date();
  const snapshot = await db.collection('payment_intents').where('expiresAt', '<=', now).limit(100).get();
  for (const intent of snapshot.docs) {
    if (intent.data().status === 'pending') await _releasePaymentIntent(String(intent.data().userId || ''), intent.id).catch(() => {});
  }
});

function _asDate(value) {
  if (!value) return null;
  if (typeof value.toDate === 'function') return value.toDate();
  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}
function _kstDateKey(date) {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Seoul', year: 'numeric', month: '2-digit', day: '2-digit',
  }).format(date);
}
function _formatKstDate(date) {
  return new Intl.DateTimeFormat('ko-KR', {
    timeZone: 'Asia/Seoul', year: 'numeric', month: '2-digit', day: '2-digit',
  }).format(date);
}
async function _claimExclusiveRenewalNotice(orderId, noticeKey) {
  const markerRef = db.collection('orders').doc(orderId)
    .collection('notification_deliveries').doc(`exclusive_renewal_${noticeKey}`);
  const now = Date.now();
  const claimed = await db.runTransaction(async (tx) => {
    const snap = await tx.get(markerRef);
    const marker = snap.data() || {};
    const claimedAt = Number(marker.claimedAtMs || 0);
    if (marker.status === 'sent' ||
        (marker.status === 'processing' && claimedAt && now - claimedAt < 10 * 60 * 1000)) return false;
    tx.set(markerRef, {
      status: 'processing', noticeKey, attempts: Number(marker.attempts || 0) + 1,
      claimedAtMs: now, updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return true;
  });
  return claimed ? markerRef : null;
}

// 배송완료 후 7일이 지난 주문을 하루 한 번 자동 구매확정합니다.
// 트랜잭션으로 재실행·중복 실행에도 한 번만 상태를 전환합니다.
exports.autoConfirmDeliveredOrdersDaily = onSchedule({
  schedule: 'every day 03:20',
  timeZone: 'Asia/Seoul',
}, async () => {
  const snapshot = await db.collection('orders')
    .where('status', '==', 'delivered')
    .get();
  const cutoff = Date.now() - 7 * 24 * 60 * 60 * 1000;
  let checked = 0;
  let confirmed = 0;

  for (const orderSnap of snapshot.docs) {
    const data = orderSnap.data() || {};
    const deliveredAt = _asDate(data.deliveredAt);
    if (!deliveredAt || deliveredAt.getTime() > cutoff) continue;
    checked++;

    const changed = await db.runTransaction(async (tx) => {
      const currentSnap = await tx.get(orderSnap.ref);
      const current = currentSnap.data() || {};
      if (current.status !== 'delivered') return false;
      const currentDeliveredAt = _asDate(current.deliveredAt);
      if (!currentDeliveredAt || currentDeliveredAt.getTime() > cutoff) return false;
      tx.update(orderSnap.ref, {
        status: 'purchaseConfirmed',
        autoPurchaseConfirmedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return true;
    });
    if (changed) confirmed++;
  }

  console.log('autoConfirmDeliveredOrdersDaily completed', { checked, confirmed });
});

exports.sendExclusiveRenewalNoticesDaily = onSchedule({
  schedule: 'every day 09:00',
  timeZone: 'Asia/Seoul',
  secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET, RESEND_API_KEY],
}, async () => {
  const todayKey = _kstDateKey(new Date());
  const snapshot = await db.collection('orders').where('status', '==', 'delivered').get();
  let checked = 0;
  let sent = 0;
  for (const orderSnap of snapshot.docs) {
    const data = orderSnap.data() || {};
    const opts = data.customOptions || {};
    const isGroup = data.orderType === 'group' || data.orderType === 'additional' ||
      opts.orderType === 'group' || opts.orderType === 'additional';
    const isExclusive = data.exclusiveDesign === true || opts.exclusiveDesign === true;
    if (!isGroup || !isExclusive) continue;
    const deliveredAt = _asDate(data.deliveredAt);
    if (!deliveredAt) continue;
    checked++;
    const expiryDate = new Date(deliveredAt);
    expiryDate.setFullYear(expiryDate.getFullYear() + 1);
    const noticeDate = new Date(expiryDate.getTime() - 7 * 24 * 60 * 60 * 1000);
    // 당일 대상뿐 아니라 일시적 발송 실패로 지난 알림일도 만료 전까지 재시도합니다.
    if (_kstDateKey(noticeDate) > todayKey || expiryDate <= new Date()) continue;

    const markerRef = await _claimExclusiveRenewalNotice(orderSnap.id, todayKey);
    if (!markerRef) continue;
    const userId = String(data.userId || '').trim();
    const user = userId ? (await db.collection('users').doc(userId).get()).data() || {} : {};
    const name = String(data.userName || user.name || '고객').slice(0, 80);
    const phone = String(data.userPhone || user.phone || user.phoneNumber || '')
      .replace(/[^0-9+]/g, '');
    const email = String(data.userEmail || user.email || '').trim().toLowerCase();
    const orderNumber = String(orderSnap.id).slice(0, 80);
    const expiryText = _formatKstDate(expiryDate);
    const results = {};

    if (userId) {
      await db.collection('notifications').add({
        userId,
        title: '1년 독점 기간 만료 예정 안내',
        body: `${name}님의 단체주문 독점 기간이 ${expiryText}에 종료됩니다. 계속 이용을 원하시면 재신청해 주세요.`,
        type: 'exclusive_renewal', orderId: orderSnap.id, isRead: false,
        createdAt: FieldValue.serverTimestamp(),
      }).catch((error) => console.error('exclusive in-app notification failed', {
        orderId: orderSnap.id,
        code: _errorCode(error, 'exclusive-in-app-notification-failed'),
      }));
      results.inApp = 'sent';
    } else {
      results.inApp = 'skipped_no_user';
    }

    const configuredTemplateId = KAKAO_EXCLUSIVE_RENEWAL_TEMPLATE_ID.value().trim();
    const templateId = configuredTemplateId === '__UNCONFIGURED__' ? '' : configuredTemplateId;
    if (templateId && /^\+?[0-9]{8,15}$/.test(phone)) {
      try {
        const result = await _sendSolapiAlimtalk({
          phone, templateId,
          variables: {
            '#{고객명}': name,
            '#{주문번호}': orderNumber,
            '#{만료일}': expiryText,
            '#{재신청URL}': 'https://nextr.co.kr/#/group-order',
          },
        });
        results.alimtalk = result.ok ? 'sent' : `failed_${result.statusCode}`;
      } catch (error) {
        console.error('exclusive renewal alimtalk error', { code: _errorCode(error, 'exclusive-alimtalk-delivery-failed') });
        results.alimtalk = 'failed';
      }
    } else {
      results.alimtalk = templateId ? 'skipped_invalid_phone' : 'skipped_template_not_configured';
    }

    if (email && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      try {
        const result = await _sendResendEmail({
          to: email,
          subject: `[NEXTR] 1년 독점 기간 만료 예정 안내 (${orderNumber})`,
          text: `[NEXTR] ${name}님, 단체주문 독점 기간이 ${expiryText}에 종료됩니다. 계속 이용을 원하시면 재신청해 주세요. 주문번호: ${orderNumber}`,
          html: `<p>${name}님, 단체주문 독점 기간이 <strong>${expiryText}</strong>에 종료됩니다.</p><p>계속 이용을 원하시면 NEXTR에서 재신청해 주세요.</p><p>주문번호: ${orderNumber}</p>`,
        });
        results.email = result.ok ? 'sent' : `failed_${result.statusCode}`;
      } catch (error) {
        console.error('exclusive renewal email error', { code: _errorCode(error, 'exclusive-email-delivery-failed') });
        results.email = 'failed';
      }
    } else {
      results.email = 'skipped_no_valid_email';
    }

    const delivered = Object.values(results).some((status) => status === 'sent');
    await markerRef.set({
      status: delivered ? 'sent' : 'failed', results,
      expiryDate: expiryDate.toISOString(), noticeDate: noticeDate.toISOString(),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    if (delivered) sent++;
  }
  console.log(`exclusive renewal notices: checked=${checked}, sent=${sent}`);
});

exports.cleanupExpiredBankTransferOrders = onSchedule({
  schedule: 'every 15 minutes',
  secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET, RESEND_API_KEY],
}, async () => {
  const now = new Date();
  const baseQuery = db.collection('orders')
    .where('paymentStatus', '==', 'awaiting_deposit')
    .where('expiresAt', '<=', now)
    .orderBy('expiresAt', 'asc');
  let expired = 0;
  let skipped = 0;
  let failed = 0;
  let scanned = 0;
  let batches = 0;
  let lastDoc = null;
  while (true) {
    let query = baseQuery.limit(100);
    if (lastDoc) query = query.startAfter(lastDoc);
    const snapshot = await query.get();
    batches++;
    scanned += snapshot.size;
    for (const orderSnap of snapshot.docs) {
      try {
        const result = await _expireBankTransferOrder(orderSnap.ref);
        if (result?.status === 'expired') {
          expired++;
          try {
            await _sendExpiredBankTransferNotifications({ orderId: orderSnap.id, order: result.order });
          } catch (notificationError) {
            // 주문 취소는 이미 commit 되었으므로 알림 실패가 Scheduler 전체를 실패시키지 않습니다.
            console.error('bank-transfer expiration notification failed:', {
              orderId: orderSnap.id,
              code: _errorCode(notificationError, 'bank-transfer-expiration-notification-failed'),
            });
          }
        }
        else skipped++;
      } catch (error) {
        failed++;
        console.error('cleanupExpiredBankTransferOrders failed:', {
          orderId: orderSnap.id,
          code: error?.code || 'unknown',
          message: error?.message || 'unknown',
        });
      }
    }
    if (snapshot.size < 100) break;
    lastDoc = snapshot.docs[snapshot.docs.length - 1];
  }
  console.log('cleanupExpiredBankTransferOrders completed:', {
    scanned,
    batches,
    expired,
    skipped,
    failed,
  });
  if (failed > 0) {
    const error = new Error(`Failed to expire ${failed} bank-transfer orders`);
    error.code = 'bank-transfer-expiration-partial-failure';
    throw error;
  }
});

exports.retryFailedBankTransferNotifications = onSchedule({
  schedule: 'every 15 minutes',
  secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET, RESEND_API_KEY],
}, async () => {
  const now = Date.now();
  let scanned = 0;
  let retried = 0;
  let skipped = 0;
  const snapshot = await db.collectionGroup('notification_deliveries')
    .where('notificationType', '==', 'bank_transfer_expired')
    .where('status', '==', 'failed')
    .limit(100)
    .get();

  for (const markerSnap of snapshot.docs) {
    scanned++;
    const marker = markerSnap.data() || {};
    if (!Number(marker.nextRetryAtMs) || Number(marker.nextRetryAtMs) > now) {
      skipped++;
      continue;
    }
    const orderRef = markerSnap.ref.parent.parent;
    if (!orderRef) {
      skipped++;
      continue;
    }
    const orderSnap = await orderRef.get();
    if (!orderSnap.exists) {
      await markerSnap.ref.set({
        status: 'dead_letter',
        deadLetterReason: 'order-not-found',
        nextRetryAtMs: null,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      continue;
    }
    try {
      await _sendExpiredBankTransferNotifications({
        orderId: orderSnap.id,
        order: orderSnap.data(),
      });
      retried++;
    } catch (error) {
      // 다음 실행에서 다시 처리할 수 있도록 helper 내부 marker 상태를 보존합니다.
      console.error('retryFailedBankTransferNotifications failed', {
        orderId: orderSnap.id,
        code: _errorCode(error, 'bank-transfer-notification-retry-failed'),
      });
    }
  }
  console.log('retryFailedBankTransferNotifications completed:', { scanned, retried, skipped });
});

async function _sendDeadLetterSlackAlert({ orderId, marker }) {
  if (process.env.FIRESTORE_EMULATOR_HOST) {
    return process.env.NOTIFICATION_PROVIDER_MODE === 'slack-fail'
      ? { ok: false, statusCode: 503, mocked: true }
      : { ok: true, statusCode: 200, mocked: true };
  }
  const webhookUrl = SLACK_DEAD_LETTER_WEBHOOK_URL.value().trim();
  if (!/^https:\/\/hooks\.slack\.com\/services\//.test(webhookUrl)) {
    return { ok: false, statusCode: 0, code: 'slack-webhook-not-configured' };
  }
  const failedChannels = Object.entries(marker.results || {})
    .filter(([, status]) => String(status).startsWith('failed'))
    .map(([channel, status]) => `${channel}: ${status}`)
    .join(', ') || '확인 필요';
  const projectId = process.env.GCLOUD_PROJECT || 'fit-mall';
  const logQuery = [
    'resource.type="cloud_run_revision"',
    `(textPayload:"${orderId.replace(/[^A-Za-z0-9_-]/g, '')}" OR jsonPayload.orderId="${orderId.replace(/[^A-Za-z0-9_-]/g, '')}")`,
  ].join('\n');
  const logsUrl = `https://console.cloud.google.com/logs/query?project=${encodeURIComponent(projectId)}&query=${encodeURIComponent(logQuery)}`;
  const summary = [
    '*Dead Letter 알림 발생*',
    '',
    `• *주문번호:* \`${orderId}\``,
    `• *재시도 횟수:* ${Number(marker.attempts || 0)}회`,
    `• *실패 채널:* ${failedChannels}`,
    `• *사유:* \`${String(marker.deadLetterReason || 'unknown').slice(0, 120)}\``,
    '',
    `:mag: <${logsUrl}|상세 Cloud Logging 로그 열기>`,
  ].join('\n');
  const response = await fetch(webhookUrl, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      text: summary,
      blocks: [
        {
          type: 'header',
          text: { type: 'plain_text', text: 'NEXTR Dead Letter 알림' },
        },
        {
          type: 'section',
          text: { type: 'mrkdwn', text: summary },
        },
        {
          type: 'context',
          elements: [{
            type: 'mrkdwn',
            text: '관리자 API에서 상태를 확인한 뒤 필요한 경우 수동 Replay을 실행하세요.',
          }],
        },
      ],
    }),
  });
  await response.text();
  return { ok: response.ok, statusCode: response.status };
}

exports.monitorDeadLetterBankTransferNotifications = onSchedule({
  schedule: 'every day 09:00',
  timeZone: 'Asia/Seoul',
  secrets: [SLACK_DEAD_LETTER_WEBHOOK_URL],
}, async () => {
  const snapshot = await db.collectionGroup('notification_deliveries')
    .where('notificationType', '==', 'bank_transfer_expired')
    .where('status', '==', 'dead_letter')
    .limit(100)
    .get();
  let scanned = 0;
  let alerted = 0;
  let skipped = 0;
  let failed = 0;
  for (const markerSnap of snapshot.docs) {
    scanned++;
    const marker = markerSnap.data() || {};
    const deadLetterAtMs = Number(marker.deadLetterAtMs || 0);
    const lastAlertedAtMs = Number(marker.lastAlertedAtMs || 0);
    if (lastAlertedAtMs && (!deadLetterAtMs || lastAlertedAtMs >= deadLetterAtMs)) {
      skipped++;
      continue;
    }
    const orderRef = markerSnap.ref.parent.parent;
    const orderId = orderRef?.id || marker.orderId || 'unknown';
    try {
      const result = await _sendDeadLetterSlackAlert({ orderId, marker });
      if (result.ok) {
        await markerSnap.ref.set({
          lastAlertedAtMs: Date.now(),
          lastAlertChannel: 'slack',
          updatedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
        alerted++;
      } else {
        failed++;
        console.error('dead-letter Slack alert failed', {
          orderId,
          code: result.code || `slack-http-${result.statusCode || 'unknown'}`,
        });
      }
    } catch (error) {
      failed++;
      console.error('dead-letter Slack alert error', {
        orderId,
        code: _errorCode(error, 'dead-letter-slack-alert-failed'),
      });
    }
  }
  console.log('monitorDeadLetterBankTransferNotifications completed:', {
    scanned, alerted, skipped, failed,
  });
  if (failed > 0) {
    const error = new Error(`Failed to alert ${failed} dead-letter notifications`);
    error.code = 'dead-letter-slack-alert-partial-failure';
    throw error;
  }
});

async function _sendDeadLetterSlackTestAlert() {
  if (process.env.FIRESTORE_EMULATOR_HOST) {
    return { ok: true, statusCode: 200, mocked: true };
  }
  const webhookUrl = SLACK_DEAD_LETTER_WEBHOOK_URL.value().trim();
  if (!/^https:\/\/hooks\.slack\.com\/services\//.test(webhookUrl)) {
    return { ok: false, statusCode: 0, code: 'slack-webhook-not-configured' };
  }
  const text = [
    '*TEST — NEXTR Dead Letter 모니터링 연결 테스트*',
    '',
    '• 이 메시지는 관리자용 Slack Webhook 테스트입니다.',
    '• 운영 주문, 구매자 알림, 결제, Firestore 업무 데이터는 변경하지 않았습니다.',
    '• 실제 장애 알림이 아니므로 조치가 필요하지 않습니다.',
  ].join('\n');
  const response = await fetch(webhookUrl, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      text,
      blocks: [
        {
          type: 'header',
          text: { type: 'plain_text', text: 'TEST — NEXTR Dead Letter 모니터링' },
        },
        {
          type: 'section',
          text: { type: 'mrkdwn', text },
        },
      ],
    }),
  });
  await response.text();
  return { ok: response.ok, statusCode: response.status };
}

exports.sendDeadLetterSlackTestAlert = onRequest({
  secrets: [SLACK_DEAD_LETTER_WEBHOOK_URL],
  cors: PAYMENT_CORS,
}, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Method Not Allowed' });
    return;
  }
  const decoded = await requireSignedIn(req, res, { checkRevoked: true });
  if (!decoded) return;
  if (decoded.admin !== true) {
    res.status(403).json({ error: 'Administrator access required' });
    return;
  }
  if (!(await enforceRateLimit(req, res, `dead-letter-slack-test:${decoded.uid}`, {
    limit: 3, windowMs: 15 * 60 * 1000,
  }))) return;

  try {
    const result = await _sendDeadLetterSlackTestAlert();
    if (!result.ok) {
      console.error('dead-letter Slack test alert failed', {
        code: result.code || `slack-http-${result.statusCode || 'unknown'}`,
      });
      res.status(502).json({ error: 'Slack test alert failed' });
      return;
    }
    res.status(200).json({
      ok: true,
      message: 'Test Slack alert sent. No order or buyer data was changed.',
    });
  } catch (error) {
    console.error('dead-letter Slack test alert error', {
      code: _errorCode(error, 'dead-letter-slack-test-failed'),
    });
    res.status(502).json({ error: 'Slack test alert failed' });
  }
});

exports.listDeadLetterBankTransferNotifications = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'GET') {
    res.status(405).json({ error: 'Method Not Allowed' });
    return;
  }
  const decoded = await requireSignedIn(req, res, { checkRevoked: true });
  if (!decoded) return;
  if (decoded.admin !== true) {
    res.status(403).json({ error: 'Administrator access required' });
    return;
  }
  if (!(await enforceRateLimit(req, res, `bank-transfer-notification-dlq-list:${decoded.uid}`, {
    limit: 30, windowMs: 15 * 60 * 1000,
  }))) return;

  const requestedLimit = Number.parseInt(String(req.query.limit || '50'), 10);
  const limit = Math.min(Math.max(Number.isFinite(requestedLimit) ? requestedLimit : 50, 1), 100);
  const snapshot = await db.collectionGroup('notification_deliveries')
    .where('notificationType', '==', 'bank_transfer_expired')
    .where('status', '==', 'dead_letter')
    .limit(limit)
    .get();
  const items = snapshot.docs.map((markerSnap) => {
    const marker = markerSnap.data() || {};
    const orderRef = markerSnap.ref.parent.parent;
    return {
      orderId: orderRef?.id || marker.orderId || null,
      status: marker.status,
      attempts: Number(marker.attempts || 0),
      results: marker.results || {},
      deadLetterReason: marker.deadLetterReason || null,
      updatedAt: marker.updatedAt || null,
      nextRetryAtMs: marker.nextRetryAtMs ?? null,
    };
  });
  res.status(200).json({ items, count: items.length });
});

exports.replayDeadLetterBankTransferNotification = onRequest({
  secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET, RESEND_API_KEY],
  cors: PAYMENT_CORS,
}, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Method Not Allowed' });
    return;
  }
  const decoded = await requireSignedIn(req, res, { checkRevoked: true });
  if (!decoded) return;
  if (decoded.admin !== true) {
    res.status(403).json({ error: 'Administrator access required' });
    return;
  }
  if (!(await enforceRateLimit(req, res, `bank-transfer-notification-dlq-replay:${decoded.uid}`, {
    limit: 20, windowMs: 15 * 60 * 1000,
  }))) return;

  const orderId = String(req.body?.orderId || '').trim().slice(0, 120);
  if (!/^[A-Za-z0-9_-]{1,120}$/.test(orderId)) {
    res.status(400).json({ error: 'Valid orderId is required' });
    return;
  }
  const markerRef = db.collection('orders').doc(orderId)
    .collection('notification_deliveries').doc('bank_transfer_expired');
  const replayed = await db.runTransaction(async (tx) => {
    const markerSnap = await tx.get(markerRef);
    const marker = markerSnap.data() || {};
    if (!markerSnap.exists) return { error: 'not_found' };
    if (marker.status !== 'dead_letter') return { error: 'not_dead_letter', status: marker.status };
    tx.set(markerRef, {
      status: 'failed',
      nextRetryAtMs: Date.now(),
      attempts: 0,
      manualReplayCount: Number(marker.manualReplayCount || 0) + 1,
      replayedBy: decoded.uid,
      replayedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return { error: null };
  });
  if (replayed.error === 'not_found') {
    res.status(404).json({ error: 'Dead Letter notification not found' });
    return;
  }
  if (replayed.error === 'not_dead_letter') {
    res.status(409).json({ error: 'Notification is not in Dead Letter state', status: replayed.status });
    return;
  }

  const orderSnap = await db.collection('orders').doc(orderId).get();
  if (!orderSnap.exists) {
    await markerRef.set({
      status: 'dead_letter',
      deadLetterReason: 'order-not-found',
      nextRetryAtMs: null,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    res.status(404).json({ error: 'Order not found', status: 'dead_letter' });
    return;
  }
  try {
    await _sendExpiredBankTransferNotifications({ orderId, order: orderSnap.data() });
    const marker = (await markerRef.get()).data() || {};
    res.status(200).json({
      orderId,
      status: marker.status,
      attempts: Number(marker.attempts || 0),
      results: marker.results || {},
    });
  } catch (error) {
    console.error('manual dead-letter notification replay failed', {
      orderId,
      code: _errorCode(error, 'manual-notification-replay-failed'),
    });
    res.status(502).json({ error: 'Notification replay failed', code: 'notification-replay-failed' });
  }
});

async function _expireBankTransferOrder(orderRef) {
  return db.runTransaction(async (tx) => {
    const latest = await tx.get(orderRef);
    const order = latest.data() || {};
    const expiresAtMs = order.expiresAt?.toDate?.()?.getTime?.() || 0;
    if (!latest.exists || order.paymentStatus !== 'awaiting_deposit' || !expiresAtMs || expiresAtMs > Date.now()) {
      return 'skipped';
    }
    const uid = String(order.userId || '');
    if (!uid) return 'skipped';
    const usedPoints = Math.max(0, Math.floor(Number(order.usedPoints || 0)));
    let userRef;
    let userBalance;
    if (usedPoints > 0) {
      userRef = db.collection('users').doc(uid);
      const user = await tx.get(userRef);
      userBalance = Math.floor(Number(user.data()?.points || 0));
    }
    // Read all required documents before issuing writes in this transaction.
    await _restoreOrderStock(tx, orderRef, order);
    const couponIds = Array.isArray(order.couponIds)
      ? order.couponIds
      : (order.couponId ? [order.couponId] : []);
    for (const couponId of couponIds) {
      tx.set(db.collection('user_coupons').doc(uid).collection('coupons').doc(couponId), {
        isReserved: false,
        reservedOrderId: FieldValue.delete(),
        reservedAt: FieldValue.delete(),
      }, { merge: true });
    }
    if (usedPoints > 0) {
      tx.set(userRef, { points: userBalance + usedPoints }, { merge: true });
      tx.set(userRef.collection('point_history').doc(nextrOperationId('expire', orderRef.id)), {
        action: 'admin', amount: usedPoints,
        desc: `무통장입금 만료 주문 ${orderRef.id} 포인트 복구`,
        orderId: orderRef.id, createdAt: FieldValue.serverTimestamp(),
      });
    }
    tx.update(orderRef, {
      status: 'cancelled', paymentStatus: 'expired',
      cancelReason: '입금 기한 만료', updatedAt: FieldValue.serverTimestamp(),
    });
      return {
        status: 'expired',
        order: {
          ...order,
          status: 'cancelled',
          paymentStatus: 'expired',
          cancelReason: '입금 기한 만료',
        },
      };
  });
}

function _readCheckoutPayload(body) {
  const items = Array.isArray(body?.items) ? body.items : [];
  if (items.length < 1 || items.length > 30) throw new Error('Invalid order items');
  const deliveryAddress = String(body?.deliveryAddress || '').trim();
  if (!deliveryAddress || deliveryAddress.length > 500) throw new Error('Invalid delivery address');
  const customerName = String(body?.customerName || '').trim().slice(0, 100);
  const customerPhone = String(body?.customerPhone || '').trim().slice(0, 40);
  const customerEmail = String(body?.customerEmail || '').trim().toLowerCase().slice(0, 254);
  const paymentMethod = String(body?.paymentMethod || '').trim().slice(0, 60);
  if (!paymentMethod) throw new Error('Invalid payment method');
  const rawCouponIds = Array.isArray(body?.couponIds)
    ? body.couponIds
    : (body?.couponId ? [body.couponId] : []);
  const couponIds = [...new Set(rawCouponIds
    .map((id) => String(id || '').trim().slice(0, 120))
    .filter(Boolean))];
  if (couponIds.length > 10) throw new Error('Too many coupons');
  return {
    items,
    deliveryAddress,
    customerName,
    customerPhone,
    customerEmail,
    paymentMethod,
    memo: String(body?.memo || '').trim().slice(0, 500),
    couponIds,
    // 이전 클라이언트와의 호환을 위해 첫 번째 쿠폰 ID도 유지합니다.
    couponId: couponIds[0] || '',
    // 현재 판매 정책은 쿠폰만 허용하며 포인트 사용은 일시 중단합니다.
    usedPoints: 0,
  };
}

const _CHECKOUT_COLOR_OPTIONS = [
  'K (블랙)', 'N (네이비)', 'W (화이트)', 'G (그레이)',
  'DG (다크그레이)', 'SB (스카이블루)', 'B (블루)', 'DB (다크블루)',
  'SP (스킨핑크)', 'LP (라이트핑크)', 'IO (아이보리)', 'LG (라이트그레이)',
  'R (레드)', 'PP (퍼플네이비)', 'ND (올리브그린)', 'BB (틸블루)',
  'FP (형광핑크)', 'FO (형광오렌지)', 'FG (형광그린)',
];

const _COLOR_ALIAS_GROUPS = [
  ['black', '블랙', '검정', '검은색'],
  ['white', '화이트', '흰색'],
  ['navy', '네이비'],
  ['gray', 'grey', '그레이', '회색'],
  ['red', '레드', '빨강', '빨간색'],
  ['blue', '블루', '파랑', '파란색'],
  ['pink', '핑크', '분홍', '분홍색'],
  ['purple', '퍼플', '보라', '보라색'],
  ['green', '그린', '초록', '초록색'],
  ['yellow', '옐로우', '노랑', '노란색'],
  ['orange', '오렌지', '주황', '주황색'],
  ['beige', '베이지'],
  ['brown', '브라운', '갈색'],
];

function _resolveProductOption(value, allowed) {
  const raw = String(value || '').trim();
  if (!Array.isArray(allowed) || allowed.length === 0 || allowed.includes(raw)) return raw;
  const candidates = new Set([raw]);
  const parenthesized = raw.match(/\(([^)]+)\)/)?.[1]?.trim();
  if (parenthesized) candidates.add(parenthesized);
  candidates.add(raw.replace(/\s*\([^)]*\)\s*/g, '').trim());
  const normalize = (text) => String(text).toLowerCase().replace(/[\s_\-./]+/g, '');
  const aliases = (text) => {
    const normalized = normalize(text);
    const group = _COLOR_ALIAS_GROUPS.find((items) => items.some((item) => normalize(item) === normalized));
    return new Set([normalized, ...(group || []).map(normalize)]);
  };
  for (const option of allowed) {
    const optionAliases = aliases(option);
    if ([...candidates].some((candidate) => {
      const candidateAliases = aliases(candidate);
      return [...candidateAliases].some((alias) => optionAliases.has(alias));
    })) return option;
  }
  return raw;
}
async function _prepareOrderFromServerData(uid, payload) {
  const userSnap = await db.collection('users').doc(uid).get();
  if (!userSnap.exists) throw new Error('User profile unavailable');
  const user = userSnap.data() || {};
  const items = [];
  let subtotal = 0;
  let isGroup = false;
  for (const requested of payload.items) {
    const productId = String(requested?.productId || '').slice(0, 120);
    const quantity = Math.floor(Number(requested?.quantity || 0));
    const size = String(requested?.size || '').trim().slice(0, 80);
    const normalizedSize = size.toLocaleLowerCase('ko-KR');
    const requestedColor = String(requested?.color || '').slice(0, 80);
    const requestedOptions = requested?.customOptions && typeof requested.customOptions === 'object'
      ? requested.customOptions
      : null;
    const requestedGroupOrder = requestedOptions?.orderType === 'group' || requestedOptions?.orderType === 'additional';
    if (!productId || quantity < 1 || quantity > 50) throw new Error('Invalid product quantity');
    const productSnap = await db.collection('products').doc(productId).get();
    const product = productSnap.data();
    if (!productSnap.exists || product.isActive === false || !Number.isFinite(Number(product.price))) throw new Error('Product is unavailable');
    const productAllowsGroupOrder = product.isGroup === true
      || product.isGroupOnly === true
      || String(product.category || '').trim() === '단체주문';
    if (requestedGroupOrder && !productAllowsGroupOrder) {
      throw new Error('Group order is not available for this product');
    }
    const isGroupItem = requestedGroupOrder && productAllowsGroupOrder;
    const availableSizes = Array.isArray(product.sizes)
      ? product.sizes.map((value) => String(value).trim().toLocaleLowerCase('ko-KR'))
      : [];
    // 단체주문은 장바구니에서 실제 의류 사이즈가 아닌 가상 사이즈 `단체`를
    // 사용하고, 실제 팀원별 사이즈는 customOptions.persons에 저장합니다.
    if (!isGroupItem && availableSizes.length && !availableSizes.includes(normalizedSize)) {
      throw new Error('Invalid product size');
    }
    const color = _resolveProductOption(requestedColor, product.colors);
    // 색상 선택이 없는 상품은 클라이언트가 '-'를 전송하므로 검증에서 제외합니다.
    const hasColorSelection = !['', '-', '없음', '미지정'].includes(requestedColor.trim());
    const knownColor = _resolveProductOption(requestedColor, _CHECKOUT_COLOR_OPTIONS);
    const isKnownCheckoutColor = _CHECKOUT_COLOR_OPTIONS.includes(knownColor)
      || /^커스텀\s*\(#[0-9a-f]{6}\)$/i.test(requestedColor);
    if (hasColorSelection && Array.isArray(product.colors) && product.colors.length && !product.colors.includes(color) && !isKnownCheckoutColor) {
      console.error('Invalid product color', {
        productId,
        requestedColor,
        allowedColors: product.colors,
      });
      throw new Error('Invalid product color');
    }
    const soldOutSizes = Array.isArray(product.soldOutSizes)
      ? product.soldOutSizes.map((value) => String(value).trim().toLocaleLowerCase('ko-KR'))
      : [];
    const stockData = product.stockData && typeof product.stockData === 'object'
      ? product.stockData
      : null;
    const optionStock = !isGroupItem && stockData && stockData[size] &&
      typeof stockData[size] === 'object'
      ? Number(stockData[size][color] ?? stockData[size][requestedColor])
      : null;
    if ((!isGroupItem && soldOutSizes.includes(normalizedSize)) ||
        (optionStock != null && Number.isFinite(optionStock) && optionStock < quantity) ||
        (optionStock == null && Number(product.stockCount || 0) < quantity)) {
      throw new Error('Product is out of stock');
    }
    const colorPrices = product.colorPrices && typeof product.colorPrices === 'object'
      ? product.colorPrices
      : {};
    const configuredExtra = Number(colorPrices[color] ?? colorPrices[requestedColor] ?? 0);
    const colorExtra = Number.isFinite(configuredExtra) && configuredExtra > 0
      ? Math.round(configuredExtra)
      : 0;
    // 단체주문 심리스 선택은 클라이언트 장바구니와 동일하게 장당 8,000원을
    // 서버에서도 재계산합니다. 임의의 customOptions 금액은 신뢰하지 않고,
    // 허용된 원단명과 seamless 플래그가 함께 일치할 때만 적용합니다.
    const requestedFabricType = String(
      requestedOptions?.fabricType ?? requestedOptions?.options?.fabricType ?? '',
    ).trim();
    const requestedSeamless = requestedOptions?.seamless === true ||
      requestedOptions?.options?.seamless === true;
    const fabricExtra = isGroupItem && requestedSeamless &&
        requestedFabricType === '심리스 (무봉제)'
      ? 8000
      : 0;
    const requestedBottomLength = String(
      requestedOptions?.bottomLength ?? requestedOptions?.options?.bottomLength ?? '',
    ).trim();
    // 단체 타이즈 9부 선택은 장당 20,000원을 서버에서도 재계산합니다.
    const bottomLengthExtra = isGroupItem && requestedBottomLength === '9부'
      ? 20000
      : 0;
    const extraPrice = colorExtra + fabricExtra + bottomLengthExtra;
    const unitPrice = Math.round(Number(product.price)) + extraPrice;
    subtotal += unitPrice * quantity;
    if (isGroupItem) isGroup = true;
    items.push({ productId, productName: String(product.name || '').slice(0, 200), category: String(product.category || '').slice(0, 120), subCategory: String(product.subCategory || '').slice(0, 120), size, color, quantity, price: unitPrice, extraPrice, customOptions: requestedOptions || null, imageUrl: Array.isArray(product.images) ? String(product.images[0] || '') : '' });
  }
  const shippingFee = subtotal >= SHIPPING_FREE_THRESHOLD ? 0 : DEFAULT_SHIPPING_FEE;
  const coupons = await _calculateCoupons(uid, payload.couponIds, subtotal + shippingFee);
  if (payload.usedPoints && (payload.usedPoints < 10000 || payload.usedPoints > subtotal + shippingFee - coupons.discount)) throw new Error('Invalid points amount');
  const totalAmount = Math.max(0, subtotal + shippingFee - coupons.discount - payload.usedPoints);
  if (!Number.isSafeInteger(totalAmount) || totalAmount < 0) throw new Error('Invalid payment amount');
  const orderId = `${isGroup ? 'GRP' : 'ORD'}-${Date.now()}-${crypto.randomBytes(3).toString('hex')}`;
  const ordererPhone = String(payload.customerPhone || user.phone || '').slice(0, 40);
  const order = { id: orderId, userId: uid, userName: payload.customerName || String(user.name || '고객').slice(0, 100), userEmail: payload.customerEmail || String(user.email || '').slice(0, 254), userPhone: ordererPhone, ordererPhone, userAddress: payload.deliveryAddress, items, subtotal, totalAmount, shippingFee, couponId: coupons.ids[0] || null, couponIds: coupons.ids, couponDiscount: coupons.discount, couponDiscounts: coupons.discounts, usedPoints: payload.usedPoints, pointDiscount: payload.usedPoints, paymentMethod: payload.paymentMethod, status: 'pending', orderType: isGroup ? 'group' : 'regular', memo: payload.memo || null };
  return { orderId, order, orderName: `${items[0].productName}${items.length > 1 ? ` 외 ${items.length - 1}건` : ''}`, couponId: coupons.ids[0] || '', couponIds: coupons.ids, usedPoints: payload.usedPoints, isBankTransfer: payload.paymentMethod.includes('무통장') };
}

async function _calculateCoupons(uid, couponIds, orderAmount) {
  const ids = Array.isArray(couponIds) ? couponIds : [];
  if (ids.length === 0) return { ids: [], discounts: [], discount: 0 };

  const coupons = [];
  for (const couponId of ids) {
    const snap = await db.collection('user_coupons').doc(uid).collection('coupons').doc(couponId).get();
    const coupon = snap.data();
    if (!snap.exists || coupon.isUsed === true || coupon.isReserved === true || coupon.expiresAt?.toDate?.() <= new Date()) {
      throw new Error('Coupon is unavailable');
    }
    // 관리자 수정사항은 이미 발급된 쿠폰에도 반영합니다.
    // 원본이 삭제된 경우에는 발급 당시의 사용자 쿠폰 설정을 유지합니다.
    const sourceSnap = await db.collection('admin_coupons').doc(couponId).get();
    const source = sourceSnap.data();
    const effectiveCoupon = sourceSnap.exists
      ? { ...coupon, isStackable: source?.isStackable === true }
      : coupon;
    coupons.push({ id: couponId, data: effectiveCoupon });
  }

  // 한 장만 쓸 때는 기존 쿠폰도 사용할 수 있지만, 여러 장이면
  // 선택된 모든 쿠폰이 관리자 설정상 중복 사용 허용이어야 합니다.
  if (coupons.length > 1 && coupons.some(({ data }) => data.isStackable !== true)) {
    throw new Error('Coupons cannot be combined');
  }

  const discounts = [];
  let remaining = orderAmount;
  for (const { data: coupon } of coupons) {
    const minimum = Number(coupon.minOrderAmount || 0);
    if (orderAmount < minimum) throw new Error('Coupon minimum order amount is not met');
    let discount = coupon.type === 'percent'
      ? Math.floor(remaining * Number(coupon.value || 0) / 100)
      : Math.floor(Number(coupon.value || 0));
    if (coupon.maxDiscountAmount != null) {
      discount = Math.min(discount, Math.floor(Number(coupon.maxDiscountAmount)));
    }
    discount = Math.max(0, Math.min(discount, remaining));
    discounts.push(discount);
    remaining -= discount;
  }
  return {
    ids: coupons.map(({ id }) => id),
    discounts,
    discount: discounts.reduce((sum, value) => sum + value, 0),
  };
}

async function _finalizeBankTransferOrder(uid, prepared) {
  await db.runTransaction(async (tx) => {
    const userRef = db.collection('users').doc(uid);
    const user = await tx.get(userRef);
    if (!user.exists) throw new Error('User profile unavailable');
    await _reserveOrderStock(tx, prepared.order);
    await _reserveBenefits(tx, uid, prepared, prepared.orderId, user.data() || {});
    tx.set(db.collection('orders').doc(prepared.orderId), {
      ...prepared.order,
      paymentStatus: 'awaiting_deposit',
      stockReserved: true,
      expiresAt: new Date(Date.now() + BANK_TRANSFER_TTL_MS),
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
}

async function _reserveBenefits(tx, uid, prepared, orderId, user) {
  const couponIds = Array.isArray(prepared.couponIds)
    ? prepared.couponIds
    : (prepared.couponId ? [prepared.couponId] : []);
  const couponRefs = couponIds.map((couponId) =>
    db.collection('user_coupons').doc(uid).collection('coupons').doc(couponId));
  const couponSnaps = [];
  for (const couponRef of couponRefs) couponSnaps.push(await tx.get(couponRef));
  for (let i = 0; i < couponSnaps.length; i += 1) {
    const coupon = couponSnaps[i];
    if (!coupon.exists || coupon.data().isUsed === true || coupon.data().isReserved === true) {
      throw new Error('Coupon is unavailable');
    }
    tx.update(couponRefs[i], { isReserved: true, reservedOrderId: orderId, reservedAt: FieldValue.serverTimestamp() });
  }
  if (prepared.usedPoints > 0) {
    const balance = Math.floor(Number(user.points || 0));
    if (balance < prepared.usedPoints) throw new Error('Insufficient points');
    tx.update(db.collection('users').doc(uid), { points: balance - prepared.usedPoints });
    tx.set(db.collection('users').doc(uid).collection('point_history').doc(`reserve_${orderId}`), { action: 'use', amount: -prepared.usedPoints, desc: `주문 ${orderId} 포인트 사용`, orderId, createdAt: FieldValue.serverTimestamp() });
  }
}

async function _reserveOrderStock(tx, order) {
  const rows = Array.isArray(order?.items) ? order.items : [];
  const demand = new Map();
  for (const row of rows) {
    const options = row?.customOptions || {};
    const isGroup = order?.orderType === 'group' || options.orderType === 'group';
    if (isGroup) continue;
    const productId = String(row?.productId || row?.id || '').trim();
    const size = String(row?.selectedSize || row?.size || '').trim();
    const color = String(row?.selectedColor || row?.color || '').trim();
    const quantity = Number(row?.quantity || row?.qty || 0);
    if (!productId || !size || !color || !Number.isInteger(quantity) || quantity <= 0) continue;
    const key = `${productId}\u0000${size}\u0000${color}`;
    demand.set(key, (demand.get(key) || 0) + quantity);
  }
  const byProduct = new Map();
  for (const [key, quantity] of demand) {
    const [productId, size, color] = key.split('\u0000');
    if (!byProduct.has(productId)) byProduct.set(productId, []);
    byProduct.get(productId).push({ size, color, quantity });
  }
  const snapshots = new Map();
  for (const productId of byProduct.keys()) {
    const ref = db.collection('products').doc(productId);
    snapshots.set(productId, { ref, snap: await tx.get(ref) });
  }
  for (const [productId, entries] of byProduct) {
    const { ref, snap } = snapshots.get(productId);
    if (!snap.exists) throw new Error('PRODUCT_NOT_FOUND');
    const data = snap.data() || {};
    const stockData = data.stockData && typeof data.stockData === 'object' ? data.stockData : null;
    if (!stockData) continue;
    const next = JSON.parse(JSON.stringify(stockData));
    for (const { size, color, quantity } of entries) {
      const available = Number(next?.[size]?.[color]);
      if (!Number.isFinite(available) || available < quantity) throw new Error('INSUFFICIENT_STOCK');
      next[size][color] = available - quantity;
    }
    const stockCount = Object.values(next).reduce((sum, colors) =>
      sum + Object.values(colors || {}).reduce((inner, value) => inner + Number(value || 0), 0), 0);
    const soldOutSizes = Object.entries(next)
      .filter(([, colors]) => Object.values(colors || {}).every((value) => Number(value || 0) <= 0))
      .map(([size]) => size);
    tx.update(ref, { stockData: next, stockCount, soldOutSizes, updatedAt: FieldValue.serverTimestamp() });
  }
}

async function _commitReservedBenefits(tx, uid, intent, orderId) {
  const couponIds = Array.isArray(intent.couponIds)
    ? intent.couponIds
    : (intent.couponId ? [intent.couponId] : []);
  for (const couponId of couponIds) {
    tx.update(db.collection('user_coupons').doc(uid).collection('coupons').doc(couponId), {
      isUsed: true,
      usedOrderId: orderId,
      usedAt: FieldValue.serverTimestamp(),
      isReserved: false,
      reservedOrderId: FieldValue.delete(),
      reservedAt: FieldValue.delete(),
    });
  }
}

async function _releasePaymentIntent(uid, orderId, allowRecovery = false) {
  if (!uid || !orderId) throw new Error('Invalid payment request');
  await db.runTransaction(async (tx) => {
    const intentRef = db.collection('payment_intents').doc(orderId);
    const intentSnap = await tx.get(intentRef);
    const intent = intentSnap.data();
    const releasable = allowRecovery
      ? ['pending', 'approving', 'recovery_required'].includes(intent?.status)
      : intent?.status === 'pending';
    if (!intentSnap.exists || intent.userId !== uid || !releasable) return;
    const couponIds = Array.isArray(intent.couponIds)
      ? intent.couponIds
      : (intent.couponId ? [intent.couponId] : []);
    for (const couponId of couponIds) {
      tx.update(db.collection('user_coupons').doc(uid).collection('coupons').doc(couponId), {
        isReserved: false,
        reservedOrderId: FieldValue.delete(),
        reservedAt: FieldValue.delete(),
      });
    }
    if (Number(intent.usedPoints || 0) > 0) {
      const userRef = db.collection('users').doc(uid);
      const user = await tx.get(userRef);
      const balance = Math.floor(Number(user.data()?.points || 0));
      tx.update(userRef, { points: balance + Number(intent.usedPoints) });
      tx.set(userRef.collection('point_history').doc(`refund_${orderId}`), { action: 'admin', amount: Number(intent.usedPoints), desc: `미완료 주문 ${orderId} 포인트 복구`, orderId, createdAt: FieldValue.serverTimestamp() });
    }
    tx.update(intentRef, { status: 'cancelled', cancelledAt: FieldValue.serverTimestamp() });
  });
}

function _safeCheckoutError(error) {
  const allowed = new Set(['Invalid order items', 'Invalid delivery address', 'Invalid customer information', 'Invalid payment method', 'Invalid product quantity', 'Product is unavailable', 'Group order is not available for this product', 'Invalid product size', 'Invalid product color', 'Product is out of stock', 'Coupon is unavailable', 'Coupon minimum order amount is not met', 'Coupons cannot be combined', 'Too many coupons', 'Invalid points amount', 'Insufficient points']);
  return allowed.has(error?.message) ? error.message : 'Unable to prepare a secure order';
}

function _publicCouponData(couponId, coupon) {
  return {
    id: couponId,
    code: String(coupon.code || ''),
    name: String(coupon.name || ''),
    type: coupon.type === 'percent' ? 'percent' : 'fixed',
    value: Math.max(0, Number(coupon.value || 0)),
    minOrderAmount: Math.max(0, Number(coupon.minOrderAmount || 0)),
    ...(coupon.maxDiscountAmount != null ? { maxDiscountAmount: Number(coupon.maxDiscountAmount) } : {}),
    ...(coupon.startsAt ? { startsAt: coupon.startsAt } : {}),
    ...(coupon.expiresAt ? { expiresAt: coupon.expiresAt } : {}),
    isDownloadable: coupon.isDownloadable === true,
    isStackable: coupon.isStackable === true,
    ...(coupon.downloadLimit != null ? { downloadLimit: Number(coupon.downloadLimit) } : {}),
    downloadCount: Math.max(0, Number(coupon.downloadCount || 0)),
  };
}

// 기존 인증 완료 회원의 전화번호 인덱스를 점검·생성합니다.
// 기본값은 dry-run이며, body.apply === true일 때만 실제로 기록합니다.
exports.migratePhoneIndexes = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  if (!(await requireAdmin(req, res))) return;
  if (!(await enforceRateLimit(req, res, `migrate-phone-indexes:${req.adminUid}`, { limit: 1, windowMs: 60 * 60 * 1000 }))) return;

  const normalizePhone = (value) => {
    const raw = String(value || '').trim().replace(/[^0-9+]/g, '');
    if (!raw) return '';
    if (raw.startsWith('+')) return raw;
    if (raw.startsWith('82')) return `+${raw}`;
    if (raw.startsWith('0')) return `+82${raw.slice(1)}`;
    return `+${raw}`;
  };
  const maskPhone = (value) => value.length > 4 ? `***${value.slice(-4)}` : '***';
  const apply = req.body?.apply === true;
  const usersSnap = await db.collection('users').get();
  let eligible = 0;
  let alreadyIndexed = 0;
  let migrated = 0;
  let repaired = 0;
  const conflicts = [];
  const pendingOwners = new Map();
  let batch = db.batch();
  let writes = 0;

  try {
    for (const userDoc of usersSnap.docs) {
      const user = userDoc.data() || {};
      if (user.phoneVerified !== true) continue;
      const phone = normalizePhone(user.phone || user.phoneNumber);
      if (!/^\+?[0-9]{8,15}$/.test(phone)) continue;
      eligible += 1;
      const phoneId = phone.replaceAll('+', 'p');
      const pendingOwner = pendingOwners.get(phoneId);
      if (pendingOwner && pendingOwner !== userDoc.id) {
        conflicts.push({ phone: maskPhone(phone), userId: userDoc.id, indexedUid: pendingOwner });
        continue;
      }
      const indexRef = db.collection('phoneIndex').doc(phoneId);
      const indexSnap = await indexRef.get();
      if (indexSnap.exists) {
        const ownerUid = String(indexSnap.data()?.uid || '');
        if (ownerUid === userDoc.id) {
          alreadyIndexed += 1;
          if (apply && indexSnap.data()?.phone !== phoneId) {
            batch.set(indexRef, {
              uid: userDoc.id,
              phone: phoneId,
              updatedAt: FieldValue.serverTimestamp(),
            }, { merge: true });
            writes += 1;
            repaired += 1;
          }
        } else {
          conflicts.push({ phone: maskPhone(phone), userId: userDoc.id, indexedUid: ownerUid });
        }
        continue;
      }
      pendingOwners.set(phoneId, userDoc.id);
      if (apply) {
        batch.set(indexRef, {
          uid: userDoc.id,
          phone,
          updatedAt: FieldValue.serverTimestamp(),
        });
        writes += 1;
        migrated += 1;
        if (writes >= 400) {
          await batch.commit();
          batch = db.batch();
          writes = 0;
        }
      } else {
        migrated += 1;
      }
    }
    if (apply && writes > 0) await batch.commit();
    res.json({ success: true, dryRun: !apply, eligible, alreadyIndexed, migrated, repaired, conflicts });
  } catch (error) {
    console.error('migratePhoneIndexes failed:', { code: error?.code || 'phone-index-migration-failed' });
    res.status(500).json({ error: 'Phone index migration failed' });
  }
});

// 기존 관리자 쿠폰을 고객 공개용 컬렉션으로 이전하는 관리자 전용 1회성 함수입니다.
exports.migratePublicCoupons = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  if (!(await requireAdmin(req, res))) return;
  if (!(await enforceRateLimit(req, res, `migrate-public-coupons:${req.adminUid}`, { limit: 2, windowMs: 60 * 60 * 1000 }))) return;
  try {
    const snap = await db.collection('admin_coupons').get();
    let batch = db.batch();
    let count = 0;
    for (const doc of snap.docs) {
      batch.set(db.collection('public_coupons').doc(doc.id), _publicCouponData(doc.id, doc.data()), { merge: true });
      count += 1;
      if (count % 400 === 0) {
        await batch.commit();
        batch = db.batch();
      }
    }
    if (count % 400 !== 0) await batch.commit();
    res.json({ success: true, migrated: count });
  } catch (error) {
    console.error('migratePublicCoupons failed:', { code: error?.code || 'coupon-migration-failed' });
    res.status(500).json({ error: 'Coupon migration failed' });
  }
});

// 쿠폰 할인 조건·다운로드 수·중복 발급을 서버에서 원자적으로 검증합니다.
exports.downloadSecureCoupon = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
  const decoded = await requireSignedIn(req, res, { checkRevoked: true });
  if (!decoded) return;
  if (!(await enforceRateLimit(req, res, `download-coupon:${decoded.uid}`, { limit: 20, windowMs: 60 * 60 * 1000 }))) return;
  const couponId = String(req.body?.couponId || '').slice(0, 120);
  if (!couponId) { res.status(400).json({ error: 'Coupon ID is required' }); return; }
  try {
    const result = await db.runTransaction(async (tx) => {
      const sourceRef = db.collection('admin_coupons').doc(couponId);
      const publicRef = db.collection('public_coupons').doc(couponId);
      const targetRef = db.collection('user_coupons').doc(decoded.uid).collection('coupons').doc(couponId);
      const source = await tx.get(sourceRef);
      const existing = await tx.get(targetRef);
      if (!source.exists || source.data()?.isDownloadable !== true) return 'not_downloadable';
      if (existing.exists) return 'already_downloaded';
      const coupon = source.data() || {};
      const expiresAt = coupon.expiresAt?.toDate?.();
      if (expiresAt && expiresAt <= new Date()) return 'expired';
      const limit = Number.isFinite(Number(coupon.downloadLimit)) ? Number(coupon.downloadLimit) : null;
      const count = Math.floor(Number(coupon.downloadCount || 0));
      if (limit !== null && count >= limit) return 'limit_exceeded';
      tx.set(targetRef, { couponId, code: String(coupon.code || ''), name: String(coupon.name || ''), type: coupon.type === 'percent' ? 'percent' : 'fixed', value: Math.max(0, Number(coupon.value || 0)), minOrderAmount: Math.max(0, Number(coupon.minOrderAmount || 0)), ...(coupon.maxDiscountAmount != null ? { maxDiscountAmount: Number(coupon.maxDiscountAmount) } : {}), ...(coupon.startsAt ? { startsAt: coupon.startsAt } : {}), ...(coupon.expiresAt ? { expiresAt: coupon.expiresAt } : {}), isUsed: false, isEvent: coupon.isEvent === true || coupon.eventCoupon === true || coupon.couponType === 'event' || coupon.category === 'event', isStackable: coupon.isStackable === true, downloadedAt: FieldValue.serverTimestamp() });
      tx.update(sourceRef, { downloadCount: FieldValue.increment(1) });
      tx.set(publicRef, {
        id: couponId,
        code: String(coupon.code || ''),
        name: String(coupon.name || ''),
        type: coupon.type === 'percent' ? 'percent' : 'fixed',
        value: Math.max(0, Number(coupon.value || 0)),
        minOrderAmount: Math.max(0, Number(coupon.minOrderAmount || 0)),
        ...(coupon.maxDiscountAmount != null ? { maxDiscountAmount: Number(coupon.maxDiscountAmount) } : {}),
        ...(coupon.startsAt ? { startsAt: coupon.startsAt } : {}),
        ...(coupon.expiresAt ? { expiresAt: coupon.expiresAt } : {}),
        isDownloadable: coupon.isDownloadable === true,
        isStackable: coupon.isStackable === true,
        ...(coupon.downloadLimit != null ? { downloadLimit: Number(coupon.downloadLimit) } : {}),
        downloadCount: FieldValue.increment(1),
      }, { merge: true });
      return '';
    });
    res.status(200).json({ success: result === '', result });
  } catch (error) {
    console.error('downloadSecureCoupon failed:', { code: error?.code || 'coupon-download-failed' });
    res.status(400).json({ error: 'Coupon could not be downloaded' });
  }
});

const ADMIN_NOTIFICATION_POLICY_DOC = 'app_settings/admin_notification_policy';

function _validAdminPhone(value) {
  const phone = String(value || '').replace(/[^0-9+]/g, '');
  return /^\+?[0-9]{8,15}$/.test(phone) ? phone : null;
}

async function _readAdminNotificationPolicy() {
  const snap = await db.doc(ADMIN_NOTIFICATION_POLICY_DOC).get();
  const data = snap.data() || {};
  return {
    // 기존 운영 동작을 유지하기 위해 정책 문서가 없으면 활성화합니다.
    smsEnabled: data.smsEnabled !== false,
    adminPhone: _validAdminPhone(data.adminPhone) || SOLAPI_ADMIN_PHONE,
  };
}

exports.getAdminNotificationPolicy = onRequest(
  { cors: PAYMENT_CORS },
  async (req, res) => {
    if (req.method !== 'GET') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
    const decoded = await requireSignedIn(req, res, { checkRevoked: true });
    if (!decoded) return;
    if (decoded.admin !== true) { res.status(403).json({ error: 'Administrator access required' }); return; }
    const policy = await _readAdminNotificationPolicy();
    res.status(200).json(policy);
  },
);

exports.updateAdminNotificationPolicy = onRequest(
  { cors: PAYMENT_CORS },
  async (req, res) => {
    if (req.method !== 'PUT') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
    const decoded = await requireSignedIn(req, res, { checkRevoked: true });
    if (!decoded) return;
    if (decoded.admin !== true) { res.status(403).json({ error: 'Administrator access required' }); return; }
    const adminPhone = _validAdminPhone(req.body?.adminPhone);
    if (!adminPhone) { res.status(400).json({ error: 'Valid adminPhone is required' }); return; }
    const smsEnabled = req.body?.smsEnabled === true;
    await db.doc(ADMIN_NOTIFICATION_POLICY_DOC).set({
      smsEnabled,
      adminPhone,
      updatedBy: decoded.uid,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    res.status(200).json({ smsEnabled, adminPhone });
  },
);

async function _sendAdminNewOrderNotifications({ orderId, data }) {
  const policy = await _readAdminNotificationPolicy();
  if (!policy.smsEnabled || !policy.adminPhone) return;

  const markerRef = db.collection('orders').doc(orderId)
    .collection('notification_deliveries').doc('admin_new_order');
  const claim = await db.runTransaction(async (tx) => {
    const snap = await tx.get(markerRef);
    if (snap.data()?.status === 'sent') return false;
    tx.set(markerRef, {
      status: 'processing',
      channel: 'alimtalk_then_sms',
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return true;
  });
  if (!claim) return;

  const items = Array.isArray(data.items) ? data.items : [];
  const itemSummary = (items.length
    ? `${items[0].productName || '상품'}${items.length > 1 ? ` 외 ${items.length - 1}건` : ''}`
    : '상품').slice(0, 160);
  const name = String(data.userName || '고객').slice(0, 80);
  const number = String(orderId).slice(0, 80);
  const amount = Number(data.totalAmount || 0).toLocaleString('ko-KR');
  const text = `[NEXTR] 새 주문이 접수되었습니다. 고객: ${name}, 주문번호: ${number}, 상품: ${itemSummary}, 결제금액: ${amount}원`;

  try {
    const alimtalk = await _sendSolapiAlimtalk({
      phone: policy.adminPhone,
      templateId: KAKAO_ADMIN_NEW_ORDER_TEMPLATE_ID,
      variables: {
        '#{고객명}': name,
        '#{주문번호}': number,
        '#{상품명}': itemSummary,
        '#{결제금액}': amount,
        '#{시간}': _formatKstTime(new Date()),
      },
    });
    if (alimtalk.ok) {
      await markerRef.set({
        status: 'sent',
        channel: 'alimtalk',
        sentAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      return;
    }

    const sms = await _sendSolapiSms(policy.adminPhone, text);
    await markerRef.set({
      status: sms.ok ? 'sent' : 'failed',
      channel: sms.ok ? 'sms_fallback' : 'alimtalk_and_sms_failed',
      lastStatusCode: sms.statusCode || alimtalk.statusCode || null,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  } catch (error) {
    await markerRef.set({
      status: 'failed',
      channel: 'alimtalk_then_sms',
      errorCode: _errorCode(error, 'admin-new-order-notification-failed'),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true }).catch(() => {});
    console.error('admin new-order notification failed', {
      orderId,
      code: _errorCode(error, 'admin-new-order-notification-failed'),
    });
  }
}

exports.sendSolapiChatAlert = onRequest(
  { secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET], cors: [
    'https://nextr.co.kr', 'https://fit-mall.web.app', 'http://localhost:5000',
  ] },
  async (req, res) => {
    if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
    const decoded = await requireSignedIn(req, res);
    if (!decoded) return;
    if (!(await enforceRateLimit(req, res, `chat-alert:${decoded.uid}`, { limit: 3, windowMs: 10 * 60 * 1000 }))) return;
    const userName = String(req.body?.userName || '고객').slice(0, 80);
    const message = String(req.body?.message || '').trim().slice(0, 500);
    const language = String(req.body?.language || 'KO').slice(0, 10);
    if (!message) { res.status(400).json({ error: 'message is required' }); return; }
    const policy = await _readAdminNotificationPolicy();
    if (!policy.smsEnabled) {
      res.status(200).json({ success: true, skipped: true, reason: 'admin_sms_disabled' });
      return;
    }
    const result = await _sendSolapiAlimtalk({
      phone: policy.adminPhone,
      templateId: KAKAO_CHAT_ALERT_TEMPLATE_ID,
      variables: {
        '#{고객명}': userName,
        '#{시간}': _formatKstTime(new Date()),
        '#{주문번호}': '최근 주문 없음',
        '#{메시지}': `[${language}] ${message}`.slice(0, 500),
      },
    });
        res.status(result.ok ? 200 : 502).json({ success: result.ok, statusCode: result.statusCode });
  },
);
// 채팅 알림 전용 이름으로도 노출해 구형 SMS 호출 경로와 명확히 분리합니다.
exports.sendSolapiChatAlimtalk = exports.sendSolapiChatAlert;
exports.sendSolapiOrderNotification = onRequest(
  { secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET], cors: [
    'https://nextr.co.kr', 'https://fit-mall.web.app', 'http://localhost:5000',
  ] },
  async (req, res) => {
    if (req.method !== 'POST') { res.status(405).json({ error: 'Method Not Allowed' }); return; }
    const decoded = await requireSignedIn(req, res);
    if (!decoded) return;
    if (!(await enforceRateLimit(req, res, `order-notification:${decoded.uid}`, { limit: 5, windowMs: 60 * 60 * 1000 }))) return;
    const orderId = String(req.body?.orderId || '').trim().slice(0, 120);
    const kind = String(req.body?.kind || '');
    const params = req.body?.params && typeof req.body.params === 'object' ? req.body.params : {};
    if (!orderId || !ALLOWED_ORDER_NOTIFICATION_KINDS.has(kind)) {
      res.status(400).json({ error: 'Valid orderId and notification kind are required' }); return;
    }
    const orderSnap = await db.collection('orders').doc(orderId).get();
    if (!orderSnap.exists) { res.status(404).json({ error: 'Order not found' }); return; }
    const order = orderSnap.data();
    const isAdminUser = decoded.admin === true;
    if (!isAdminUser && order.userId !== decoded.uid) {
      res.status(403).json({ error: 'Order access denied' }); return;
    }
    // Customers may receive the one-time order-confirmed message only.
    // Delivery-state and cancellation notices are trusted back-office actions.
    if (!isAdminUser && kind !== 'order_confirmed') {
      res.status(403).json({ error: 'Only administrators may send order state notifications' }); return;
    }
    const phone = String(order.userPhone || '').replace(/[^0-9+]/g, '');
    if (!/^\+?[0-9]{8,15}$/.test(phone)) {
      res.status(400).json({ error: 'Order phone is invalid' }); return;
    }
    const items = Array.isArray(order.items) ? order.items : [];
    const itemSummary = items.length ? `${items[0].productName || '상품'}${items.length > 1 ? ` 외 ${items.length - 1}건` : ''}` : '상품';
    const name = String(order.userName || '고객').slice(0, 80);
    const number = orderId.slice(0, 80);
    if (kind === 'order_confirmed') {
      const result = await _sendSolapiAlimtalk({
        phone,
        templateId: KAKAO_REGULAR_PAYMENT_COMPLETE_TEMPLATE_ID.value().trim(),
        variables: {
          '#{고객명}': name,
          '#{주문번호}': number,
          '#{상품명}': itemSummary.slice(0, 100),
          '#{결제금액}': Number(order.totalAmount || 0).toLocaleString(),
          '#{결제수단}': String(order.paymentMethod || '-').slice(0, 40),
          '#{배송주소}': String(order.userAddress || order.deliveryAddress || '-').slice(0, 200),
        },
      });
      res.status(result.ok ? 200 : 502).json({ success: result.ok, statusCode: result.statusCode });
      return;
    }
    let text;
    if (kind === 'shipped') {
      text = `[NEXTR] ${name}님 상품이 발송되었습니다. 주문번호: ${number}, 택배사: ${String(params.courierName || '').slice(0, 60)}, 운송장번호: ${String(params.trackingNumber || '').slice(0, 80)}`;
    } else if (kind === 'delivered') {
      text = `[NEXTR] ${name}님 상품이 배송 완료되었습니다. 주문번호: ${number}, 상품: ${itemSummary}`;
    } else {
      text = `[NEXTR] ${name}님 주문이 취소되었습니다. 주문번호: ${number}, 사유: ${String(params.reason || '').slice(0, 200)}`;
    }
    const result = await _sendSolapiSms(phone, text);
    res.status(result.ok ? 200 : 502).json({ success: result.ok, statusCode: result.statusCode });
  },
);

// ══════════════════════════════════════════════════════
// 단체주문 고객 접수 알림: 알림톡 + 이메일
// ══════════════════════════════════════════════════════
async function _sendRegularOrderReceiptNotification({ orderId, data }) {
  const orderType = String(data.orderType || data.customOptions?.orderType || 'regular');
  if (orderType === 'group' || orderType === 'additional') return;
  const phone = String(data.userPhone || data.ordererPhone || '').replace(/[^0-9+]/g, '');
  const templateId = data.paymentStatus === 'awaiting_deposit'
    ? KAKAO_BANK_DEPOSIT_GUIDE_TEMPLATE_ID.value().trim()
    : KAKAO_REGULAR_ORDER_RECEIVED_TEMPLATE_ID.value().trim();
  if (!templateId || !/^\+?[0-9]{8,15}$/.test(phone)) return;

  const markerRef = db.collection('orders').doc(orderId)
    .collection('notification_deliveries').doc('regular_order_receipt');
  const claim = await db.runTransaction(async (tx) => {
    const snap = await tx.get(markerRef);
    if (snap.data()?.status === 'sent') return false;
    tx.set(markerRef, { status: 'processing', updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    return true;
  });
  if (!claim) return;

  const items = Array.isArray(data.items) ? data.items : [];
  const itemSummary = (items.length
    ? `${items[0].productName || '상품'}${items.length > 1 ? ` 외 ${items.length - 1}건` : ''}`
    : '상품').slice(0, 160);
  const name = String(data.userName || '고객').slice(0, 80);
  const variables = {
    '#{고객명}': name,
    '#{주문번호}': String(orderId).slice(0, 80),
    '#{주문상품}': itemSummary,
    '#{결제금액}': Number(data.totalAmount || 0).toLocaleString('ko-KR'),
    '#{결제방법}': String(data.paymentMethod || '-').slice(0, 40),
    '#{은행명}': String(data.virtualAccount?.bankName || data.bankName || '-').slice(0, 60),
    '#{계좌번호}': String(data.virtualAccount?.accountNumber || data.accountNumber || '-').slice(0, 80),
    '#{예금주}': String(data.virtualAccount?.customerName || data.accountHolder || 'NEXTR').slice(0, 60),
    '#{입금기한}': _formatKstTime(data.expiresAt?.toDate?.() || new Date()),
  };
  try {
    const result = await _sendSolapiAlimtalk({ phone, templateId, variables });
    await markerRef.set({ status: result.ok ? 'sent' : 'failed', statusCode: result.statusCode, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  } catch (error) {
    await markerRef.set({ status: 'failed', errorCode: _errorCode(error, 'regular-order-receipt-failed'), updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  }
}

async function _sendGroupOrderReceiptNotifications({ orderId, data }) {
  // 일반 상품 주문에는 발송하지 않고 단체주문만 대상으로 합니다.
  const orderType = String(data.orderType || data.customOptions?.orderType || '');
  if (orderType !== 'group' && orderType !== 'additional') return;

  const phone = String(data.userPhone || data.customOptions?.phone || '').replace(/[^0-9+]/g, '');
  const email = String(data.userEmail || data.customOptions?.email || '').trim().toLowerCase();
  const markerRef = db.collection('orders').doc(orderId)
    .collection('notification_deliveries').doc('group_order_receipt');
  const now = Date.now();

  // Firestore 트리거 재시도/중복 실행을 방지합니다. 10분이 지나면 실패한 발송을 재시도할 수 있습니다.
  const claim = await db.runTransaction(async (tx) => {
    const snap = await tx.get(markerRef);
    const marker = snap.data() || {};
    const claimedAt = Number(marker.claimedAtMs || 0);
    if (marker.status === 'sent' || (claimedAt && now - claimedAt < 10 * 60 * 1000)) {
      return null;
    }
    tx.set(markerRef, {
      status: 'processing',
      claimedAtMs: now,
      attempts: Number(marker.attempts || 0) + 1,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return marker;
  });
  if (claim === null) return;

  const name = String(data.userName || data.customOptions?.manager || '고객').slice(0, 80);
  const teamName = String(data.groupName || data.customOptions?.teamName || '-').slice(0, 100);
  const items = Array.isArray(data.items) ? data.items : [];
  const itemSummary = (items.length ? items.map((item) => item.productName || '상품').join(', ') : '단체주문 상품').slice(0, 160);
  const quantity = Number(data.groupCount || data.customOptions?.totalCount || items.reduce((sum, item) => sum + Number(item.quantity || 0), 0) || 0);
  const amount = Number(data.totalAmount || 0).toLocaleString('ko-KR');
  const orderNumber = String(orderId).slice(0, 80);
  const templateId = KAKAO_GROUP_ORDER_TEMPLATE_ID.value().trim();
  const results = {};

  if (templateId && /^\+?[0-9]{8,15}$/.test(phone)) {
    try {
      const result = await _sendSolapiAlimtalk({
        phone,
        templateId,
        variables: {
          '#{고객명}': name,
          '#{주문번호}': orderNumber,
          '#{팀명}': teamName,
          '#{상품명}': itemSummary,
          '#{주문수량}': String(quantity),
          '#{결제금액}': amount,
        },
      });
      results.alimtalk = result.ok ? 'sent' : `failed_${result.statusCode}`;
    } catch (error) {
      console.error('group order alimtalk error', { code: _errorCode(error, 'group-order-alimtalk-failed') });
      results.alimtalk = 'failed';
    }
  } else {
    results.alimtalk = templateId ? 'skipped_invalid_phone' : 'skipped_template_not_configured';
  }

  if (email && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    try {
      const result = await _sendResendEmail({
        to: email,
        subject: `[NEXTR] 단체주문 접수 완료 (${orderNumber})`,
        text: `[NEXTR] ${name}님, 단체주문이 접수되었습니다.\\n주문번호: ${orderNumber}\\n팀명: ${teamName}\\n상품: ${itemSummary}\\n수량: ${quantity}\\n담당자가 확인 후 연락드리겠습니다.`,
        html: _groupOrderReceiptEmailHtml({ name, orderNumber, teamName, itemSummary, quantity, amount }),
      });
      results.email = result.ok ? 'sent' : `failed_${result.statusCode}`;
    } catch (error) {
      console.error('group order email error', { code: _errorCode(error, 'group-order-email-failed') });
      results.email = 'failed';
    }
  } else {
    results.email = email ? 'skipped_invalid_email' : 'skipped_no_email';
  }

  const sent = Object.values(results).some((status) => status === 'sent');
  await markerRef.set({
    status: sent ? 'sent' : 'failed',
    results,
    // 발송 로그에는 이메일·전화번호 원문을 저장하지 않습니다.
    updatedAt: FieldValue.serverTimestamp(),
  }, { merge: true });
}

function _escapeHtml(value) {
  return String(value).replace(/[&<>'\"]/g, (char) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', "'": '&#39;', '\"': '&quot;',
  }[char]));
}

function _groupOrderReceiptEmailHtml({ name, orderNumber, teamName, itemSummary, quantity, amount }) {
  return `<!doctype html><html lang="ko"><body style="margin:0;background:#f6f5f2;font-family:Arial,'Apple SD Gothic Neo',sans-serif;color:#172033;">
  <div style="max-width:600px;margin:0 auto;padding:32px 18px;"><div style="background:#172033;color:#fff;border-radius:18px 18px 0 0;padding:24px 26px;"><div style="font-size:12px;letter-spacing:1.5px;opacity:.75;">NEXTR</div><h1 style="font-size:22px;margin:10px 0 0;">단체주문 접수 완료</h1></div>
  <div style="background:#fff;padding:28px 26px;border-radius:0 0 18px 18px;"><p style="font-size:16px;line-height:1.7;"><strong>${_escapeHtml(name)}님</strong>, 단체주문 신청이 정상적으로 접수되었습니다.</p>
  <div style="background:#f6f5f2;border-radius:12px;padding:18px;margin:22px 0;line-height:1.9;"><div><b>주문번호</b> ${_escapeHtml(orderNumber)}</div><div><b>팀명</b> ${_escapeHtml(teamName)}</div><div><b>상품</b> ${_escapeHtml(itemSummary)}</div><div><b>수량</b> ${_escapeHtml(quantity)}</div><div><b>예상 금액</b> ${_escapeHtml(amount)}원</div></div>
  <p style="font-size:14px;line-height:1.7;color:#5d6675;">담당자가 주문 내용을 확인한 뒤 디자인·견적 및 진행 일정을 안내드리겠습니다. 문의사항은 쇼핑몰 문의 채널을 이용해 주세요.</p>
  <p style="margin-top:28px;font-size:12px;color:#9299a5;">본 메일은 NEXTR 단체주문 접수 안내입니다.</p></div></div></body></html>`;
}

async function _sendCancellationEmail({
  to, name, orderId, reason, refundAmount, refundShippingFee,
  noRefund, noRefundReason, eventCouponNotRestored, items,
}) {
  const orderNumber = String(orderId).slice(0, 80);
  const itemSummary = (items.length
    ? items.map((item) => String(item.productName || '상품')).join(', ')
    : '상품').slice(0, 180);
  const refundText = _fmt(refundAmount);
  const shippingText = _fmt(refundShippingFee);
  const couponNotice = eventCouponNotRestored
    ? '\n※ 이벤트성 쿠폰은 주문 취소 또는 환불 시 복구되지 않습니다.'
    : '';
  const refundNotice = noRefund
    ? (noRefundReason || '쿠폰·포인트 적용으로 환불 금액이 0원입니다.')
    : '환불 금액은 결제수단에 따라 3~5영업일 내 반영됩니다.';
  const subject = `[NEXTR] 주문 취소 및 환불 안내 (${orderNumber})`;
  const text = `[NEXTR] ${name}님, 주문 취소가 완료되었습니다.\n`
    + `주문번호: ${orderNumber}\n상품: ${itemSummary}\n취소 사유: ${reason}\n`
    + `환불 금액: ${refundText}원\n배송비 환불: ${shippingText}원\n`
    + `${refundNotice}${couponNotice}`;
  const safeName = _escapeHtml(name);
  const safeReason = _escapeHtml(reason);
  const safeItems = _escapeHtml(itemSummary);
  const html = `<!doctype html><html lang="ko"><body style="margin:0;background:#f6f5f2;font-family:Arial,'Apple SD Gothic Neo',sans-serif;color:#172033;">
  <div style="max-width:600px;margin:0 auto;padding:28px 16px;">
    <div style="background:#172033;color:#fff;padding:24px 26px;border-radius:16px 16px 0 0;">
      <div style="font-size:12px;letter-spacing:1.5px;opacity:.75;">NEXTR</div>
      <h1 style="font-size:22px;margin:10px 0 0;">주문 취소가 완료되었습니다</h1>
    </div>
    <div style="background:#fff;padding:26px;border-radius:0 0 16px 16px;">
      <p style="font-size:16px;line-height:1.7;"><strong>${safeName}님</strong>, 요청하신 주문 취소가 정상적으로 처리되었습니다.</p>
      <div style="background:#f6f5f2;border-radius:12px;padding:18px;margin:20px 0;line-height:1.9;">
        <div><b>주문번호</b> ${_escapeHtml(orderNumber)}</div>
        <div><b>상품</b> ${safeItems}</div>
        <div><b>취소 사유</b> ${safeReason}</div>
        <div><b>환불 금액</b> ${refundText}원</div>
        <div><b>배송비 환불</b> ${shippingText}원</div>
      </div>
      <p style="font-size:14px;line-height:1.8;color:#4b5563;">${refundNotice}${noRefund ? '' : ' 카드사·은행 사정에 따라 실제 반영일은 달라질 수 있습니다.'}</p>
      ${eventCouponNotRestored ? '<p style="padding:12px;background:#fff8e8;border-radius:10px;font-size:13px;color:#765b1a;">이벤트성 쿠폰은 주문 취소 또는 환불 시 복구되지 않습니다.</p>' : ''}
      <a href="https://nextr.co.kr/#/mypage" style="display:inline-block;margin-top:14px;padding:13px 18px;background:#172033;color:#fff;text-decoration:none;border-radius:10px;">주문 내역 확인하기</a>
      <p style="margin-top:26px;font-size:12px;color:#9299a5;">문의사항은 NEXTR 고객센터 또는 카카오채널로 문의해 주세요.</p>
    </div>
  </div></body></html>`;
  return _sendResendEmail({ to, subject, text, html });
}

async function _sendResendEmail({ to, subject, text, html }) {
  if (process.env.FIRESTORE_EMULATOR_HOST) {
    return process.env.NOTIFICATION_PROVIDER_MODE === 'fail'
      ? { ok: false, statusCode: 503, mocked: true }
      : { ok: true, statusCode: 200, mocked: true };
  }
  const response = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${RESEND_API_KEY.value()}`,
    },
    body: JSON.stringify({ from: RESEND_FROM_EMAIL.value(), to: [to], subject, text, html }),
  });
  await response.text();
  if (!response.ok) {
    console.error('Resend email request rejected', {
      status: response.status,
      code: 'resend-provider-rejected',
    });
  }
  return { ok: response.ok, statusCode: response.status };
}

// ══════════════════════════════════════════════════════
// 9) 서버 전용 SOLAPI SMS 발송 (관리자만)
// ══════════════════════════════════════════════════════
exports.sendSolapiSms = onRequest(
  { secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET] },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).json({ error: 'Method Not Allowed' });
      return;
    }
    if (!(await requireAdmin(req, res))) return;

    const phone = String(req.body?.phone || '').replace(/[^0-9+]/g, '');
    const text = String(req.body?.text || '').trim();
    if (!/^\+?[0-9]{8,15}$/.test(phone) || !text || text.length > 2000) {
      res.status(400).json({ error: 'Valid phone and text are required' });
      return;
    }

    try {
      const result = await _sendSolapiSms(phone, text);
      res.status(result.ok ? 200 : 502).json({
        success: result.ok,
        statusCode: result.statusCode,
      });
    } catch (error) {
      console.error('sendSolapiSms error:', {
        code: _errorCode(error, 'sms-delivery-failed'),
        statusCode: error?.statusCode || null,
      });
      res.status(500).json({ error: 'SMS delivery failed' });
    }
  }
);

// ══════════════════════════════════════════════════════
// 헬퍼 함수들
// ══════════════════════════════════════════════════════
async function _getOrCreateNaverUser({ naverId, email, name, photoUrl }) {
  let user;
  try {
    user = await getAuth().getUserByEmail(email);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
    user = await getAuth().createUser({ email, displayName: name, photoURL: photoUrl || undefined });
  }
  const userRef = db.collection('users').doc(user.uid);
  const existing = await userRef.get();
  const data = existing.data() || {};
  const userData = {
    id: user.uid,
    name,
    email,
    phone: data.phone || '',
    phoneVerified: data.phoneVerified === true,
    profileImageUrl: photoUrl || data.profileImageUrl || '',
    grade: data.grade || 'bronze',
    memberTier: data.memberTier || data.grade || 'bronze',
    isAdmin: data.isAdmin === true,
    points: Number.isFinite(data.points) ? data.points : 0,
    coupons: Array.isArray(data.coupons) ? data.coupons : [],
    wishlist: Array.isArray(data.wishlist) ? data.wishlist : [],
    loginProvider: 'naver',
    naverId,
    ...(existing.exists ? { lastLoginAt: FieldValue.serverTimestamp() } :
      { createdAt: FieldValue.serverTimestamp() }),
  };
  await userRef.set(userData, { merge: true });
  return user;
}

async function _getAdminTokens() {
  const doc = await db.doc(ADMIN_TOKENS_DOC).get();
  return (doc.data()?.tokens || []).filter(t => t && t.length > 10);
}

// 색상×사이즈 조합별 현재 재고가 임계치 이하로 내려갔을 때
// 한 번만 알림을 만들고, 재입고 후 다시 부족해지면 재알림합니다.
async function _detectLowStockAlerts(orderItems) {
  const alerts = [];
  const seen = new Set();
  for (const item of Array.isArray(orderItems) ? orderItems : []) {
    const productId = String(item?.productId || '').trim();
    const size = String(item?.size || '').trim();
    const color = String(item?.color || '').trim();
    if (!productId || !size || !color || seen.has(`${productId}|${size}|${color}`)) continue;
    seen.add(`${productId}|${size}|${color}`);
    const result = await db.runTransaction(async (tx) => {
      const productRef = db.collection('products').doc(productId);
      const productSnap = await tx.get(productRef);
      if (!productSnap.exists) return null;
      const product = productSnap.data() || {};
      const stockData = product.stockData && typeof product.stockData === 'object'
        ? product.stockData : {};
      const sizeStock = stockData[size] && typeof stockData[size] === 'object'
        ? stockData[size] : null;
      if (!sizeStock || sizeStock[color] == null) return null;
      const stock = Math.max(0, Math.floor(Number(sizeStock[color] || 0)));
      const threshold = Math.max(0, Math.floor(Number(product.lowStockThreshold ?? 5)));
      const stateId = `low_stock_${crypto.createHash('sha1').update(`${productId}|${size}|${color}`).digest('hex')}`;
      const stateRef = db.collection('inventory_alert_states').doc(stateId);
      const stateSnap = await tx.get(stateRef);
      const wasAlerted = stateSnap.data()?.alerted === true;
      if (stock > threshold) {
        if (wasAlerted) tx.set(stateRef, { alerted: false, stock, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
        return null;
      }
      if (wasAlerted) {
        tx.set(stateRef, { stock, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
        return null;
      }
      const productName = String(product.name || '상품').slice(0, 120);
      const alertRef = db.collection('admin_notifications').doc(stateId);
      tx.set(stateRef, { alerted: true, stock, productId, size, color, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
      tx.set(alertRef, {
        id: stateId,
        title: stock === 0 ? '⚠️ 옵션 품절' : '⚠️ 옵션 재고 부족',
        body: `${productName} · ${size} · ${color}: ${stock === 0 ? '품절' : `재고 ${stock}개`}`,
        type: 'low_stock', productId, productName, size, color, stock,
        isRead: false, createdAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      return { productId, size, color, stock, outOfStock: stock === 0, body: `${productName} · ${size} · ${color}: ${stock === 0 ? '품절' : `재고 ${stock}개`}` };
    });
    if (result) alerts.push(result);
  }
  return alerts;
}

async function _sendMulticast(tokens, { title, body, data: msgData = {} }) {
  if (tokens.length === 0) return;
  const startedAt = Date.now();
  const sentAt = new Date().toISOString();
  const response = await getMessaging().sendEachForMulticast({
    tokens,
    notification: { title, body },
    data: { ...msgData, sentAt },
    android: { notification: { channelId: 'chat_alerts', priority: 'high', sound: 'default' } },
    apns:    { payload: { aps: { sound: 'default', badge: 1 } } },
    webpush: {
      notification: { icon: 'https://nextr.co.kr/icons/Icon-192.png', requireInteraction: true },
      fcmOptions: { link: 'https://nextr.co.kr/#/admin?tab=chat' },
    },
  });
  console.log(`FCM multicast timing: sentAt=${sentAt}, serverDurationMs=${Date.now() - startedAt}, success=${response.successCount}, failure=${response.failureCount}`);

  // 만료 토큰 제거
  const invalid = [];
  response.responses.forEach((r, i) => {
    if (!r.success) {
      const code = r.error?.code;
      if (code === 'messaging/invalid-registration-token' ||
          code === 'messaging/registration-token-not-registered') {
        invalid.push(tokens[i]);
      }
    }
  });
  if (invalid.length > 0) {
    const valid = tokens.filter(t => !invalid.includes(t));
    await db.doc(ADMIN_TOKENS_DOC).set({ tokens: valid }, { merge: true });
    console.log(`만료 토큰 ${invalid.length}개 제거`);
  }
}

async function _sendSolapiAlimtalk({ phone, templateId, variables }) {
  if (process.env.FIRESTORE_EMULATOR_HOST) {
    return process.env.NOTIFICATION_PROVIDER_MODE === 'fail'
      ? { ok: false, statusCode: 503, mocked: true }
      : { ok: true, statusCode: 200, mocked: true };
  }
  const date = new Date().toISOString();
  const salt = crypto.randomBytes(16).toString('hex');
  const signature = crypto
    .createHmac('sha256', SOLAPI_API_SECRET.value())
    .update(`${date}${salt}`)
    .digest('hex');
  const response = await fetch('https://api.solapi.com/messages/v4/send', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      Authorization: `HMAC-SHA256 apiKey=${SOLAPI_API_KEY.value()}, date=${date}, salt=${salt}, signature=${signature}`,
    },
    body: JSON.stringify({
      messages: [{
        to: phone,
        // disableSms=true이므로 차단된 기존 번호는 대체 SMS 발신에 사용되지 않습니다.
        from: SOLAPI_SENDER_PHONE,
        kakaoOptions: {
          pfId: KAKAO_CHANNEL_ID,
          templateId,
          disableSms: true,
          variables,
        },
      }],
    }),
  });
  await response.text();
  if (!response.ok) {
    console.error('SOLAPI Alimtalk request rejected', {
      status: response.status,
      code: 'solapi-alimtalk-provider-rejected',
    });
  } else {
    console.log('SOLAPI Alimtalk request accepted:', response.status);
  }
  return { ok: response.ok, statusCode: response.status };
}

async function _sendSolapiSms(phone, text) {
  const date = new Date().toISOString();
  const salt = crypto.randomBytes(16).toString('hex');
  const signature = crypto
    .createHmac('sha256', SOLAPI_API_SECRET.value())
    .update(`${date}${salt}`)
    .digest('hex');

  const response = await fetch('https://api.solapi.com/messages/v4/send', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      Authorization: `HMAC-SHA256 apiKey=${SOLAPI_API_KEY.value()}, date=${date}, salt=${salt}, signature=${signature}`,
    },
    body: JSON.stringify({
      message: {
        to: phone,
        from: SOLAPI_SENDER_PHONE,
        type: text.length > 90 ? 'LMS' : 'SMS',
        text,
      },
    }),
  });

  await response.text();
  if (!response.ok) {
    // API 자격증명·메시지 본문은 로그에 남기지 않고 상태와 응답 코드만 기록합니다.
    console.error('SOLAPI request rejected', {
      status: response.status,
      code: 'solapi-sms-provider-rejected',
    });
  } else {
    console.log('SOLAPI request accepted:', response.status);
  }
  return { ok: response.ok, statusCode: response.status };
}

function _formatKstTime(date) {
  return new Intl.DateTimeFormat('ko-KR', {
    timeZone: 'Asia/Seoul',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).format(date).replace(/\. /g, '.').replace(/\.$/, '');
}

function _fmt(n) {
  return Math.round(n).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',');
}

// 공개 웹페이지에서 로그인 없이 계정 삭제 요청을 접수합니다.
// 실제 삭제는 가입자 확인 후 운영자가 처리하며, 비밀번호·인증번호는 수집하지 않습니다.
exports.requestAccountDeletion = onRequest(
  {
    region: 'us-central1',
    cors: ['https://nextr.co.kr', 'https://fit-mall.web.app', 'http://localhost:5000'],
  },
  async (req, res) => {
    if (req.method !== 'POST') {
      return res.status(405).json({ ok: false, message: 'POST 요청만 허용됩니다.' });
    }
    const body = req.body || {};
    if (String(body.website || '').trim()) {
      return res.status(400).json({ ok: false, message: '잘못된 요청입니다.' });
    }
    const account = String(body.account || '').trim().slice(0, 200);
    const name = String(body.name || '').trim().slice(0, 100);
    const reason = String(body.reason || '').trim().slice(0, 1000);
    if (!account || !name || !reason) {
      return res.status(400).json({ ok: false, message: '가입 이메일 또는 전화번호, 이름, 요청 내용을 입력해 주세요.' });
    }
    const isEmail = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(account);
    const isPhone = /^\+?[0-9][0-9\s-]{7,19}$/.test(account);
    if (!isEmail && !isPhone) {
      return res.status(400).json({ ok: false, message: '이메일 또는 전화번호 형식을 확인해 주세요.' });
    }
    const accountHash = crypto.createHash('sha256')
      .update(account.toLowerCase().replace(/\s/g, ''))
      .digest('hex');
    if (!(await enforceRateLimit(req, res, `public-account-deletion:${accountHash}`, { limit: 3, windowMs: 60 * 60 * 1000 }))) return;
    if (!(await enforceRateLimit(req, res, 'public-account-deletion-ip', { limit: 20, windowMs: 60 * 60 * 1000 }))) return;
    try {
      await db.collection('account_deletion_requests').add({
        account,
        accountHash,
        name,
        reason,
        status: 'received',
        source: 'public_web',
        createdAt: FieldValue.serverTimestamp(),
      });
      return res.status(200).json({ ok: true, message: '계정 삭제 요청이 접수되었습니다. 본인 확인 후 처리 결과를 안내해 드립니다.' });
    } catch (error) {
      console.error('requestAccountDeletion error', {
        code: _errorCode(error, 'account-deletion-failed'),
      });
      return res.status(500).json({ ok: false, message: '요청을 접수하지 못했습니다. 잠시 후 다시 시도해 주세요.' });
    }
  },
);
// NEXTR group-order payment links. Loaded by functions/index.js.
function nextrTokenHash(token) {
  return crypto.createHash('sha256').update(String(token)).digest('hex');
}
function nextrTokenFrom(req) {
  return String(req.body?.token || req.body?.linkToken || '').trim();
}
function nextrMoney(value) {
  const n = Number(value);
  return Number.isSafeInteger(n) && n > 0 ? n : 0;
}
function isNextrConsultationPaymentProduct(product) {
  const category = String(product?.category || '').trim().toLowerCase();
  const name = String(product?.name || '').trim().toLowerCase();
  return (category.includes('싱글렛') || category.includes('라운드티') ||
    name.includes('싱글렛') || name.includes('라운드티'));
}
function _orderNeedsAutomaticDesignReview(order) {
  if (order?.orderType !== 'group') return false;
  const items = Array.isArray(order?.items) ? order.items : [];
  return items.some((item) => !isNextrConsultationPaymentProduct(item));
}

// 일반 단체주문은 결제 직후 고객이 카카오채널로 자료를 전달하기 전까지
// 결제완료 단계로 표시합니다. 기존 customOptions는 모두 보존합니다.
function _withInitialGroupConsultationStatus(order) {
  if (!order || order.orderType !== 'group' || !_orderNeedsAutomaticDesignReview(order)) {
    return order;
  }
  return {
    ...order,
    customOptions: {
      ...(order.customOptions || {}),
      consultationStatus: order.customOptions?.consultationStatus || 'payment_complete',
    },
  };
}
const NEXTR_PAYMENT_LINK_TTL_MS = 3 * 24 * 60 * 60 * 1000;
function nextrPublicLink(token) {
  return `https://nextr.co.kr/payment/group/${encodeURIComponent(token)}`;
}
async function writeNextrOrderLinkAudit(data) {
  try {
    await db.collection('admin_audit_logs').add({
      ...buildNextrOrderLinkAudit(data),
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    console.error('NEXTR order link audit failed', {
      code: _errorCode(error, 'nextr-link-audit-failed'),
    });
  }
}
async function writeAdminAuditLog(data) {
  try {
    await db.collection('admin_audit_logs').add({
      action: String(data.action || '').slice(0, 80),
      orderId: String(data.orderId || '').slice(0, 120),
      adminUid: String(data.adminUid || '').slice(0, 160),
      adminEmail: String(data.adminEmail || '').slice(0, 254),
      before: data.before || null,
      after: data.after || null,
      reason: String(data.reason || '').slice(0, 300),
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    console.error('admin audit log failed', { code: _errorCode(error, 'admin-audit-failed') });
  }
}
async function nextrFindCustomerByPhone(phone) {
  const normalized = String(phone || '').trim();
  if (!normalized) return null;
  const candidates = new Set([normalized, normalized.replace(/[^0-9+]/g, '')]);
  for (const value of candidates) {
    if (!value) continue;
    for (const field of ['phone', 'phoneNumber']) {
      const snapshot = await db.collection('users').where(field, '==', value).limit(2).get();
      if (snapshot.size === 1) {
        const doc = snapshot.docs[0];
        return { uid: doc.id, data: doc.data() || {} };
      }
    }
  }
  return null;
}
exports.createNextrGroupPaymentLink = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  if (!(await requireAdmin(req, res))) return;
  if (!(await enforceRateLimit(req, res, `nextr-create:${req.adminUid}`, { limit: 30, windowMs: 10 * 60 * 1000 }))) return;
  try {
    const productId = String(req.body?.productId || '').trim().slice(0, 120);
    const existingOrderId = String(req.body?.orderId || '').trim().slice(0, 120);
    const quantity = Math.floor(Number(req.body?.quantity || 0));
    const name = String(req.body?.customerName || '').trim().slice(0, 100);
    const phone = String(req.body?.customerPhone || '').trim().slice(0, 40);
    const address = String(req.body?.deliveryAddress || '').trim().slice(0, 500);
    const memo = String(req.body?.memo || '').trim().slice(0, 500);
    const inquiryId = String(req.body?.inquiryId || '').trim().slice(0, 160);
    const groupOrderNumber = String(req.body?.groupOrderNumber || '').trim().slice(0, 80);
    const requestedFinalAmount = req.body?.finalAmount == null
      ? null
      : Math.floor(Number(req.body.finalAmount));
    let existingOrder = null;
    if (existingOrderId) {
      const existingOrderSnap = await db.collection('orders').doc(existingOrderId).get();
      if (!existingOrderSnap.exists) return res.status(404).json({ error: '연결할 주문을 찾을 수 없습니다.' });
      existingOrder = existingOrderSnap.data() || {};
      if (existingOrder.orderType !== 'group') return res.status(400).json({ error: '단체주문만 상담 결제에 연결할 수 있습니다.' });
    }
    const resolvedProductId = productId || String(existingOrder?.items?.[0]?.productId || '').trim();
    const resolvedQuantity = quantity || Math.floor(Number(existingOrder?.items?.[0]?.quantity || existingOrder?.groupCount || 0));
    const resolvedName = name || String(existingOrder?.userName || existingOrder?.customOptions?.managerName || '').trim();
    const resolvedPhone = phone || String(existingOrder?.userPhone || existingOrder?.customOptions?.phone || '').trim();
    const resolvedAddress = address || String(existingOrder?.userAddress || '').trim();
    if (!resolvedProductId || resolvedQuantity < 1 || resolvedQuantity > 200 || !resolvedName || !resolvedPhone || !resolvedAddress) {
      return res.status(400).json({ error: '상품, 수량, 고객명, 연락처, 배송지를 입력해 주세요.' });
    }
    const productSnap = await db.collection('products').doc(resolvedProductId).get();
    const product = productSnap.data() || {};
    const isGroup = product.isGroup === true || product.isGroupOnly === true || product.category === '단체주문';
    if (!productSnap.exists || product.isActive === false || !isGroup) {
      return res.status(400).json({ error: '단체주문 상품만 결제 링크로 만들 수 있습니다.' });
    }
    if (requestedFinalAmount != null && (!Number.isSafeInteger(requestedFinalAmount) || requestedFinalAmount < 100 || requestedFinalAmount > 50000000)) {
      return res.status(400).json({ error: '최종 결제금액은 100원 이상 5,000만원 이하로 입력해 주세요.' });
    }
    const unitPrice = nextrMoney(product.price);
    if (!unitPrice) return res.status(400).json({ error: '상품 판매가가 올바르지 않습니다.' });
    // 상담 시 입력한 연락처가 기존 회원과 정확히 하나로 매칭되면
    // 결제 링크·주문에 회원 UID를 보존해 결제 후 마이페이지에 표시합니다.
    const customer = await nextrFindCustomerByPhone(resolvedPhone);
    const linkedUserId = customer?.uid || null;
    const linkedUserEmail = String(customer?.data?.email || '').slice(0, 254);
    // 현금 전용 42,000원/39,000원 할인은 카드 결제 링크에 절대 적용하지 않습니다.
    const defaultSubtotal = unitPrice * resolvedQuantity;
    const shippingFee = defaultSubtotal >= SHIPPING_FREE_THRESHOLD ? 0 : DEFAULT_SHIPPING_FEE;
    const amount = requestedFinalAmount ?? (defaultSubtotal + shippingFee);
    const subtotal = requestedFinalAmount == null
      ? defaultSubtotal
      : Math.max(0, amount - shippingFee);
    const token = crypto.randomBytes(32).toString('base64url');
    const linkId = `nextr-${crypto.randomBytes(10).toString('hex')}`;
    // 싱글렛·라운드티는 결제 후 관리자 확인으로 디자인 수정중 전환하고,
    // 그 외 단체주문은 결제 승인 즉시 디자인 수정중으로 전환합니다.
    const consultationPayment = isNextrConsultationPaymentProduct(product);
    const preOrderId = existingOrderId || (consultationPayment && linkedUserId ? createNextrOrderId() : null);
    const now = new Date();
    const expiresAt = new Date(now.getTime() + NEXTR_PAYMENT_LINK_TTL_MS);
    // 같은 상담서에서 결제링크를 재발급할 때 이전의 미결제 활성 링크를
    // 함께 무효화해, 구매자가 서로 다른 금액의 링크를 혼동하지 않도록 합니다.
    if (inquiryId) {
      const previousLinks = await db.collection('nextr_group_payment_links')
        .where('inquiryId', '==', inquiryId)
        .where('status', '==', 'active')
        .limit(20)
        .get();
      if (!previousLinks.empty) {
        const batch = db.batch();
        previousLinks.docs.forEach((previous) => {
          batch.update(previous.ref, {
            status: 'superseded',
            supersededAt: FieldValue.serverTimestamp(),
            supersededBy: linkId,
            updatedAt: FieldValue.serverTimestamp(),
          });
        });
        await batch.commit();
      }
    }
    const link = {
      linkId, tokenHash: nextrTokenHash(token), status: 'active', brand: 'NEXTR',
      productId: resolvedProductId, productName: String(product.name || '').slice(0, 200),
      productImage: Array.isArray(product.images) ? String(product.images[0] || '') : '',
      quantity: resolvedQuantity, unitPrice, subtotal, shippingFee, amount,
      customerName: resolvedName, customerPhone: resolvedPhone, deliveryAddress: resolvedAddress, memo,
      inquiryId, groupOrderNumber,
      linkedUserId, linkedUserEmail,
      createdBy: req.adminUid, createdByEmail: req.adminEmail,
      createdAt: FieldValue.serverTimestamp(), expiresAt,
      paidAt: null, orderId: null, paymentKey: null,
      consultationPayment, preOrderId,
    };
    await db.collection('nextr_group_payment_links').doc(linkId).set(link);
    if (existingOrderId) {
      await db.collection('orders').doc(existingOrderId).set({
        totalAmount: amount,
        subtotal,
        shippingFee,
        paymentStatus: 'pending',
        paymentMethod: '카드 결제',
        paymentLinkId: linkId,
        paymentLinkUrl: nextrPublicLink(token),
        updatedAt: FieldValue.serverTimestamp(),
        customOptions: {
          ...(existingOrder.customOptions || {}),
          consultationStatus: 'completed',
          consultationPaymentPending: true,
        },
      }, { merge: true });
    } else if (preOrderId) {
      await db.collection('orders').doc(preOrderId).set({
        id: preOrderId, brand: 'NEXTR', orderType: 'group', status: 'pending_payment',
        paymentStatus: 'pending', paymentMethod: '카드 결제', paymentLinkId: linkId,
        paymentLinkUrl: nextrPublicLink(token), groupInquiryId: inquiryId || null,
        groupOrderNumber: groupOrderNumber || null, userId: linkedUserId,
        userName: resolvedName, userPhone: resolvedPhone, ordererPhone: resolvedPhone,
        userEmail: linkedUserEmail, userAddress: resolvedAddress, subtotal, shippingFee,
        totalAmount: amount, items: [{ productId: resolvedProductId, productName: link.productName,
        quantity: resolvedQuantity, price: unitPrice, size: '단체', color: '', imageUrl: link.productImage,
          customOptions: { orderType: 'group', paymentLinkId: linkId } }],
        memo: memo || null, createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    res.json({ success: true, linkId, url: nextrPublicLink(token), amount, expiresAt: expiresAt.toISOString(), orderName: `${link.productName} ${resolvedQuantity}장` });
  } catch (error) {
    console.error('createNextrGroupPaymentLink failed:', { code: _errorCode(error, 'nextr-link-create-failed') });
    res.status(400).json({ error: '결제 링크를 생성하지 못했습니다.' });
  }
});

exports.getNextrGroupPaymentLink = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  const token = nextrTokenFrom(req);
  if (!token || token.length < 40) return res.status(400).json({ error: 'Invalid payment link' });
  if (!(await enforceRateLimit(req, res, `nextr-public:${req.ip || 'unknown'}`, { limit: 60, windowMs: 10 * 60 * 1000 }))) return;
  const snap = await db.collection('nextr_group_payment_links').where('tokenHash', '==', nextrTokenHash(token)).limit(1).get();
  if (snap.empty) return res.status(404).json({ error: '결제 링크를 찾을 수 없습니다.' });
  const data = snap.docs[0].data();
  const expiresMs = data.expiresAt?.toDate?.()?.getTime() || 0;
  const intentAgeOk = data.status === 'reserved' && (data.intentCreatedAt?.toDate?.()?.getTime() || 0) + PAYMENT_INTENT_TTL_MS > Date.now();
  const status = (data.status === 'active' && expiresMs > Date.now()) || intentAgeOk ? 'active' : (data.status === 'active' ? 'expired' : data.status);
  res.json({ success: true, linkId: data.linkId, status, brand: 'NEXTR', productName: data.productName, productImage: data.productImage, quantity: data.quantity, unitPrice: data.unitPrice, subtotal: data.subtotal, shippingFee: data.shippingFee, amount: data.amount, expiresAt: data.expiresAt?.toDate?.()?.toISOString() || null });
});

exports.prepareNextrGroupPayment = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  const token = nextrTokenFrom(req);
  if (!token || token.length < 40 || token.length > 512) return res.status(400).json({ error: 'Invalid payment link' });
  if (!(await enforceRateLimit(req, res, `nextr-prepare:${nextrTokenHash(token)}`, { limit: 10, windowMs: 10 * 60 * 1000 }))) return;
  const snap = await db.collection('nextr_group_payment_links').where('tokenHash', '==', nextrTokenHash(token)).limit(1).get();
  if (snap.empty) return res.status(404).json({ error: '결제 링크를 찾을 수 없습니다.' });
  const ref = snap.docs[0].ref; const link = snap.docs[0].data();
  const expiresMs = link.expiresAt?.toDate?.()?.getTime() || 0;
  if (link.status === 'reserved' && link.intentOrderId) {
    const existingIntent = await db.collection('nextr_group_payment_intents').doc(link.intentOrderId).get();
    const existing = existingIntent.data() || {};
    if (existing.status === 'pending' && (existing.expiresAt?.toDate?.()?.getTime() || 0) > Date.now()) {
      return res.json({ success: true, orderId: existing.orderId, amount: existing.amount, orderName: `${link.productName} ${link.quantity}장` });
    }
  }
  if (link.status !== 'active' || expiresMs <= Date.now()) return res.status(409).json({ error: '만료되었거나 사용할 수 없는 결제 링크입니다.' });
  const orderId = link.preOrderId || createNextrOrderId();
  await db.runTransaction(async (tx) => {
    const current = await tx.get(ref); const latest = current.data() || {};
    if (latest.status !== 'active' || (latest.expiresAt?.toDate?.()?.getTime() || 0) <= Date.now()) throw new Error('link-unavailable');
    tx.update(ref, { status: 'reserved', intentOrderId: orderId, intentCreatedAt: FieldValue.serverTimestamp() });
    tx.set(db.collection('nextr_group_payment_intents').doc(orderId), { orderId, linkId: link.linkId, tokenHash: nextrTokenHash(token), amount: link.amount, status: 'pending', expiresAt: new Date(Date.now() + PAYMENT_INTENT_TTL_MS), createdAt: FieldValue.serverTimestamp() });
  });
  res.json({ success: true, orderId, amount: link.amount, orderName: `${link.productName} ${link.quantity}장` });
});

exports.confirmNextrGroupPayment = onRequest({ secrets: [TOSS_SECRET_KEY], cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  const token = nextrTokenFrom(req); const paymentKey = String(req.body?.paymentKey || '').trim(); const orderId = String(req.body?.orderId || '').trim(); const amount = Number(req.body?.amount);
  if (!token || !paymentKey || !orderId || !Number.isSafeInteger(amount)) return res.status(400).json({ error: 'Invalid payment confirmation request' });
  if (token.length < 40 || token.length > 512 || paymentKey.length > 256 || orderId.length > 128) return res.status(400).json({ error: 'Invalid payment confirmation request' });
  if (!(await enforceRateLimit(req, res, `nextr-confirm:${orderId}`, { limit: 5, windowMs: 15 * 60 * 1000 }))) return;
  const intentRef = db.collection('nextr_group_payment_intents').doc(orderId); const intentSnap = await intentRef.get(); const intent = intentSnap.data() || {};
  if (!intentSnap.exists || intent.tokenHash !== nextrTokenHash(token) || intent.amount !== amount) return res.status(400).json({ error: '결제 금액 또는 링크가 일치하지 않습니다.' });
  if (intent.status === 'confirmed') return res.json({ success: true, orderId });
  if (intent.status === 'approving') return res.status(409).json({ error: '결제를 확인하는 중입니다. 잠시 후 주문내역을 확인해 주세요.', recoveryRequired: true });
  if (intent.status !== 'pending' || (intent.expiresAt?.toDate?.()?.getTime() || 0) <= Date.now()) return res.status(409).json({ error: '이미 처리되었거나 만료된 결제입니다.' });
  const linkSnap = await db.collection('nextr_group_payment_links').doc(intent.linkId).get(); const link = linkSnap.data() || {};
  if (!linkSnap.exists || link.status !== 'reserved' || link.intentOrderId !== orderId || link.amount !== amount) return res.status(409).json({ error: '결제 링크 상태가 올바르지 않습니다.' });
  await db.runTransaction(async (tx) => {
    const latest = await tx.get(intentRef);
    if (latest.data()?.status !== 'pending') throw new Error('intent-already-processing');
    tx.update(intentRef, { status: 'approving', approvalStartedAt: FieldValue.serverTimestamp() });
  }).catch((error) => {
    if (error?.message === 'intent-already-processing') throw error;
    throw error;
  });
  const secret = TOSS_SECRET_KEY.value();
  if (!secret) {
    await intentRef.update({ status: 'pending', lastApprovalError: 'payment-service-not-configured', updatedAt: FieldValue.serverTimestamp() });
    return res.status(503).json({ error: 'Payment service is not configured' });
  }
  const tossResponse = await fetch('https://api.tosspayments.com/v1/payments/confirm', { method: 'POST', headers: { Authorization: `Basic ${Buffer.from(`${secret}:`).toString('base64')}`, 'Content-Type': 'application/json', 'Idempotency-Key': `nextr-confirm-${orderId}` }, body: JSON.stringify({ paymentKey, orderId, amount }) });
  const toss = await tossResponse.json();
  if (!tossResponse.ok || toss.orderId !== orderId || Number(toss.totalAmount) !== amount) { await intentRef.update({ status: 'pending', lastApprovalError: String(toss?.code || 'approval-rejected').slice(0, 120) }); return res.status(400).json({ error: 'Payment approval failed' }); }
  try {
    await db.runTransaction(async (tx) => {
    const latest = await tx.get(intentRef); if (latest.data()?.status === 'confirmed') return;
    if (latest.data()?.status !== 'approving') throw new Error('intent-state-changed');
    const orderRef = db.collection('orders').doc(orderId);
    const existingOrderSnap = await tx.get(orderRef);
    const existingOrder = existingOrderSnap.data() || {};
    tx.set(orderRef, { ...existingOrder, id: orderId, brand: 'NEXTR', orderType: 'group', status: link.consultationPayment ? 'confirmed' : 'design_review', paymentStatus: 'paid', paymentMethod: '카드 결제', paymentKey, userId: existingOrder.userId || link.linkedUserId || null, userName: existingOrder.userName || link.customerName, userPhone: existingOrder.userPhone || link.customerPhone, ordererPhone: existingOrder.ordererPhone || link.customerPhone, userEmail: existingOrder.userEmail || link.linkedUserEmail || '', userAddress: existingOrder.userAddress || link.deliveryAddress, subtotal: link.subtotal, shippingFee: link.shippingFee, totalAmount: link.amount, items: existingOrder.items || [{ productId: link.productId, productName: link.productName, quantity: link.quantity, price: link.unitPrice, size: '단체', color: '', imageUrl: link.productImage, customOptions: { orderType: 'group', paymentLinkId: link.linkId, cashDiscountExcluded: true } }], memo: existingOrder.memo || link.memo || null, paymentLinkId: link.linkId, groupOrderNumber: existingOrder.groupOrderNumber || link.groupOrderNumber || null, groupInquiryId: existingOrder.groupInquiryId || link.inquiryId || null, customOptions: { ...(existingOrder.customOptions || {}), ...(link.preOrderId === orderId ? { consultationStatus: 'payment_complete', consultationPaymentPending: false } : {}) }, paidAt: FieldValue.serverTimestamp(), createdAt: existingOrder.createdAt || FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
    tx.update(intentRef, { status: 'confirmed', paymentKey, confirmedAt: FieldValue.serverTimestamp() });
    tx.update(linkSnap.ref, { status: 'paid', orderId, paymentKey, paidAt: FieldValue.serverTimestamp() });
    if (link.inquiryId) {
      const inquiryRef = db.collection('group_order_inquiries').doc(link.inquiryId);
      tx.update(inquiryRef, { status: link.consultationPayment ? 'paid' : 'design_review', paidOrderId: orderId, paidAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
    }
    });
  } catch (error) {
    await intentRef.set({ status: 'recovery_required', paymentKey, tossStatus: toss.status || 'DONE', finalizationError: _errorCode(error, 'group-order-finalization-failed'), updatedAt: FieldValue.serverTimestamp() }, { merge: true }).catch(() => {});
    return res.status(202).json({ success: false, recoveryRequired: true, error: '결제는 승인되었으며 주문을 확인하는 중입니다.' });
  }
  res.json({ success: true, orderId, paymentKey, method: toss.method || '카드 결제', linkedUserId: link.linkedUserId || null });
});

async function _reconcileNextrGroupIntent(intentSnap, secret) {
  const intent = intentSnap.data() || {};
  const paymentKey = String(intent.paymentKey || '').trim();
  if (!paymentKey || intent.status !== 'recovery_required') return;
  const tossResponse = await fetch(`https://api.tosspayments.com/v1/payments/${encodeURIComponent(paymentKey)}`, {
    headers: { Authorization: `Basic ${Buffer.from(`${secret}:`).toString('base64')}` },
  });
  const toss = await tossResponse.json();
  if (!tossResponse.ok || toss.status !== 'DONE' || Number(toss.totalAmount) !== Number(intent.amount)) return;
  const linkRef = db.collection('nextr_group_payment_links').doc(intent.linkId);
  const linkSnap = await linkRef.get();
  const link = linkSnap.data() || {};
  if (!linkSnap.exists || link.status !== 'reserved' || link.intentOrderId !== intent.orderId) return;
  const intentRef = intentSnap.ref;
  await db.runTransaction(async (tx) => {
    const latest = await tx.get(intentRef);
    if (latest.data()?.status === 'confirmed') return;
    if (latest.data()?.status !== 'recovery_required') return;
    const orderRef = db.collection('orders').doc(intent.orderId);
    const existingOrderSnap = await tx.get(orderRef);
    const existingOrder = existingOrderSnap.data() || {};
    tx.set(orderRef, {
      ...existingOrder,
      id: intent.orderId, brand: 'NEXTR', orderType: 'group', status: link.consultationPayment ? 'confirmed' : 'design_review', paymentStatus: 'paid',
      paymentMethod: '카드 결제', paymentKey, userId: existingOrder.userId || link.linkedUserId || null, userName: existingOrder.userName || link.customerName,
      userPhone: existingOrder.userPhone || link.customerPhone, ordererPhone: existingOrder.ordererPhone || link.customerPhone, userEmail: existingOrder.userEmail || link.linkedUserEmail || '',
      userAddress: existingOrder.userAddress || link.deliveryAddress, subtotal: link.subtotal, shippingFee: link.shippingFee,
      totalAmount: link.amount, items: existingOrder.items || [{ productId: link.productId, productName: link.productName,
        quantity: link.quantity, price: link.unitPrice, size: '단체', color: '', imageUrl: link.productImage,
        customOptions: { orderType: 'group', paymentLinkId: link.linkId, cashDiscountExcluded: true } }],
      memo: existingOrder.memo || link.memo || null, paymentLinkId: link.linkId, groupOrderNumber: existingOrder.groupOrderNumber || link.groupOrderNumber || null,
      groupInquiryId: existingOrder.groupInquiryId || link.inquiryId || null,
      customOptions: { ...(existingOrder.customOptions || {}), ...(link.preOrderId === intent.orderId ? { consultationStatus: 'payment_complete', consultationPaymentPending: false } : {}) },
      paidAt: FieldValue.serverTimestamp(), createdAt: existingOrder.createdAt || FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    });
    tx.update(intentRef, { status: 'confirmed', confirmedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
    tx.update(linkRef, { status: 'paid', orderId: intent.orderId, paymentKey, paidAt: FieldValue.serverTimestamp() });
    if (link.inquiryId) {
      tx.set(db.collection('group_order_inquiries').doc(link.inquiryId), {
        status: link.consultationPayment ? 'paid' : 'design_review', paidOrderId: intent.orderId, paidAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
  });
}

exports.reconcileNextrGroupPaymentIntents = onSchedule(
  { schedule: 'every 10 minutes', secrets: [TOSS_SECRET_KEY] },
  async () => {
    const secret = TOSS_SECRET_KEY.value();
    if (!secret) return;
    const snapshot = await db.collection('nextr_group_payment_intents')
      .where('status', '==', 'recovery_required').limit(50).get();
    for (const doc of snapshot.docs) {
      try {
        await _reconcileNextrGroupIntent(doc, secret);
      } catch (error) {
        await _recordRecoveryFailure(doc.ref, 'group-payment-recovery', error);
        console.error('reconcileNextrGroupPaymentIntents failed', {
          orderId: doc.id, code: _errorCode(error, 'group-payment-recovery-failed'),
        });
      }
    }
  },
);

exports.confirmBankTransferOrder = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  if (!(await requireAdmin(req, res))) return;
  const orderId = String(req.body?.orderId || '').trim().slice(0, 120);
  if (!orderId) return res.status(400).json({ error: 'orderId required' });
  try {
    await db.runTransaction(async (tx) => {
      const orderRef = db.collection('orders').doc(orderId);
      const snap = await tx.get(orderRef);
      const order = snap.data() || {};
      if (!snap.exists) throw new Error('order-not-found');
      if (order.paymentStatus === 'paid') return;
      if (order.paymentStatus !== 'awaiting_deposit') throw new Error('order-not-awaiting-deposit');
      const uid = String(order.userId || '').trim();
      if (!uid) throw new Error('order-owner-missing');
      if (!order.stockReserved) {
        await _reserveOrderStock(tx, order);
      }
      const couponIds = Array.isArray(order.couponIds) ? order.couponIds : (order.couponId ? [order.couponId] : []);
      for (const couponId of couponIds) {
        tx.update(db.collection('user_coupons').doc(uid).collection('coupons').doc(couponId), {
          isUsed: true, usedOrderId: orderId, usedAt: FieldValue.serverTimestamp(),
          isReserved: false, reservedOrderId: FieldValue.delete(), reservedAt: FieldValue.delete(),
        });
      }
      tx.update(orderRef, {
        status: _orderNeedsAutomaticDesignReview(order) ? 'design_review' : 'confirmed', paymentStatus: 'paid', paidAt: FieldValue.serverTimestamp(),
        stockReserved: true,
        confirmedBy: req.adminUid, confirmedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
      });
    });
    await writeAdminAuditLog({
      action: 'confirm_bank_transfer',
      orderId,
      adminUid: req.adminUid,
      adminEmail: req.adminEmail,
      before: { paymentStatus: 'awaiting_deposit' },
      after: { paymentStatus: 'paid', status: 'confirmed' },
      reason: '관리자 입금 확인',
    });
    res.json({ success: true, orderId, paymentStatus: 'paid' });
  } catch (error) {
    const message = error?.message;
    const status = message === 'order-not-found' ? 404 : (message === 'order-not-awaiting-deposit' ? 409 : 400);
    res.status(status).json({ error: '입금 확인을 처리하지 못했습니다.' });
  }
});

exports.searchNextrOrderMembers = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  if (!(await requireAdmin(req, res))) return;
  if (!(await enforceRateLimit(req, res, `nextr-member-search:${req.adminUid}`, { limit: 30, windowMs: 10 * 60 * 1000 }))) return;
  const query = String(req.body?.query || '').trim().slice(0, 120);
  if (query.length < 2) return res.status(400).json({ error: '검색어를 2자 이상 입력해 주세요.' });
  try {
    const normalizedPhone = nextrNormalizedPhone(query);
    const candidates = new Map();
    const lookups = [
      ['name', query],
      ['email', query.toLowerCase()],
      ['phone', query],
      ['phone', normalizedPhone],
      ['phoneNumber', query],
      ['phoneNumber', normalizedPhone],
    ];
    for (const [field, value] of lookups) {
      if (!value) continue;
      const snapshot = await db.collection('users').where(field, '==', value).limit(20).get();
      for (const doc of snapshot.docs) candidates.set(doc.id, doc);
    }
    res.json({ success: true, members: [...candidates.values()].slice(0, 20).map((doc) => {
      const data = doc.data() || {};
      return {
        uid: doc.id,
        name: String(data.name || data.nickname || '회원').slice(0, 80),
        email: nextrMaskedEmail(data.email),
        phone: nextrMaskedPhone(data.phone || data.phoneNumber),
      };
    }) });
  } catch (error) {
    console.error('searchNextrOrderMembers failed', { code: _errorCode(error, 'member-search-failed') });
    res.status(400).json({ error: '회원 검색에 실패했습니다.' });
  }
});

exports.linkNextrOrderToMember = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  if (!(await requireAdmin(req, res))) return;
  if (!(await enforceRateLimit(req, res, `nextr-member-link:${req.adminUid}`, { limit: 30, windowMs: 10 * 60 * 1000 }))) return;
  const orderId = String(req.body?.orderId || '').trim().slice(0, 120);
  const targetUid = String(req.body?.userId || '').trim().slice(0, 160);
  if (!orderId || !targetUid) return res.status(400).json({ error: '주문과 회원을 확인해 주세요.' });
  try {
    const userSnap = await db.collection('users').doc(targetUid).get();
    if (!userSnap.exists) return res.status(404).json({ error: '회원을 찾을 수 없습니다.' });
    await db.runTransaction(async (tx) => {
      const orderRef = db.collection('orders').doc(orderId);
      const orderSnap = await tx.get(orderRef);
      const order = orderSnap.data() || {};
      if (!orderSnap.exists) throw new Error('order-not-found');
      if (!isEligibleNextrOrder(order)) throw new Error('order-not-eligible');
      const currentUid = String(order.userId || '').trim();
      if (currentUid && currentUid !== targetUid) throw new Error('order-already-linked');
      const profile = userSnap.data() || {};
      const paymentLinkRef = db.collection('nextr_group_payment_links').doc(String(order.paymentLinkId));
      const paymentLinkSnap = await tx.get(paymentLinkRef);
      if (!paymentLinkSnap.exists || !isMatchingNextrPaymentLink(paymentLinkSnap.data(), orderId)) {
        throw new Error('payment-link-mismatch');
      }
      tx.update(orderRef, {
        userId: targetUid,
        userEmail: String(profile.email || order.userEmail || '').slice(0, 254),
        manualLinkedBy: req.adminUid,
        manualLinkedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(paymentLinkRef, {
        linkedUserId: targetUid,
        linkedUserEmail: String(profile.email || '').slice(0, 254),
        manuallyLinkedBy: req.adminUid,
        manuallyLinkedAt: FieldValue.serverTimestamp(),
      });
    });
    await writeNextrOrderLinkAudit({
      action: 'nextr_order_member_link',
      orderId,
      actorUid: req.adminUid,
      actorEmail: req.adminEmail,
      targetUserId: targetUid,
      source: 'admin_manual',
    });
    res.json({ success: true, orderId, userId: targetUid });
  } catch (error) {
    const status = error?.message === 'order-not-found' ? 404 : (error?.message === 'order-already-linked' ? 409 : 400);
    res.status(status).json({ error: error?.message === 'order-already-linked' ? '이미 다른 회원에게 연결된 주문입니다.' : '연결할 수 있는 결제 완료 단체주문이 아닙니다.' });
  }
});

exports.claimNextrGuestOrder = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  const decoded = await requireSignedIn(req, res);
  if (!decoded) return;
  if (!(await enforceRateLimit(req, res, `nextr-guest-claim:${decoded.uid}`, { limit: 5, windowMs: 15 * 60 * 1000 }))) return;
  const orderId = String(req.body?.orderId || '').trim().slice(0, 120);
  const verifiedPhone = String(decoded.phone_number || '').trim();
  if (!orderId || !nextrNormalizedPhone(verifiedPhone)) return res.status(400).json({ error: '로그인 계정의 인증 전화번호가 필요합니다.' });
  try {
    await db.runTransaction(async (tx) => {
      const orderRef = db.collection('orders').doc(orderId);
      const orderSnap = await tx.get(orderRef);
      const order = orderSnap.data() || {};
      if (!orderSnap.exists) throw new Error('order-not-found');
      const currentUid = String(order.userId || '').trim();
      if (currentUid === decoded.uid) return;
      if (currentUid) throw new Error('order-already-linked');
      if (!isEligibleNextrOrder(order)) throw new Error('order-not-eligible');
      if (!nextrPhonesMatch(order.ordererPhone || order.userPhone, verifiedPhone)) throw new Error('phone-mismatch');
      const userSnap = await tx.get(db.collection('users').doc(decoded.uid));
      const profile = userSnap.data() || {};
      const paymentLinkRef = db.collection('nextr_group_payment_links').doc(String(order.paymentLinkId));
      const paymentLinkSnap = await tx.get(paymentLinkRef);
      if (!paymentLinkSnap.exists || !isMatchingNextrPaymentLink(paymentLinkSnap.data(), orderId)) {
        throw new Error('payment-link-mismatch');
      }
      tx.update(orderRef, {
        userId: decoded.uid,
        userEmail: String(profile.email || decoded.email || order.userEmail || '').slice(0, 254),
        claimedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(paymentLinkRef, { linkedUserId: decoded.uid, linkedUserEmail: String(profile.email || decoded.email || '').slice(0, 254), claimedAt: FieldValue.serverTimestamp() });
    });
    await writeNextrOrderLinkAudit({
      action: 'nextr_order_member_link',
      orderId,
      actorUid: decoded.uid,
      actorEmail: decoded.email,
      targetUserId: decoded.uid,
      source: 'customer_claim',
    });
    res.json({ success: true, orderId, userId: decoded.uid });
  } catch (error) {
    const message = error?.message;
    const status = message === 'order-already-linked' ? 409 : 403;
    res.status(status).json({ error: message === 'order-already-linked' ? '이미 다른 회원에게 연결된 주문입니다.' : '주문을 계정에 연결하지 못했습니다.' });
  }
});

exports.listNextrGroupPaymentLinks = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  if (!(await requireAdmin(req, res))) return;
  const snap = await db.collection('nextr_group_payment_links').orderBy('createdAt', 'desc').limit(100).get();
  res.json({ success: true, links: snap.docs.map((doc) => { const d = doc.data(); return { linkId: d.linkId, status: d.status, productName: d.productName, quantity: d.quantity, amount: d.amount, customerName: d.customerName, customerPhone: d.customerPhone, linkedUserId: d.linkedUserId || null, expiresAt: d.expiresAt?.toDate?.()?.toISOString() || null, orderId: d.orderId || null }; }) });
});

exports.cleanupExpiredNextrGroupPaymentLinks = onSchedule('every 15 minutes', async () => {
  const now = new Date();
  const links = await db.collection('nextr_group_payment_links')
    .where('status', '==', 'active').where('expiresAt', '<=', now).limit(100).get();
  for (const doc of links.docs) {
    await doc.ref.update({ status: 'expired', expiredAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() }).catch(() => {});
  }
  const intents = await db.collection('nextr_group_payment_intents')
    .where('status', '==', 'pending').where('expiresAt', '<=', now).limit(100).get();
  for (const doc of intents.docs) {
    await db.runTransaction(async (tx) => {
      const latest = await tx.get(doc.ref);
      if (latest.data()?.status !== 'pending') return;
      const data = latest.data() || {};
      tx.update(doc.ref, { status: 'expired', expiredAt: FieldValue.serverTimestamp() });
      const linkRef = db.collection('nextr_group_payment_links').doc(String(data.linkId || ''));
      const link = await tx.get(linkRef);
      if (link.exists && link.data()?.status === 'reserved' && link.data()?.intentOrderId === doc.id) {
        tx.update(linkRef, { status: 'active', intentOrderId: FieldValue.delete(), intentCreatedAt: FieldValue.delete(), updatedAt: FieldValue.serverTimestamp() });
      }
    }).catch((error) => console.error('cleanupExpiredNextrGroupPaymentLinks failed', { orderId: doc.id, code: _errorCode(error, 'group-link-expiry-failed') }));
  }
});

exports.cancelNextrGroupPaymentLink = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method Not Allowed' });
  if (!(await requireAdmin(req, res))) return;
  const linkId = String(req.body?.linkId || '').trim(); if (!linkId) return res.status(400).json({ error: 'linkId required' });
  if (!(await enforceRateLimit(req, res, `nextr-cancel:${req.adminUid}`, { limit: 30, windowMs: 10 * 60 * 1000 }))) return;
  const ref = db.collection('nextr_group_payment_links').doc(linkId); const snap = await ref.get(); if (!snap.exists) return res.status(404).json({ error: 'link not found' });
  const data = snap.data(); if (['paid', 'cancelled'].includes(data.status)) return res.status(409).json({ error: '이미 처리된 링크입니다.' });
  await ref.update({ status: 'cancelled', cancelledBy: req.adminUid, cancelledAt: FieldValue.serverTimestamp() });
  await writeAdminAuditLog({ action: 'cancel_group_payment_link', orderId: data.orderId || '', adminUid: req.adminUid, adminEmail: req.adminEmail, before: { status: data.status }, after: { status: 'cancelled' }, reason: '관리자 결제링크 취소' });
  res.json({ success: true });
});


// ══════════════════════════════════════════════════════
// 결제 전 단체주문 상담서 접수
// 주문서 화면에서 미리 표시한 주문번호를 서버 transaction에서 확정합니다.
// ══════════════════════════════════════════════════════
exports.submitGroupOrderInquiry = onRequest({ cors: PAYMENT_CORS }, async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });
  const auth = await requireSignedIn(req, res);
  if (!auth) return;
  try {
    await enforceRateLimit(req, res, `group-inquiry:${auth.uid}`, {
      limit: 10,
      windowMs: 10 * 60 * 1000,
    });
    if (res.headersSent) return;

    const body = req.body && typeof req.body === 'object' ? req.body : {};
    const text = (value, max) => typeof value === 'string' && value.trim().length <= max;
    const quantity = Number(body.quantity);
    const members = Array.isArray(body.members) ? body.members : [];
    if (!Number.isInteger(quantity) || quantity < 5 || quantity > 500) {
      return res.status(400).json({ error: '주문 수량은 5장 이상 500장 이하로 입력해 주세요.' });
    }
    if (members.length !== quantity || members.length > 500) {
      return res.status(400).json({ error: '주문자 수량과 주문 수량이 일치하지 않습니다.' });
    }
    if (!text(body.teamName, 100) || !text(body.managerName, 50) || !text(body.phone, 30)) {
      return res.status(400).json({ error: '팀명·담당자명·연락처를 확인해 주세요.' });
    }
    if (!body.product || !text(body.product.id, 120) || !text(body.product.name, 200)) {
      return res.status(400).json({ error: '상품 정보가 올바르지 않습니다.' });
    }
    if (!members.every((member) => member && typeof member === 'object' &&
      Object.keys(member).every((key) => [
        'name', 'size', 'topSize', 'bottomSize', 'gender', 'color', 'quantity', 'memo',
      ].includes(key)) &&
      Object.entries(member).every(([key, value]) => key === 'quantity'
        ? Number.isInteger(Number(value)) && Number(value) > 0 && Number(value) <= 20
        : text(String(value ?? ''), 100)) &&
      (text(String(member.size || ''), 50)
        || text(String(member.topSize || ''), 50)
        || text(String(member.bottomSize || ''), 50)))) {
      return res.status(400).json({ error: '주문자별 사이즈를 확인해 주세요.' });
    }

    const productId = String(body.product.id).trim();
    const productSnap = await db.collection('products').doc(productId).get();
    if (!productSnap.exists) return res.status(400).json({ error: '상품 정보를 확인할 수 없습니다.' });
    const product = productSnap.data() || {};
    const safeMembers = members.map((member) => {
      const safe = {};
      for (const key of ['name', 'size', 'topSize', 'bottomSize', 'gender', 'color', 'quantity', 'memo']) {
        if (member[key] != null) safe[key] = key === 'quantity' ? Number(member[key]) : String(member[key]).trim();
      }
      return safe;
    });
    const safeInquiry = {
      teamName: body.teamName.trim(),
      managerName: body.managerName.trim(),
      phone: body.phone.trim(),
      quantity,
      members: safeMembers,
      product: {
        id: productId,
        name: String(product.name || '').slice(0, 200),
        category: String(product.category || '').slice(0, 100),
      },
    };

    const now = new Date();
    const dateKey = now.toISOString().slice(0, 10).replace(/-/g, '');
    const counterRef = db.collection('_counters').doc(`group_inquiry_${dateKey}`);
    const inquiryRef = db.collection('group_order_inquiries').doc();
    const requestedOrderNumber = typeof body.orderNumber === 'string'
      && /^GO-\d{8}-[A-Z0-9]{6}$/.test(body.orderNumber.trim())
      ? body.orderNumber.trim()
      : '';
    let orderNumber = '';
    await db.runTransaction(async (tx) => {
      if (requestedOrderNumber) {
        const duplicateSnap = await tx.get(
          db.collection('group_order_inquiries')
            .where('orderNumber', '==', requestedOrderNumber)
            .limit(1),
        );
        if (duplicateSnap.empty) orderNumber = requestedOrderNumber;
      }
      if (!orderNumber) {
        const counterSnap = await tx.get(counterRef);
        const next = Number(counterSnap.data()?.value || 0) + 1;
        tx.set(counterRef, { value: next, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
        orderNumber = `GO-${dateKey}-${String(next).padStart(4, '0')}`;
      }
      tx.set(inquiryRef, {
        ...safeInquiry,
        userId: auth.uid,
        orderNumber,
        status: 'submitted',
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        pricing: { subtotal: null, shippingFee: null, finalAmount: null, paymentLinkToken: null },
      });
    });
    return res.status(201).json({ orderNumber, inquiryId: inquiryRef.id, status: 'submitted' });
  } catch (error) {
    console.error('submitGroupOrderInquiry failed:', { code: _errorCode(error, 'group-inquiry-submit-failed') });
    return res.status(500).json({ error: '단체주문서 제출 중 오류가 발생했습니다.' });
  }
});

// 단체주문 문의 상태가 관리자 화면에서 변경되면 고객에게 자동 안내합니다.
exports.onGroupOrderInquiryStatusChanged = onDocumentUpdated(
  { document: 'group_order_inquiries/{inquiryId}', secrets: [SOLAPI_API_KEY, SOLAPI_API_SECRET] },
  async (event) => {
    const before = event.data?.before?.data();
    const after = event.data?.after?.data();
    if (!before || !after || before.status === after.status) return;
    const status = String(after.status || '').trim().toLowerCase();
    const isConsulting = ['consulting', '상담중', '상담 진행중'].includes(status);
    const isPaymentGuide = ['consultation_completed', 'consulting_completed', '상담완료', '결제대기'].includes(status);
    if (!isConsulting && !isPaymentGuide) return;
    const templateId = (isPaymentGuide
      ? KAKAO_GROUP_PAYMENT_GUIDE_TEMPLATE_ID
      : KAKAO_GROUP_CONSULTING_TEMPLATE_ID).value().trim();
    const phone = String(after.phone || after.customerPhone || after.managerPhone || '').replace(/[^0-9+]/g, '');
    if (!templateId || !/^\+?[0-9]{8,15}$/.test(phone)) return;
    const pricing = after.pricing && typeof after.pricing === 'object' ? after.pricing : {};
    const quantity = Number(after.quantity || after.totalCount || 0);
    const variables = {
      '#{고객명}': String(after.managerName || after.customerName || '고객').slice(0, 80),
      '#{주문번호}': String(after.orderNumber || event.params.inquiryId).slice(0, 80),
      '#{상품명}': String(after.product?.name || after.productName || '단체주문 상품').slice(0, 160),
      '#{주문수량}': String(quantity),
      '#{결제금액}': Number(pricing.finalAmount || after.finalAmount || 0).toLocaleString('ko-KR'),
      '#{결제링크}': String(pricing.paymentLinkUrl || after.paymentLinkUrl || NEXTR_PUBLIC_MYPAGE_URL).slice(0, 500),
      '#{주문내역URL}': NEXTR_PUBLIC_MYPAGE_URL,
      '#{카카오채널URL}': NEXTR_KAKAO_CHAT_URL,
    };
    try {
      await _sendSolapiAlimtalk({ phone, templateId, variables });
    } catch (error) {
      console.error('group inquiry status alimtalk failed', {
        inquiryId: event.params.inquiryId,
        code: _errorCode(error, 'group-inquiry-alimtalk-failed'),
      });
    }
  },
);
