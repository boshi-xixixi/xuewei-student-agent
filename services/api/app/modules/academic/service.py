"""校历、课表和调课业务；所有查询均限定当前用户。"""

from datetime import date, datetime, time

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.deps import get_owned_or_404
from app.core.errors import AppError
from app.core.time import local_now, to_local
from app.models.academic import Course, CourseSession, Holiday, Semester, SessionOverride
from app.modules.academic.rules import (
    effective_weekday,
    session_matches_week,
    teaching_week,
    week_date_range,
    week_parity,
)
from app.schemas.academic import (
    CourseCreate,
    CourseOccurrence,
    CourseUpdate,
    DaySchedule,
    OverrideCreate,
    SemesterCreate,
    SemesterUpdate,
    SessionCreate,
    SessionUpdate,
)


async def get_current_semester(db: AsyncSession, user_id) -> Semester | None:
    """优先取标记为当前的学期；否则取包含今天的学期，避免多学期时误算。"""
    today = local_now().date()
    semester = await db.scalar(
        select(Semester).where(Semester.user_id == user_id, Semester.is_current.is_(True))
    )
    if semester:
        return semester
    return await db.scalar(
        select(Semester)
        .where(
            Semester.user_id == user_id,
            Semester.start_date <= today,
            Semester.end_date >= today,
        )
        .order_by(Semester.start_date.desc())
    )


async def get_semester(db: AsyncSession, user_id, semester_id) -> Semester:
    """读取属于当前用户的学期。"""
    return await get_owned_or_404(db, Semester, semester_id, user_id)


async def create_semester(db: AsyncSession, user_id, data: SemesterCreate) -> Semester:
    """创建学期；total_weeks 未填时按起止日期自然周数计算。"""
    total_weeks = data.total_weeks or (data.end_date - data.start_date).days // 7 + 1
    if total_weeks < 1 or total_weeks > 40:
        raise AppError("INVALID_SEMESTER_WEEKS", "学期周数需在 1~40 之间")
    if data.is_current:
        await _clear_current_semesters(db, user_id)
    semester = Semester(
        user_id=user_id, **data.model_dump(exclude={"total_weeks"}), total_weeks=total_weeks
    )
    db.add(semester)
    await db.commit()
    await db.refresh(semester)
    return semester


async def update_semester(db: AsyncSession, user_id, semester_id, data: SemesterUpdate) -> Semester:
    """局部更新学期；修改起点后教学周会整体重算，需客户端提示用户核对。"""
    semester = await get_semester(db, user_id, semester_id)
    values = data.model_dump(exclude_unset=True)
    if values.get("is_current"):
        await _clear_current_semesters(db, user_id)
    for field, value in values.items():
        setattr(semester, field, value)
    if semester.end_date < semester.start_date:
        raise AppError("INVALID_SEMESTER_DATE", "结束日期不能早于开始日期")
    if semester.start_date.weekday() != 0:
        raise AppError("INVALID_SEMESTER_START", "学期开始日期必须是第一周周一")
    await db.commit()
    await db.refresh(semester)
    return semester


async def _clear_current_semesters(db: AsyncSession, user_id) -> None:
    """取消其他学期的当前标记，保证同一用户最多一个当前学期。"""
    semesters = (
        await db.scalars(
            select(Semester).where(Semester.user_id == user_id, Semester.is_current.is_(True))
        )
    ).all()
    for item in semesters:
        item.is_current = False


async def list_holidays(db: AsyncSession, user_id, semester_id) -> list[Holiday]:
    """列出学期内节假日与调休日。"""
    await get_semester(db, user_id, semester_id)
    return list(
        await db.scalars(
            select(Holiday).where(Holiday.semester_id == semester_id).order_by(Holiday.date)
        )
    )


async def create_holiday(db: AsyncSession, user_id, semester_id, data) -> Holiday:
    """新增或更新同一天的节假日配置，重复导入时幂等。"""
    semester = await get_semester(db, user_id, semester_id)
    if not semester.start_date <= data.date <= semester.end_date:
        raise AppError("HOLIDAY_OUT_OF_SEMESTER", "日期不在当前学期范围内")
    holiday = await db.scalar(
        select(Holiday).where(Holiday.semester_id == semester_id, Holiday.date == data.date)
    )
    if holiday is None:
        holiday = Holiday(semester_id=semester_id, **data.model_dump())
        db.add(holiday)
    else:
        for field, value in data.model_dump().items():
            setattr(holiday, field, value)
    await db.commit()
    await db.refresh(holiday)
    return holiday


async def delete_holiday(db: AsyncSession, user_id, semester_id, holiday_id) -> None:
    """删除节假日配置。"""
    await get_semester(db, user_id, semester_id)
    holiday = await db.scalar(
        select(Holiday).where(Holiday.id == holiday_id, Holiday.semester_id == semester_id)
    )
    if holiday is None:
        raise AppError("HOLIDAY_NOT_FOUND", "节假日不存在", 404)
    await db.delete(holiday)
    await db.commit()


async def create_course(db: AsyncSession, user_id, data: CourseCreate) -> Course:
    """在本人学期下创建课程，禁止把课程挂到他人学期。"""
    await get_semester(db, user_id, data.semester_id)
    course = Course(user_id=user_id, **data.model_dump())
    db.add(course)
    await db.commit()
    await db.refresh(course)
    return course


async def list_courses(
    db: AsyncSession, user_id, semester_id=None, include_archived=False
) -> list[Course]:
    """列出课程，可按学期过滤；默认不返回归档课程。"""
    stmt = select(Course).where(Course.user_id == user_id)
    if semester_id:
        await get_semester(db, user_id, semester_id)
        stmt = stmt.where(Course.semester_id == semester_id)
    if not include_archived:
        stmt = stmt.where(Course.archived.is_(False))
    return list(await db.scalars(stmt.order_by(Course.created_at)))


async def update_course(db: AsyncSession, user_id, course_id, data: CourseUpdate) -> Course:
    """修改课程信息。"""
    course = await get_owned_or_404(db, Course, course_id, user_id)
    for field, value in data.model_dump(exclude_unset=True).items():
        setattr(course, field, value)
    await db.commit()
    await db.refresh(course)
    return course


async def create_session(db: AsyncSession, user_id, data: SessionCreate) -> CourseSession:
    """给本人课程添加周课次。"""
    if data.course_id is None:
        raise AppError("COURSE_REQUIRED", "课次必须关联课程")
    course = await get_owned_or_404(db, Course, data.course_id, user_id)
    session = CourseSession(
        user_id=user_id, **data.model_dump(exclude={"course_id"}), course_id=course.id
    )
    db.add(session)
    await db.commit()
    await db.refresh(session)
    return session


async def update_session(
    db: AsyncSession, user_id, session_id, data: SessionUpdate
) -> CourseSession:
    """修改周课次模板。"""
    session = await get_owned_or_404(db, CourseSession, session_id, user_id)
    values = data.model_dump(exclude_unset=True)
    for field, value in values.items():
        setattr(session, field, value)
    if session.period_end < session.period_start:
        raise AppError("INVALID_PERIODS", "结束节次不能小于开始节次")
    if session.valid_to_week and session.valid_to_week < session.valid_from_week:
        raise AppError("INVALID_WEEK_RANGE", "结束周不能小于开始周")
    await db.commit()
    await db.refresh(session)
    return session


async def delete_session(db: AsyncSession, user_id, session_id) -> None:
    """删除周课次模板；已有调课记录中的 session_id 会置空。"""
    session = await get_owned_or_404(db, CourseSession, session_id, user_id)
    await db.delete(session)
    await db.commit()


async def create_override(
    db: AsyncSession, user_id, data: OverrideCreate
) -> tuple[SessionOverride, list[dict]]:
    """保存单次调课并检测目标日冲突；冲突不阻止保存，但会明确返回。"""
    course_id = data.course_id
    if data.session_id:
        session = await get_owned_or_404(db, CourseSession, data.session_id, user_id)
        course_id = session.course_id
    if course_id is None:
        raise AppError("COURSE_REQUIRED", "新增课程安排必须提供 course_id")
    await get_owned_or_404(db, Course, course_id, user_id)
    override = SessionOverride(
        user_id=user_id, course_id=course_id, **data.model_dump(exclude={"course_id"})
    )
    db.add(override)
    await db.commit()
    await db.refresh(override)
    target_date = data.new_date if data.action in {"move", "add"} else None
    conflicts: list[dict] = []
    if target_date:
        schedule = await get_day_schedule(db, user_id, target_date)
        course_id_text = str(override.course_id)
        conflicts = [
            item for item in schedule.conflicts if course_id_text in item.get("course_ids", [])
        ]
    return override, conflicts


async def get_day_schedule(db: AsyncSession, user_id, day: date) -> DaySchedule:
    """计算某一天的真实课表，合并节假日、单双周、取消/移动/新增和冲突。"""
    semester = await get_current_semester(db, user_id)
    if semester is None:
        return DaySchedule(
            date=day,
            weekday=day.isoweekday(),
            teaching_week=None,
            week_type=None,
            effective_weekday=day.isoweekday(),
            setup_required=True,
            courses=[],
            conflicts=[],
        )
    week = teaching_week(day, semester)
    parity = week_parity(week)
    holiday = await db.scalar(
        select(Holiday).where(Holiday.semester_id == semester.id, Holiday.date == day)
    )
    effective_weekday_value = effective_weekday(day, holiday)

    courses = {
        course.id: course
        for course in await db.scalars(
            select(Course).where(Course.user_id == user_id, Course.semester_id == semester.id)
        )
    }
    sessions = list(
        await db.scalars(
            select(CourseSession).where(
                CourseSession.user_id == user_id,
                CourseSession.weekday == effective_weekday_value,
            )
        )
    )
    overrides = list(
        await db.scalars(
            select(SessionOverride).where(
                SessionOverride.user_id == user_id,
                (SessionOverride.date == day) | (SessionOverride.new_date == day),
            )
        )
    )
    by_session: dict = {}
    added: list[CourseOccurrence] = []
    for session in sessions:
        if session.course_id not in courses:
            continue
        if not session_matches_week(
            week,
            session.week_type,
            session.valid_from_week,
            session.valid_to_week,
            session.week_numbers,
        ):
            continue
        by_session[session.id] = _occurrence_from_session(session, courses[session.course_id], day)

    for override in overrides:
        course = courses.get(override.course_id)
        if course is None:
            continue
        if (
            override.date == day
            and override.action in {"cancel", "move"}
            and override.session_id in by_session
        ):
            occurrence = by_session[override.session_id]
            occurrence.status = "cancelled" if override.action == "cancel" else "moved"
            occurrence.changed = True
            occurrence.override_id = override.id
            occurrence.change_note = (
                "已停课" if override.action == "cancel" else f"调至 {override.new_date}"
            )
        if override.new_date == day and override.action in {"move", "add"}:
            base = by_session.get(override.session_id) if override.session_id else None
            start_period = override.new_period_start or (base.period_start if base else 1)
            end_period = override.new_period_end or (base.period_end if base else start_period)
            occurrence = CourseOccurrence(
                occurrence_key=f"override:{override.id}",
                session_id=override.session_id,
                override_id=override.id,
                course_id=course.id,
                course_name=course.name,
                teacher=course.teacher,
                room=override.new_room or (base.room if base else course.room),
                color=course.color,
                weekday=effective_weekday_value,
                date=day,
                period_start=start_period,
                period_end=end_period,
                start_time=override.new_start_time or (base.start_time if base else None),
                end_time=override.new_end_time or (base.end_time if base else None),
                changed=True,
                change_note="调课" if override.action == "move" else "新增课程",
                recording_enabled=course.recording_enabled,
            )
            added.append(occurrence)

    occurrences = list(by_session.values()) + added
    occurrences = [
        item for item in occurrences if item.status not in {"cancelled", "moved"} or item.changed
    ]
    occurrences.sort(
        key=lambda item: (item.start_time or time.min, item.period_start, item.course_name)
    )
    _apply_ongoing_status(occurrences, day)
    conflicts = detect_conflicts(occurrences)
    return DaySchedule(
        date=day,
        weekday=day.isoweekday(),
        teaching_week=week,
        week_type=parity,
        is_holiday=bool(holiday and holiday.type == "holiday"),
        holiday_name=holiday.name if holiday else None,
        effective_weekday=effective_weekday_value,
        courses=occurrences,
        conflicts=conflicts,
    )


def _occurrence_from_session(session: CourseSession, course: Course, day: date) -> CourseOccurrence:
    """把周课次模板转换为某一天的课程实例。"""
    return CourseOccurrence(
        occurrence_key=f"session:{session.id}",
        session_id=session.id,
        course_id=course.id,
        course_name=course.name,
        teacher=course.teacher,
        room=session.room_override or course.room,
        color=course.color,
        weekday=session.weekday,
        date=day,
        period_start=session.period_start,
        period_end=session.period_end,
        start_time=session.start_time,
        end_time=session.end_time,
        recording_enabled=course.recording_enabled,
    )


def _apply_ongoing_status(occurrences: list[CourseOccurrence], day: date) -> None:
    """按本地当前时间标记正在进行/已结束；查询历史日期时全部保持 ended 由前端按需处理。"""
    now = local_now()
    if to_local(datetime.combine(day, time.min, tzinfo=now.tzinfo)).date() != now.date():
        return
    current = now.time().replace(tzinfo=None)
    for item in occurrences:
        if item.status != "scheduled" or not item.start_time or not item.end_time:
            continue
        if item.start_time <= current < item.end_time:
            item.status = "ongoing"
        elif current >= item.end_time:
            item.status = "ended"


def detect_conflicts(occurrences: list[CourseOccurrence]) -> list[dict]:
    """两两检测有效课程的时间冲突；取消/已移走的课不参与。"""
    active = [item for item in occurrences if item.status not in {"cancelled", "moved"}]
    conflicts: list[dict] = []
    for index, first in enumerate(active):
        for second in active[index + 1 :]:
            overlap = False
            if first.start_time and first.end_time and second.start_time and second.end_time:
                overlap = first.start_time < second.end_time and second.start_time < first.end_time
            else:
                overlap = not (
                    first.period_end < second.period_start or second.period_end < first.period_start
                )
            if overlap:
                conflicts.append(
                    {
                        "course_ids": [str(first.course_id), str(second.course_id)],
                        "course_names": [first.course_name, second.course_name],
                        "message": f"{first.course_name} 与 {second.course_name} 时间重叠",
                    }
                )
    return conflicts


async def import_timetable(db: AsyncSession, user_id, data) -> tuple[list[Course], int]:
    """事务内批量创建课程与课次；任一课程学期不一致则整体回滚。"""
    await get_semester(db, user_id, data.semester_id)
    created: list[Course] = []
    session_count = 0
    for item in data.courses:
        if item.semester_id != data.semester_id:
            raise AppError("SEMESTER_MISMATCH", "批量导入中的课程必须属于同一学期")
        values = item.model_dump(exclude={"sessions"})
        course = Course(user_id=user_id, **values)
        db.add(course)
        await db.flush()
        for session_data in item.sessions:
            payload = session_data.model_dump(exclude={"course_id"})
            db.add(CourseSession(user_id=user_id, course_id=course.id, **payload))
            session_count += 1
        created.append(course)
    await db.commit()
    for course in created:
        await db.refresh(course)
    return created, session_count


async def get_week_schedule(db: AsyncSession, user_id, week: int | None):
    """获取整周课表；week 为空时使用当前教学周。"""
    from app.schemas.academic import WeekSchedule

    semester = await get_current_semester(db, user_id)
    if semester is None:
        raise AppError("SEMESTER_REQUIRED", "请先创建学期并导入课表", 409)
    if week is None:
        current = teaching_week(local_now().date(), semester)
        if current is None:
            raise AppError("NOT_IN_SEMESTER", "今天不在学期范围内，请指定教学周", 400)
        week = current
    start, end = week_date_range(semester, week)
    days = []
    for offset in range(7):
        days.append(
            await get_day_schedule(db, user_id, start.fromordinal(start.toordinal() + offset))
        )
    return WeekSchedule(week=week, start_date=start, end_date=end, days=days)
