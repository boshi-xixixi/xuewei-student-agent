/// 法律文档与协议确认的 HTTP 实现。
library;

import '../../domain/legal.dart';
import '../../domain/repositories.dart';
import 'api_client.dart';

/// 通过后端公开接口和当前登录用户接口处理协议。
class HttpLegalRepository implements LegalRepository {
  HttpLegalRepository(this._api);

  final ApiClient _api;

  @override
  Future<LegalDocument> document(LegalDocumentType type) async {
    final json = await _api.get<Map<String, dynamic>>(
      '/legal/documents/${type.apiValue}',
    );
    return LegalDocument.fromJson(json);
  }

  @override
  Future<LegalStatus> status() async {
    final json = await _api.get<Map<String, dynamic>>('/users/me/legal-status');
    return LegalStatus.fromJson(json);
  }

  @override
  Future<LegalStatus> accept({
    required String termsVersion,
    required String privacyVersion,
    required String ageGroup,
    required bool guardianConfirmed,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/users/me/consents',
      data: <String, dynamic>{
        'terms_version': termsVersion,
        'privacy_version': privacyVersion,
        'age_group': ageGroup,
        'guardian_confirmed': guardianConfirmed,
        'platform': 'flutter',
      },
    );
    return LegalStatus.fromJson(json);
  }
}
