; A memset with another value than 0 writes numbers, not references. An object that also has
; a reference then stays on the heap (from Julia 1.15 on in the C++ pass,
; JuliaLang/julia#66120; adopted for every version). Before, the port made references of the
; bytes.

; RUN: opt -passes='function(jl-alloc-opt)' -S %s | FileCheck %s

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128-ni:10:11:12:13"

@tag = external addrspace(10) global {}

declare noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr, i64, ptr addrspace(10))
declare void @llvm.memset.p11.i64(ptr addrspace(11), i8, i64, i1)

; CHECK-LABEL: @nonzero(
; CHECK: @julia.gc_alloc_obj
; CHECK-NOT: inttoptr
; CHECK: call void @llvm.memset.p11.i64(ptr addrspace(11) align 8 %data, i8 1, i64 8, i1 false)
; CHECK: %x = load ptr addrspace(10), ptr addrspace(11) %data, align 8
define ptr addrspace(10) @nonzero(ptr %ptls) {
  %obj = call noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr %ptls, i64 8, ptr addrspace(10) @tag)
  %data = addrspacecast ptr addrspace(10) %obj to ptr addrspace(11)
  call void @llvm.memset.p11.i64(ptr addrspace(11) align 8 %data, i8 1, i64 8, i1 false)
  %x = load ptr addrspace(10), ptr addrspace(11) %data, align 8
  ret ptr addrspace(10) %x
}

; CHECK-LABEL: @zero(
; CHECK-NOT: @julia.gc_alloc_obj
; CHECK: ret ptr addrspace(10) null
define ptr addrspace(10) @zero(ptr %ptls) {
  %obj = call noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr %ptls, i64 8, ptr addrspace(10) @tag)
  %data = addrspacecast ptr addrspace(10) %obj to ptr addrspace(11)
  call void @llvm.memset.p11.i64(ptr addrspace(11) align 8 %data, i8 0, i64 8, i1 false)
  %x = load ptr addrspace(10), ptr addrspace(11) %data, align 8
  ret ptr addrspace(10) %x
}

; without references, the value doesn't matter
; CHECK-LABEL: @numbers(
; CHECK-NOT: @julia.gc_alloc_obj
; CHECK: call void @llvm.memset.p0.i64(ptr {{.*}}, i8 1, i64 8, i1 false)
define i64 @numbers(ptr %ptls) {
  %obj = call noalias ptr addrspace(10) @julia.gc_alloc_obj(ptr %ptls, i64 8, ptr addrspace(10) @tag)
  %data = addrspacecast ptr addrspace(10) %obj to ptr addrspace(11)
  call void @llvm.memset.p11.i64(ptr addrspace(11) align 8 %data, i8 1, i64 8, i1 false)
  %x = load i64, ptr addrspace(11) %data, align 8
  ret i64 %x
}
