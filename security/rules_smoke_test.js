const path = require('path');
const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, Timestamp } = require('firebase/firestore');

(async () => {
  const root = path.resolve(__dirname, '..');
  const testEnv = await initializeTestEnvironment({
    projectId: process.env.FIREBASE_PROJECT_ID || 'fit-mall-rules-test',
    firestore: { rules: require('fs').readFileSync(path.join(root, 'firestore.rules'), 'utf8') },
  });

  try {
    const guest = testEnv.unauthenticatedContext();
    const user = testEnv.authenticatedContext('user-a', { email: 'user-a@example.com' });
    const otherUser = testEnv.authenticatedContext('user-b', { email: 'user-b@example.com' });
    const admin = testEnv.authenticatedContext('admin-a', {
      email: 'admin@example.com',
      admin: true,
    });

    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'orders', 'order-a'), { userId: 'user-a', status: 'pending' });
      await setDoc(doc(context.firestore(), 'app_settings', 'admin_notification_policy'), {
        smsEnabled: true,
        adminPhone: '+821012345678',
        updatedBy: 'admin-a',
        updatedAt: Timestamp.now(),
      });
    });
    await assertSucceeds(getDoc(doc(guest.firestore(), 'products', 'product-a')));
    await assertFails(getDoc(doc(guest.firestore(), 'app_settings', 'admin_notification_policy')));
    await assertFails(getDoc(doc(user.firestore(), 'app_settings', 'admin_notification_policy')));
    await assertSucceeds(getDoc(doc(admin.firestore(), 'app_settings', 'admin_notification_policy')));
    await assertFails(setDoc(doc(user.firestore(), 'app_settings', 'admin_notification_policy'), {
      smsEnabled: false,
      adminPhone: '+821099999999',
      updatedBy: 'user-a',
      updatedAt: Timestamp.now(),
    }));
    await assertSucceeds(setDoc(doc(admin.firestore(), 'app_settings', 'admin_notification_policy'), {
      smsEnabled: false,
      adminPhone: '+821099999999',
      updatedBy: 'admin-a',
      updatedAt: Timestamp.now(),
    }));
    await assertFails(setDoc(doc(admin.firestore(), 'app_settings', 'admin_notification_policy'), {
      smsEnabled: true,
      adminPhone: 'not-a-phone',
      updatedBy: 'admin-a',
      updatedAt: Timestamp.now(),
    }));
    await assertFails(setDoc(doc(admin.firestore(), 'app_settings', 'admin_notification_policy'), {
      smsEnabled: true,
      adminPhone: '+821012345678',
      updatedBy: 'admin-a',
      updatedAt: Timestamp.now(),
      secretField: 'must-be-rejected',
    }));
    await assertFails(getDoc(doc(guest.firestore(), 'admin_notifications', 'notice-a')));
    await assertFails(setDoc(doc(user.firestore(), 'products', 'product-a'), { name: 'blocked' }));
    await assertSucceeds(setDoc(doc(user.firestore(), 'restock_alerts', 'alert-a'), {
      userId: 'user-a',
      productId: 'product-a',
    }));
    await assertSucceeds(getDoc(doc(user.firestore(), 'orders', 'order-a')));
    await assertFails(getDoc(doc(otherUser.firestore(), 'orders', 'order-a')));
    await assertFails(setDoc(doc(user.firestore(), 'orders', 'order-a'), {
      userId: 'user-a',
      status: 'cancelled',
    }, { merge: true }));
    await assertFails(setDoc(doc(user.firestore(), 'orders', 'order-a'), {
      userId: 'user-a',
      stockReservedAt: new Date(),
    }, { merge: true }));
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'orders', 'order-a'), {
        userId: 'user-a', status: 'confirmed',
      });
      await setDoc(doc(context.firestore(), 'exchange_requests', 'exchange-a'), {
        userId: 'user-a', type: 'exchange', status: 'pending_payment',
        shippingPaymentStatus: 'unpaid', refundStatus: 'not_required',
      });
    });
    await assertFails(setDoc(doc(user.firestore(), 'orders', 'order-a'), {
      userId: 'user-a', status: 'pending',
    }, { merge: true }));
    await assertFails(setDoc(doc(admin.firestore(), 'exchange_requests', 'exchange-a'), {
      status: 'completed',
    }, { merge: true }));
    await assertSucceeds(setDoc(doc(admin.firestore(), 'exchange_requests', 'exchange-a'), {
      status: 'payment_paid', shippingPaymentStatus: 'paid',
    }, { merge: true }));

    const customerMessage = {
      senderId: 'user-a',
      senderName: '고객',
      message: '배송 문의',
      text: '배송 문의',
      originalText: '배송 문의',
      isAdmin: false,
      isSystem: false,
      createdAt: Timestamp.now(),
      isRead: false,
    };
    await assertSucceeds(setDoc(
      doc(user.firestore(), 'chats', 'user-a', 'messages', 'customer-a'),
      customerMessage,
    ));
    await assertFails(setDoc(
      doc(user.firestore(), 'chats', 'user-a', 'messages', 'forged-admin'),
      { ...customerMessage, senderId: 'admin', isAdmin: true },
    ));
    await assertSucceeds(setDoc(
      doc(admin.firestore(), 'chats', 'user-a', 'messages', 'admin-a'),
      { ...customerMessage, senderId: 'admin', senderName: 'NEXTR 고객센터', isAdmin: true },
    ));
    await assertSucceeds(setDoc(
      doc(user.firestore(), 'chats', 'user-a', 'messages', 'system-a'),
      {
        ...customerMessage,
        senderId: 'system',
        senderName: 'NEXTR 고객센터',
        isSystem: true,
        isRead: true,
      },
    ));
    await assertFails(setDoc(
      doc(otherUser.firestore(), 'chats', 'user-a', 'messages', 'other-user'),
      customerMessage,
    ));

    const reviewData = {
      id: 'review-a',
      userId: 'user-a',
      userName: '고객',
      productId: 'product-a',
      rating: 5,
      content: '좋아요',
      images: [],
      createdAt: Timestamp.now(),
      isBest: false,
      adminReply: '',
    };
    await assertSucceeds(setDoc(doc(user.firestore(), 'reviews', 'review-a'), reviewData));
    await assertSucceeds(setDoc(
      doc(user.firestore(), 'reviews', 'review-a'),
      { ...reviewData, rating: 4, updatedAt: Timestamp.now() },
      { merge: true },
    ));
    await assertFails(setDoc(
      doc(user.firestore(), 'reviews', 'review-forged'),
      { ...reviewData, id: 'review-forged', isBest: true },
    ));

    console.log('Rules smoke test passed');
  } finally {
    await testEnv.cleanup();
  }
})().catch((error) => {
  console.error('Rules smoke test failed:', error.stack || error.code || error.message);
  process.exitCode = 1;
});
