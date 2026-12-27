/* Both ways between the engine's ids and numbers made like CRuby's: a number of its own for a known name, else
 * the engine's id above all of those, with the kind of name in the low bits. */
#include "ids.h"
#define BASE ((ID)1 << 20)
int rb_enc_symname_type(const char *name, long len, rb_encoding *enc, unsigned int allowed_attrset);

static st_table *to, *from;

static void
learn(ID number, const char *name, long len)
{
    ID id = (rb_intern2)(name, len);
    st_insert(to, number, id);
    st_insert(from, id, number);
}

static void
start(void)
{
    if (to) return;
    to = st_init_numtable();
    from = st_init_numtable();
    for (int c = '!'; c <= '~'; c++) {
        char name = (char)c;
        if (!ISALNUM(c) && c != '_') learn(c, &name, 1);
    }
#define X(id, name) learn(id, name, sizeof(name) - 1);
    KNOWN(X)
#undef X
}

ID
bor_ripper_id(ID number)
{
    st_data_t id;
    start();
    if (number >> ID_SCOPE_SHIFT >= BASE) return (number >> ID_SCOPE_SHIFT) - BASE;
    return st_lookup(to, number, &id) ? (ID)id : 0;
}

ID
bor_ripper_number(ID id)
{
    st_data_t number;
    if (!id) return 0;
    start();
    if (!st_lookup(from, id, &number)) {
        VALUE name = (rb_id2str)(id);
        const char *s = RSTRING_PTR(name);
        long len = RSTRING_LEN(name);
        int type = rb_enc_symname_type(s, len, rb_enc_get(name), ~(~0U << (1 << ID_SCOPE_SHIFT)) & ~(1U << ID_ATTRSET));
        if (type < 0) type = ID_JUNK;
        number = ((id + BASE) << ID_SCOPE_SHIFT) | type;
        st_insert(from, id, number);
        RB_GC_GUARD(name);
    }
    return (ID)number;
}

/* A local that no program can name. */
ID
bor_temporary_id(size_t n)
{
    char name[32];
    return bor_ripper_number((rb_intern2)(name, snprintf(name, sizeof name, "\2%zu", n)));
}
