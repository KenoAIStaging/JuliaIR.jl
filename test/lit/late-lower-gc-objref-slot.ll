; LateLowerGCFrame replaces `julia.objref_slot`, through which the code generator loads
; references behind a type check from Julia 1.15 on (JuliaLang/julia#66120), by its argument
; before it places the roots. So the object is known to be in use as long as something is
; loaded from the result. From upstream's late-lower-gc.ll, with p13 added.

; REQUIRES: julia-ge-1.15
; RUN: opt -passes='function(LateLowerGCFrame)' -S %s | FileCheck %s

target datalayout = "e-m:e-i64:64-n8:16:32:64-S128-ni:10:11:12:13"
target triple = "x86_64-unknown-linux-gnu"

declare ptr @julia.get_pgcstack()
declare ptr addrspace(10) @jl_box_int64(i64)
declare void @jl_safepoint()
declare void @boxed_simple(ptr addrspace(10), ptr addrspace(10))
declare ptr addrspace(13) @julia.gc_loaded(ptr addrspace(10), ptr)
declare ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11)) #0
declare ptr addrspace(13) @julia.objref_slot.p13(ptr addrspace(13)) #0

; CHECK-LABEL: @objref_slot(
; CHECK: call ptr @julia.new_gc_frame(i32 1)
; CHECK: [[SLOT:%.*]] = call ptr @julia.get_gc_frame_slot(ptr %gcframe, i32 0)
; CHECK-NEXT: store ptr addrspace(10) %aboxed, ptr [[SLOT]]
; CHECK-NEXT: call void @jl_safepoint()
; CHECK-NEXT: load ptr addrspace(10), ptr addrspace(11) %data
define void @objref_slot(i64 %a) {
top:
  %pgcstack = call ptr @julia.get_pgcstack()
  %aboxed = call ptr addrspace(10) @jl_box_int64(i64 signext %a)
  %data = addrspacecast ptr addrspace(10) %aboxed to ptr addrspace(11)
  %slot = call align 8 dereferenceable(8) ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %data)
  call void @jl_safepoint()
  %x = load ptr addrspace(10), ptr addrspace(11) %slot, align 8
  call void @boxed_simple(ptr addrspace(10) %x, ptr addrspace(10) %x)
  ret void
}

; the data of a Memory
; CHECK-LABEL: @objref_slot_memory(
; CHECK: call ptr @julia.new_gc_frame(i32 1)
; CHECK: store ptr addrspace(10) %mem, ptr
; CHECK-NEXT: call void @jl_safepoint()
; CHECK-NEXT: load ptr addrspace(10), ptr addrspace(13) %data
define void @objref_slot_memory(ptr %p) {
top:
  %pgcstack = call ptr @julia.get_pgcstack()
  %mem = call ptr addrspace(10) @jl_box_int64(i64 0)
  %data = call ptr addrspace(13) @julia.gc_loaded(ptr addrspace(10) %mem, ptr %p)
  %slot = call ptr addrspace(13) @julia.objref_slot.p13(ptr addrspace(13) %data)
  call void @jl_safepoint()
  %x = load ptr addrspace(10), ptr addrspace(13) %slot, align 8
  call void @boxed_simple(ptr addrspace(10) %x, ptr addrspace(10) %x)
  ret void
}

; without a GC stack, the calls are replaced too
; CHECK-LABEL: @objref_slot_no_pgcstack(
; CHECK-NEXT: %x = load ptr addrspace(10), ptr addrspace(11) %data
; CHECK-NEXT: ret ptr addrspace(10) %x
define ptr addrspace(10) @objref_slot_no_pgcstack(ptr addrspace(11) %data) {
  %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %data)
  %x = load ptr addrspace(10), ptr addrspace(11) %slot, align 8
  ret ptr addrspace(10) %x
}

; as declared by Julia's code generator
attributes #0 = { memory(none) nounwind speculatable willreturn norecurse nosync }
