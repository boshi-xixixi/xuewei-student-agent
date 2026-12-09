/// 题目编辑与图片 OCR 候选确认页。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';

import '../../core/icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../data/remote/question_book_repository.dart';
import '../../domain/question_book.dart';

/// 新建/编辑题目；传入 [question] 时为编辑已有题目。
class QuestionEditorPage extends ConsumerStatefulWidget {
  const QuestionEditorPage({super.key, this.question, this.initialType = 'wrong'});

  final QuestionItem? question;
  final String initialType;

  @override
  ConsumerState<QuestionEditorPage> createState() => _QuestionEditorPageState();
}

class _QuestionEditorPageState extends ConsumerState<QuestionEditorPage> {
  late final TextEditingController _stem;
  late final TextEditingController _answer;
  late final TextEditingController _analysis;
  late String _type;
  bool _busy = false;
  String _status = '';
  String? _questionId;

  @override
  void initState() {
    super.initState();
    _stem = TextEditingController(text: widget.question?.stem ?? '');
    _answer = TextEditingController(text: widget.question?.answer ?? '');
    _analysis = TextEditingController(text: widget.question?.analysis ?? '');
    _type = widget.question?.type ?? widget.initialType;
    _questionId = widget.question?.id;
  }

  @override
  void dispose() {
    _stem.dispose();
    _answer.dispose();
    _analysis.dispose();
    super.dispose();
  }

  /// 选择图片、创建必要的题目记录并上传，再请求 OCR 候选。
  Future<void> _pickAndRecognize() async {
    if (_busy) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: false,
    );
    final file = picked?.files.single;
    final path = file?.path;
    if (path == null || !mounted) return;

    setState(() {
      _busy = true;
      _status = '正在上传题目图片…';
    });
    try {
      final repository = ref.read(questionBookRepositoryProvider);
      var questionId = _questionId;
      if (questionId == null) {
        final created = await repository.create(
          type: _type,
          stem: _stem.text.trim(),
          answer: _answer.text.trim(),
          analysis: _analysis.text.trim(),
        );
        questionId = created.id;
        _questionId = questionId;
      }
      final mediaId = await repository.uploadImage(
        questionId,
        path,
        file!.name,
      );
      if (mediaId.isEmpty) {
        throw const ApiException(code: 'INVALID_MEDIA', message: '图片上传响应缺少媒体 ID');
      }
      if (!mounted) return;
      setState(() => _status = '图片已上传，正在识别文字…');
      final candidate = await repository.recognizeImage(questionId, mediaId);
      if (!mounted) return;
      setState(() {
        // OCR 只填入可编辑题干，不自动保存，也不生成答案。
        _stem.text = candidate.text;
        _status = '识别完成，请逐行核对公式、符号和题号后保存';
      });
    } on Object catch (error) {
      if (mounted) setState(() => _status = '识别未完成：${apiErrorMessage(error)}。可手动输入题干后保存。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 保存用户确认后的题干、答案和分析。
  Future<void> _save() async {
    if (_busy) return;
    final stem = _stem.text.trim();
    if (stem.isEmpty && _questionId == null) {
      setState(() => _status = '请先填写题干，或选择图片识别');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在保存…';
    });
    try {
      final repository = ref.read(questionBookRepositoryProvider);
      final id = _questionId;
      if (id == null) {
        await repository.create(
          type: _type,
          stem: stem,
          answer: _answer.text,
          analysis: _analysis.text,
        );
      } else {
        await repository.update(
          id,
          type: _type,
          stem: stem,
          answer: _answer.text,
          analysis: _analysis.text,
        );
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } on Object catch (error) {
      if (mounted) setState(() => _status = '保存失败：${apiErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return DetailScaffold(
      title: widget.question == null ? '收藏题目' : '题目详情',
      subtitle: '识别文本可能有误差，公式和符号请核对后再保存',
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: SecondaryButton(
                    label: _type == 'wrong' ? '当前：错题' : '当前：好题',
                    icon: _type == 'wrong' ? AppIcons.alert : AppIcons.book,
                    onTap: _busy
                        ? null
                        : () => setState(
                            () => _type = _type == 'wrong' ? 'good' : 'wrong',
                          ),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: SecondaryButton(
                    label: _busy ? '处理中…' : '选择图片识别',
                    icon: AppIcons.scan,
                    onTap: _busy ? null : _pickAndRecognize,
                  ),
                ),
              ],
            ),
            if (_status.isNotEmpty) ...<Widget>[
              const SizedBox(height: Gap.md),
              AppCard(
                color: c.blueWash.withValues(alpha: 0.45),
                child: Text(
                  _status,
                  style: AppText.caption.copyWith(color: c.inkSoft, height: 1.55),
                ),
              ),
            ],
            const SizedBox(height: Gap.lg),
            Text('题干（需确认）', style: AppText.bodyStrong),
            const SizedBox(height: Gap.sm),
            TextField(
              controller: _stem,
              maxLines: 8,
              minLines: 4,
              maxLength: 20000,
              decoration: const InputDecoration(
                hintText: '输入或粘贴题干；也可以选择题目图片识别',
              ),
            ),
            const SizedBox(height: Gap.md),
            Text('答案（可选）', style: AppText.bodyStrong),
            const SizedBox(height: Gap.sm),
            TextField(
              controller: _answer,
              maxLines: 3,
              minLines: 2,
              maxLength: 20000,
              decoration: const InputDecoration(hintText: '填写你确认的答案，AI 不会自动生成'),
            ),
            const SizedBox(height: Gap.md),
            Text('分析 / 错因（可选）', style: AppText.bodyStrong),
            const SizedBox(height: Gap.sm),
            TextField(
              controller: _analysis,
              maxLines: 4,
              minLines: 2,
              maxLength: 20000,
              decoration: const InputDecoration(hintText: '记录解题步骤、知识点或错误原因'),
            ),
            const SizedBox(height: Gap.md),
            Text(
              '图片会上传到你的账号并受登录鉴权保护。删除题目时，图片对象由后端清理。'
              '请确认你有权保存该题目图片。',
              style: AppText.caption.copyWith(color: c.pencil, height: 1.6),
            ),
          ],
        ),
      ),
      footer: PrimaryButton(
        label: '保存题目',
        icon: AppIcons.check,
        loading: _busy,
        onTap: _busy ? null : _save,
      ),
    );
  }
}
