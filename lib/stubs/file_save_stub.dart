import 'dart:typed_data';

/// Hors version web : pas de téléchargement direct de fichier.
Future<bool> saveBytes(Uint8List bytes, String filename, String mime) async => false;
