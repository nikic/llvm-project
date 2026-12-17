; RUN: llc -mtriple=x86_64-unknown-linux-gnu -stop-after=finalize-isel < %s | FileCheck %s

; A sufficiently aligned load may be widened past the end of the original
; access. Such loads must be marked as widened, as the excess bytes may lie
; outside the underlying IR object.

@g = global <3 x float> zeroinitializer, align 16

define <3 x float> @widen_global() {
; CHECK-LABEL: name: widen_global
; CHECK: MOVAPSrm {{.*}} :: (dereferenceable widened load (s128) from @g)
  %v = load <3 x float>, ptr @g, align 16
  ret <3 x float> %v
}

define <3 x float> @widen_arg(ptr %p) {
; CHECK-LABEL: name: widen_arg
; CHECK: MOVAPSrm {{.*}} :: (widened load (s128) from %ir.p)
  %v = load <3 x float>, ptr %p, align 16
  ret <3 x float> %v
}

; Only the second load extends past the end of the original access.
define <6 x float> @widen_tail(ptr %p) {
; CHECK-LABEL: name: widen_tail
; CHECK: MOVAPSrm {{.*}} :: (load (s128) from %ir.p)
; CHECK: MOV64rm {{.*}} :: (widened load (s64) from %ir.p + 16, align 16)
  %v = load <6 x float>, ptr %p, align 16
  ret <6 x float> %v
}

; Not sufficiently aligned, so the load is not widened.
define <3 x float> @no_widen(ptr %p) {
; CHECK-LABEL: name: no_widen
; CHECK: MOVQI2PQIrm {{.*}} :: (load (s64) from %ir.p, align 4)
; CHECK: MOVSSrm {{.*}} :: (load (s32) from %ir.p + 8)
  %v = load <3 x float>, ptr %p, align 4
  ret <3 x float> %v
}
