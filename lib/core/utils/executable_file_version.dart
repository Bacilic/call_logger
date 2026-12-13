import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Η έκδοση «X.Y.Z» που είναι γραμμένη **μέσα** στο εκτελέσιμο [path] — όπως
/// τη δείχνουν οι Ιδιότητες του αρχείου στα Windows — ή `null` όταν δεν
/// διαβάζεται.
///
/// Χρειάζεται επειδή το μητρώο αντιγράφων θυμάται τι έτρεξε **τελευταία φορά**
/// σε μια θέση· το αρχείο εκεί μπορεί να έχει αντικατασταθεί από τότε
/// (ενημέρωση, νέο κτίσιμο). Το αρχείο απαντά για το **τώρα**.
String? executableFileVersion(String path) {
  if (!Platform.isWindows) return null;
  final pathPtr = path.toPcwstr(allocator: calloc);
  final subBlock = r'\'.toPcwstr(allocator: calloc);
  final valuePtr = calloc<Pointer>();
  final valueLen = calloc<Uint32>();
  Pointer<Uint8>? data;
  try {
    final size = GetFileVersionInfoSize(pathPtr, null).value;
    if (size <= 0) return null;
    data = calloc<Uint8>(size);
    if (!GetFileVersionInfo(pathPtr, size, data).value) return null;
    if (!VerQueryValue(data, subBlock, valuePtr, valueLen)) return null;
    if (valueLen.value < sizeOf<VS_FIXEDFILEINFO>()) return null;
    final info = valuePtr.value.cast<VS_FIXEDFILEINFO>().ref;
    if (info.dwSignature != 0xFEEF04BD) return null;
    final major = info.dwProductVersionMS >> 16;
    final minor = info.dwProductVersionMS & 0xFFFF;
    final patch = info.dwProductVersionLS >> 16;
    return '$major.$minor.$patch';
  } catch (_) {
    return null;
  } finally {
    calloc.free(pathPtr);
    calloc.free(subBlock);
    calloc.free(valuePtr);
    calloc.free(valueLen);
    if (data != null) calloc.free(data);
  }
}
