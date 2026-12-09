import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { request } from "@xuewei/api-client";
import { Button, Card, CardBody, Icon, SkeletonList } from "@xuewei/ui";
import { ArrowLeft, FileText, LoaderCircle } from "lucide-react";

/** 法律文档类型；路由只允许 terms/privacy，避免把任意路径传给接口。 */
type LegalType = "terms" | "privacy";

/** 服务条款路由入口，固定请求 terms 文档 */
export function TermsLegalPage() {
  return <LegalPage type="terms" />;
}

/** 隐私政策路由入口，固定请求 privacy 文档 */
export function PrivacyLegalPage() {
  return <LegalPage type="privacy" />;
}

/**
 * 公开法律文本页。
 * 登录前可从登录页打开，登录后可从设置页打开；内容以后端当前版本为准。
 */
export function LegalPage({ type }: { type: LegalType }) {
  const document = useQuery({
    queryKey: ["legal", type],
    queryFn: () =>
      request("get", "/api/v1/legal/documents/{document_type}", {
        path: { document_type: type },
      }),
  });

  return (
    <main className="min-h-screen bg-paper px-5 py-8 md:px-8">
      <div className="mx-auto flex max-w-3xl flex-col gap-5">
        <Link
          to="/login"
          className="inline-flex w-fit items-center gap-1.5 text-[13px] text-pencil hover:text-ink"
        >
          <Icon icon={ArrowLeft} size="sm" />
          返回登录
        </Link>

        {document.isLoading ? <SkeletonList rows={6} /> : null}
        {document.isError ? (
          <Card>
            <CardBody className="flex flex-col items-start gap-4">
              <p role="alert" className="text-[13px] leading-[1.7] text-redpen">
                法律文本加载失败，请检查网络后重试。
              </p>
              <Button
                type="button"
                size="sm"
                variant="secondary"
                onClick={() => void document.refetch()}
                icon={<Icon icon={LoaderCircle} size="sm" />}
              >
                重新加载
              </Button>
            </CardBody>
          </Card>
        ) : null}

        {document.data ? (
          <>
            <header className="border-b border-line pb-5">
              <p className="mb-2 flex items-center gap-1.5 text-[12px] text-pencil">
                <Icon icon={FileText} size="sm" />
                版本 {document.data.version} · 生效日期 {document.data.effective_date}
              </p>
              <h1 className="text-page-title font-semibold tracking-[-0.035em] text-ink">
                {document.data.title}
              </h1>
              <p className="mt-3 text-[12px] leading-[1.7] text-pencil">
                当前为自托管部署的协议模板。正式公开运营前，部署者需补齐主体、联系方式、第三方服务及备案信息，并按实际运营情况完成专业复核。
              </p>
            </header>

            {document.data.sections.map((section) => (
              <section key={section.heading} className="flex flex-col gap-3">
                <h2 className="text-[16px] font-semibold text-ink">{section.heading}</h2>
                {(section.paragraphs ?? []).map((paragraph) => (
                  <p
                    key={paragraph}
                    className="whitespace-pre-wrap text-[13px] leading-[1.9] text-ink-soft"
                  >
                    {paragraph}
                  </p>
                ))}
                {(section.bullets ?? []).length > 0 ? (
                  <ul className="flex list-disc flex-col gap-2 pl-5 text-[13px] leading-[1.85] text-ink-soft">
                    {(section.bullets ?? []).map((bullet) => (
                      <li key={bullet}>{bullet}</li>
                    ))}
                  </ul>
                ) : null}
              </section>
            ))}

            <p className="border-t border-line pt-5 text-[12px] leading-[1.8] text-pencil">
              如对本内容有疑问，请通过产品内“设置 → 意见反馈”或协议中填写的联系方式联系我们。
            </p>
          </>
        ) : null}
      </div>
    </main>
  );
}
