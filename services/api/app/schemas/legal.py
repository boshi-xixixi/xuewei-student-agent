"""法律文档、协议确认与录音授权契约。"""

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field, model_validator


class LegalSectionOut(BaseModel):
    """法律文档的一节；正文和条目均由后端统一提供。"""

    heading: str
    paragraphs: list[str] = Field(default_factory=list)
    bullets: list[str] = Field(default_factory=list)


class LegalDocumentOut(BaseModel):
    """可公开读取的法律文档版本。"""

    document_type: Literal["terms", "privacy"]
    title: str
    version: str
    effective_date: str
    updated_at: datetime | None = None
    sections: list[LegalSectionOut]


class ConsentStatusOut(BaseModel):
    """当前用户对最新协议的确认状态。"""

    required_versions: dict[str, str]
    accepted: dict[str, bool]
    needs_acceptance: bool
    latest_age_group: str | None = None


class ConsentAcceptRequest(BaseModel):
    """一次提交两份协议确认及年龄段，不收集身份号码。"""

    terms_version: str = Field(min_length=1, max_length=40)
    privacy_version: str = Field(min_length=1, max_length=40)
    age_group: Literal["adult", "minor_14_17", "under_14"]
    guardian_confirmed: bool = False
    platform: str | None = Field(default=None, max_length=30)

    @model_validator(mode="after")
    def validate_guardian_confirmation(self):
        """未满 14 周岁必须明确监护人已同意，其他年龄段不强制该字段。"""
        if self.age_group == "under_14" and not self.guardian_confirmed:
            raise ValueError("未满 14 周岁须由监护人确认同意")
        return self


class RecordingAiConsentRequest(BaseModel):
    """事后补充语音识别或 AI 纪要处理授权。"""

    confirmed: bool
    privacy_version: str = Field(min_length=1, max_length=40)
