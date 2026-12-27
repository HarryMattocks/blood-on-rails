/* Ripper asks CRuby's symbol numbers what kind of name they stand for. So it works with numbers made the same way, and these
 * lead to the engine's and back. Included after CRuby's symbol.h. */
ID bor_ripper_number(ID id);
ID bor_ripper_id(ID id);
VALUE bor_message(void);
ID bor_temporary_id(size_t n);
#undef rb_intern
#undef rb_intern2
#undef rb_intern3
#undef rb_intern_const
#undef ID2SYM
#undef SYM2ID
#undef STATIC_ID2SYM
#define rb_intern(s) bor_ripper_number((rb_intern)(s))
#define rb_intern2(s, n) bor_ripper_number((rb_intern2)(s, n))
#define rb_intern3(s, n, e) bor_ripper_number((rb_intern3)(s, n, e))
#define rb_intern_str(s) bor_ripper_number((rb_intern_str)(s))
#define rb_intern_const(s) bor_ripper_number((rb_intern2)(s, (long)strlen(s)))
#define rb_id2str(id) (rb_id2str)(bor_ripper_id(id))
#define rb_id2name(id) (rb_id2name)(bor_ripper_id(id))
#define ID2SYM(id) (rb_id2sym)(bor_ripper_id(id))
#define STATIC_ID2SYM(id) ID2SYM(id)
#define SYM2ID(sym) bor_ripper_number((rb_sym2id)(sym))
#define rb_make_temporary_id(n) bor_temporary_id(n)
