; RUN: opt %loadNPMPolly '-passes=polly-custom<scops>' -plugin-arg=Polly,-polly-print-scops -disable-output < %s 2>&1 | FileCheck %s
; RUN: opt %loadNPMPolly '-passes=polly-custom<scops>' -plugin-arg=Polly,-polly-print-scops -plugin-arg=Polly,-polly-delinearize=false -disable-output < %s 2>&1 | FileCheck %s --check-prefix=NODELIN
;
; Fixed-size multi-dimensional arrays are recovered from the constant strides
; of the access functions if the GEPs do not describe the array shape.

target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

;    void two_dim(float A[][100], long n, long m) {
;      for (long i = 0; i < n; i++)
;        for (long j = 0; j < m; j++)
;          A[i][j] += 1;
;    }
;
; The inner subscript is assumed to be in bounds of the inferred dimension.
;
; CHECK-LABEL: Function: two_dim
; CHECK:       Assumed Context:
; CHECK-NEXT:  [n, m] -> {  : m <= 100 }
; CHECK:       Arrays {
; CHECK-NEXT:      float MemRef_A[*][100]; // Element size 4
; CHECK-NEXT:  }
; CHECK:       ReadAccess := [Reduction Type: NONE] [Scalar: 0]
; CHECK-NEXT:      [n, m] -> { Stmt_body[i0, i1] -> MemRef_A[i0, i1] };
; CHECK-NEXT:  MustWriteAccess :=  [Reduction Type: NONE] [Scalar: 0]
; CHECK-NEXT:      [n, m] -> { Stmt_body[i0, i1] -> MemRef_A[i0, i1] };
;
; NODELIN-LABEL: Function: two_dim
; NODELIN:       Arrays {
; NODELIN-NEXT:      float MemRef_A[*]; // Element size 4
; NODELIN-NEXT:  }
; NODELIN:       ReadAccess := [Reduction Type: NONE] [Scalar: 0]
; NODELIN-NEXT:      [n, m] -> { Stmt_body[i0, i1] -> MemRef_A[100i0 + i1] };
define void @two_dim(ptr %A, i64 %n, i64 %m) {
entry:
  br label %outer

outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.latch ]
  %i.cmp = icmp slt i64 %i, %n
  br i1 %i.cmp, label %inner, label %exit

inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %body ]
  %j.cmp = icmp slt i64 %j, %m
  br i1 %j.cmp, label %body, label %outer.latch

body:
  %row = getelementptr inbounds [400 x i8], ptr %A, i64 %i
  %elt = getelementptr inbounds [4 x i8], ptr %row, i64 %j
  %val = load float, ptr %elt
  %add = fadd float %val, 1.0
  store float %add, ptr %elt
  %j.next = add nuw nsw i64 %j, 1
  br label %inner

outer.latch:
  %i.next = add nuw nsw i64 %i, 1
  br label %outer

exit:
  ret void
}

;    void parametric_offset_and_column(float A[][100], long n, long k) {
;      for (long i = 0; i < 50; i++)
;        for (long j = 0; j < 100; j++)
;          A[i + n][j] = A[i][k];
;    }
;
; The shape of the array is also used for the access A[i][k] that has only one
; constant stride, and for the access with a parametric offset.
;
; CHECK-LABEL: Function: parametric_offset_and_column
; CHECK:       Assumed Context:
; CHECK-NEXT:  [k, n] -> {  : 0 <= k <= 99 }
; CHECK:       Arrays {
; CHECK-NEXT:      float MemRef_A[*][100]; // Element size 4
; CHECK-NEXT:  }
; CHECK:       ReadAccess := [Reduction Type: NONE] [Scalar: 0]
; CHECK-NEXT:      [k, n] -> { Stmt_body[i0, i1] -> MemRef_A[i0, k] };
; CHECK-NEXT:  MustWriteAccess :=  [Reduction Type: NONE] [Scalar: 0]
; CHECK-NEXT:      [k, n] -> { Stmt_body[i0, i1] -> MemRef_A[n + i0, i1] };
define void @parametric_offset_and_column(ptr %A, i64 %n, i64 %k) {
entry:
  br label %outer

outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.latch ]
  %i.n = add nsw i64 %i, %n
  br label %body

body:
  %j = phi i64 [ 0, %outer ], [ %j.next, %body ]
  %src.row = getelementptr inbounds [400 x i8], ptr %A, i64 %i
  %src = getelementptr inbounds [4 x i8], ptr %src.row, i64 %k
  %val = load float, ptr %src
  %dst.row = getelementptr inbounds [400 x i8], ptr %A, i64 %i.n
  %dst = getelementptr inbounds [4 x i8], ptr %dst.row, i64 %j
  store float %val, ptr %dst
  %j.next = add nuw nsw i64 %j, 1
  %j.cmp = icmp slt i64 %j.next, 100
  br i1 %j.cmp, label %body, label %outer.latch

outer.latch:
  %i.next = add nuw nsw i64 %i, 1
  %i.cmp = icmp slt i64 %i.next, 50
  br i1 %i.cmp, label %outer, label %exit

exit:
  ret void
}

;    void different_shapes(float A[][100]) {
;      for (long i = 0; i < 50; i++)
;        for (long j = 0; j < 100; j++)
;          A[i][j] = A[2 * i][j];
;    }
;
; The strides suggest A[*][100] for one access and A[*][200] for the other. Use
; neither of them instead of discarding the SCoP for inconsistent shapes.
;
; CHECK-LABEL: Function: different_shapes
; CHECK:       Arrays {
; CHECK-NEXT:      float MemRef_A[*]; // Element size 4
; CHECK-NEXT:  }
; CHECK:       ReadAccess := [Reduction Type: NONE] [Scalar: 0]
; CHECK-NEXT:      { Stmt_body[i0, i1] -> MemRef_A[200i0 + i1] };
; CHECK-NEXT:  MustWriteAccess :=  [Reduction Type: NONE] [Scalar: 0]
; CHECK-NEXT:      { Stmt_body[i0, i1] -> MemRef_A[100i0 + i1] };
define void @different_shapes(ptr %A) {
entry:
  br label %outer

outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.latch ]
  %i2 = shl nuw nsw i64 %i, 1
  br label %body

body:
  %j = phi i64 [ 0, %outer ], [ %j.next, %body ]
  %src.row = getelementptr inbounds [400 x i8], ptr %A, i64 %i2
  %src = getelementptr inbounds [4 x i8], ptr %src.row, i64 %j
  %val = load float, ptr %src
  %dst.row = getelementptr inbounds [400 x i8], ptr %A, i64 %i
  %dst = getelementptr inbounds [4 x i8], ptr %dst.row, i64 %j
  store float %val, ptr %dst
  %j.next = add nuw nsw i64 %j, 1
  %j.cmp = icmp slt i64 %j.next, 100
  br i1 %j.cmp, label %body, label %outer.latch

outer.latch:
  %i.next = add nuw nsw i64 %i, 1
  %i.cmp = icmp slt i64 %i.next, 50
  br i1 %i.cmp, label %outer, label %exit

exit:
  ret void
}

;    void linearized(int *sum) {
;      for (long i = 0; i < 100; i++)
;        for (long j = 0; j < 100; j++)
;          sum[i + 2 * j] += 1;
;    }
;
; The strides suggest sum[*][2] with sum[j][i], but i is never in bounds of the
; inner dimension. Model the accesses as one-dimensional instead of taking an
; assumption that is always false.
;
; CHECK-LABEL: Function: linearized
; CHECK:       Assumed Context:
; CHECK-NEXT:  {  :  }
; CHECK:       Arrays {
; CHECK-NEXT:      i32 MemRef_sum[*]; // Element size 4
; CHECK-NEXT:  }
; CHECK:       ReadAccess := [Reduction Type: +] [Scalar: 0]
; CHECK-NEXT:      { Stmt_body[i0, i1] -> MemRef_sum[i0 + 2i1] };
; CHECK-NEXT:  MustWriteAccess :=  [Reduction Type: +] [Scalar: 0]
; CHECK-NEXT:      { Stmt_body[i0, i1] -> MemRef_sum[i0 + 2i1] };
define void @linearized(ptr %sum) {
entry:
  br label %outer

outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.latch ]
  br label %body

body:
  %j = phi i64 [ 0, %outer ], [ %j.next, %body ]
  %j2 = shl nuw nsw i64 %j, 1
  %idx = add nuw nsw i64 %i, %j2
  %elt = getelementptr inbounds [4 x i8], ptr %sum, i64 %idx
  %val = load i32, ptr %elt
  %add = add nsw i32 %val, 1
  store i32 %add, ptr %elt
  %j.next = add nuw nsw i64 %j, 1
  %j.cmp = icmp slt i64 %j.next, 100
  br i1 %j.cmp, label %body, label %outer.latch

outer.latch:
  %i.next = add nuw nsw i64 %i, 1
  %i.cmp = icmp slt i64 %i.next, 100
  br i1 %i.cmp, label %outer, label %exit

exit:
  ret void
}
