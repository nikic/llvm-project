; RUN: opt -aa-pipeline=basic-aa -passes=aa-eval -print-all-alias-modref-info -disable-output %s 2>&1 | FileCheck %s

; BasicAA looks through explicit trunc instructions in GEP indices, like it
; handles the implicit truncation of GEP indices wider than the index size.
; The index size is 32 bits. The IR parser turns narrower GEP indices into
; explicit sext instructions.

target datalayout = "p:32:32"

; CHECK-LABEL: Function: trunc_add
; CHECK: NoAlias: i32* %a, i32* %b
define void @trunc_add(ptr %p, i64 %x) {
  %t = trunc i64 %x to i32
  %x1 = add i64 %x, 1
  %t1 = trunc i64 %x1 to i32
  %a = getelementptr i32, ptr %p, i32 %t
  %b = getelementptr i32, ptr %p, i32 %t1
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; trunc(x + 2^32) == trunc(x)
; CHECK-LABEL: Function: trunc_add_wrap
; CHECK: MustAlias: i32* %a, i32* %b
define void @trunc_add_wrap(ptr %p, i64 %x) {
  %t = trunc i64 %x to i32
  %x1 = add nuw nsw i64 %x, 4294967296
  %t1 = trunc i64 %x1 to i32
  %a = getelementptr i32, ptr %p, i32 %t
  %b = getelementptr i32, ptr %p, i32 %t1
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; CHECK-LABEL: Function: trunc_trunc
; CHECK: NoAlias: i32* %a, i32* %b
define void @trunc_trunc(ptr %p, i64 %x) {
  %t = trunc i64 %x to i48
  %t1 = add i48 %t, 1
  %tt = trunc i48 %t to i32
  %tt1 = trunc i48 %t1 to i32
  %a = getelementptr i32, ptr %p, i32 %tt
  %b = getelementptr i32, ptr %p, i32 %tt1
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; sext(trunc nsw x) == x
; CHECK-LABEL: Function: sext_trunc_nsw
; CHECK: NoAlias: i32* %a, i32* %b
define void @sext_trunc_nsw(ptr %p, i32 %x) {
  %x1 = add nsw i32 %x, 1
  %t = trunc nsw i32 %x to i16
  %t1 = trunc nsw i32 %x1 to i16
  %s = sext i16 %t to i32
  %s1 = sext i16 %t1 to i32
  %a = getelementptr i32, ptr %p, i32 %s
  %b = getelementptr i32, ptr %p, i32 %s1
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; sext(trunc nsw x) is trunc(x) if the sext is narrower than the trunc.
; CHECK-LABEL: Function: sext_trunc_nsw_narrower
; CHECK: NoAlias: i32* %a, i32* %b
define void @sext_trunc_nsw_narrower(ptr %p, i64 %x) {
  %x1 = add nsw i64 %x, 1
  %t = trunc nsw i64 %x to i16
  %t1 = trunc nsw i64 %x1 to i16
  %a = getelementptr i32, ptr %p, i16 %t
  %b = getelementptr i32, ptr %p, i16 %t1
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; Without nsw on the trunc, sext(trunc(x + 2^16)) == sext(trunc(x)).
; CHECK-LABEL: Function: sext_trunc_no_nsw
; CHECK: {{MayAlias|MustAlias}}: i32* %a, i32* %b
define void @sext_trunc_no_nsw(ptr %p, i32 %x) {
  %x1 = add nsw i32 %x, 65536
  %t = trunc i32 %x to i16
  %t1 = trunc i32 %x1 to i16
  %s = sext i16 %t to i32
  %s1 = sext i16 %t1 to i32
  %a = getelementptr i32, ptr %p, i32 %s
  %b = getelementptr i32, ptr %p, i32 %s1
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; zext(trunc nuw x) == x
; CHECK-LABEL: Function: zext_trunc_nuw
; CHECK: NoAlias: i32* %a, i32* %b
define void @zext_trunc_nuw(ptr %p, i32 %x) {
  %x1 = add nuw i32 %x, 1
  %t = trunc nuw i32 %x to i16
  %t1 = trunc nuw i32 %x1 to i16
  %s = zext i16 %t to i32
  %s1 = zext i16 %t1 to i32
  %a = getelementptr i32, ptr %p, i32 %s
  %b = getelementptr i32, ptr %p, i32 %s1
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; Without nuw on the trunc, zext(trunc(x + 2^16)) == zext(trunc(x)).
; CHECK-LABEL: Function: zext_trunc_no_nuw
; CHECK: {{MayAlias|MustAlias}}: i32* %a, i32* %b
define void @zext_trunc_no_nuw(ptr %p, i32 %x) {
  %x1 = add nuw i32 %x, 65536
  %t = trunc nsw i32 %x to i16
  %t1 = trunc nsw i32 %x1 to i16
  %s = zext i16 %t to i32
  %s1 = zext i16 %t1 to i32
  %a = getelementptr i32, ptr %p, i32 %s
  %b = getelementptr i32, ptr %p, i32 %s1
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; zext(sext(trunc nsw x)) == zext(sext(x))
; CHECK-LABEL: Function: zext_sext_trunc_nsw
; CHECK: NoAlias: i32* %a, i32* %b
define void @zext_sext_trunc_nsw(ptr %p, i32 %x) {
  %x1 = add nsw nuw i32 %x, 1
  %t = trunc nsw i32 %x to i8
  %t1 = trunc nsw i32 %x1 to i8
  %s = sext i8 %t to i16
  %s1 = sext i8 %t1 to i16
  %z = zext i16 %s to i32
  %z1 = zext i16 %s1 to i32
  %a = getelementptr i32, ptr %p, i32 %z
  %b = getelementptr i32, ptr %p, i32 %z1
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; trunc nuw nsw implies a non-negative result, so %a is at or after %p.
; CHECK-LABEL: Function: trunc_nuw_nsw_nonneg
; CHECK: NoAlias: i32* %a, i32* %b
define void @trunc_nuw_nsw_nonneg(ptr %p, i64 %x) {
  %t = trunc nuw nsw i64 %x to i32
  %a = getelementptr i8, ptr %p, i32 %t
  %b = getelementptr i8, ptr %p, i32 -4
  load i32, ptr %a
  load i32, ptr %b
  ret void
}

; CHECK-LABEL: Function: trunc_nsw_not_nonneg
; CHECK: MayAlias: i32* %a, i32* %b
define void @trunc_nsw_not_nonneg(ptr %p, i64 %x) {
  %t = trunc nsw i64 %x to i32
  %a = getelementptr i8, ptr %p, i32 %t
  %b = getelementptr i8, ptr %p, i32 -4
  load i32, ptr %a
  load i32, ptr %b
  ret void
}
