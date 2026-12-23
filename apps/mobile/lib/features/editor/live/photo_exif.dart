import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 사진 파일 속 사진 정보(EXIF·XMP)를 찾고, 위치만 지우고, 저장본에 다시 넣는다.
///
/// - JPEG: APP1 `Exif\0\0` 조각 안의 TIFF.
/// - HEIC/HEIF(아이폰 기본): `meta` 상자의 `Exif` 항목(ISO/IEC 23008-12 · 14496-12 iinf/iloc).
///
/// 위치 지우기는 **파일 크기를 바꾸지 않고 그 자리의 글자만 0·공백으로 덮는다** — 그림을 다시 굽지 않고
/// (원본 화질 그대로), HEIC 의 상자 위치표(iloc)도 그대로 맞는다.
class PhotoExif {
  new _();

  /// 사진 정보 TIFF 조각 [시작, 끝) (없으면 null).
  static (int, int)? tiffRange(Uint8List b) {
    if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) return _jpegTiff(b);
    if (_isHeif(b)) return _heifTiff(b);
    return null;
  }

  /// 사진 정보 전체 (못 읽으면 null). 날짜·위치 읽기용.
  static img.ExifData? read(Uint8List b) {
    final r = tiffRange(b);
    if (r == null) return null;
    try {
      final input = img.InputBuffer(Uint8List.sublistView(b, r.$1, r.$2), bigEndian: true);
      return img.ExifData.fromInputBuffer(input);
    } on Object {
      return null;
    }
  }

  /// 위치(GPS) 묶음 (없으면 null).
  static img.IfdDirectory? gps(Uint8List b) {
    final exif = read(b);
    final dir = exif?.directories['ifd0']?.sub.directories['gps'];
    return dir == null || dir.isEmpty ? null : dir;
  }

  /// 내보낸 JPEG 에 사진 정보를 넣는다: [gps] 가 있으면 위치, [retouched] 면 보정 표기.
  /// 넣을 게 없거나 실패하면 [jpeg] 를 그대로 돌려준다 (저장은 막지 않는다).
  static Uint8List stamp(Uint8List jpeg, {img.IfdDirectory? gps, bool retouched = false}) {
    if (gps == null && !retouched) return jpeg;
    final exif = img.ExifData();
    if (retouched) {
      exif.imageIfd[0x010E] = img.IfdValueAscii(retouchedDescription); // ImageDescription
      exif.imageIfd[0x0131] = img.IfdValueAscii(software); // Software
    }
    if (gps != null) exif.imageIfd.sub['gps'] = gps.clone();
    return img.injectJpgExif(jpeg, exif) ?? jpeg;
  }

  /// 보정 표기 (사진 정보의 설명 칸, 화면 문구 아님).
  static const retouchedDescription = 'Retouched';

  /// 만든 앱 (사진 정보의 Software 칸).
  static const software = 'BeautyChange';

  /// [b] 에서 위치만 지운다 (제자리, 크기 그대로). 지운 게 있으면 true.
  /// EXIF 의 GPS 묶음 + XMP 의 `exif:GPS…` 값.
  static bool stripLocation(Uint8List b) {
    final r = tiffRange(b);
    final gps = r != null && _zeroGps(b, r.$1, r.$2);
    return _blankXmpGps(b) || gps;
  }

  // ---- JPEG ----

  static (int, int)? _jpegTiff(Uint8List b) {
    var p = 2;
    while (p + 4 <= b.length) {
      if (b[p] != 0xFF) return null;
      final m = b[p + 1];
      if (m == 0xFF) {
        p++; // 채움 바이트
        continue;
      }
      if (m == 0xD9 || m == 0xDA) return null; // 끝·그림 시작 — 사진 정보는 그 앞에만
      if (m == 0x01 || (m >= 0xD0 && m <= 0xD7)) {
        p += 2;
        continue;
      }
      final len = (b[p + 2] << 8) | b[p + 3];
      final start = p + 4;
      final end = p + 2 + len;
      if (len < 2 || end > b.length) return null;
      if (m == 0xE1 &&
          end - start > 6 &&
          b[start] == 0x45 && // E
          b[start + 1] == 0x78 && // x
          b[start + 2] == 0x69 && // i
          b[start + 3] == 0x66 && // f
          b[start + 4] == 0 &&
          b[start + 5] == 0) {
        return (start + 6, end);
      }
      p = end;
    }
    return null;
  }

  // ---- HEIF ----

  static bool _isHeif(Uint8List b) {
    if (b.length < 12) return false;
    if (String.fromCharCodes(b, 4, 8) != 'ftyp') return false;
    final brands = String.fromCharCodes(b, 8, 12);
    return const {
      'heic',
      'heix',
      'hevc',
      'hevx',
      'heim',
      'heis',
      'mif1',
      'msf1',
      'avif',
    }.contains(brands);
  }

  static int _u16(Uint8List b, int p) => (b[p] << 8) | b[p + 1];
  static int _u32(Uint8List b, int p) =>
      (b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3];
  static int _uN(Uint8List b, int p, int n) {
    var v = 0;
    for (var i = 0; i < n; i++) {
      v = (v << 8) | b[p + i];
    }
    return v;
  }

  /// [from, to) 안의 상자들: (종류, 몸 시작, 끝).
  static Iterable<(String, int, int)> _boxes(Uint8List b, int from, int to) sync* {
    var p = from;
    while (p + 8 <= to) {
      var size = _u32(b, p);
      final type = String.fromCharCodes(b, p + 4, p + 8);
      var body = p + 8;
      if (size == 1) {
        if (p + 16 > to) return;
        size = _uN(b, p + 8, 8);
        body = p + 16;
      } else if (size == 0) {
        size = to - p;
      }
      if (size < 8 || p + size > to) return;
      yield (type, body, p + size);
      p += size;
    }
  }

  static (int, int)? _heifTiff(Uint8List b) {
    for (final (type, body, end) in _boxes(b, 0, b.length)) {
      if (type != 'meta') continue;
      final children = body + 4; // FullBox 판·깃발
      int? exifId;
      final locs = <int, (int, int)>{};
      for (final (t, cb, ce) in _boxes(b, children, end)) {
        if (t == 'iinf') exifId = _exifItemId(b, cb, ce);
        if (t == 'iloc') locs.addAll(_itemLocations(b, cb, ce));
      }
      final loc = exifId == null ? null : locs[exifId];
      if (loc == null) return null;
      final (start, len) = loc;
      if (start + 4 > b.length || start + len > b.length) return null;
      // Exif 항목 = 4바이트(TIFF 머리까지 거리) + 'Exif\0\0' + TIFF.
      final tiff = start + 4 + _u32(b, start);
      return tiff < start + len ? (tiff, start + len) : null;
    }
    return null;
  }

  static int? _exifItemId(Uint8List b, int body, int end) {
    final version = b[body];
    final first = body + 4 + (version == 0 ? 2 : 4);
    for (final (t, cb, _) in _boxes(b, first, end)) {
      if (t != 'infe') continue;
      final v = b[cb];
      if (v < 2) continue;
      final idLen = v == 2 ? 2 : 4;
      final id = _uN(b, cb + 4, idLen);
      final typeAt = cb + 4 + idLen + 2;
      if (typeAt + 4 > b.length) continue;
      if (String.fromCharCodes(b, typeAt, typeAt + 4) == 'Exif') return id;
    }
    return null;
  }

  /// iloc: 항목 → (파일 안 시작, 길이). 첫 조각만, 파일 안에 있는 것(construction_method 0)만.
  static Map<int, (int, int)> _itemLocations(Uint8List b, int body, int end) {
    final out = <int, (int, int)>{};
    final version = b[body];
    var p = body + 4;
    final offsetSize = b[p] >> 4;
    final lengthSize = b[p] & 0xF;
    final baseSize = b[p + 1] >> 4;
    final indexSize = version == 1 || version == 2 ? b[p + 1] & 0xF : 0;
    p += 2;
    final count = version < 2 ? _u16(b, p) : _u32(b, p);
    p += version < 2 ? 2 : 4;
    for (var i = 0; i < count && p < end; i++) {
      final id = version < 2 ? _u16(b, p) : _u32(b, p);
      p += version < 2 ? 2 : 4;
      var method = 0;
      if (version == 1 || version == 2) {
        method = _u16(b, p) & 0xF;
        p += 2;
      }
      p += 2; // data_reference_index
      final base = _uN(b, p, baseSize);
      p += baseSize;
      final extents = _u16(b, p);
      p += 2;
      for (var e = 0; e < extents; e++) {
        p += indexSize;
        final off = _uN(b, p, offsetSize);
        p += offsetSize;
        final len = _uN(b, p, lengthSize);
        p += lengthSize;
        if (e == 0 && method == 0) out[id] = (base + off, len);
      }
    }
    return out;
  }

  // ---- 위치 지우기 ----

  static const _typeSize = {
    1: 1,
    2: 1,
    3: 2,
    4: 4,
    5: 8,
    6: 1,
    7: 1,
    8: 2,
    9: 4,
    10: 8,
    11: 4,
    12: 8,
    13: 4,
  };

  /// TIFF 안 GPS 묶음의 값·항목을 0 으로 덮고 항목 수를 0 으로 (빈 묶음 = 올바른 TIFF).
  static bool _zeroGps(Uint8List b, int start, int end) {
    if (end - start < 8) return false;
    final little = b[start] == 0x49 && b[start + 1] == 0x49;
    if (!little && !(b[start] == 0x4D && b[start + 1] == 0x4D)) return false;
    int u16(int p) => little ? b[p] | (b[p + 1] << 8) : (b[p] << 8) | b[p + 1];
    int u32(int p) => little
        ? b[p] | (b[p + 1] << 8) | (b[p + 2] << 16) | (b[p + 3] << 24)
        : (b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3];
    bool inside(int p, int n) => p >= start && p + n <= end;

    final ifd0 = start + u32(start + 4);
    if (!inside(ifd0, 2)) return false;
    final n0 = u16(ifd0);
    int? gpsAt;
    for (var i = 0; i < n0; i++) {
      final e = ifd0 + 2 + i * 12;
      if (!inside(e, 12)) return false;
      if (u16(e) == 0x8825) gpsAt = start + u32(e + 8);
    }
    if (gpsAt == null || !inside(gpsAt, 2)) return false;
    final n = u16(gpsAt);
    if (n == 0) return false;
    for (var i = 0; i < n; i++) {
      final e = gpsAt + 2 + i * 12;
      if (!inside(e, 12)) break;
      final size = (_typeSize[u16(e + 2)] ?? 1) * u32(e + 4);
      if (size > 4) {
        final at = start + u32(e + 8);
        if (inside(at, size)) b.fillRange(at, at + size, 0);
      }
      b.fillRange(e, e + 12, 0);
    }
    b[gpsAt] = 0;
    b[gpsAt + 1] = 0;
    return true;
  }

  /// XMP(글자)의 `exif:GPS…="값"`·`<exif:GPS…>값</…>` 값을 같은 길이의 공백으로.
  static bool _blankXmpGps(Uint8List b) {
    // 글자 그대로 한 바이트씩 (latin1) — 위치가 바이트 위치와 같다.
    final text = latin1.decode(b, allowInvalid: true);
    if (!text.contains('GPS')) return false;
    var changed = false;
    void blank(int from, int to) {
      for (var i = from; i < to; i++) {
        if (b[i] != 0x20) {
          b[i] = 0x20;
          changed = true;
        }
      }
    }

    for (final m in _attr.allMatches(text)) {
      final value = m.start + m[0]!.indexOf('"') + 1;
      blank(value, m.end - 1);
    }
    // 요소 안에 다른 태그가 있으면(rdf:Seq 등) 태그는 두고 글자만 지운다 — XML 모양은 그대로.
    for (final m in _elem.allMatches(text)) {
      final open = m.start + m[0]!.indexOf('>') + 1;
      var inTag = false;
      for (var i = open; i < open + m[2]!.length; i++) {
        final c = b[i];
        if (c == 0x3C) inTag = true; // <
        if (!inTag && c != 0x20) {
          b[i] = 0x20;
          changed = true;
        }
        if (c == 0x3E) inTag = false; // >
      }
    }
    return changed;
  }

  static final _attr = RegExp(r'exif:GPS\w+="[^"]*"');
  static final _elem = RegExp(r'<exif:(GPS\w+)>([\s\S]*?)</exif:(GPS\w+)>');
}
