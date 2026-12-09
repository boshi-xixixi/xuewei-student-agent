"""考试安排与成绩业务逻辑；所有数据库访问都强制限定 user_id。"""

from datetime import datetime
from decimal import Decimal
from typing import Any
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import now_utc
from app.models.academic import Course, Semester
from app.models.ddl import Ddl
from app.models.exam import CourseGrade, Exam
from app.modules.exam.grades import calculate_summary, get_gpa_rule, is_score_passed
from app.schemas.exam import ExamCreate, ExamOut, ExamUpdate, GradeCreate, GradeOut, GradeUpdate


def _ensure_aware(value: datetime | None, field_name: str) -> None:
    """拒绝不带时区的时间，避免把本地时间误当 UTC 或服务器时间。"""
    if value is not None and value.tzinfo is None:
        raise AppError("TIMEZONE_REQUIRED", f"{field_name} 必须包含时区")


async def _get_course(db: AsyncSession, user_id: UUID, course_id: UUID) -> Course:
    """读取本人课程；他人课程与不存在的课程统一返回 404。"""
    return await get_owned_or_404(db, Course, course_id, user_id)


async def _validate_semester(
    db: AsyncSession,
    user_id: UUID,
    semester_id: UUID | None,
    course: Course,
) -> UUID:
    """校验学期归属及课程一致性；未传学期时使用课程当前学期。"""
    effective_id = semester_id or course.semester_id
    semester = await get_owned_or_404(db, Semester, effective_id, user_id)
    if semester.id != course.semester_id:
        raise AppError("SEMESTER_MISMATCH", "课程与学期不匹配")
    return semester.id


async def _validate_ddl(
    db: AsyncSession, user_id: UUID, ddl_id: UUID | None, course_id: UUID
) -> None:
    """校验可选 DDL 归属；若 DDL 已关联课程，则不能挂到另一门课。"""
    if ddl_id is None:
        return
    ddl = await get_owned_or_404(db, Ddl, ddl_id, user_id)
    if ddl.course_id is not None and ddl.course_id != course_id:
        raise AppError("DDL_COURSE_MISMATCH", "关联 DDL 不属于当前课程")


async def _validate_exam_link(
    db: AsyncSession,
    user_id: UUID,
    exam_id: UUID | None,
    course_id: UUID,
    semester_id: UUID,
) -> None:
    """校验成绩关联的考试属于本人，且课程、学期与成绩一致。"""
    if exam_id is None:
        return
    exam = await get_owned_or_404(db, Exam, exam_id, user_id)
    if exam.course_id != course_id:
        raise AppError("EXAM_COURSE_MISMATCH", "关联考试不属于当前课程")
    if exam.semester_id != semester_id:
        raise AppError("EXAM_SEMESTER_MISMATCH", "关联考试与学期不一致")


def _automatic_passed(score: Decimal) -> bool:
    """按当前默认 4.0 规则的及格线判定；用户显式 is_passed 优先。"""
    rule = get_gpa_rule(4.0)
    return is_score_passed(score, rule["pass_score"])


def _validate_exam_time(start_at: datetime, end_at: datetime | None) -> None:
    """保证考试结束时间（如有）严格晚于开始时间。"""
    if end_at is not None and end_at <= start_at:
        raise AppError("INVALID_EXAM_TIME", "end_at 必须晚于 start_at")


async def _course_name_map(
    db: AsyncSession, user_id: UUID, course_ids: set[UUID]
) -> dict[UUID, str]:
    """批量查询课程名，避免列表序列化产生 N+1 查询。"""
    if not course_ids:
        return {}
    courses = await db.scalars(
        select(Course).where(Course.user_id == user_id, Course.id.in_(course_ids))
    )
    return {course.id: course.name for course in courses}


def _exam_out(exam: Exam, course_name: str | None = None) -> ExamOut:
    """把考试 ORM 对象转换为可 JSON 序列化的输出模型。"""
    return ExamOut.model_validate(exam).model_copy(update={"course_name": course_name})


def _grade_out(grade: CourseGrade, course_name: str | None = None) -> GradeOut:
    """把成绩 ORM 对象转换为输出模型，Decimal 由 Schema 统一序列化。"""
    return GradeOut.model_validate(grade).model_copy(update={"course_name": course_name})


async def create_exam(db: AsyncSession, user_id: UUID, data: ExamCreate) -> ExamOut:
    """创建考试，并校验课程、学期和可选 DDL 的归属与一致性。"""
    _ensure_aware(data.start_at, "start_at")
    _ensure_aware(data.end_at, "end_at")
    _validate_exam_time(data.start_at, data.end_at)
    course = await _get_course(db, user_id, data.course_id)
    semester_id = await _validate_semester(db, user_id, data.semester_id, course)
    await _validate_ddl(db, user_id, data.ddl_id, course.id)

    values = data.model_dump(exclude={"semester_id", "course_id"})
    confirmed_at = now_utc() if data.confirmation_status == "confirmed" else None
    exam = Exam(
        user_id=user_id,
        course_id=course.id,
        semester_id=semester_id,
        confirmed_at=confirmed_at,
        **values,
    )
    db.add(exam)
    await db.commit()
    await db.refresh(exam)
    return _exam_out(exam, course.name)


async def list_exams(
    db: AsyncSession,
    user_id: UUID,
    *,
    course_id: UUID | None = None,
    semester_id: UUID | None = None,
    status: str | None = None,
    confirmation_status: str | None = None,
    start_after: datetime | None = None,
    start_before: datetime | None = None,
    limit: int = 100,
) -> list[ExamOut]:
    """按条件列出本人考试；开始时间升序，最多返回 limit 条。"""
    _ensure_aware(start_after, "start_after")
    _ensure_aware(start_before, "start_before")
    stmt = select(Exam).where(Exam.user_id == user_id)
    if course_id is not None:
        await _get_course(db, user_id, course_id)
        stmt = stmt.where(Exam.course_id == course_id)
    if semester_id is not None:
        await get_owned_or_404(db, Semester, semester_id, user_id)
        stmt = stmt.where(Exam.semester_id == semester_id)
    if status and status != "all":
        stmt = stmt.where(Exam.status == status)
    if confirmation_status and confirmation_status != "all":
        stmt = stmt.where(Exam.confirmation_status == confirmation_status)
    if start_after is not None:
        stmt = stmt.where(Exam.start_at >= start_after)
    if start_before is not None:
        stmt = stmt.where(Exam.start_at <= start_before)
    stmt = stmt.order_by(Exam.start_at, Exam.created_at).limit(limit)
    exams = list(await db.scalars(stmt))
    names = await _course_name_map(db, user_id, {exam.course_id for exam in exams})
    return [_exam_out(exam, names.get(exam.course_id)) for exam in exams]


async def get_exam(db: AsyncSession, user_id: UUID, exam_id: UUID) -> ExamOut:
    """读取本人考试详情，他人资源返回 404。"""
    exam = await get_owned_or_404(db, Exam, exam_id, user_id)
    course = await db.scalar(
        select(Course).where(Course.id == exam.course_id, Course.user_id == user_id)
    )
    return _exam_out(exam, course.name if course else None)


async def update_exam(db: AsyncSession, user_id: UUID, exam_id: UUID, data: ExamUpdate) -> ExamOut:
    """局部更新考试；跨课程修改时自动采用新课程学期并重新校验关联。"""
    exam = await get_owned_or_404(db, Exam, exam_id, user_id)
    values = data.model_dump(exclude_unset=True)
    for required_field in ("course_id", "title", "start_at", "confirmation_status", "status"):
        if required_field in values and values[required_field] is None:
            raise AppError("VALIDATION_ERROR", f"{required_field} 不能为 null", 422)

    new_course_id = values.get("course_id") or exam.course_id
    course = await _get_course(db, user_id, new_course_id)
    if "course_id" in values:
        if "semester_id" not in values or values.get("semester_id") is None:
            values["semester_id"] = course.semester_id
        if "ddl_id" not in values and exam.ddl_id is not None:
            # 换课后旧 DDL 很可能属于原课程；未显式提供时解除旧关联。
            values["ddl_id"] = None

    await _validate_semester(db, user_id, values.get("semester_id"), course)

    if "ddl_id" in values:
        await _validate_ddl(db, user_id, values["ddl_id"], course.id)

    effective_start = values.get("start_at", exam.start_at)
    effective_end = values.get("end_at", exam.end_at)
    _ensure_aware(effective_start, "start_at")
    _ensure_aware(effective_end, "end_at")
    _validate_exam_time(effective_start, effective_end)

    new_confirmation = values.get("confirmation_status")
    if new_confirmation == "confirmed" and exam.confirmation_status != "confirmed":
        exam.confirmed_at = now_utc()
    elif new_confirmation == "pending":
        exam.confirmed_at = None

    # 所有校验通过后再统一修改 ORM，避免中途异常留下未提交的脏状态。
    for field, value in values.items():
        setattr(exam, field, value)

    await db.commit()
    await db.refresh(exam)
    return _exam_out(exam, course.name)


async def delete_exam(db: AsyncSession, user_id: UUID, exam_id: UUID) -> None:
    """删除考试；关联成绩的 exam_id 由外键置空，不删除历史成绩。"""
    exam = await get_owned_or_404(db, Exam, exam_id, user_id)
    await db.delete(exam)
    await db.commit()


async def list_upcoming_exam_details(
    db: AsyncSession,
    user_id: UUID,
    *,
    start_after: datetime | None = None,
    start_before: datetime | None = None,
    limit: int = 100,
) -> list[ExamOut]:
    """供通知 scheduler 调用：返回已确认且未取消的未来考试详情。

    scheduler 可按 3 天/1 天提醒窗口传入 start_after/start_before。返回项带有
    ddl_id，调用方可据此跳过同一考试 DDL 的重复提醒；本函数不创建通知、不绕过
    既有频控，也不修改 scheduler。
    """
    current = now_utc()
    return await list_exams(
        db,
        user_id,
        status="scheduled",
        confirmation_status="confirmed",
        start_after=start_after or current,
        start_before=start_before,
        limit=limit,
    )


async def create_grade(db: AsyncSession, user_id: UUID, data: GradeCreate) -> GradeOut:
    """录入成绩；同一课程允许创建多条记录，不按课程或批次去重。"""
    course = await _get_course(db, user_id, data.course_id)
    semester_id = await _validate_semester(db, user_id, data.semester_id, course)
    await _validate_exam_link(db, user_id, data.exam_id, course.id, semester_id)
    recorded_at = data.recorded_at or now_utc()
    _ensure_aware(recorded_at, "recorded_at")

    values = data.model_dump(exclude={"semester_id", "course_id", "recorded_at"})
    if values.get("is_passed") is None:
        values["is_passed"] = _automatic_passed(values["score"])
    grade = CourseGrade(
        user_id=user_id,
        course_id=course.id,
        semester_id=semester_id,
        recorded_at=recorded_at,
        **values,
    )
    db.add(grade)
    await db.commit()
    await db.refresh(grade)
    return _grade_out(grade, course.name)


async def list_grades(
    db: AsyncSession,
    user_id: UUID,
    *,
    course_id: UUID | None = None,
    semester_id: UUID | None = None,
    grade_type: str | None = None,
    limit: int = 200,
) -> list[GradeOut]:
    """按学期、课程或成绩类型列出本人成绩，按录入时间倒序。"""
    stmt = select(CourseGrade).where(CourseGrade.user_id == user_id)
    if course_id is not None:
        await _get_course(db, user_id, course_id)
        stmt = stmt.where(CourseGrade.course_id == course_id)
    if semester_id is not None:
        await get_owned_or_404(db, Semester, semester_id, user_id)
        stmt = stmt.where(CourseGrade.semester_id == semester_id)
    if grade_type and grade_type != "all":
        stmt = stmt.where(CourseGrade.grade_type == grade_type)
    stmt = stmt.order_by(CourseGrade.recorded_at.desc(), CourseGrade.created_at.desc()).limit(limit)
    grades = list(await db.scalars(stmt))
    names = await _course_name_map(db, user_id, {grade.course_id for grade in grades})
    return [_grade_out(grade, names.get(grade.course_id)) for grade in grades]


async def get_grade(db: AsyncSession, user_id: UUID, grade_id: UUID) -> GradeOut:
    """读取单条本人成绩，他人资源统一 404。"""
    grade = await get_owned_or_404(db, CourseGrade, grade_id, user_id)
    course = await db.scalar(
        select(Course).where(Course.id == grade.course_id, Course.user_id == user_id)
    )
    return _grade_out(grade, course.name if course else None)


async def update_grade(
    db: AsyncSession, user_id: UUID, grade_id: UUID, data: GradeUpdate
) -> GradeOut:
    """局部更新成绩；分数变化且未显式传通过状态时，按默认及格线重算。"""
    grade = await get_owned_or_404(db, CourseGrade, grade_id, user_id)
    values = data.model_dump(exclude_unset=True)
    for required_field in ("course_id", "score", "credits", "grade_type", "recorded_at"):
        if required_field in values and values[required_field] is None:
            raise AppError("VALIDATION_ERROR", f"{required_field} 不能为 null", 422)

    new_course_id = values.get("course_id") or grade.course_id
    course = await _get_course(db, user_id, new_course_id)
    if "course_id" in values:
        if "semester_id" not in values or values.get("semester_id") is None:
            values["semester_id"] = course.semester_id
        if "exam_id" not in values and grade.exam_id is not None:
            # 换课后不能保留原课程的考试关联；显式传 exam_id 时会重新校验。
            values["exam_id"] = None

    semester_id = await _validate_semester(db, user_id, values.get("semester_id"), course)

    if "exam_id" in values:
        await _validate_exam_link(db, user_id, values["exam_id"], course.id, semester_id)

    if values.get("recorded_at") is not None:
        _ensure_aware(values["recorded_at"], "recorded_at")

    if values.get("is_passed") is None and ("score" in values or "is_passed" in values):
        effective_score = values.get("score", grade.score)
        values["is_passed"] = _automatic_passed(effective_score)

    # 所有校验通过后再统一修改成绩，避免异常路径产生部分更新。
    for field, value in values.items():
        setattr(grade, field, value)

    await db.commit()
    await db.refresh(grade)
    return _grade_out(grade, course.name)


async def delete_grade(db: AsyncSession, user_id: UUID, grade_id: UUID) -> None:
    """删除一条成绩；下一次汇总查询会立即反映删除结果。"""
    grade = await get_owned_or_404(db, CourseGrade, grade_id, user_id)
    await db.delete(grade)
    await db.commit()


async def summarize_grades(db: AsyncSession, user_id: UUID) -> dict[str, Any]:
    """供周报复用的累计成绩汇总，固定使用默认 4.0 规则。"""
    return await get_grade_summary(db, user_id)


async def get_grade_summary(
    db: AsyncSession,
    user_id: UUID,
    *,
    semester_id: UUID | None = None,
    scale: float = 4.0,
) -> dict[str, Any]:
    """实时聚合学期或累计成绩，不保存汇总快照，因此修改后无需额外刷新。"""
    if semester_id is not None:
        await get_owned_or_404(db, Semester, semester_id, user_id)
    if scale not in {4.0, 5.0}:
        raise AppError("GPA_SCALE_UNSUPPORTED", "仅支持 4.0 或 5.0 分制", 400)
    rule = get_gpa_rule(scale)
    stmt = select(CourseGrade).where(CourseGrade.user_id == user_id)
    if semester_id is not None:
        stmt = stmt.where(CourseGrade.semester_id == semester_id)
    stmt = stmt.order_by(CourseGrade.recorded_at, CourseGrade.created_at)
    grades = list(await db.scalars(stmt))
    return calculate_summary(grades, rule, semester_id=semester_id)
