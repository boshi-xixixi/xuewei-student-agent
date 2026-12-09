"""应用配置：所有环境相关的值只从环境变量或 .env 读取。"""

from functools import lru_cache

from pydantic import Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """后端运行配置，字段名与 .env 中的大写变量一一对应。"""

    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    app_env: str = "development"
    app_debug: bool = True
    app_name: str = "学委"
    app_base_url: str = "http://127.0.0.1:8000"
    public_web_url: str = "http://127.0.0.1:8080"
    api_v1_prefix: str = "/api/v1"
    admin_prefix: str = "/api/admin"

    # 社区版仅提供法律文本模板；公开运营前必须由部署者填写真实主体和联系方式。
    legal_operator: str = ""
    legal_contact_email: str = ""
    legal_complaint_contact: str = ""
    legal_effective_date: str = "2026-12-09"

    database_url: str = "postgresql+asyncpg://xuewei:xuewei@127.0.0.1:5432/xuewei"
    redis_url: str = "redis://127.0.0.1:6379/0"

    jwt_secret: str = "dev-only-change-me-please-32-bytes"
    jwt_algorithm: str = "HS256"
    jwt_issuer: str = "xuewei-api"
    jwt_audience: str = "xuewei-client"
    jwt_access_minutes: int = 15
    jwt_refresh_days: int = 30

    rate_limit_enabled: bool = True
    app_timezone: str = "Asia/Shanghai"
    cors_origins: str = "http://localhost:5173,http://localhost:5174"

    default_daily_recording_minutes: int = 180
    default_daily_push_limit: int = 3
    default_quiet_start: str = "22:30"
    default_quiet_end: str = "07:30"
    audio_retention_days: int = 90
    max_audio_upload_mb: int = Field(default=200, ge=1, le=1024)
    max_material_upload_mb: int = Field(default=50, ge=1, le=200)

    storage_backend: str = "local"
    local_storage_dir: str = "var/uploads"
    tos_endpoint_url: str = "https://tos-cn-beijing.volces.com"
    tos_region: str = "cn-beijing"
    tos_bucket: str = ""
    tos_access_key_id: str = ""
    tos_secret_access_key: str = ""

    ark_base_url: str = "https://ark.cn-beijing.volces.com/api/plan/v3"
    ark_api_key: str = ""
    ark_llm_model: str = "doubao-seed-2.1-pro"
    ark_vision_model: str = "doubao-seed-2.1-pro"
    ark_timeout_seconds: float = 60.0
    image_max_bytes: int = 10 * 1024 * 1024
    asr_provider: str = "disabled"
    asr_ws_url: str = "wss://openspeech.bytedance.com/api/v3/plan/sauc/bigmodel_async"
    asr_api_key: str = ""
    asr_resource_id: str = "volc.seedasr.sauc.duration"
    asr_model: str = "bigmodel"
    asr_batch_enabled: bool = True
    asr_batch_max_duration_seconds: int = Field(default=14400, ge=60, le=43200)

    ark_embedding_model: str = "doubao-embedding-vision-251215"
    ark_embedding_path: str = "/embeddings/multimodal"
    embedding_dimensions: int = Field(default=1024, ge=64, le=4096)
    rag_similarity_threshold: float = Field(default=0.78, ge=0.0, le=2.0)
    rag_chunk_size: int = Field(default=1000, ge=300, le=4000)
    rag_chunk_overlap: int = Field(default=120, ge=0, le=1000)

    arq_enabled: bool = True
    push_provider: str = "disabled"
    jpush_app_key: str = ""
    jpush_master_secret: str = ""
    jpush_receipt_secret: str = ""
    jpush_apns_production: bool | None = None

    # 邮件通道：disabled、smtp 或 wecom_exmail；默认不连接任何外部邮件服务。
    email_provider: str = "disabled"
    smtp_host: str = ""
    smtp_port: int = 465
    smtp_username: str = ""
    smtp_password: str = ""
    smtp_from_email: str = ""
    smtp_from_name: str = "学委"
    smtp_use_ssl: bool = True
    wecom_corp_id: str = ""
    wecom_mail_secret: str = ""
    wecom_mail_from: str = ""
    email_token_ttl_minutes: int = 30
    email_code_ttl_minutes: int = Field(default=5, ge=1, le=15)
    email_code_resend_seconds: int = Field(default=60, ge=10, le=600)
    email_verification_required: bool = False

    webpush_vapid_public_key: str = ""
    webpush_vapid_private_key: str = ""
    webpush_vapid_subject: str = "mailto:admin@xuewei.local"

    @model_validator(mode="after")
    def validate_production_secrets(self):
        """生产/预发布环境禁止使用公开的开发默认密钥，避免伪造令牌和数据库风险。"""
        if self.app_env not in {"production", "staging"}:
            return self
        if (
            self.jwt_secret
            in {
                "dev-only-change-me-please-32-bytes",
                "test-secret-with-at-least-32-characters",
            }
            or len(self.jwt_secret) < 32
        ):
            raise ValueError("生产环境必须设置至少 32 位的随机 JWT_SECRET")
        if any(
            marker in self.database_url
            for marker in (
                "xuewei_dev_2026",
                "xuewei:xuewei@",
                "xuewei_test_password",
                "replace-with",
            )
        ):
            raise ValueError("生产环境不得使用公开的开发数据库默认口令或占位密码")
        return self

    @property
    def cors_origin_list(self) -> list[str]:
        """把逗号分隔的允许来源转换为列表，避免为简单配置引入 JSON 转义。"""
        return [item.strip() for item in self.cors_origins.split(",") if item.strip()]

    @property
    def ai_configured(self) -> bool:
        """判断文本模型是否具备最基本的调用条件。"""
        return bool(self.ark_api_key and self.ark_base_url and self.ark_llm_model)

    @property
    def is_production(self) -> bool:
        """判断是否生产环境，用于隐藏调试信息和强制安全检查。"""
        return self.app_env == "production"


@lru_cache
def get_settings() -> Settings:
    """缓存配置对象，避免每个请求重复读取环境文件。"""
    return Settings()


settings = get_settings()
