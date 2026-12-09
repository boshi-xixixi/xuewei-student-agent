"""集中导入所有模型，确保 Alembic 自动迁移能发现表。"""

from app.models.academic import Course, CourseSession, Holiday, Semester, SessionOverride
from app.models.account import EmailToken, WebPushSubscription
from app.models.analytics import AnalyticsEvent
from app.models.assistant import AssistantConversation, AssistantMessage
from app.models.base import Base
from app.models.ddl import Ddl
from app.models.email_code import EmailLoginCode
from app.models.exam import CourseGrade, Exam
from app.models.experiment import Experiment, ExperimentAssignment
from app.models.file_tool import FileJob
from app.models.legal import PendingObjectDeletion, RecordingConsent, UserConsent
from app.models.material import CourseMaterial, MaterialChunk
from app.models.notice import Notice, NoticeItem
from app.models.notification import AdminAuditLog, Feedback, Notification, Rule, SystemFlag
from app.models.ops import ErrorLog
from app.models.question import Question, QuestionMedia
from app.models.recording import (
    DailyUsage,
    Minute,
    Recording,
    RecordingChunk,
    TranscriptSegment,
)
from app.models.review import ReviewCard, ReviewLog
from app.models.study import FocusSession, StudyPlan, StudyPlanItem, TaskSubtask
from app.models.user import AuthSession, DeviceToken, User, UserProfile

__all__ = [
    "AdminAuditLog",
    "AnalyticsEvent",
    "AuthSession",
    "AssistantConversation",
    "AssistantMessage",
    "Base",
    "Course",
    "CourseGrade",
    "CourseMaterial",
    "CourseSession",
    "DailyUsage",
    "Ddl",
    "DeviceToken",
    "EmailToken",
    "EmailLoginCode",
    "ErrorLog",
    "Exam",
    "Experiment",
    "ExperimentAssignment",
    "Feedback",
    "FileJob",
    "FocusSession",
    "Holiday",
    "MaterialChunk",
    "Minute",
    "Notice",
    "NoticeItem",
    "Notification",
    "PendingObjectDeletion",
    "Question",
    "QuestionMedia",
    "Recording",
    "RecordingChunk",
    "RecordingConsent",
    "ReviewCard",
    "ReviewLog",
    "Rule",
    "Semester",
    "SessionOverride",
    "StudyPlan",
    "StudyPlanItem",
    "SystemFlag",
    "TaskSubtask",
    "TranscriptSegment",
    "User",
    "UserConsent",
    "UserProfile",
    "WebPushSubscription",
]
