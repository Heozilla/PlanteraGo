from app.core.deps import CurrentUser
from app.core.errors import AppError

# Match the version displayed on the public /terms page.
TERMS_VERSION = 1


def require_terms(user: CurrentUser) -> None:
    if user.posting_restricted:
        raise AppError(
            "posting_restricted",
            "Tài khoản đang bị hạn chế chia sẻ. Xem Điều khoản sử dụng để đề nghị xem xét lại.",
            403,
        )
    if user.accepted_terms_version != TERMS_VERSION or user.terms_accepted_at is None:
        raise AppError(
            "terms_required",
            "Hãy mở Điều khoản sử dụng trong tab Tôi để đồng ý. "
            "Nếu chưa có mục này, hãy cập nhật PlanteraGo.",
            403,
            extra={"terms_version": TERMS_VERSION},
        )
