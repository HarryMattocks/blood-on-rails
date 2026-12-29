#!/usr/bin/env ruby
# Writes src/loop.blood, the instruction loop as one small function for each instruction. Each ends by calling the next,
# which the compiler makes a jump, so the code pointer, the stack pointer, the locals' base, the frame record and self
# stay in registers from one instruction to the next and nothing is saved or restored between them.
#
# In a body: NEXT(ip, sp) goes on in the same frame, GO(ip, sp, lp, fp, me) in another, SLOW(W, n) does the n bytes of
# this instruction out of line on the interpreter's frame (Vm.go_slow), and OUT has the old loop do it (Vm.go_old). A body must not call anything that is not inlined
# except as the last thing it does: a call in the middle makes the compiler save registers on every entry.
# For the same reason nothing it ends in may take more than these six arguments: a seventh goes on the machine stack,
# and then the call is not a jump. Memory is read and written through the accessors of src/raw.blood only.
#
# An instruction that has no function here is run by the old loop in run.blood, until the last has moved.

H = {}
H['OP_GETLOC0'] = <<'BLOOD'.chomp
vm.sw(sp, vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)); NEXT(ip + 12, sp + 8)
BLOOD
H['OP_SETLOC0'] = <<'BLOOD'.chomp
if vm.go_heap(lp) { return vm.go_setloc_heap(ip, sp, lp, fp, me) }
    vm.vw(lp + vm.cr(ip + 4).to_u64() * 8, vm.sr(sp - 8)); NEXT(ip + 12, sp - 8)
BLOOD
H['16'] = <<'BLOOD'.chomp
vm.sw(sp, NIL); NEXT(ip + 4, sp + 8)
BLOOD
H['17'] = <<'BLOOD'.chomp
vm.sw(sp, me); NEXT(ip + 4, sp + 8)
BLOOD
H['35'] = <<'BLOOD'.chomp
NEXT(ip + 4, sp - 8)
BLOOD
H['36'] = <<'BLOOD'.chomp
vm.sw(sp, vm.sr(sp - 8)); NEXT(ip + 4, sp + 8)
BLOOD
H['OP_PUTINT'] = <<'BLOOD'.chomp
vm.sw(sp, int(vm.cr(ip + 4).to_i32().to_i64())); NEXT(ip + 8, sp + 8)
BLOOD
H['OP_PUTSYM'] = <<'BLOOD'.chomp
vm.sw(sp, sym(vm.cr(ip + 4))); NEXT(ip + 8, sp + 8)
BLOOD
H['OP_PUTBOOL'] = <<'BLOOD'.chomp
vm.sw(sp, if vm.cr(ip + 4) != 0 { TRUE } else { FALSE }); NEXT(ip + 8, sp + 8)
BLOOD
H['18'] = <<'BLOOD'.chomp
let v = vm.lr(vm.go.lits + vm.cr(ip + 4).to_u64() * 8)
    if v == UNDEF { OUT }
    vm.sw(sp, v); NEXT(ip + 8, sp + 8)
BLOOD
H['57'] = <<'BLOOD'.chomp
let to = vm.fr(fp + 48) + vm.cr(ip + 4).to_u64() * 4
    if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
    NEXT(to, sp)
BLOOD
H['58'] = <<'BLOOD'.chomp
let to = vm.fr(fp + 48) + vm.cr(ip + 4).to_u64() * 4
    if truthy(vm.sr(sp - 8)) {
        if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
        NEXT(to, sp - 8)
    }
    NEXT(ip + 8, sp - 8)
BLOOD
H['59'] = <<'BLOOD'.chomp
if truthy(vm.sr(sp - 8)) { NEXT(ip + 8, sp - 8) }
    let to = vm.fr(fp + 48) + vm.cr(ip + 4).to_u64() * 4
    if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
    NEXT(to, sp - 8)
BLOOD
H['60'] = <<'BLOOD'.chomp
if vm.sr(sp - 8) == NIL {
        let to = vm.fr(fp + 48) + vm.cr(ip + 4).to_u64() * 4
        if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
        NEXT(to, sp - 8)
    }
    NEXT(ip + 8, sp - 8)
BLOOD
H['OP_LOC_LT_LIT_BU'] = <<'BLOOD'.chomp
let x = vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)
    let y = vm.lr(vm.go.lits + vm.cr(ip + 16).to_u64() * 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_LT != 0 {
        if x.to_i64() < y.to_i64() { NEXT(ip + 40, sp) }
        let to = vm.fr(fp + 48) + vm.cr(ip + 8).to_u64() * 4
        if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
        NEXT(to, sp)
    }
    OUT
BLOOD
H['OP_LOC_LT_LIT_BIF'] = <<'BLOOD'.chomp
let x = vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)
    let y = vm.lr(vm.go.lits + vm.cr(ip + 16).to_u64() * 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_LT != 0 {
        if x.to_i64() < y.to_i64() { let to = vm.fr(fp + 48) + vm.cr(ip + 8).to_u64() * 4; if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }; NEXT(to, sp) }
        NEXT(ip + 40, sp)
    }
    OUT
BLOOD
H['OP_LOC_ADD_LIT_SET'] = <<'BLOOD'.chomp
let x = vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)
    let y = vm.lr(vm.go.lits + vm.cr(ip + 16).to_u64() * 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_PLUS != 0 {
        let r = to_int(x) + to_int(y)
        if fits(r) && !vm.go_heap(lp) { vm.vw(lp + vm.cr(ip + 8).to_u64() * 8, int(r)); NEXT(ip + 44, sp) }
    }
    OUT
BLOOD
H['OP_SELF_LOC_OP_LIT'] = <<'BLOOD'.chomp
let x = vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)
    let y = vm.lr(vm.go.lits + vm.cr(ip + 20).to_u64() * 8)
    let sub = vm.cr(ip + 8)
    if is_int(x) && is_int(y) {
        if sub == OP_MINUS && vm.fast.bop_flags & BOP_INT_MINUS != 0 {
            let r = to_int(x) - to_int(y)
            if fits(r) { vm.sw(sp, me); vm.sw(sp + 8, int(r)); NEXT(ip + 36, sp + 16) }
        } else if sub == OP_PLUS && vm.fast.bop_flags & BOP_INT_PLUS != 0 {
            let r = to_int(x) + to_int(y)
            if fits(r) { vm.sw(sp, me); vm.sw(sp + 8, int(r)); NEXT(ip + 36, sp + 16) }
        }
    }
    OUT
BLOOD
H['OP_PLUS'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_PLUS != 0 {
        let r = to_int(x) + to_int(y)
        if fits(r) { vm.sw(sp - 16, int(r)); NEXT(ip + 12, sp - 8) }
    }
    SLOW(W_OP, 12)
BLOOD
H['OP_MINUS'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_MINUS != 0 {
        let r = to_int(x) - to_int(y)
        if fits(r) { vm.sw(sp - 16, int(r)); NEXT(ip + 12, sp - 8) }
    }
    SLOW(W_OP, 12)
BLOOD
H['OP_LT'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_LT != 0 { vm.sw(sp - 16, of_bool(x.to_i64() < y.to_i64())); NEXT(ip + 12, sp - 8) }
    SLOW(W_OP, 12)
BLOOD
H['OP_LE'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_LE != 0 { vm.sw(sp - 16, of_bool(x.to_i64() <= y.to_i64())); NEXT(ip + 12, sp - 8) }
    SLOW(W_OP, 12)
BLOOD
H['OP_GT'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_GT != 0 { vm.sw(sp - 16, of_bool(x.to_i64() > y.to_i64())); NEXT(ip + 12, sp - 8) }
    SLOW(W_OP, 12)
BLOOD
H['OP_GE'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_GE != 0 { vm.sw(sp - 16, of_bool(x.to_i64() >= y.to_i64())); NEXT(ip + 12, sp - 8) }
    SLOW(W_OP, 12)
BLOOD
H['OP_LT_BIF'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_LT != 0 {
        if (x.to_i64() < y.to_i64()) == true {
            let to = vm.fr(fp + 48) + vm.cr(ip + 8).to_u64() * 4
            if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
            NEXT(to, sp - 16)
        }
        NEXT(ip + 20, sp - 16)
    }
    SLOW(W_OP, 12)
BLOOD
H['OP_LT_BU'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if is_int(x) && is_int(y) && vm.fast.bop_flags & BOP_INT_LT != 0 {
        if (x.to_i64() < y.to_i64()) == false {
            let to = vm.fr(fp + 48) + vm.cr(ip + 8).to_u64() * 4
            if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
            NEXT(to, sp - 16)
        }
        NEXT(ip + 20, sp - 16)
    }
    SLOW(W_OP, 12)
BLOOD
H['OP_AREF'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if kind(x) == K_ARRAY && is_int(y) && vm.fast.bop_flags & BOP_ARY_AREF != 0 {
        let ai = slot(x)
        if vm.arrs[ai].cls == 0 {
            let n = vm.arrs[ai].v.len().to_i64()
            let k = if to_int(y) < 0 { to_int(y) + n } else { to_int(y) }
            vm.sw(sp - 16, if k < 0 || k >= n { NIL } else { vm.arrs[ai].v[k.to_u64()] })
            NEXT(ip + 12, sp - 8)
        }
    }
    return vm.go_aref(ip, sp, lp, fp, me)
BLOOD
H['8'] = <<'BLOOD'.chomp
if me & 255 == 20 {
        let oi = me >> 8
        let ci = vm.cr(ip + 4).to_u64()
        let cls = vm.objs[oi].cls
        if cls == vm.fast.iv_caches[ci].c0 {
            let idx = vm.fast.iv_caches[ci].s0.to_u64()
            let v = if idx < vm.objs[oi].iv.len() { vm.objs[oi].iv[idx] } else { UNDEF }
            vm.sw(sp, if v == UNDEF { NIL } else { v })
            NEXT(ip + 8, sp + 8)
        }
    }
    return vm.go_ivar(ip, sp, lp, fp, me)
BLOOD
H['9'] = <<'BLOOD'.chomp
return vm.go_ivar_set(ip, sp, lp, fp, me)
BLOOD
H['OP_GETCONST_LEX'] = <<'BLOOD'.chomp
let ci = vm.cr(ip + 16).to_u64()
    if vm.fast.const_caches[ci].epoch == vm.fast.const_epoch && vm.fast.const_caches[ci].lexical && vm.fast.const_caches[ci].key.to_u64() == vm.fr(fp + 24) >> 32 { vm.sw(sp, vm.fast.const_caches[ci].val); NEXT(ip + 20, sp + 8) }
    OUT
BLOOD
H['22'] = <<'BLOOD'.chomp
return vm.go_text(ip, sp, lp, fp, me)
BLOOD
H['OP_SIZE'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 8)
    if kind(x) == K_ARRAY && vm.fast.bop_flags & (BOP_ARY_SIZE | BOP_ARY_LEN) == BOP_ARY_SIZE | BOP_ARY_LEN && vm.arrs[slot(x)].cls == 0 { vm.sw(sp - 8, int(vm.arrs[slot(x)].v.len().to_i64())); NEXT(ip + 12, sp) }
    SLOW(W_OP, 12)
BLOOD
H['OP_LENGTH'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 8)
    if kind(x) == K_ARRAY && vm.fast.bop_flags & (BOP_ARY_SIZE | BOP_ARY_LEN) == BOP_ARY_SIZE | BOP_ARY_LEN && vm.arrs[slot(x)].cls == 0 { vm.sw(sp - 8, int(vm.arrs[slot(x)].v.len().to_i64())); NEXT(ip + 12, sp) }
    SLOW(W_OP, 12)
BLOOD
H['OP_LOC_AREF_LOC'] = <<'BLOOD'.chomp
let x = vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)
    let y = vm.vr(lp + vm.cr(ip + 8).to_u64() * 8)
    if kind(x) == K_ARRAY && is_int(y) && vm.fast.bop_flags & BOP_ARY_AREF != 0 {
        let ai = slot(x)
        if vm.arrs[ai].cls == 0 {
            let n = vm.arrs[ai].v.len().to_i64()
            let k = if to_int(y) < 0 { to_int(y) + n } else { to_int(y) }
            vm.sw(sp, if k < 0 || k >= n { NIL } else { vm.arrs[ai].v[k.to_u64()] })
            NEXT(ip + 36, sp + 8)
        }
    }
    OUT
BLOOD
H['20'] = <<'BLOOD'.chomp
return vm.go_text(ip, sp, lp, fp, me)
BLOOD
H['52'] = <<'BLOOD'.chomp
return vm.go_text(ip, sp, lp, fp, me)
BLOOD
H['21'] = <<'BLOOD'.chomp
return vm.go_text(ip, sp, lp, fp, me)
BLOOD
H['OP_SEND_PLAIN'] = <<'BLOOD'.chomp
// The quick case only: a method in Ruby, with room and no safepoint due; `g_enter` makes its frame. Everything else
    // is `Vm.go_send_slow`.
    let a = vm.cr(ip + 4)
    let at_r = sp - 8 - (a >> 24).to_u64() * 8
    let recv = vm.sr(at_r)
    let sb = vm.go.sites + (a & 16777215).to_u64() * 64
    if vm.t64(sb) == vm.epoch.to_u64() | vm.go_cls(recv).to_u64() << 32 && vm.t8(sb + 62) == FK_CODE
        && fp + REC < vm.go.s.fr_lim && sp + ROOM < vm.go.st_lim && (!vm.refined || vm.crefs[vm.t32(sb + 32).to_u64()].uses == 0) && !vm.go_tick() {
        return g_enter(mut vm, ip + 12, at_r + 8, sb, fp, recv)
    }
    vm.go.a0 = (a >> 24).to_u64() | 12 << 8; vm.go.a1 = sb; return vm.go_send_slow(ip, sp, lp, fp, me)
BLOOD
H['OP_PUTSELF_SEND0'] = <<'BLOOD'.chomp
// The quick case only: a method in Ruby, with room and no safepoint due; `g_enter` makes its frame. Everything else
    // is `Vm.go_send_slow`.
    let recv = me
    let sb = vm.go.sites + vm.cr(ip + 4).to_u64() * 64
    vm.sw(sp, recv)
    if vm.t64(sb) == vm.epoch.to_u64() | vm.go_cls(recv).to_u64() << 32 && vm.t8(sb + 62) == FK_CODE
        && fp + REC < vm.go.s.fr_lim && sp + ROOM < vm.go.st_lim && (!vm.refined || vm.crefs[vm.t32(sb + 32).to_u64()].uses == 0) && !vm.go_tick() {
        return g_enter(mut vm, ip + 16, sp + 8, sb, fp, recv)
    }
    vm.go.a0 = 16 << 8 | 65536; vm.go.a1 = sb; return vm.go_send_slow(ip, sp + 8, lp, fp, me)
BLOOD
H['OP_GETLOC0_SEND0'] = <<'BLOOD'.chomp
// The quick case only: a method in Ruby, with room and no safepoint due; `g_enter` makes its frame. Everything else
    // is `Vm.go_send_slow`.
    let recv = vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)
    let sb = vm.go.sites + vm.cr(ip + 8).to_u64() * 64
    vm.sw(sp, recv)
    if vm.t64(sb) == vm.epoch.to_u64() | vm.go_cls(recv).to_u64() << 32 && vm.t8(sb + 62) == FK_CODE
        && fp + REC < vm.go.s.fr_lim && sp + ROOM < vm.go.st_lim && (!vm.refined || vm.crefs[vm.t32(sb + 32).to_u64()].uses == 0) && !vm.go_tick() {
        return g_enter(mut vm, ip + 24, sp + 8, sb, fp, recv)
    }
    vm.go.a0 = 24 << 8 | 65536; vm.go.a1 = sb; return vm.go_send_slow(ip, sp + 8, lp, fp, me)
BLOOD
H['OP_SEND_BLK'] = <<'BLOOD'.chomp
let sb = vm.go.sites + vm.cr(ip + 4).to_u64() * 64
    let blk_i = vm.cr(ip + 8)
    let argc = vm.t32(sb + 20).to_u64()
    let at_r = sp - 8 - argc * 8
    let recv = vm.sr(at_r)
    if vm.t64(sb) == vm.epoch.to_u64() | vm.go_cls(recv).to_u64() << 32 && vm.t8(sb + 62) == FK_CODE && vm.t32(sb + 40) == 0 {
        let bs_p1 = vm.iseq_at[(blk_i - 1).to_u64()]
        if bs_p1 != 0 && vm.iseqs[vm.t32(sb + 24).to_u64()].no_capture && vm.iseqs[bs_p1.to_u64() - 1].no_outer {
            // The block names this frame by its place among the interpreter's frames.
            if vm.go.s.mat_fp != fp { return vm.go_mat_again(ip, sp, lp, fp, me) }
            let fi = vm.frames.len() - 1
            let blk = BLK_INLINE_BIT | ((blk_i.to_u64() - 1) << 32) | (fi << 9) | 256u64 | 2u64
            if fp + REC >= vm.go.s.fr_lim || sp + ROOM >= vm.go.st_lim { return vm.go_out(ip, sp, lp, fp) }
            if vm.refined && vm.crefs[vm.t32(sb + 32).to_u64()].uses != 0 { OUT }
            if vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
            let nloc = vm.t16(sb + 60).to_u64()
            let k = argc
            while k < nloc { vm.sw(at_r + 8 + k * 8, NIL); k = k + 1 }
            let nfp = fp + REC
            vm.fw(nfp, ip + 12)
            vm.fw(nfp + 8, at_r + 8)
            vm.fw(nfp + 16, recv)
            vm.fw(nfp + 24, vm.t32(sb + 24).to_u64() | vm.t32(sb + 32).to_u64() << 32)
            vm.fw(nfp + 32, vm.t32(sb + 8).to_u64())
            vm.fw(nfp + 40, blk)
            vm.fw(nfp + 48, vm.go.code + vm.t32(sb + 36).to_u64() * 4)
            GO(vm.go.code + (vm.t32(sb + 36).to_u64() + vm.t32(sb + 28).to_u64()) * 4, at_r + 8 + (if nloc > argc { nloc } else { argc }) * 8, at_r + 8, nfp, recv)
        }
    }
    SLOW(W_SEND_BLK, 12)
BLOOD
H['OP_YIELD_PLAIN'] = <<'BLOOD'.chomp
let a = vm.cr(ip + 4)
    let argc = (a >> 24).to_u64()
    let b = vm.fr(fp + 40)
    if (vm.fr(fp + 32) >> 32) & G_BLOCK == 0 && b != UNDEF && b & BLK_INLINE_BIT != 0 && vm.spread == NIL {
        let bs_p1 = vm.iseq_at[(b >> 32) & 1073741823]
        if bs_p1 != 0 {
            let bsu = bs_p1.to_u64() - 1
            let lead = vm.iseqs[bsu].lead.to_u64()
            let first = sp - argc * 8
            if vm.iseqs[bsu].simple && vm.iseqs[bsu].lead < 120 && vm.iseqs[bsu].locals < 65000 && argc == lead
                && (argc != 1 || vm.iseqs[bsu].flags & 1 != 0 || ((is_int(vm.sr(first)) || kind(vm.sr(first)) == K_STR || kind(vm.sr(first)) == K_SYM) && vm.no_to_ary(vm.sr(first)))) {
                if fp + REC >= vm.go.s.fr_lim || sp + ROOM >= vm.go.st_lim { return vm.go_out(ip, sp, lp, fp) }
                if vm.refined && vm.crefs[vm.frames[(b >> 9) & 8388607].cref.to_u64()].uses != 0 { OUT }
            if vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
                let pfi = (b >> 9) & 8388607
                let nloc = vm.iseqs[bsu].locals.to_u64()
                let k = lead
                while k < nloc { vm.sw(first + k * 8, NIL); k = k + 1 }
                let nfp = fp + REC
                let pme = vm.frames[pfi].me
                vm.fw(nfp, ip + 8)
                vm.fw(nfp + 8, first)
                vm.fw(nfp + 16, pme)
                vm.fw(nfp + 24, bsu | vm.frames[pfi].cref.to_u64() << 32)
                vm.fw(nfp + 32, pfi | (G_BLOCK | (if b & 256 != 0 { G_SKIP } else { 0 })) << 32)
                vm.fw(nfp + 40, if b & 256 != 0 { UNDEF } else { vm.frames[pfi].env })
                vm.fw(nfp + 48, vm.go.code + vm.iseqs[bsu].code_at.to_u64() * 4)
                GO(vm.go.code + vm.iseqs[bsu].code_at.to_u64() * 4, first + nloc * 8, first, nfp, pme)
            }
        }
    }
    if (vm.fr(fp + 32) >> 32) & G_BLOCK == 0 && kind(b) == K_PROC && vm.spread == NIL { return vm.go_yield_proc(ip, sp, lp, fp, me) }
    OUT
BLOOD
H['55'] = <<'BLOOD'.chomp
let v = vm.sr(sp - 8)
    let w4 = vm.fr(fp + 32)
    if (w4 >> 32) & (G_MAT | G_ENTRY) != 0 { return vm.go_leave_cold(ip, sp, lp, fp, me) }
    let at = if (w4 >> 32) & G_BLOCK != 0 { lp } else { lp - 8 }
    vm.sw(at, v)
    // A collection that is due has its turn where the caller goes on, as in the old loop.
    if vm.heap.born >= vm.heap.limit { return vm.go_poll_at(vm.fr(fp), at + 8, vm.fr(fp - REC + 8), fp - REC, vm.fr(fp - REC + 16)) }
    GO(vm.fr(fp), at + 8, vm.fr(fp - REC + 8), fp - REC, vm.fr(fp - REC + 16))
BLOOD
H['OP_LOC_LEAVE'] = <<'BLOOD'.chomp
let v = vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)
    let w4 = vm.fr(fp + 32)
    if (w4 >> 32) & (G_MAT | G_ENTRY) != 0 { return vm.go_leave_cold(ip, sp, lp, fp, me) }
    let at = if (w4 >> 32) & G_BLOCK != 0 { lp } else { lp - 8 }
    vm.sw(at, v)
    // A collection that is due has its turn where the caller goes on, as in the old loop.
    if vm.heap.born >= vm.heap.limit { return vm.go_poll_at(vm.fr(fp), at + 8, vm.fr(fp - REC + 8), fp - REC, vm.fr(fp - REC + 16)) }
    GO(vm.fr(fp), at + 8, vm.fr(fp - REC + 8), fp - REC, vm.fr(fp - REC + 16))
BLOOD
H['0'] = <<'BLOOD'.chomp
NEXT(ip + 4, sp)
BLOOD
H['40'] = <<'BLOOD'.chomp
vm.sw(sp, vm.sr(sp - 8 - vm.cr(ip + 4).to_u64() * 8)); NEXT(ip + 8, sp + 8)
BLOOD
H['41'] = <<'BLOOD'.chomp
vm.sw(sp - 8 - vm.cr(ip + 4).to_u64() * 8, vm.sr(sp - 8)); NEXT(ip + 8, sp)
BLOOD
H['OP_GETLOC1'] = <<'BLOOD'.chomp
let up = vm.fr(fp + 40)
    if (vm.fr(fp + 32) >> 32) & G_BLOCK != 0 && up != UNDEF && up != NIL {
        let e = slot(up)
        vm.sw(sp, vm.envs[e].v[vm.envs[e].v.len() + 2 - vm.cr(ip + 4).to_u64()])
        NEXT(ip + 12, sp + 8)
    }
    OUT
BLOOD
H['OP_SELF_ARY_AT_LOC'] = <<'BLOOD'.chomp
let y = vm.vr(lp + vm.cr(ip + 8).to_u64() * 8)
    if kind(me) == K_ARRAY && is_int(y) {
        let ai = slot(me)
        let n = vm.arrs[ai].v.len().to_i64()
        let k = if to_int(y) < 0 { to_int(y) + n } else { to_int(y) }
        vm.sw(sp, if k < 0 || k >= n { NIL } else { vm.arrs[ai].v[k.to_u64()] })
        NEXT(ip + 28, sp + 8)
    }
    OUT
BLOOD
H['OP_LOC_LT_ARYSIZE_BIF'] = <<'BLOOD'.chomp
let x = vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)
    if is_int(x) && kind(me) == K_ARRAY && vm.fast.bop_flags & BOP_INT_LT != 0 {
        if to_int(x) < vm.arrs[slot(me)].v.len().to_i64() {
            let to = vm.fr(fp + 48) + vm.cr(ip + 8).to_u64() * 4
            if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
            NEXT(to, sp)
        }
        NEXT(ip + 48, sp)
    }
    OUT
BLOOD
H['OP_GETCONST_QUAL'] = <<'BLOOD'.chomp
let from = vm.sr(sp - 8)
    let ci = vm.cr(ip + 12).to_u64()
    if kind(from) == K_CLASS && vm.fast.const_caches[ci].epoch == vm.fast.const_epoch && !vm.fast.const_caches[ci].lexical && vm.fast.const_caches[ci].key == slot(from).to_u32() {
        vm.sw(sp - 8, vm.fast.const_caches[ci].val); NEXT(ip + 16, sp)
    }
    OUT
BLOOD
H['OP_GETLOC0_BU'] = <<'BLOOD'.chomp
if truthy(vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)) { NEXT(ip + 20, sp) }
    let to = vm.fr(fp + 48) + vm.cr(ip + 8).to_u64() * 4
    if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
    NEXT(to, sp)
BLOOD
H['OP_GETLOC0_BIF'] = <<'BLOOD'.chomp
if truthy(vm.vr(lp + vm.cr(ip + 4).to_u64() * 8)) {
        let to = vm.fr(fp + 48) + vm.cr(ip + 8).to_u64() * 4
        if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
        NEXT(to, sp)
    }
    NEXT(ip + 20, sp)
BLOOD
H['OP_GETIVAR_BU'] = <<'BLOOD'.chomp
return vm.go_ivar_branch(ip, sp, lp, fp, me)
BLOOD
H['OP_GETIVAR_DUP_BIF'] = <<'BLOOD'.chomp
return vm.go_ivar_branch(ip, sp, lp, fp, me)
BLOOD
H['OP_ARY_ISIZE'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 8)
    if kind(x) == K_ARRAY { vm.sw(sp - 8, int(vm.arrs[slot(x)].v.len().to_i64())); NEXT(ip + 12, sp) }
    OUT
BLOOD
H['OP_ARY_IAT'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if kind(x) == K_ARRAY && is_int(y) {
        let ai = slot(x)
        let n = vm.arrs[ai].v.len().to_i64()
        let k = if to_int(y) < 0 { to_int(y) + n } else { to_int(y) }
        vm.sw(sp - 16, if k < 0 || k >= n { NIL } else { vm.arrs[ai].v[k.to_u64()] })
        NEXT(ip + 12, sp - 8)
    }
    OUT
BLOOD
H['OP_EQ'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    let b = vm.fast.bop_flags
    if (is_int(x) && is_int(y) && b & BOP_INT_EQ != 0) || (kind(x) == K_SYM && kind(y) == K_SYM && b & BOP_SYM_EQ != 0) {
        vm.sw(sp - 16, of_bool(x == y)); NEXT(ip + 12, sp - 8)
    }
    if (x == NIL && b & BOP_NIL_EQ != 0) || (x == TRUE && b & BOP_TRUE_EQ != 0) || (x == FALSE && b & BOP_FALSE_EQ != 0) {
        vm.sw(sp - 16, of_bool(y == x)); NEXT(ip + 12, sp - 8)
    }
    return vm.go_eq(ip, sp, lp, fp, me)
BLOOD
H['OP_NOT'] = <<'BLOOD'.chomp
return vm.go_not(ip, sp, lp, fp, me)
BLOOD
H['OP_NIL'] = <<'BLOOD'.chomp
return vm.go_not(ip, sp, lp, fp, me)
BLOOD
H['OP_EMPTY'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 8)
    let b = vm.fast.bop_flags
    if kind(x) == K_ARRAY && b & BOP_ARY_EMPTY != 0 && vm.arrs[slot(x)].cls == 0 { vm.sw(sp - 8, of_bool(vm.arrs[slot(x)].v.len() == 0)); NEXT(ip + 12, sp) }
    if kind(x) == K_HASH && b & BOP_HSH_EMPTY != 0 && vm.hshs[slot(x)].cls == 0 { vm.sw(sp - 8, of_bool(vm.hshs[slot(x)].live == 0)); NEXT(ip + 12, sp) }
    if kind(x) == K_STR && b & BOP_STR_EMPTY != 0 && vm.strs[slot(x)].cls == 0 { vm.sw(sp - 8, of_bool(vm.strs[slot(x)].b.len() == 0)); NEXT(ip + 12, sp) }
    SLOW(W_OP, 12)
BLOOD
H['25'] = <<'BLOOD'.chomp
return vm.go_text(ip, sp, lp, fp, me)
BLOOD
H['OP_LTLT'] = <<'BLOOD'.chomp
return vm.go_ltlt(ip, sp, lp, fp, me)
BLOOD
H['OP_ASET'] = <<'BLOOD'.chomp
return vm.go_aset(ip, sp, lp, fp, me)
BLOOD
H['OP_TO_S'] = <<'BLOOD'.chomp
return vm.go_to_s(ip, sp, lp, fp, me)
BLOOD
H['OP_LOC_AREF_LIT'] = <<'BLOOD'.chomp
return vm.go_loc_aref_lit(ip, sp, lp, fp, me)
BLOOD
H['OP_SUPER_PLAIN'] = <<'BLOOD'.chomp
return vm.go_super(ip, sp, lp, fp, me)
BLOOD
H['1'] = <<'BLOOD'.chomp
if vm.cr(ip + 8) == 0 {
        let nl = vm.iseqs[vm.fr(fp + 24) & 4294967295].locals.to_u64() + 2
        vm.sw(sp, vm.vr(lp + (nl - vm.cr(ip + 4).to_u64()) * 8))
        NEXT(ip + 12, sp + 8)
    }
    return vm.go_getloc_up(ip, sp, lp, fp, me)
BLOOD
H['3'] = <<'BLOOD'.chomp
if vm.cr(ip + 8) == 0 {
        let nl = vm.iseqs[vm.fr(fp + 24) & 4294967295].locals.to_u64() + 2
        vm.sw(sp, vm.vr(lp + (nl - vm.cr(ip + 4).to_u64()) * 8))
        NEXT(ip + 12, sp + 8)
    }
    return vm.go_getloc_up(ip, sp, lp, fp, me)
BLOOD
H['5'] = <<'BLOOD'.chomp
if vm.cr(ip + 8) == 0 {
        let nl = vm.iseqs[vm.fr(fp + 24) & 4294967295].locals.to_u64() + 2
        vm.sw(sp, vm.vr(lp + (nl - vm.cr(ip + 4).to_u64()) * 8))
        NEXT(ip + 12, sp + 8)
    }
    return vm.go_getloc_up(ip, sp, lp, fp, me)
BLOOD
H['2'] = <<'BLOOD'.chomp
if vm.cr(ip + 8) == 0 {
        if vm.go_heap(lp) { return vm.go_setloc_heap(ip, sp, lp, fp, me) }
        let nl = vm.iseqs[vm.fr(fp + 24) & 4294967295].locals.to_u64() + 2
        vm.vw(lp + (nl - vm.cr(ip + 4).to_u64()) * 8, vm.sr(sp - 8))
        NEXT(ip + 12, sp - 8)
    }
    OUT
BLOOD
H['4'] = <<'BLOOD'.chomp
if vm.cr(ip + 8) == 0 {
        if vm.go_heap(lp) { return vm.go_setloc_heap(ip, sp, lp, fp, me) }
        let nl = vm.iseqs[vm.fr(fp + 24) & 4294967295].locals.to_u64() + 2
        vm.vw(lp + (nl - vm.cr(ip + 4).to_u64()) * 8, vm.sr(sp - 8))
        NEXT(ip + 12, sp - 8)
    }
    OUT
BLOOD
H['OP_SETLOC1'] = <<'BLOOD'.chomp
return vm.go_setloc1(ip, sp, lp, fp, me)
BLOOD
H['OP_HSH_NEXT'] = <<'BLOOD'.chomp
return vm.go_hsh_next(ip, sp, lp, fp, me)
BLOOD
H['OP_HSH_KEY'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if kind(x) == K_HASH && is_int(y) {
        let hi = slot(x)
        let i = to_int(y).to_u64()
        vm.sw(sp - 16, if i < vm.hshs[hi].keys.len() { vm.hshs[hi].keys[i] } else { NIL })
        NEXT(ip + 12, sp - 8)
    }
    SLOW(W_OP, 12)
BLOOD
H['OP_HSH_VAL'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    if kind(x) == K_HASH && is_int(y) {
        let hi = slot(x)
        let i = to_int(y).to_u64()
        vm.sw(sp - 16, if i < vm.hshs[hi].vals.len() { vm.hshs[hi].vals[i] } else { NIL })
        NEXT(ip + 12, sp - 8)
    }
    SLOW(W_OP, 12)
BLOOD
H['OP_HSH_PAIR'] = <<'BLOOD'.chomp
return vm.go_hsh_pair(ip, sp, lp, fp, me)
BLOOD
H['OP_NEQ'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    let b = vm.fast.bop_flags
    if (is_int(x) && is_int(y) && b & BOP_INT_NEQ != 0) || (kind(x) == K_SYM && kind(y) == K_SYM && b & BOP_SYM_NEQ != 0) {
        vm.sw(sp - 16, of_bool(x != y)); NEXT(ip + 12, sp - 8)
    }
    return vm.go_eq(ip, sp, lp, fp, me)
BLOOD
H['OP_NEQ_BU'] = <<'BLOOD'.chomp
let x = vm.sr(sp - 16)
    let y = vm.sr(sp - 8)
    let b = vm.fast.bop_flags
    if (is_int(x) && is_int(y) && b & BOP_INT_NEQ != 0) || (kind(x) == K_SYM && kind(y) == K_SYM && b & BOP_SYM_NEQ != 0) {
        if x != y { NEXT(ip + 20, sp - 16) }
        let to = vm.fr(fp + 48) + vm.cr(ip + 8).to_u64() * 4
        if to <= ip && vm.go_tick() { return vm.go_poll_at(ip, sp, lp, fp, me) }
        NEXT(to, sp - 16)
    }
    return vm.go_eq(ip, sp, lp, fp, me)
BLOOD
H['12'] = <<'BLOOD'.chomp
let from = vm.sr(sp - 16)
    let lexical = from == NIL && vm.sr(sp - 8) == TRUE
    let ci = vm.cr(ip + 4).to_u64()
    let key = if lexical { (vm.fr(fp + 24) >> 32).to_u32() } else if kind(from) == K_CLASS { slot(from).to_u32() } else { 0 }
    if vm.fast.const_caches[ci].epoch == vm.fast.const_epoch && vm.fast.const_caches[ci].lexical == lexical && vm.fast.const_caches[ci].key == key && (lexical || kind(from) == K_CLASS) {
        vm.sw(sp - 16, vm.fast.const_caches[ci].val); NEXT(ip + 8, sp - 8)
    }
    OUT
BLOOD
H['37'] = <<'BLOOD'.chomp
return vm.go_shuffle(ip, sp, lp, fp, me)
BLOOD
H['38'] = <<'BLOOD'.chomp
let y = vm.sr(sp - 8)
    vm.sw(sp - 8, vm.sr(sp - 16)); vm.sw(sp - 16, y)
    NEXT(ip + 4, sp)
BLOOD
H['39'] = <<'BLOOD'.chomp
return vm.go_shuffle(ip, sp, lp, fp, me)
BLOOD
H['42'] = <<'BLOOD'.chomp
NEXT(ip + 8, sp - vm.cr(ip + 4).to_u64() * 8)
BLOOD
H['OP_SEND_AMP'] = <<'BLOOD'.chomp
SLOW(W_SEND_AMP, 12)
BLOOD
H['OP_SEND_KW'] = <<'BLOOD'.chomp
SLOW(W_SUPER_KW, 12)
BLOOD
H['OP_SUPER_KW'] = <<'BLOOD'.chomp
SLOW(W_SUPER_KW, 12)
BLOOD
H['51'] = <<'BLOOD'.chomp
SLOW(W_SEND, 12)
BLOOD
H['53'] = <<'BLOOD'.chomp
SLOW(W_SUPER, 12)
BLOOD
# A fused instruction whose first part is one of the above keeps the rest of its code as it was written: after that
# part the loop goes on at the branch that follows.
{ "OP_PUTSELF_SEND0_BU" => "OP_PUTSELF_SEND0", "OP_PUTSELF_SEND0_BIF" => "OP_PUTSELF_SEND0", "OP_EQ_BU" => "OP_EQ",
  "OP_NIL_BU" => "OP_NIL", "OP_NIL_BIF" => "OP_NIL", "OP_EMPTY_BU" => "OP_EMPTY", "OP_EMPTY_BIF" => "OP_EMPTY",
  "OP_NOT_BU" => "OP_NOT" }.each { |fused, first| H[fused] = H.fetch(first) }

# Parts of instructions: functions with the loop's six arguments that are reached from an instruction's function by a
# jump, where one function would need more registers than there are without saving some.
P = {}
# Enter a method in Ruby that a site has cached: `ip` is where the caller goes on, `sp` where the method's locals start
# (its arguments are there, the receiver below them), `lp` the site, `me` the receiver.
P['g_enter'] = <<'BLOOD'.chomp
let sb = lp
    let nloc = vm.t16(sb + 60).to_u64()
    let argc = vm.t32(sb + 20).to_u64()
    let k = argc
    while k < nloc { vm.sw(sp + k * 8, NIL); k = k + 1 }
    let nfp = fp + REC
    vm.fw(nfp, ip)
    vm.fw(nfp + 8, sp)
    vm.fw(nfp + 16, me)
    vm.fw(nfp + 24, vm.t32(sb + 24).to_u64() | vm.t32(sb + 32).to_u64() << 32)
    vm.fw(nfp + 32, vm.t32(sb + 8).to_u64())
    vm.fw(nfp + 40, NIL)
    vm.fw(nfp + 48, vm.go.code + vm.t32(sb + 36).to_u64() * 4)
    GO(vm.go.code + (vm.t32(sb + 36).to_u64() + vm.t32(sb + 28).to_u64()) * 4, sp + (if nloc > argc { nloc } else { argc }) * 8, sp, nfp, me)
BLOOD

SIG = "mut vm: Vm, ip: u64, sp: u64, lp: u64, fp: u64, me: u64"
# A release build makes the call of the next instruction a jump. A build without optimisation does not, and would use
# machine stack for every instruction; there each function hands the next state back to a loop instead (status 2).
JUMPS = ENV["BOR_MODE"].to_s.include?("--release")
NAMES = H.keys.to_h { |l| [l, l.match?(/\A\d+\z/) ? "g_i#{l}" : "g_" + l.downcase.sub("op_", "").gsub(/\W/, "")] }
$n = 0

# The arguments of a call whose text starts after its opening bracket, and the place after its closing one.
def split_args(text, k)
  depth = 1; m = k; args = []; cur = k
  while depth > 0
    c = text[m]
    if "([{".include?(c) then depth += 1
    elsif ")]}".include?(c) then depth -= 1
    elsif c == "," && depth == 1 then args << text[cur...m].strip; cur = m + 1
    end
    m += 1
  end
  args << text[cur...m - 1].strip
  [args, m]
end

def dispatch(args)
  ip, sp, lp, fp, me = args
  return "{ return vm.go_to(#{ip}, #{sp}, #{lp}, #{fp}, #{me}) }" unless JUMPS
  return "{ return g_next(mut vm, #{ip}, #{sp}, #{lp}, #{fp}, #{me}) }" unless ENV["BOR_LOOP_INLINE"]
  jumps(args)
end

def jumps(args)
  $n += 1; n = $n
  ip, sp, lp, fp, me = args
  arms = NAMES.map { |label, fn| " #{label} => { return #{fn}(mut vm, i#{n}, s#{n}, l#{n}, f#{n}, m#{n}) }," }.join
  "{ let i#{n} = #{ip}; let s#{n} = #{sp}; let l#{n} = #{lp}; let f#{n} = #{fp}; let m#{n} = #{me}; " \
    "match vm.cr(i#{n}) {#{arms} _ => { return vm.go_old(i#{n}, s#{n}, l#{n}, f#{n}, m#{n}) }, } }"
end

def expand(text)
  [["NEXT(", ->(a) { dispatch(a + %w[lp fp me]) }], ["GO(", ->(a) { dispatch(a) }]].each do |macro, fill|
    res = +""; i = 0
    while (j = text.index(macro, i))
      args, m = split_args(text, j + macro.size)
      res << text[i...j] << fill.(args); i = m
    end
    text = res << text[i..]
  end
  text = text.gsub(/SLOW\((\w+), (\d+)\)/) { "{ vm.go.a0 = #{$1} | #{$2} << 8; return vm.go_slow(ip, sp, lp, fp, me) }" }
  text.gsub("OUT", "{ return vm.go_old(ip, sp, lp, fp, me) }")
end

out = ["// Written by loop.rb. Do not edit.", "namespace rb", ""]
H.each do |label, body|
  out << "@overflow(wrap) fn #{NAMES[label]}(#{SIG}) -> u64 needs { Os } {\n    #{expand(body)}\n}\n"
end
P.each do |name, body|
  out << "@inline(never) @overflow(wrap) fn #{name}(#{SIG}) -> u64 needs { Os } {\n    #{expand(body)}\n}\n"
end
if JUMPS
  out << "/// The instruction at `ip`.\n@inline(never) pub fn g_next(#{SIG}) -> u64 needs { Os } {\n    #{jumps(%w[ip sp lp fp me])}\n}\n"
  out << "/// Go on at `ip`: the last thing a function of the loop does.\n@inline(always) pub fn Vm.go_to(#{SIG}) -> u64 needs { Os } { g_next(mut vm, ip, sp, lp, fp, me) }\n"
else
  arms = NAMES.map { |label, fn| "            #{label} => #{fn}(mut vm, i, s, l, f, m)," }.join("\n")
  out << <<~BLOOD
    /// The instructions from `ip` on, one after another, until one ends the run.
    pub fn g_next(#{SIG}) -> u64 needs { Os } {
        let i = ip
        let s = sp
        let l = lp
        let f = fp
        let m = me
        while true {
            // Code, sites and literals may have been added by the instruction before: what is there now is in range.
            vm.go_lims()
            if vm.go.log { std.sys.Stdio.eprintln("go: instruction ${vm.cr(i)}") }
            let r = match vm.cr(i) {
    #{arms}
                _ => vm.go_old(i, s, l, f, m),
            }
            if r != 2 { return r }
            i = vm.go.t_ip
            s = vm.go.t_sp
            l = vm.go.t_lp
            f = vm.go.t_fp
            m = vm.go.t_me
        }
        0
    }
    /// Go on at `ip`: the last thing a function of the loop does.
    @inline pub fn Vm.go_to(#{SIG}) -> u64 { vm.go.t_ip = ip; vm.go.t_sp = sp; vm.go.t_lp = lp; vm.go.t_fp = fp; vm.go.t_me = me; 2 }
  BLOOD
end
File.write(File.join(__dir__, "src/loop.blood"), out.join("\n"))
# A release build reads and writes without tests; every other build tests each address (see src/raw.blood).
checked = !ENV["BOR_MODE"].to_s.include?("--release")
# A package (package.sh sets BOR_PACKAGE=1) is built without what only tests need: the second loop cannot be switched on
# in it, nor can the switches that change what a program does.
test_build = ENV["BOR_PACKAGE"] != "1"
small_limits = test_build && ENV["BOR_SMALL_LIMITS"] == "1"
mode = "// Written by loop.rb. Do not edit.\nnamespace rb\n\npub const RAW_CHECK: bool = #{checked}\n" \
  "/// False in a package: BOR_GO and BOR_COMPILE are not read there, and the second loop's code is left out.\npub const TEST_BUILD: bool = #{test_build}\n" \
  "/// True only in small-limits test builds (`BOR_SMALL_LIMITS=1`).\npub const SMALL_LIMITS: bool = #{small_limits}\n"
path = File.join(__dir__, "src/raw_mode.blood")
File.write(path, mode) unless File.exist?(path) && File.read(path) == mode
puts "#{H.size} instructions in the new loop"
