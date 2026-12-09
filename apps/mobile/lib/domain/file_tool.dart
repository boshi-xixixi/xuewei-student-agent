/// 文件处理任务的领域模型。
library;

/// 后端支持的文件操作；压缩和 Office 转换尚未有任务契约。
enum FileOperation {
  imageToPdf('image_to_pdf', '图片转 PDF'),
  pdfMerge('pdf_merge', 'PDF 合并'),
  pdfSplit('pdf_split', 'PDF 拆分'),
  ocr('ocr', '图片 / PDF OCR');

  const FileOperation(this.apiValue, this.label);

  final String apiValue;
  final String label;

  /// 将后端字符串转换为枚举，未知值统一走 OCR 之外的安全兜底。
  static FileOperation fromApi(String value) {
    return values.firstWhere(
      (item) => item.apiValue == value,
      orElse: () => FileOperation.imageToPdf,
    );
  }
}

/// 任务状态。
enum FileJobStatus {
  queued('queued', '排队中'),
  processing('processing', '处理中'),
  succeeded('succeeded', '已完成'),
  failed('failed', '处理失败');

  const FileJobStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  bool get isRunning => this == queued || this == processing;
  bool get isSucceeded => this == succeeded;

  /// 解析后端状态；未知状态按处理中展示，避免轮询提前停止。
  static FileJobStatus fromApi(String value) {
    return switch (value) {
      'queued' => FileJobStatus.queued,
      'processing' => FileJobStatus.processing,
      'succeeded' => FileJobStatus.succeeded,
      'failed' => FileJobStatus.failed,
      _ => FileJobStatus.processing,
    };
  }
}

/// 校验 PDF 拆分页码；返回 null 表示通过，否则返回可展示的中文原因。
///
/// 支持 "1-3,5"，页码从 1 开始、不能重复，一次最多选择 100 页。
String? validatePageSelectionInput(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return '请填写要提取的页码，例如 1-3,5';
  if (value.length > 500) return '页码范围过长';
  final selected = <int>{};
  for (final rawPart in value.split(',')) {
    final part = rawPart.trim();
    final match = RegExp(r'^(\d+)(?:-(\d+))?$').firstMatch(part);
    if (match == null) return '页码格式应为 1-3,5，不能包含空项或其他字符';
    final start = int.parse(match.group(1)!);
    final end = int.parse(match.group(2) ?? match.group(1)!);
    if (start < 1 || end < 1) return '页码必须从 1 开始';
    if (start > end) return '页码范围的起点不能大于终点';
    if (end - start + 1 > 100 || selected.length + end - start + 1 > 100) {
      return '一次最多选择 100 页';
    }
    for (var page = start; page <= end; page++) {
      if (!selected.add(page)) return '页码 $page 重复，请只保留一次';
    }
  }
  return null;
}

/// 一次文件处理任务及其结果元数据。
class FileJob {
  const FileJob({
    required this.id,
    required this.operation,
    required this.status,
    required this.pageCount,
    required this.createdAt,
    this.resultName,
    this.resultContentType,
    this.errorCode,
    this.errorMessage,
    this.expiresAt,
  });

  final String id;
  final FileOperation operation;
  final FileJobStatus status;
  final int pageCount;
  final DateTime createdAt;
  final String? resultName;
  final String? resultContentType;
  final String? errorCode;
  final String? errorMessage;
  final DateTime? expiresAt;

  /// 从 OpenAPI 对应的 JSON 转换，缺省字段不阻塞任务状态展示。
  factory FileJob.fromJson(Map<String, dynamic> json) {
    return FileJob(
      id: json['id']?.toString() ?? '',
      operation: FileOperation.fromApi(json['operation']?.toString() ?? ''),
      status: FileJobStatus.fromApi(json['status']?.toString() ?? ''),
      pageCount: (json['page_count'] as num?)?.toInt() ?? 0,
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      resultName: json['result_name']?.toString(),
      resultContentType: json['result_content_type']?.toString(),
      errorCode: json['error_code']?.toString(),
      errorMessage: json['error_message']?.toString(),
      expiresAt: DateTime.tryParse(json['expires_at']?.toString() ?? ''),
    );
  }
}
