/// 课程资料领域模型与仓库接口。
library;

/// 一份课程文件元数据
class CourseMaterial {
  const CourseMaterial({
    required this.id,
    required this.courseId,
    required this.name,
    required this.contentType,
    required this.sizeBytes,
    required this.createdAt,
    this.parseStatus = 'uploaded',
    this.parseError,
    this.chunkCount = 0,
  });

  final String id;
  final String courseId;
  final String name;
  final String contentType;
  final int sizeBytes;
  final DateTime? createdAt;

  /// uploaded/parsing/ready/failed；只有 ready 且有分块的资料参与检索。
  final String parseStatus;
  final String? parseError;
  final int chunkCount;

  /// 是否已经可以参与课件问答
  bool get isReadyForQA => parseStatus == 'ready' && chunkCount > 0;

  /// 适合列表展示的文件类型标签
  String get extensionLabel {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return 'FILE';
    return name.substring(dot + 1).toUpperCase();
  }

  /// 格式化文件大小
  String get sizeLabel {
    if (sizeBytes >= 1024 * 1024) {
      return '${(sizeBytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(sizeBytes / 1024).ceil()} KB';
  }

  /// 从后端 JSON 解析资料元数据
  factory CourseMaterial.fromJson(Map<String, dynamic> json) {
    return CourseMaterial(
      id: json['id'] as String? ?? '',
      courseId: json['course_id'] as String? ?? '',
      name: json['original_name'] as String? ?? '未命名文件',
      contentType:
          json['content_type'] as String? ?? 'application/octet-stream',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      parseStatus: json['parse_status'] as String? ?? 'uploaded',
      parseError: json['parse_error'] as String?,
      chunkCount: (json['chunk_count'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 一条带课件页码的回答依据
class CourseQASource {
  const CourseQASource({
    required this.materialId,
    required this.materialName,
    required this.pageStart,
    required this.pageEnd,
    required this.quote,
  });

  final String materialId;
  final String materialName;
  final int pageStart;
  final int pageEnd;
  final String quote;

  /// 页码展示；页码为 0 时不误导用户
  String get pageLabel => pageStart <= 0
      ? materialName
      : '《$materialName》第 $pageStart${pageEnd > pageStart ? '-$pageEnd' : ''} 页';

  /// 从后端引用 JSON 转换
  factory CourseQASource.fromJson(Map<String, dynamic> json) {
    return CourseQASource(
      materialId: json['material_id']?.toString() ?? '',
      materialName: json['material_name']?.toString() ?? '课件',
      pageStart: (json['page_start'] as num?)?.toInt() ?? 0,
      pageEnd: (json['page_end'] as num?)?.toInt() ?? 0,
      quote: json['quote']?.toString() ?? '',
    );
  }
}

/// 课件问答结果
class CourseQAAnswer {
  const CourseQAAnswer({required this.answer, required this.sources});

  final String answer;
  final List<CourseQASource> sources;

  /// 从后端响应转换；无依据时 sources 为空，由 UI 明确提示核对课件。
  factory CourseQAAnswer.fromJson(Map<String, dynamic> json) {
    final rawSources = json['sources'] as List? ?? const [];
    return CourseQAAnswer(
      answer: json['answer']?.toString() ?? '没有生成有效回答',
      sources: rawSources
          .whereType<Map>()
          .map(
            (item) => CourseQASource.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
    );
  }
}

/// 课程资料数据操作
abstract interface class MaterialRepository {
  /// 获取课程资料列表
  Future<List<CourseMaterial>> list(String courseId);

  /// 上传本地文件路径；Web 端不使用该实现
  Future<CourseMaterial> upload(
    String courseId,
    String filePath,
    String? fileName,
  );

  /// 重新提交解析；失败或仍在排队时由调用方展示真实状态。
  Future<CourseMaterial> reparse(CourseMaterial material);

  /// 下载到应用临时目录并返回本地路径
  Future<String> download(CourseMaterial material);

  /// 删除资料
  Future<void> delete(CourseMaterial material);

  /// 基于已解析课件回答问题；history 只保留最近几轮对话。
  Future<CourseQAAnswer> ask(
    String courseId, {
    required String question,
    List<Map<String, String>> history = const [],
    List<String> materialIds = const [],
  });
}
