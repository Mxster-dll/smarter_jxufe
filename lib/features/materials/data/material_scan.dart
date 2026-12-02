/// 材料库「上传证书 → AI 识图」：提示词、结果解析、一次识图请求。
///
/// 用户 2026-11-03：「我们希望更新逻辑，直接上传材料，然后调用 AI 的 API 来自动识图并填入内容」。
///
/// 三段职责分开（都可单测）：
/// 1. 提示词 = [materialScanSystemPrompt]（**材料类型与档位表由 `zcTypeSpecs` 现生成**，
///    品类/档位改了这里自动跟着变，别把 19 类手抄一遍）；
/// 2. 解析 = [parseMaterialScanResult]（纯函数：剥围栏 → JSON → 类型/档位/日期归一）；
/// 3. 请求 = [scanMaterialCertificate]（OpenAI 兼容多模态：`content` 数组 + `image_url`）。
///
/// 图片先压缩，再以 base64 直接发送给已配置的视觉模型。
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:meta/meta.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/ai/data/ai_client.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_catalog.dart';

/// 一次识图的结果（已归一，可直接填表）。
@immutable
class MaterialScanResult {
  const MaterialScanResult({
    required this.typeId,
    required this.name,
    this.levelIndex,
    this.optionIndex,
    this.dateIso = '',
    this.org = '',
    this.confidence = '',
    this.reason = '',
  });

  /// 材料类型（模型从 19 类里挑，解析时校验过枚举）。
  final ZcTypeId typeId;

  /// 证书上的名称原文。
  final String name;

  /// 级别 / 档位序号（越界 / 认不出 = null，交给用户选）。
  final int? levelIndex;

  /// 奖项 / 细分序号（可为 null）。
  final int? optionIndex;

  /// 盖章日期（`YYYY-MM-DD`；看不清 = 空串 = 允许留空保存）。
  final String dateIso;

  /// 发证 / 组织单位。
  final String org;

  /// `high` / `medium` / `low`（模型自评，界面给个提示，不据此拦截）。
  final String confidence;

  /// 模型给的一句话依据（填进备注，方便用户核对）。
  final String reason;

  bool get lowConfidence => confidence == 'low';

  /// 未识别的档位按编辑器默认值预填；识别结果本身仍保留 null。
  int get draftLevel => levelIndex ?? 0;
  int get draftOption => optionIndex ?? 0;
  String get draftNote => [
    'AI 识别，请核对',
    if (reason.isNotEmpty) reason,
    if (lowConfidence) '（模型自评把握不大）',
  ].join('；');

  Map<String, Object?> draftJson() => {
    'typeId': typeId.name,
    'name': name,
    'dateIso': dateIso,
    'org': org,
    'level': draftLevel,
    'opt': draftOption,
    'note': draftNote,
  };
}

/// 识图失败（给用户看的中文原因）。
///
/// 照 §33 的异常口径 `extends AppException`（**不要**自己 `implements Exception`）：
/// 基类的 `toString()` 恒等于 message，界面 `'…：$e'` 打出来就是干净文案。
class MaterialScanException extends AppException {
  const MaterialScanException(super.message);
}

class MaterialScanImageException extends MaterialScanException {
  const MaterialScanImageException() : super('无法识别图片，请选择有效的图片文件。');
}

/// GUI 与 CLI 的完整识图流程；只返回预填结果，不写材料账本。
Future<MaterialScanResult> scanMaterialImage({
  required AiClient client,
  required AiConfig config,
  required Uint8List imageBytes,
}) async {
  final jpeg = await _prepareMaterialScanImage(imageBytes);
  return scanMaterialCertificate(
    client: client,
    config: config,
    imageBytes: jpeg,
    mime: 'image/jpeg',
  );
}

// Keep the isolate closure out of the scope that holds the HTTP client.
Future<Uint8List> _prepareMaterialScanImage(Uint8List bytes) =>
    Isolate.run(() => _encodeMaterialScanJpeg(bytes));

Uint8List _encodeMaterialScanJpeg(Uint8List bytes) {
  const maxEdge = 1600;
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      throw const MaterialScanImageException();
    }
    final oriented = img.bakeOrientation(decoded);
    final working = oriented.width <= maxEdge && oriented.height <= maxEdge
        ? oriented
        : img.copyResize(
            oriented,
            width: oriented.width >= oriented.height ? maxEdge : null,
            height: oriented.height > oriented.width ? maxEdge : null,
            interpolation: img.Interpolation.linear,
          );
    final flattened = img.Image(width: working.width, height: working.height);
    img.fill(flattened, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(flattened, working);
    return img.encodeJpg(flattened, quality: 82);
  } catch (_) {
    throw const MaterialScanImageException();
  }
}

/// 材料类型与档位清单（提示词用）——**从 `zcTypeSpecs` 现生成**。
String materialScanTypeCatalog() {
  final lines = <String>[];
  for (final spec in zcTypeSpecs) {
    final levels = spec.levels.isEmpty
        ? ''
        : '；级别/档位：${[
            for (var i = 0; i < spec.levels.length; i++) '${spec.levels[i]}[$i]',
          ].join(' / ')}';
    final opts = spec.opts.isEmpty
        ? ''
        : '；奖项/细分：${[
            for (var i = 0; i < spec.opts.length; i++) '${spec.opts[i]}[$i]',
          ].join(' / ')}';
    lines.add('- ${spec.id.name}（${spec.label}）$levels$opts');
  }
  return lines.join('\n');
}

/// 识图系统提示词。
String materialScanSystemPrompt() => '''
你是「智慧江财」App 的材料登记助手。用户会给你一张奖状 / 证书 / 证明 / 获奖公示的图片，请只输出**一个 JSON 对象**（不要 markdown 代码围栏、不要任何解释文字）。

字段：
{
  "type": "<材料类型 id，必须是下面列出的之一>",
  "name": "<证书上的名称原文：赛事名 / 荣誉名 / 证书名，去掉多余空白与换行>",
  "levelIndex": <整数：级别 / 档位序号，从 0 开始；判断不出就 null>,
  "optionIndex": <整数：奖项 / 细分序号，从 0 开始；没有就 null>,
  "date": "<YYYY-MM-DD：证书上的盖章 / 发证日期；看不清或只有年份就 null，不要猜>",
  "org": "<发证单位 / 组织单位原文；没有就 null>",
  "confidence": "high | medium | low",
  "reason": "<不超过 40 字：依据图片里的哪些字做出判断>"
}

材料类型与档位（方括号里的数字就是序号）：
${materialScanTypeCatalog()}

规则：
1. type 只能从上面选；有比赛名次按竞赛（contest），有「优秀 / 先进 / 标兵 / 之星」按荣誉（honorP 个人、honorG 集体），外语证书按 foreign。
2. 学科竞赛的类别（Ⅰ~Ⅳ 类）**不要猜**，留空。
3. 日期只认证书上的盖章 / 落款日期；只有年份（如「2025年」）时也填 null。
4. name 必须是图片上的原文，不要补全、不要翻译、不要改写成简称。
5. 只输出 JSON 本身。
''';

/// 把一次识图的原始文本解析成结果；解析不出 → null。
///
/// 容错点（实测模型最容易出的三种偏差）：
/// - 包在 ```json 围栏里 / 前后带解释 → 剥围栏、再退化到「第一个 { 到最后一个 }」；
/// - 字段名写成 `level` / `opt` / `organization`（同义）→ 都认；
/// - 档位直接给了**文案**而不是序号 → 按文案在档位表里找。
MaterialScanResult? parseMaterialScanResult(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  Object? decoded;
  try {
    decoded = decodeAiJsonLoose(text);
  } catch (_) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } catch (_) {
      return null;
    }
  }
  if (decoded is! Map) return null;
  final map = Map<String, dynamic>.from(decoded);

  final typeId = _materialTypeOf(map['type'] ?? map['typeId']);
  if (typeId == null) return null;
  final spec = zcTypeSpecOf[typeId]!;

  final name = _textOf(map['name']);
  if (name.isEmpty) return null;

  return MaterialScanResult(
    typeId: typeId,
    name: name,
    levelIndex: _indexOf(map['levelIndex'] ?? map['level'], spec.levels),
    optionIndex: _indexOf(
      map['optionIndex'] ?? map['option'] ?? map['opt'],
      spec.opts,
    ),
    dateIso: normalizeMaterialDate(_textOf(map['date'])),
    org: _textOf(map['org'] ?? map['organization'] ?? map['issuer']),
    confidence: _textOf(map['confidence']).toLowerCase(),
    reason: _textOf(map['reason']),
  );
}

/// 日期归一：`2025-06-01` / `2025/6/1` / `2025年6月1日` → `2025-06-01`；认不出 → 空串。
///
/// ⚠ **空串是合法值**（用户 2026-11-03：证书没下来时日期可留空），所以这里不抛错。
String normalizeMaterialDate(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '';
  final m =
      RegExp(r'^(\d{4})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?$')
          .firstMatch(text);
  if (m == null) return '';
  final year = int.tryParse(m.group(1)!);
  final month = int.tryParse(m.group(2)!);
  final day = int.tryParse(m.group(3)!);
  if (year == null || month == null || day == null) return '';
  if (year < 1900 || year > 2100) return '';
  if (month < 1 || month > 12) return '';
  if (day < 1 || day > 31) return '';
  final mm = month.toString().padLeft(2, '0');
  final dd = day.toString().padLeft(2, '0');
  return '$year-$mm-$dd';
}

/// 图片 → `data:` URL（OpenAI 多模态格式）。
String materialScanDataUrl(Uint8List bytes, String mime) {
  final safeMime = mime.trim().isEmpty ? 'image/jpeg' : mime.trim();
  return 'data:$safeMime;base64,${base64Encode(bytes)}';
}

/// 发一次识图请求：图片（+ 固定提示词）→ 解析成结果。
///
/// [config] 用 `visionModelOrMain` 当模型名（设置页「识图模型」留空 = 主模型）。
Future<MaterialScanResult> scanMaterialCertificate({
  required AiClient client,
  required AiConfig config,
  required Uint8List imageBytes,
  required String mime,
}) async {
  if (imageBytes.isEmpty) {
    throw const MaterialScanException('图片是空的，请重新选择');
  }
  if (!config.ready) {
    throw const MaterialScanException(
      'AI 助手还没配置好：设置 → AI 助手，填接口地址、模型名和 API Key。',
    );
  }
  final messages = [
    AiChatMessage(
      id: 'material-scan-system',
      role: AiRole.system,
      content: materialScanSystemPrompt(),
      createdAt: DateTime.now(),
    ),
    AiChatMessage(
      id: 'material-scan-user',
      role: AiRole.user,
      content: '请识别这张证书。',
      images: [materialScanDataUrl(imageBytes, mime)],
      createdAt: DateTime.now(),
    ),
  ];

  final buffer = StringBuffer();
  await for (final event in client.chat(
    config: config,
    messages: messages,
    stream: false,
    modelOverride: config.visionModelOrMain,
  )) {
    if (event is AiTextEvent) {
      buffer.write(event.text);
    } else if (event is AiErrorEvent) {
      throw const MaterialScanException('AI 识图请求失败，请检查 AI 助手配置或稍后重试。');
    } else if (event is AiDoneEvent && buffer.isEmpty) {
      buffer.write(event.completion.content);
    }
  }
  final parsed = parseMaterialScanResult(buffer.toString());
  if (parsed == null) {
    throw const MaterialScanException(
      'AI 没有返回可用的识别结果（可能这张图不是证书，或模型不支持看图）。可以换个模型或手动填写。',
    );
  }
  return parsed;
}

// ---------------------------------------------------------------------------
// 解析辅助
// ---------------------------------------------------------------------------

String _textOf(Object? raw) {
  if (raw == null) return '';
  if (raw is String) return raw.trim();
  if (raw is num || raw is bool) return raw.toString();
  return '';
}

/// 类型：认 `ZcTypeId.name`（大小写不敏感），也认中文 label。
ZcTypeId? _materialTypeOf(Object? raw) {
  final text = _textOf(raw);
  if (text.isEmpty) return null;
  final lower = text.toLowerCase();
  for (final id in ZcTypeId.values) {
    if (id.name.toLowerCase() == lower) return id;
  }
  for (final spec in zcTypeSpecs) {
    if (spec.label == text) return spec.id;
  }
  return null;
}

/// 档位：给整数就直接用（越界 → null）；给文案就在档位表里找（包含匹配）。
int? _indexOf(Object? raw, List<String> options) {
  if (options.isEmpty) return null;
  if (raw is num) {
    final i = raw.toInt();
    return i >= 0 && i < options.length ? i : null;
  }
  final text = _textOf(raw);
  if (text.isEmpty) return null;
  final asInt = int.tryParse(text);
  if (asInt != null) return asInt >= 0 && asInt < options.length ? asInt : null;
  final norm = text.replaceAll(RegExp(r'\s+'), '');
  for (var i = 0; i < options.length; i++) {
    final option = options[i].replaceAll(RegExp(r'\s+'), '');
    if (option.contains(norm) || norm.contains(option)) return i;
  }
  return null;
}
