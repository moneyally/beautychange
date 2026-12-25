// 효과 공장의 시험대 (.claude/skills/effect-factory). 앱에 들어가는 코드가 아니다.
// ignore_for_file: type=lint, strict_raw_type, inference_failure_on_untyped_parameter, inference_failure_on_collection_literal, inference_failure_on_function_invocation, inference_failure_on_instance_creation
// 시험판: 안전한 계산식 (글 → 닫힌 함수). 반복문·저장·통신 없음.
import 'dart:math' as m;

typedef Env = Map<String, double>;
typedef Ex = double Function(Env e);

double _hash(double a, double b) {
  final x = m.sin(a * 127.1 + b * 311.7 + 1.234) * 43758.5453;
  return x - x.floorToDouble();
}

final Map<String, (int, double Function(List<double>))> fns = {
  'sin': (1, (a) => m.sin(a[0])),
  'cos': (1, (a) => m.cos(a[0])),
  'abs': (1, (a) => a[0].abs()),
  'floor': (1, (a) => a[0].floorToDouble()),
  'fract': (1, (a) => a[0] - a[0].floorToDouble()),
  'sqrt': (1, (a) => m.sqrt(m.max(0, a[0]))),
  'exp': (1, (a) => m.exp(a[0].clamp(-60, 60))),
  'min': (2, (a) => m.min(a[0], a[1])),
  'max': (2, (a) => m.max(a[0], a[1])),
  'mod': (2, (a) => a[1] == 0 ? 0 : a[0] - a[1] * (a[0] / a[1]).floorToDouble()),
  'pow': (2, (a) => m.pow(m.max(0, a[0]), a[1]).toDouble()),
  'atan': (2, (a) => m.atan2(a[0], a[1])),
  'len': (2, (a) => m.sqrt(a[0] * a[0] + a[1] * a[1])),
  'rnd': (2, (a) => _hash(a[0], a[1])),
  'clamp': (3, (a) => m.min(m.max(a[0], a[1]), a[2])),
  'mix': (3, (a) => a[0] + (a[1] - a[0]) * a[2]),
  'step': (2, (a) => a[1] >= a[0] ? 1 : 0),
  'smooth': (
    3,
    (a) {
      final q = a[1] == a[0] ? 0.0 : m.min(m.max((a[2] - a[0]) / (a[1] - a[0]), 0.0), 1.0);
      return q * q * (3 - 2 * q);
    },
  ),
  'bump': (
    3,
    (a) {
      final q = (a[0] * a[0] + a[1] * a[1]) / (a[2] * a[2]);
      return q >= 1 ? 0 : (1 - q) * (1 - q);
    },
  ),
  'if': (3, (a) => a[0] != 0 ? a[1] : a[2]),
};

class P {
  P(String src) : s = src.replaceAll(RegExp(r'\s+'), '');
  final String s;
  int i = 0;
  static Ex parse(Object? v, [double or = 0]) {
    if (v == null) return (_) => or;
    if (v is num) {
      final d = v.toDouble();
      return (_) => d;
    }
    final p = P('$v');
    final e = p.or();
    if (p.i != p.s.length) throw FormatException('식 오류: $v @${p.i}');
    return e;
  }

  bool eat(String t) {
    if (s.startsWith(t, i)) {
      i += t.length;
      return true;
    }
    return false;
  }

  Ex or() {
    var a = and();
    while (eat('||')) {
      final x = a, y = and();
      a = (e) => x(e) != 0 || y(e) != 0 ? 1 : 0;
    }
    return a;
  }

  Ex and() {
    var a = cmp();
    while (eat('&&')) {
      final x = a, y = cmp();
      a = (e) => x(e) != 0 && y(e) != 0 ? 1 : 0;
    }
    return a;
  }

  Ex cmp() {
    final a = sum();
    for (final o in ['>=', '<=', '==', '!=', '>', '<']) {
      if (eat(o)) {
        final b = sum();
        return (e) {
          final x = a(e), y = b(e);
          return (switch (o) {
                '>=' => x >= y,
                '<=' => x <= y,
                '==' => x == y,
                '!=' => x != y,
                '>' => x > y,
                _ => x < y,
              })
              ? 1
              : 0;
        };
      }
    }
    return a;
  }

  Ex sum() {
    var a = mul();
    while (true) {
      if (eat('+')) {
        final x = a, y = mul();
        a = (e) => x(e) + y(e);
      } else if (eat('-')) {
        final x = a, y = mul();
        a = (e) => x(e) - y(e);
      } else {
        return a;
      }
    }
  }

  Ex mul() {
    var a = un();
    while (true) {
      if (eat('*')) {
        final x = a, y = un();
        a = (e) => x(e) * y(e);
      } else if (eat('/')) {
        final x = a, y = un();
        a = (e) {
          final d = y(e);
          return d == 0 ? 0 : x(e) / d;
        };
      } else {
        return a;
      }
    }
  }

  Ex un() {
    if (eat('-')) {
      final a = un();
      return (e) => -a(e);
    }
    if (i < s.length && s[i] == '!' && !s.startsWith('!=', i)) {
      i++;
      final a = un();
      return (e) => a(e) == 0 ? 1 : 0;
    }
    return atom();
  }

  Ex atom() {
    if (eat('(')) {
      final a = or();
      if (!eat(')')) throw FormatException('괄호 $s @$i');
      return a;
    }
    final n = RegExp(r'\d*\.?\d+').matchAsPrefix(s, i);
    if (n != null) {
      i = n.end;
      final d = double.parse(n[0]!);
      return (_) => d;
    }
    final w = RegExp(r'[A-Za-z_][A-Za-z0-9_]*').matchAsPrefix(s, i);
    if (w == null) throw FormatException('모르는 글자 $s @$i');
    i = w.end;
    final name = w[0]!;
    if (eat('(')) {
      final f = fns[name];
      if (f == null) throw FormatException('모르는 함수 $name');
      final args = <Ex>[or()];
      while (eat(',')) {
        args.add(or());
      }
      if (!eat(')')) throw FormatException('괄호 $s @$i');
      if (args.length != f.$1) throw FormatException('$name 인자 ${f.$1}개 필요: $s');
      return (e) => f.$2([for (final a in args) a(e)]);
    }
    if (name == 'pi') return (_) => m.pi;
    return (e) => e[name] ?? (throw FormatException('모르는 값 $name'));
  }
}
