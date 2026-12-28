; AllocOpt follows `julia.objref_slot`, through which the code generator loads references
; behind a type check from Julia 1.15 on (JuliaLang/julia#66120). A load through it can expect
; a reference where the object has a number, in code that doesn't run for this object; such an
; object stays on the heap. @objref_slot, @objref_slot_store and @objref_slot_memset are from
; upstream's alloc-opt-pass.ll.

; REQUIRES: julia-ge-1.15
; RUN: opt -passes='function(jl-alloc-opt)' -S %s | FileCheck %s

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128-ni:10:11:12:13"

@tag = external addrspace(10) global {}

declare noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr, i64, ptr addrspace(10))
declare noalias ptr addrspace(10) @julia.gc_alloc_memory(ptr, i64, ptr addrspace(10), i64, i1)
declare ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11))
declare void @llvm.memset.p11.i64(ptr addrspace(11), i8, i64, i1)
declare token @llvm.julia.gc_preserve_begin(...)
declare void @llvm.julia.gc_preserve_end(token)
declare ptr @julia.pointer_from_objref(ptr addrspace(11))
declare void @external(ptr)
declare void @safepoint()

; neither the call nor a memset with 0 keeps an object on the heap
; CHECK-LABEL: @objref_slot(
; CHECK-NOT: @julia.gc_alloc_obj
; CHECK-NOT: @julia.objref_slot
; CHECK: ret ptr addrspace(10) %ref
define ptr addrspace(10) @objref_slot(ptr %ptls, ptr addrspace(10) %ref) {
  %obj = call noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr %ptls, i64 16, ptr addrspace(10) @tag)
  %data = addrspacecast ptr addrspace(10) %obj to ptr addrspace(11)
  call void @llvm.memset.p11.i64(ptr addrspace(11) align 8 %data, i8 0, i64 16, i1 false)
  %field = getelementptr inbounds i8, ptr addrspace(11) %data, i64 8
  store ptr addrspace(10) %ref, ptr addrspace(11) %field, align 8
  %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %field)
  %x = load ptr addrspace(10), ptr addrspace(11) %slot, align 8
  ret ptr addrspace(10) %x
}

; These objects have numbers where another type has a reference. On the stack, or without the
; call, LLVM would know that it can load the reference in front of the check.
; CHECK-LABEL: @objref_slot_store(
; CHECK: @julia.gc_alloc_obj
; CHECK: %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %data)
; CHECK: load ptr addrspace(10), ptr addrspace(11) %slot
define ptr addrspace(10) @objref_slot_store(ptr %ptls, i64 %n, i1 %check) {
  %obj = call noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr %ptls, i64 8, ptr addrspace(10) @tag)
  %data = addrspacecast ptr addrspace(10) %obj to ptr addrspace(11)
  store i64 %n, ptr addrspace(11) %data, align 8
  br i1 %check, label %other, label %exit
other:
  %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %data)
  %x = load ptr addrspace(10), ptr addrspace(11) %slot, align 8
  br label %exit
exit:
  %y = phi ptr addrspace(10) [ %x, %other ], [ null, %0 ]
  ret ptr addrspace(10) %y
}

; CHECK-LABEL: @objref_slot_memset(
; CHECK: @julia.gc_alloc_obj
; CHECK: %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %data)
; CHECK: load ptr addrspace(10), ptr addrspace(11) %slot
define ptr addrspace(10) @objref_slot_memset(ptr %ptls, i8 %n, i1 %check) {
  %obj = call noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr %ptls, i64 32, ptr addrspace(10) @tag)
  %data = addrspacecast ptr addrspace(10) %obj to ptr addrspace(11)
  call void @llvm.memset.p11.i64(ptr addrspace(11) align 8 %data, i8 %n, i64 32, i1 false)
  br i1 %check, label %other, label %exit
other:
  %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %data)
  %x = load ptr addrspace(10), ptr addrspace(11) %slot, align 8
  br label %exit
exit:
  %y = phi ptr addrspace(10) [ %x, %other ], [ null, %0 ]
  ret ptr addrspace(10) %y
}

; an object of references, one of which is loaded at an unknown offset, is moved to the stack
; as a whole
; CHECK-LABEL: @move(
; CHECK: %obj = alloca ptr addrspace(10), i64 2, align 16
; CHECK-NOT: @julia.gc_alloc_obj
; CHECK-NOT: @julia.objref_slot
; CHECK: %field = getelementptr inbounds [8 x i8], ptr %obj, i64 %i
; CHECK: %x = load ptr addrspace(10), ptr %field, align 8
define ptr addrspace(10) @move(ptr %ptls, ptr addrspace(10) %ref, i64 %i) {
  %obj = call noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr %ptls, i64 16, ptr addrspace(10) @tag)
  %data = addrspacecast ptr addrspace(10) %obj to ptr addrspace(11)
  store ptr addrspace(10) %ref, ptr addrspace(11) %data, align 8
  %field = getelementptr inbounds [8 x i8], ptr addrspace(11) %data, i64 %i
  %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %field)
  %x = load ptr addrspace(10), ptr addrspace(11) %slot, align 8
  ret ptr addrspace(10) %x
}

; an object that nothing is loaded from is removed together with the calls
; CHECK-LABEL: @remove(
; CHECK-NEXT: ret void
define void @remove(ptr %ptls, ptr addrspace(10) %ref) {
  %obj = call noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr %ptls, i64 8, ptr addrspace(10) @tag)
  %data = addrspacecast ptr addrspace(10) %obj to ptr addrspace(11)
  store ptr addrspace(10) %ref, ptr addrspace(11) %data, align 8
  %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %data)
  ret void
}

; a load of a reference from the data of a Memory doesn't touch its header, whose data pointer
; is still forwarded, so it isn't stored
; CHECK-LABEL: @memory(
; CHECK: %mem = alloca [5 x i64], align 16
; CHECK-NOT: store ptr
; CHECK: %x = load i64, ptr
define i64 @memory(ptr %ptls) {
  %mem = call noalias ptr addrspace(10) @julia.gc_alloc_memory(ptr %ptls, i64 24, ptr addrspace(10) @tag, i64 3, i1 false)
  %header = addrspacecast ptr addrspace(10) %mem to ptr addrspace(11)
  %length = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %header)
  %n = load i64, ptr addrspace(11) %length, align 8
  %ptr_field = getelementptr inbounds i8, ptr addrspace(11) %header, i64 8
  %ptr = load ptr, ptr addrspace(11) %ptr_field, align 8
  %x = load i64, ptr %ptr, align 8
  %sum = add i64 %n, %x
  ret i64 %sum
}

; the call is no safepoint, so the lifetime of the stack memory ends after it
; CHECK-LABEL: @lifetime(
; CHECK: call void @external(ptr
; CHECK-NEXT: %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %other)
; CHECK-NEXT: call void @llvm.lifetime.end.p0({{(i64 8, )?}}ptr
; CHECK-NEXT: call void @safepoint()
define ptr addrspace(10) @lifetime(ptr %ptls, i64 %n, ptr addrspace(11) %other) {
  %obj = call noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr %ptls, i64 8, ptr addrspace(10) @tag)
  %data = addrspacecast ptr addrspace(10) %obj to ptr addrspace(11)
  store i64 %n, ptr addrspace(11) %data, align 8
  %p = call ptr @julia.pointer_from_objref(ptr addrspace(11) %data)
  %tok = call token (...) @llvm.julia.gc_preserve_begin(ptr addrspace(10) %obj)
  call void @external(ptr %p)
  call void @llvm.julia.gc_preserve_end(token %tok)
  %slot = call ptr addrspace(11) @julia.objref_slot.p11(ptr addrspace(11) %other)
  call void @safepoint()
  %x = load ptr addrspace(10), ptr addrspace(11) %slot, align 8
  ret ptr addrspace(10) %x
}
