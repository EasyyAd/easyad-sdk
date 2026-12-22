/// Publicités EasyAd dans les applications Flutter (Android et iOS).
///
/// ```dart
/// EasyAd.init(publicKey: 'pk_live_…');
/// const EasyAdView(zone: 'feed');
/// ```
library;

export 'src/ad.dart';
export 'src/client.dart';
export 'src/ad_view.dart' show EasyAdView, EasyAdVariant, EasyAdStyle, EasyAdSlot, easyAdPlatform;
export 'src/full_screen.dart' show EasyAdFullScreen, EasyAdFullScreenResult, EasyAdNotShown, EasyAdAppOpen;
export 'src/video.dart' show EasyAdVideoPlayer, EasyAdVideoRequest;
export 'src/visibility.dart' show visibleFraction, ViewTracker;
