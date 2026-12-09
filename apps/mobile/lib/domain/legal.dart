/// 法律文档、版本确认与账号隐私相关模型。
library;

/// 当前隐私政策版本；创建录音和事后 AI 授权时按后端契约上报。
const String kCurrentPrivacyVersion = '2026.12-v1';

/// 录音场景确认范围版本。
const String kRecordingConsentScopeVersion = 'recording-v1';

/// 法律文档类型。
enum LegalDocumentType { terms, privacy }

/// 扩展文档类型与接口路径之间的转换。
extension LegalDocumentTypeX on LegalDocumentType {
  /// 接口路径使用的稳定标识。
  String get apiValue => switch (this) {
    LegalDocumentType.terms => 'terms',
    LegalDocumentType.privacy => 'privacy',
  };

  /// 页面展示名称。
  String get displayName => switch (this) {
    LegalDocumentType.terms => '用户协议',
    LegalDocumentType.privacy => '隐私政策',
  };

  /// 从路由参数解析类型；无法识别时返回 null。
  static LegalDocumentType? tryParse(String? value) {
    for (final type in LegalDocumentType.values) {
      if (type.apiValue == value) return type;
    }
    return null;
  }
}

/// 文档中的一个章节。
class LegalSection {
  const LegalSection({
    required this.heading,
    this.paragraphs = const <String>[],
    this.bullets = const <String>[],
  });

  /// 章节标题。
  final String heading;

  /// 普通段落。
  final List<String> paragraphs;

  /// 项目符号内容。
  final List<String> bullets;

  /// 从后端 JSON 解析章节，缺失字段按空列表处理。
  factory LegalSection.fromJson(Map<String, dynamic> json) {
    return LegalSection(
      heading: json['heading']?.toString() ?? '',
      paragraphs: _stringList(json['paragraphs']),
      bullets: _stringList(json['bullets']),
    );
  }
}

/// 用户协议或隐私政策完整内容。
class LegalDocument {
  const LegalDocument({
    required this.documentType,
    required this.title,
    required this.version,
    this.effectiveDate,
    this.updatedAt,
    this.sections = const <LegalSection>[],
  });

  /// 文档类型标识。
  final String documentType;

  /// 文档标题。
  final String title;

  /// 文档版本。
  final String version;

  /// 生效日期，保留后端原始日期文案。
  final String? effectiveDate;

  /// 更新时间，保留后端原始时间文案。
  final String? updatedAt;

  /// 正文章节。
  final List<LegalSection> sections;

  /// 从公开法律文档接口解析。
  factory LegalDocument.fromJson(Map<String, dynamic> json) {
    final rawSections = json['sections'];
    return LegalDocument(
      documentType: json['document_type']?.toString() ?? '',
      title: json['title']?.toString() ?? '法律文档',
      version: json['version']?.toString() ?? '',
      effectiveDate: _nullableString(json['effective_date']),
      updatedAt: _nullableString(json['updated_at']),
      sections: rawSections is List
          ? rawSections
                .whereType<Map>()
                .map(
                  (item) =>
                      LegalSection.fromJson(Map<String, dynamic>.from(item)),
                )
                .toList()
          : const <LegalSection>[],
    );
  }
}

/// 当前用户需要确认的协议版本及接受状态。
class LegalStatus {
  const LegalStatus({
    required this.requiredVersions,
    required this.accepted,
    required this.needsAcceptance,
    this.latestAgeGroup,
  });

  /// 后端要求的最新版本。
  final Map<String, String> requiredVersions;

  /// 用户对各类协议的接受情况。
  final Map<String, bool> accepted;

  /// 是否需要进入首次登录/版本更新确认页。
  final bool needsAcceptance;

  /// 最近一次填写的年龄段。
  final String? latestAgeGroup;

  /// 读取指定协议的必填版本；缺失时使用当前契约版本兜底。
  String versionFor(String type) =>
      requiredVersions[type] ?? kCurrentPrivacyVersion;

  /// 从登录用户法律状态接口解析。
  factory LegalStatus.fromJson(Map<String, dynamic> json) {
    return LegalStatus(
      requiredVersions: _stringMap(json['required_versions']),
      accepted: _boolMap(json['accepted']),
      needsAcceptance: json['needs_acceptance'] == true,
      latestAgeGroup: _nullableString(json['latest_age_group']),
    );
  }
}

/// 把 JSON 数组安全转换成非空字符串列表。
List<String> _stringList(Object? value) {
  if (value is! List) return const <String>[];
  return value
      .map((item) => item?.toString() ?? '')
      .where((item) => item.isNotEmpty)
      .toList();
}

/// 把任意 JSON 对象转换成字符串映射。
Map<String, String> _stringMap(Object? value) {
  if (value is! Map) return const <String, String>{};
  return value.map(
    (key, item) => MapEntry(key.toString(), item?.toString() ?? ''),
  );
}

/// 把任意 JSON 对象转换成布尔映射。
Map<String, bool> _boolMap(Object? value) {
  if (value is! Map) return const <String, bool>{};
  return value.map((key, item) => MapEntry(key.toString(), item == true));
}

/// 空字符串按 null 处理，避免页面显示空日期。
String? _nullableString(Object? value) {
  final text = value?.toString();
  return text == null || text.isEmpty ? null : text;
}
