import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Google Play 인앱 리뷰(별점 카드).
///
/// 부르는 곳은 "사용자가 실제로 무언가 해낸 직후" 한 곳뿐이다. 화면을 열 때나 앱을 켤 때는 부르지 않는다.
///
/// Play 정책상 지켜야 하는 것:
///  - 리뷰 대가(포인트·쿠폰·광고 제거 등)를 주면 안 된다. 여기엔 그런 분기가 없다.
///  - 카드 앞뒤로 "앱이 마음에 드세요?" 같은 질문을 하면 안 된다. 여기서도 하지 않는다.
///  - 카드가 실제로 떴는지는 앱이 알 수 없다. 그래서 "별점을 남겼는지"로 분기하거나 보상하지 않는다.
///  - Play가 노출 빈도를 자체 쿼터로 제한하므로 자주 부르면 조용히 아무것도 뜨지 않는다.
///    아래 게이트로 스스로 빈도를 제한한다(첫 사용 후 7일, 성공 5회 이상, 버전당 1회, 30일 간격).
class InAppReviewService {
  InAppReviewService._();

  /// 이 값이 바뀌면 같은 사용자에게 다시 한 번 물어볼 수 있다.
  static const String appVersion = '1.0.4';
  static const String _keyFirstSeen = 'inapp_review.first_seen';
  static const String _keyEvents = 'inapp_review.events';
  static const String _keyLastAskedAt = 'inapp_review.last_asked_at';
  static const String _keyAskedVersion = 'inapp_review.asked_version';

  static const int _minEvents = 5;
  static const int _minDaysSinceFirst = 7;
  static const int _cooldownDays = 30;

  static bool _running = false;

  /// 사용자가 앱으로 무언가 해낸 직후에 부른다. 실패해도 조용히 넘어간다.
  static Future<void> noteSuccessEvent(String moment) async {
    if (kIsWeb || !Platform.isAndroid || _running) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final firstSeenMs = prefs.getInt(_keyFirstSeen) ?? 0;
      if (firstSeenMs == 0) await prefs.setInt(_keyFirstSeen, now.millisecondsSinceEpoch);
      final events = (prefs.getInt(_keyEvents) ?? 0) + 1;
      await prefs.setInt(_keyEvents, events);

      final askedVersion = prefs.getString(_keyAskedVersion) ?? '';
      final lastAskedMs = prefs.getInt(_keyLastAskedAt) ?? 0;
      final firstSeen = DateTime.fromMillisecondsSinceEpoch(
        firstSeenMs == 0 ? now.millisecondsSinceEpoch : firstSeenMs,
      );

      final due = askedVersion != appVersion &&
          events >= _minEvents &&
          now.difference(firstSeen).inDays >= _minDaysSinceFirst &&
          (lastAskedMs == 0 ||
              now.difference(DateTime.fromMillisecondsSinceEpoch(lastAskedMs)).inDays >= _cooldownDays);
      if (!due) return;

      // 카드가 뜨지 않아도 다시 묻지 않도록 먼저 기록한다.
      await prefs.setString(_keyAskedVersion, appVersion);
      await prefs.setInt(_keyLastAskedAt, now.millisecondsSinceEpoch);

      _running = true;
      try {
        final review = InAppReview.instance;
        if (await review.isAvailable()) {
          // 방금 한 동작(저장)이 끝난 뒤에 카드가 뜨도록 잠깐 미룬다.
          await Future<void>.delayed(const Duration(milliseconds: 900));
          await review.requestReview();
        }
      } finally {
        _running = false;
      }
      debugPrint('in-app review requested ($moment)');
    } catch (_) {
      // 리뷰 카드는 부가 기능이다. 실패해도 앱 동작에 영향을 주지 않는다.
    }
  }
}
