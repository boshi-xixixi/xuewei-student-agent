"""校历、课表与调课路由。"""

from datetime import date
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, Query, UploadFile, status

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.modules.academic import service
from app.schemas.academic import (
    CourseCreate,
    CourseOut,
    CourseUpdate,
    DaySchedule,
    HolidayCreate,
    HolidayOut,
    OverrideCreate,
    OverrideOut,
    OverrideResult,
    SemesterCreate,
    SemesterOut,
    SemesterUpdate,
    SessionCreate,
    SessionOut,
    SessionUpdate,
    TimetableImportRequest,
    TimetableImportResult,
    TimetableRecognizeResult,
    WeekSchedule,
)

router = APIRouter(tags=["校历与课表"])


@router.get("/semesters", response_model=list[SemesterOut], summary="我的学期列表")
async def list_semesters(user: CurrentUser, db=Depends(get_db)):
    """返回当前用户全部学期，按开始日期倒序由调用方需要时再排序。"""
    from sqlalchemy import select

    from app.models.academic import Semester

    return list((await db.scalars(select(Semester).where(Semester.user_id == user.id))).all())


@router.post("/semesters", response_model=SemesterOut, status_code=201, summary="创建学期")
async def create_semester(data: SemesterCreate, user: CurrentUser, db=Depends(get_db)):
    """学期开始日期必须是第一周周一，系统据此计算教学周和单双周。"""
    return await service.create_semester(db, user.id, data)


@router.get("/semesters/current", response_model=SemesterOut | None, summary="获取当前学期")
async def current_semester(user: CurrentUser, db=Depends(get_db)):
    """优先返回 is_current 的学期，否则按今天日期匹配。"""
    return await service.get_current_semester(db, user.id)


@router.patch("/semesters/{semester_id}", response_model=SemesterOut, summary="修改学期")
async def update_semester(
    semester_id: UUID, data: SemesterUpdate, user: CurrentUser, db=Depends(get_db)
):
    """局部修改学期配置。"""
    return await service.update_semester(db, user.id, semester_id, data)


@router.get(
    "/semesters/{semester_id}/holidays", response_model=list[HolidayOut], summary="节假日与调休列表"
)
async def list_holidays(semester_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """返回指定学期的节假日和调休日。"""
    return await service.list_holidays(db, user.id, semester_id)


@router.post(
    "/semesters/{semester_id}/holidays", response_model=HolidayOut, summary="新增/更新节假日"
)
async def upsert_holiday(
    semester_id: UUID, data: HolidayCreate, user: CurrentUser, db=Depends(get_db)
):
    """同一日期重复提交会更新而不是重复创建；makeup 必须指定按星期几上课。"""
    return await service.create_holiday(db, user.id, semester_id, data)


@router.delete(
    "/semesters/{semester_id}/holidays/{holiday_id}", status_code=204, summary="删除节假日"
)
async def delete_holiday(
    semester_id: UUID, holiday_id: UUID, user: CurrentUser, db=Depends(get_db)
):
    """删除一条节假日配置。"""
    await service.delete_holiday(db, user.id, semester_id, holiday_id)


@router.get("/courses", response_model=list[CourseOut], summary="课程列表")
async def list_courses(
    user: CurrentUser,
    semester_id: UUID | None = None,
    include_archived: bool = False,
    db=Depends(get_db),
):
    """默认不返回归档课程。"""
    return await service.list_courses(db, user.id, semester_id, include_archived)


@router.post("/courses", response_model=CourseOut, status_code=201, summary="创建课程")
async def create_course(data: CourseCreate, user: CurrentUser, db=Depends(get_db)):
    """创建课程后，再添加周课次或批量导入。"""
    return await service.create_course(db, user.id, data)


@router.patch("/courses/{course_id}", response_model=CourseOut, summary="修改课程")
async def update_course(course_id: UUID, data: CourseUpdate, user: CurrentUser, db=Depends(get_db)):
    """可修改教师、教室、颜色、录音偏好和归档状态。"""
    return await service.update_course(db, user.id, course_id, data)


@router.delete("/courses/{course_id}", status_code=204, summary="删除整门课程")
async def delete_course(course_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """删除课程、周课次和单次调课；录音、纪要、资料与 DDL 的历史关联按外键处理。"""
    from sqlalchemy import delete, select

    from app.core.deps import get_owned_or_404
    from app.models.academic import Course, CourseSession, SessionOverride
    from app.models.material import CourseMaterial, MaterialChunk

    course = await get_owned_or_404(db, Course, course_id, user.id)
    await db.execute(delete(SessionOverride).where(SessionOverride.course_id == course.id))
    await db.execute(delete(CourseSession).where(CourseSession.course_id == course.id))
    # 课件随课程删除，避免留下无法从课程入口访问的私有资料和向量。
    materials = list(
        await db.scalars(
            select(CourseMaterial).where(
                CourseMaterial.course_id == course.id, CourseMaterial.user_id == user.id
            )
        )
    )
    for material in materials:
        await db.execute(delete(MaterialChunk).where(MaterialChunk.material_id == material.id))
        await db.delete(material)
    await db.delete(course)
    await db.commit()
    from app.services.storage import get_storage

    storage = get_storage()
    for material in materials:
        await storage.delete_file(material.object_key)
    from fastapi import Response

    return Response(status_code=204)


@router.post("/sessions", response_model=SessionOut, status_code=201, summary="新增周课次")
async def create_session(data: SessionCreate, user: CurrentUser, db=Depends(get_db)):
    """支持星期、节次、单双周、有效周范围和显式时间。"""
    return await service.create_session(db, user.id, data)


@router.patch("/sessions/{session_id}", response_model=SessionOut, summary="修改周课次")
async def update_session(
    session_id: UUID, data: SessionUpdate, user: CurrentUser, db=Depends(get_db)
):
    """修改的是每周模板，不是某一天的调课。"""
    return await service.update_session(db, user.id, session_id, data)


@router.delete("/sessions/{session_id}", status_code=204, summary="删除周课次")
async def delete_session(session_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """删除周课次模板。"""
    await service.delete_session(db, user.id, session_id)


@router.post(
    "/overrides", response_model=OverrideResult, status_code=201, summary="单次调课/停课/加课"
)
async def create_override(data: OverrideCreate, user: CurrentUser, db=Depends(get_db)):
    """保存单次变更并返回目标日冲突；冲突由用户确认，不自动改其他课程。"""
    override, conflicts = await service.create_override(db, user.id, data)
    return OverrideResult(override=OverrideOut.model_validate(override), conflicts=conflicts)


@router.get("/schedule/day", response_model=DaySchedule, summary="获取单日真实课表")
async def day_schedule(
    user: CurrentUser,
    date_value: Annotated[date | None, Query(alias="date")] = None,
    db=Depends(get_db),
):
    """date 省略时取本地今天；结果已合并节假日、单双周和临时调课。"""
    from app.core.time import local_today

    return await service.get_day_schedule(db, user.id, date_value or local_today())


@router.get("/schedule/week", response_model=WeekSchedule, summary="获取整周课表")
async def week_schedule(
    user: CurrentUser,
    week: Annotated[int | None, Query(ge=1, le=40)] = None,
    db=Depends(get_db),
):
    """week 省略时取当前教学周。"""
    return await service.get_week_schedule(db, user.id, week)


@router.post(
    "/timetable/import",
    response_model=TimetableImportResult,
    status_code=status.HTTP_201_CREATED,
    summary="确认后批量导入课表",
)
async def import_timetable(data: TimetableImportRequest, user: CurrentUser, db=Depends(get_db)):
    """接收 OCR/Excel 并经用户校正后的结构化课表，不做未确认的自动写入。"""
    courses, count = await service.import_timetable(db, user.id, data)
    return TimetableImportResult(
        course_count=len(courses),
        session_count=count,
        courses=[CourseOut.model_validate(course) for course in courses],
    )


@router.get("/timetable/excel-template", summary="下载 Excel 课表导入模板")
async def download_excel_template(user: CurrentUser):
    """返回真实 xlsx 模板，不写入数据库。"""
    from fastapi.responses import Response

    from app.modules.academic.excel_import import build_template_xlsx

    return Response(
        content=build_template_xlsx(),
        media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        headers={"Content-Disposition": "attachment; filename=xuewei-timetable-template.xlsx"},
    )


@router.post(
    "/timetable/import-excel",
    response_model=TimetableRecognizeResult,
    summary="解析 Excel/CSV 课表为待校正候选",
)
async def import_timetable_excel(
    user: CurrentUser,
    semester_id: UUID = Form(...),
    file: UploadFile = File(...),
    db=Depends(get_db),
):
    """只解析候选，不直接写库；错误行通过 warnings 返回具体行号。"""
    from app.modules.academic.excel_import import parse_timetable_spreadsheet
    from app.services.storage import read_upload_stream

    await service.get_semester(db, user.id, semester_id)
    from app.core.ratelimit import check_user_rate_limit

    await check_user_rate_limit(user.id, "timetable_excel", 20, 60)
    content = await read_upload_stream(file, 10 * 1024 * 1024)
    parsed = parse_timetable_spreadsheet(content, file.filename or "", semester_id)
    candidates = []
    warnings = list(parsed["warnings"])
    for index, item in enumerate(parsed["candidates"]):
        try:
            from app.schemas.academic import BulkCourseInput

            candidates.append(BulkCourseInput.model_validate(item))
        except Exception as exc:
            warnings.append(f"第 {index + 1} 门课程候选校验失败：{type(exc).__name__}")
    return TimetableRecognizeResult(
        semester_id=semester_id, candidates=candidates, warnings=warnings, model=None
    )


@router.post(
    "/timetable/recognize",
    response_model=TimetableRecognizeResult,
    summary="识别课表图片，仅返回待校正候选",
)
async def recognize_timetable(
    user: CurrentUser,
    semester_id: UUID = Form(...),
    file: UploadFile = File(...),
    db=Depends(get_db),
):
    """视觉模型输出候选课程；看不清的字段留空并给 warning，绝不直接写库。"""
    from app.core.config import settings
    from app.core.errors import AppError
    from app.modules.ai.vision import recognize_image_json
    from app.services.flags import require_enabled
    from app.services.storage import read_upload_stream

    await require_enabled(db, "timetable_ai_enabled", "TIMETABLE_AI_DISABLED", "课表识别已关闭")
    if file.content_type not in {"image/jpeg", "image/png", "image/webp"}:
        raise AppError("IMAGE_FORMAT_UNSUPPORTED", "仅支持 JPG、PNG、WebP 图片", 415)
    image_bytes = await read_upload_stream(file, settings.image_max_bytes)
    await service.get_semester(db, user.id, semester_id)
    from app.core.ratelimit import check_user_rate_limit

    await check_user_rate_limit(user.id, "timetable_ocr", 10, 60)
    prompt = (
        "你是大学课表结构化助手。只根据图片中清晰可见的内容识别课程，"
        "禁止推测学期年份、起止周或时间。返回 JSON："
        '{"courses":[{"name":"","code":null,"teacher":null,"room":null,'
        '"color":"#2F5BEA","course_type":"required","credits":null,'
        '"sessions":[{"weekday":1,"start_period":1,"end_period":2,'
        '"weeks":{"mode":"all"},"start_time":null,"end_time":null}]}],"warnings":[]}。'
        "weekday 周一为 1、周日为 7；weeks 只允许 all/odd/even/custom，"
        "custom 时提供 numbers 整数数组。看不清的字段为 null，并在 warnings 说明。"
    )
    parsed = await recognize_image_json(
        image_bytes,
        file.content_type,
        "只输出合法 JSON；不得编造看不清的课程、周次或时间。",
        prompt,
    )
    raw_courses = parsed.get("courses") if isinstance(parsed.get("courses"), list) else []
    candidates = []
    warnings = [str(item) for item in parsed.get("warnings", []) if item]
    for index, item in enumerate(raw_courses[:200]):
        if not isinstance(item, dict) or not item.get("name"):
            warnings.append(f"第 {index + 1} 个课程缺少名称，已忽略")
            continue
        try:
            from app.schemas.academic import BulkCourseInput

            candidates.append(BulkCourseInput.model_validate(item))
        except Exception as exc:
            warnings.append(f"第 {index + 1} 个课程字段不完整，请手动校正：{type(exc).__name__}")
    return TimetableRecognizeResult(
        semester_id=semester_id,
        candidates=candidates,
        warnings=warnings,
        model=settings.ark_vision_model,
    )
