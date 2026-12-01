/*
 * Minimal stand-in for Windows' system icuuc.dll, for running Qt's MSVC host tools (qmake,
 * moc, rcc, uic) under Wine, which has no ICU. Qt6Core imports only these ucnv_* converter
 * entry points (QStringConverter's non-UTF codecs); the build tools only use UTF-8/Latin-1,
 * so "no converters available" is a correct answer. Never shipped: it only lives in the
 * build image's Wine prefix. Exports are unversioned, like the Windows system ICU.
 */
#include <stddef.h>

#define U_FILE_ACCESS_ERROR 4
typedef int UErrorCode;

static void fail(UErrorCode *err) { if (err && *err <= 0) *err = U_FILE_ACCESS_ERROR; }

void *ucnv_open(const char *name, UErrorCode *err) { (void)name; fail(err); return NULL; }
void ucnv_close(void *cnv) { (void)cnv; }
void ucnv_reset(void *cnv) { (void)cnv; }
signed char ucnv_getMaxCharSize(const void *cnv) { (void)cnv; return 1; }
const char *ucnv_getName(const void *cnv, UErrorCode *err) { (void)cnv; fail(err); return NULL; }
void ucnv_getToUCallBack(const void *cnv, void **a, const void **c) { (void)cnv; if (a) *a = NULL; if (c) *c = NULL; }
void ucnv_getFromUCallBack(const void *cnv, void **a, const void **c) { (void)cnv; if (a) *a = NULL; if (c) *c = NULL; }
void ucnv_setToUCallBack(void *cnv, void *n, const void *nc, void **o, const void **oc, UErrorCode *err) { (void)cnv; (void)n; (void)nc; (void)o; (void)oc; fail(err); }
void ucnv_setFromUCallBack(void *cnv, void *n, const void *nc, void **o, const void **oc, UErrorCode *err) { (void)cnv; (void)n; (void)nc; (void)o; (void)oc; fail(err); }
void ucnv_cbToUWriteUChars(void *args, const void *s, int len, int off, UErrorCode *err) { (void)args; (void)s; (void)len; (void)off; fail(err); }
void ucnv_cbFromUWriteUChars(void *args, const void **s, const void *l, int off, UErrorCode *err) { (void)args; (void)s; (void)l; (void)off; fail(err); }
void ucnv_toUnicode(void *cnv, void **t, const void *tl, const char **s, const char *sl, int *o, signed char f, UErrorCode *err) { (void)cnv; (void)t; (void)tl; (void)s; (void)sl; (void)o; (void)f; fail(err); }
void ucnv_fromUnicode(void *cnv, char **t, const char *tl, const void **s, const void *sl, int *o, signed char f, UErrorCode *err) { (void)cnv; (void)t; (void)tl; (void)s; (void)sl; (void)o; (void)f; fail(err); }
int ucnv_toUCountPending(const void *cnv, UErrorCode *err) { (void)cnv; fail(err); return 0; }
int ucnv_fromUCountPending(const void *cnv, UErrorCode *err) { (void)cnv; fail(err); return 0; }
const char *ucnv_getStandardName(const char *n, const char *s, UErrorCode *err) { (void)n; (void)s; fail(err); return NULL; }
const char *ucnv_getAvailableName(int n) { (void)n; return NULL; }
int ucnv_countAvailable(void) { return 0; }
void UCNV_FROM_U_CALLBACK_SUBSTITUTE(const void *c, void *a, const void *s, int l, int cp, int r, UErrorCode *err) { (void)c; (void)a; (void)s; (void)l; (void)cp; (void)r; fail(err); }
void UCNV_TO_U_CALLBACK_SUBSTITUTE(const void *c, void *a, const char *s, int l, int r, UErrorCode *err) { (void)c; (void)a; (void)s; (void)l; (void)r; fail(err); }
