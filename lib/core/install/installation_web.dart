import 'dart:js_interop';

@JS('bikInstallPwa')
external JSPromise<JSBoolean> _installerPwa();

@JS('bikDownloadAndroidApk')
external void _telechargerApkAndroid();

Future<bool> installerPwa() async => (await _installerPwa().toDart).toDart;

void telechargerApkAndroid() => _telechargerApkAndroid();
