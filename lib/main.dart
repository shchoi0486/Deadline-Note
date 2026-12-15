import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;

import 'src/app.dart';
import 'src/services/job_link_parser.dart';
import 'src/services/notifications_service.dart';
import 'src/services/share_service.dart';
import 'src/services/storage_service.dart';
import 'src/state/app_state.dart';
import 'src/state/app_state_scope.dart';
import 'src/utils/ad_manager.dart';
import 'src/utils/ad_helper.dart';

/// EEA/영국 사용자 동의(UMP)를 확인한 뒤 광고 SDK를 초기화한다.
/// 동의 확인이 실패하거나 오래 걸려도 앱 시작을 막지 않는다.
Future<void> _initAds() async {
  final consentDone = Completer<void>();
  void finishConsent() {
    if (!consentDone.isCompleted) consentDone.complete();
  }

  try {
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () async {
        if (consentDone.isCompleted) return;
        try {
          await ConsentForm.loadAndShowConsentFormIfRequired((_) {});
        } catch (_) {
          // Check the SDK consent state below even if the form fails.
        } finally {
          finishConsent();
        }
      },
      (_) => finishConsent(),
    );
    await consentDone.future.timeout(const Duration(seconds: 5), onTimeout: finishConsent);
    if (!await ConsentInformation.instance.canRequestAds().timeout(
      const Duration(seconds: 2),
      onTimeout: () => false,
    )) return;
    await MobileAds.instance.initialize().timeout(const Duration(seconds: 3));
    await MobileAds.instance.updateRequestConfiguration(
      RequestConfiguration(testDeviceIds: ["F826AD408ACD78280C4BF64A87A7D31E"]),
    ).timeout(const Duration(seconds: 2));
    AdHelper.canRequestAds = true;
    AdManager.loadInterstitialAd();
  } catch (_) {
    // App features remain available even if the ads SDK cannot initialize.
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initAds();

  final notifications = await NotificationsService.create();
  final appState = AppState(
    storage: StorageService(),
    notifications: notifications,
    shareService: ShareService(),
    parser: JobLinkParser(),
  );

  runApp(AppStateScope(notifier: appState, child: const DeadlineNoteApp()));
}
