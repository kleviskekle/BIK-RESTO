// Accès au site en ligne pour détecter une nouvelle version (web uniquement).
export 'version_web_stub.dart' if (dart.library.html) 'version_web_impl.dart';
