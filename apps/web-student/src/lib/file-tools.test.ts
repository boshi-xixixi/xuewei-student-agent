import type { Schemas } from "@xuewei/api-client";
import { describe, expect, it } from "vitest";
import {
  canImportMaterial,
  isJobExpired,
  validateFiles,
  validatePageSelection,
} from "./file-tools";

/** 构造指定名称和大小的测试文件。 */
function file(name: string, bytes = 1024): File {
  return new File([new Uint8Array(bytes)], name);
}

describe("PDF 页码校验", () => {
  it("接受单页、范围和不重复的组合", () => {
    expect(validatePageSelection("1-3,5")).toBeNull();
    expect(validatePageSelection("8")).toBeNull();
  });

  it("拒绝空值、非法格式、反向范围和重复页", () => {
    expect(validatePageSelection("")).toMatch(/请填写/);
    expect(validatePageSelection("1,,3")).toMatch(/格式/);
    expect(validatePageSelection("3-1")).toMatch(/起点/);
    expect(validatePageSelection("1,1")).toMatch(/重复/);
    expect(validatePageSelection("0")).toMatch(/从 1/);
  });

  it("一次最多 100 页", () => {
    expect(validatePageSelection("1-101")).toMatch(/100/);
    expect(validatePageSelection("1-60,61-100")).toBeNull();
  });
});

describe("文件数量和类型", () => {
  it("图片转 PDF 支持 1–20 张，PDF 合并至少 2 份", () => {
    expect(validateFiles("image_to_pdf", [file("a.png")])).toBeNull();
    expect(
      validateFiles(
        "image_to_pdf",
        Array.from({ length: 21 }, (_, i) => file(`${i}.png`)),
      ),
    ).toMatch(/1–20/);
    expect(validateFiles("pdf_merge", [file("a.pdf")])).toMatch(/2–10/);
    expect(validateFiles("pdf_merge", [file("a.pdf"), file("b.pdf")])).toBeNull();
  });

  it("拆分和 OCR 只接受一个文件并校验扩展名", () => {
    expect(validateFiles("pdf_split", [file("a.pdf")])).toBeNull();
    expect(validateFiles("pdf_split", [file("a.pdf"), file("b.pdf")])).toMatch(/只能选择 1/);
    expect(validateFiles("ocr", [file("a.txt")])).toMatch(/不受支持/);
    expect(validateFiles("ocr", [file("a.png")])).toBeNull();
  });

  it("拒绝空文件和超过单文件上限的文件", () => {
    expect(validateFiles("image_to_pdf", [file("a.png", 0)])).toMatch(/空文件/);
    expect(validateFiles("image_to_pdf", [file("a.png", 15 * 1024 * 1024 + 1)])).toMatch(/15MB/);
  });
});

describe("结果可用性", () => {
  const job: Schemas["FileJobOut"] = {
    id: "job-1",
    operation: "image_to_pdf",
    status: "succeeded",
    result_name: "images.pdf",
    created_at: "2026-12-07T00:00:00Z",
    expires_at: "2099-12-08T00:00:00Z",
    page_count: 1,
  };

  it("只有成功且未过期的 PDF/TXT 可导入", () => {
    expect(canImportMaterial(job)).toBe(true);
    expect(canImportMaterial({ ...job, result_name: "ocr.txt" })).toBe(true);
    expect(canImportMaterial({ ...job, result_name: "result.zip" })).toBe(false);
    expect(canImportMaterial({ ...job, status: "failed" })).toBe(false);
    expect(canImportMaterial({ ...job, expires_at: "2026-12-06T00:00:00Z" })).toBe(false);
  });

  it("过期判断使用绝对时间", () => {
    expect(isJobExpired(job, new Date("2026-12-07T12:00:00Z"))).toBe(false);
    expect(isJobExpired(job, new Date("2099-12-08T00:00:01Z"))).toBe(true);
  });
});
