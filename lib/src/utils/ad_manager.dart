import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/ad_helper.dart';
import '../widgets/native_ad_dialog.dart';

import '../state/app_state_scope.dart';

/// 광고 노출 빈도 관리.
///
/// 가족 앱 공통 원칙: "처음이니깐 너무 많이 띄워서 사용에 지장없을정도만."
/// - 네이티브 다이얼로그: 저장 3회마다 1회 + 10분 쿨다운
/// - 전면 광고: 저장 6회마다 1회 + 1시간 쿨다운
/// - 광고 제거(adsRemoved) 사용자에게는 어떤 광고도 띄우지 않는다.
class AdManager {
  static InterstitialAd? _interstitialAd;
  static bool _isInterstitialAdLoading = false;

  static const int _dialogEveryNSaves = 3;
  static const Duration _dialogCooldown = Duration(minutes: 10);
  static const int _interstitialEveryNSaves = 6;
  static const Duration _interstitialCooldown = Duration(hours: 1);

  static const String _keySaves = 'ads.save_count';
  static const String _keyLastDialog = 'ads.last_dialog_shown_at';
  static const String _keyLastInterstitial = 'ads.last_interstitial_shown_at';

  static void loadInterstitialAd() {
    if (!AdHelper.canRequestAds || _isInterstitialAdLoading || _interstitialAd != null) return;
    _isInterstitialAdLoading = true;

    InterstitialAd.load(
      adUnitId: AdHelper.interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitialAd = ad;
          _isInterstitialAdLoading = false;
          debugPrint('InterstitialAd loaded');

          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) {
              ad.dispose();
              _interstitialAd = null;
              loadInterstitialAd(); // Load next one
            },
            onAdFailedToShowFullScreenContent: (ad, error) {
              ad.dispose();
              _interstitialAd = null;
              loadInterstitialAd();
            },
          );
        },
        onAdFailedToLoad: (error) {
          _isInterstitialAdLoading = false;
          _interstitialAd = null;
          debugPrint('InterstitialAd failed to load: $error');
        },
      ),
    );
  }

  /// 준비된 전면 광고가 있으면 보여주고 true를 반환한다.
  /// 준비가 안 됐으면 다음을 위해 로드만 하고 false(사용자 흐름을 막지 않음).
  static Future<bool> _tryShowInterstitial() async {
    final ad = _interstitialAd;
    if (ad == null) {
      loadInterstitialAd();
      return false;
    }
    _interstitialAd = null;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        loadInterstitialAd();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        loadInterstitialAd();
      },
    );
    await ad.show();
    return true;
  }

  /// 마감(또는 다음 단계) 저장 성공 후에 호출한다.
  /// 빈도 제한 안에서 전면 광고 또는 네이티브 다이얼로그를 보여준다.
  static Future<void> noteDeadlineSaved(BuildContext context) async {
    final appState = AppStateScope.of(context);
    if (!AdHelper.canRequestAds || appState.settings.adsRemoved) return;

    final prefs = await SharedPreferences.getInstance();
    final saves = (prefs.getInt(_keySaves) ?? 0) + 1;
    await prefs.setInt(_keySaves, saves);
    final now = DateTime.now().millisecondsSinceEpoch;

    // 전면 광고: 더 큰 간격으로 먼저 시도한다.
    final lastInterstitial = prefs.getInt(_keyLastInterstitial) ?? 0;
    if (saves % _interstitialEveryNSaves == 0 &&
        now - lastInterstitial >= _interstitialCooldown.inMilliseconds) {
      final shown = await _tryShowInterstitial();
      if (shown) {
        await prefs.setInt(
            _keyLastInterstitial, DateTime.now().millisecondsSinceEpoch);
        return;
      }
    }

    // 네이티브 다이얼로그: 3회 저장마다 + 10분 쿨다운.
    final lastDialog = prefs.getInt(_keyLastDialog) ?? 0;
    if (saves % _dialogEveryNSaves != 0) return;
    if (now - lastDialog < _dialogCooldown.inMilliseconds) return;
    await prefs.setInt(_keyLastDialog, now);
    if (context.mounted) {
      await NativeAdDialog.show(context);
    }
  }
}
