"""学习技能目录、结构化练习与后续复习卡草稿契约。"""

import uuid
from typing import Literal

from pydantic import BaseModel, Field

from app.schemas.assistant import AssistantHistoryMessage, AssistantSource

LearningSkillId = Literal["quiz", "feynman"]


class LearningSkillOut(BaseModel):
    """一个可被学生手动选择的学习方法流程。"""

    id: LearningSkillId
    name: str
    description: str
    method: str
    input_placeholder: str
    suggested_prompt: str
    version: str
    requires_course: bool = True


class LearningSkillRequest(BaseModel):
    """一次限定在本人课程课件范围内的学习技能请求。"""

    skill_id: LearningSkillId
    course_id: uuid.UUID
    question: str = Field(min_length=2, max_length=500)
    history: list[AssistantHistoryMessage] = Field(default_factory=list, max_length=6)
    material_ids: list[uuid.UUID] = Field(default_factory=list, max_length=5)
    question_count: int = Field(default=3, ge=1, le=5)


class QuizQuestionOut(BaseModel):
    """一道先回忆、后查看答案的课件自测题。"""

    id: str
    prompt: str
    answer: str
    explanation: str | None = None
    knowledge_point: str | None = None
    source_ref: str


class FeynmanGuideOut(BaseModel):
    """费曼讲解后的追问清单，不代替学生完成理解过程。"""

    concept: str
    checks: list[str] = Field(default_factory=list, max_length=5)
    follow_up_prompt: str | None = None


class LearningContentOut(BaseModel):
    """与具体技能对应的结构化学习内容；普通问答不会返回该字段。"""

    skill_id: LearningSkillId
    title: str
    instruction: str
    questions: list[QuizQuestionOut] = Field(default_factory=list)
    feynman: FeynmanGuideOut | None = None


class LearningSkillResponse(BaseModel):
    """技能回答、经校验的课件来源和可交互学习内容。"""

    answer: str
    sources: list[AssistantSource] = Field(default_factory=list)
    model: str
    skill_id: LearningSkillId
    course_id: uuid.UUID
    learning: LearningContentOut
