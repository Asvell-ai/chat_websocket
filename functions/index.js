const admin = require("firebase-admin");
const functions = require("firebase-functions/v1");

admin.initializeApp();

exports.sendChatMessageNotification = functions.database
  .ref("/rooms/main/messages/{messageId}")
  .onCreate(async (snapshot) => {
    const message = snapshot.val();
    if (!message || !message.senderId) {
      return null;
    }

    const usersSnapshot = await admin.database().ref("/users").get();
    if (!usersSnapshot.exists()) {
      return null;
    }

    const users = usersSnapshot.val() || {};
    const messages = [];
    const messageTargets = [];

    for (const [userId, user] of Object.entries(users)) {
      const token = user && typeof user.fcmToken === "string"
        ? user.fcmToken.trim()
        : "";

      if (!user || userId === message.senderId || !token) {
        continue;
      }

      const notificationRef = admin
        .database()
        .ref(`/notification_data/${userId}`);
      let nextUnreadCount = 1;
      await notificationRef.transaction((currentValue) => {
        const currentData =
          currentValue && typeof currentValue === "object" ? currentValue : {};
        const currentUnreadCount = Number(currentData.unreadCount || 0);
        const updatedUnreadCount = currentUnreadCount + 1;

        nextUnreadCount = updatedUnreadCount;

        return {
          ...currentData,
          unreadCount: updatedUnreadCount,
          fcmToken: token,
          updatedAt: admin.database.ServerValue.TIMESTAMP,
        };
      });

      const title = String(message.senderName || "Yangi xabar");
      const messageType = String(message.type || "text");
      const audioDurationMillis = String(message.audioDurationMillis || "0");
      const isVoiceMessage = messageType === "voice";
      const body = isVoiceMessage ? "Ovozli xabar" : String(message.text || "");

      messages.push({
        token,
        notification: {
          title,
          body,
        },
        data: {
          messageId: snapshot.key || "",
          senderId: String(message.senderId || ""),
          senderName: String(message.senderName || ""),
          roomId: "main",
          type: messageType,
          audioDurationMillis,
          title,
          body,
          badgeCount: String(nextUnreadCount),
          quantity: String(nextUnreadCount),
        },
        android: {
          priority: "high",
          notification: {
            channelId: "chat_messages",
            color: "#ff0000",
            notificationCount: nextUnreadCount,
            sound: "default",
            defaultSound: true,
            defaultVibrateTimings: true,
            notificationPriority: "PRIORITY_MAX",
            visibility: "PUBLIC",
            tag: snapshot.key || String(Date.now()),
          },
        },
        apns: {
          headers: {
            "apns-priority": "10",
            "apns-push-type": "alert",
          },
          payload: {
            aps: {
              alert: {
                title,
                body,
              },
              badge: nextUnreadCount,
              contentAvailable: true,
              sound: "default",
            },
          },
        },
      });
      messageTargets.push(userId);
    }

    if (messages.length === 0) {
      return null;
    }

    const response = await admin.messaging().sendEach(messages);
    if (response.failureCount === 0) {
      return null;
    }

    const staleTokenUpdates = {};
    response.responses.forEach((result, index) => {
      if (result.success) {
        return;
      }

      const errorCode = result.error && result.error.code;
      if (
        errorCode !== "messaging/registration-token-not-registered" &&
        errorCode !== "messaging/invalid-registration-token"
      ) {
        console.error("FCM send failed", {
          userId: messageTargets[index],
          code: errorCode,
          message: result.error && result.error.message,
        });
        return;
      }

      const targetUserId = messageTargets[index];
      if (!targetUserId) {
        return;
      }

      staleTokenUpdates[`/users/${targetUserId}/fcmToken`] = null;
      staleTokenUpdates[`/notification_data/${targetUserId}/fcmToken`] = null;
    });

    if (Object.keys(staleTokenUpdates).length > 0) {
      await admin.database().ref().update(staleTokenUpdates);
    }

    return null;
  });
