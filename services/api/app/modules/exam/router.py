"""考试、成绩与绩点汇总路由。"""

from datetime import datetime
from uuid import UUID

from fastapi import APIRouter, Depends, Query

from app.core.database import get_db
from app.core.deps import CurrentUser
from app.core.ratelimit import check_user_rate_limit
from app.modules.exam import service
from app.schemas.exam import (
    ExamCreate,
    ExamOut,
    ExamUpdate,
    GradeCreate,
    GradeOut,
    GradeSummaryOut,
    GradeUpdate,
)

router = APIRouter(tags=["考试与成绩"])


@router.post("/exams", response_model=ExamOut, status_code=201, summary="创建考试")
async def create_exam(data: ExamCreate, user: CurrentUser, db=Depends(get_db)):
    """创建本人课程下的考试；开始时间必须包含时区，默认视为已确认。"""
    await check_user_rate_limit(user.id, "exam_write", 120, 60)
    return await service.create_exam(db, user.id, data)


@router.get("/exams", response_model=list[ExamOut], summary="考试列表")
async def list_exams(
    user: CurrentUser,
    course_id: UUID | None = None,
    semester_id: UUID | None = None,
    status: str = Query(default="scheduled", description="scheduled/completed/cancelled/all"),
    confirmation_status: str = Query(
        default="confirmed", description="pending/confirmed/all；默认只看已确认考试"
    ),
    start_after: datetime | None = None,
    start_before: datetime | None = None,
    limit: int = Query(default=100, ge=1, le=200),
    db=Depends(get_db),
):
    """按开始时间升序返回考试；时间筛选参数必须包含时区。"""
    return await service.list_exams(
        db,
        user.id,
        course_id=course_id,
        semester_id=semester_id,
        status=status,
        confirmation_status=confirmation_status,
        start_after=start_after,
        start_before=start_before,
        limit=limit,
    )


@router.get("/exams/{exam_id}", response_model=ExamOut, summary="考试详情")
async def get_exam(exam_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """读取本人考试；不存在或属于他人时统一返回 404。"""
    return await service.get_exam(db, user.id, exam_id)


@router.patch("/exams/{exam_id}", response_model=ExamOut, summary="修改考试")
async def update_exam(exam_id: UUID, data: ExamUpdate, user: CurrentUser, db=Depends(get_db)):
    """局部修改考试时间、地点、座位、范围或确认状态。"""
    await check_user_rate_limit(user.id, "exam_write", 120, 60)
    return await service.update_exam(db, user.id, exam_id, data)


@router.delete("/exams/{exam_id}", status_code=204, summary="删除考试")
async def delete_exam(exam_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """删除考试安排，不删除关联成绩，成绩的 exam_id 会被置空。"""
    await check_user_rate_limit(user.id, "exam_write", 120, 60)
    await service.delete_exam(db, user.id, exam_id)


@router.post("/grades", response_model=GradeOut, status_code=201, summary="录入成绩")
async def create_grade(data: GradeCreate, user: CurrentUser, db=Depends(get_db)):
    """录入百分制成绩和学分快照；同一课程允许重修、补考等多条记录。"""
    await check_user_rate_limit(user.id, "grade_write", 180, 60)
    return await service.create_grade(db, user.id, data)


@router.get("/grades/summary", response_model=GradeSummaryOut, summary="学期或累计成绩汇总")
async def grade_summary(
    user: CurrentUser,
    semester_id: UUID | None = Query(default=None, description="不传表示全部学期累计"),
    scale: float = Query(default=4.0, description="绩点满分，仅支持 4.0/5.0"),
    db=Depends(get_db),
):
    """实时计算学分、加权均分、通过率与绩点；所有成绩记录均计入，含重修。"""
    return await service.get_grade_summary(db, user.id, semester_id=semester_id, scale=scale)


@router.get("/grades", response_model=list[GradeOut], summary="成绩列表")
async def list_grades(
    user: CurrentUser,
    course_id: UUID | None = None,
    semester_id: UUID | None = None,
    grade_type: str | None = Query(default=None, description="final/retake/makeup 等；不传为全部"),
    limit: int = Query(default=200, ge=1, le=500),
    db=Depends(get_db),
):
    """按录入时间倒序返回本人成绩，可按课程、学期和成绩类型筛选。"""
    return await service.list_grades(
        db,
        user.id,
        course_id=course_id,
        semester_id=semester_id,
        grade_type=grade_type,
        limit=limit,
    )


@router.get("/grades/{grade_id}", response_model=GradeOut, summary="成绩详情")
async def get_grade(grade_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """读取单条本人成绩；他人资源统一 404。"""
    return await service.get_grade(db, user.id, grade_id)


@router.patch("/grades/{grade_id}", response_model=GradeOut, summary="修改成绩")
async def update_grade(grade_id: UUID, data: GradeUpdate, user: CurrentUser, db=Depends(get_db)):
    """修改分数、学分、批次或通过状态；后续汇总查询会立即重算。"""
    await check_user_rate_limit(user.id, "grade_write", 180, 60)
    return await service.update_grade(db, user.id, grade_id, data)


@router.delete("/grades/{grade_id}", status_code=204, summary="删除成绩")
async def delete_grade(grade_id: UUID, user: CurrentUser, db=Depends(get_db)):
    """删除一条成绩记录；若需保留重修历史，请使用修改而不是删除。"""
    await check_user_rate_limit(user.id, "grade_write", 180, 60)
    await service.delete_grade(db, user.id, grade_id)
