#include "lexer.h"

#include <stdlib.h>
#include <string.h>

void tokenlist_free(TokenList *tl) {
    for (size_t i = 0; i < tl->len; i++) {
        free(tl->items[i].text);
    }
    free(tl->items);
    tl->items = NULL;
    tl->len = 0;
    tl->cap = 0;
}

void commentlist_free(CommentList *cl) {
    if (!cl) return;
    for (size_t i = 0; i < cl->len; i++) {
        free(cl->items[i].text);
    }
    free(cl->items);
    cl->items = NULL;
    cl->len = 0;
    cl->cap = 0;
}

static void cl_push(CommentList *cl, CommentSpan cs) {
    if (cl->len == cl->cap) {
        cl->cap = cl->cap ? cl->cap * 2 : 16;
        cl->items = xrealloc(cl->items, cl->cap * sizeof(CommentSpan));
    }
    cl->items[cl->len++] = cs;
}

static void tl_push(TokenList *tl, Token tok) {
    if (tl->len == tl->cap) {
        tl->cap = tl->cap ? tl->cap * 2 : 64;
        tl->items = xrealloc(tl->items, tl->cap * sizeof(Token));
    }
    tl->items[tl->len++] = tok;
}

static int hex_val(int c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static bool parse_escape(const char *src, size_t len, size_t *pos, int *col,
                         SrcLoc loc, uint8_t *out_byte, DiagList *diags) {
    if (*pos >= len) {
        diag_error(diags, loc, "unterminated escape sequence");
        return false;
    }
    char c = src[(*pos)++];
    (*col)++;
    switch (c) {
    case '\\': *out_byte = '\\'; return true;
    case '"':  *out_byte = '"';  return true;
    case '\'': *out_byte = '\''; return true;
    case 'n':  *out_byte = '\n'; return true;
    case 'r':  *out_byte = '\r'; return true;
    case 't':  *out_byte = '\t'; return true;
    case '0':  *out_byte = '\0'; return true;
    case 'x': {
        if (*pos + 2 > len) {
            diag_error(diags, loc, "invalid hex escape: expected exactly two hex digits after \\x");
            return false;
        }
        int h1 = hex_val((unsigned char)src[*pos]);
        int h2 = hex_val((unsigned char)src[*pos + 1]);
        if (h1 < 0 || h2 < 0) {
            diag_error(diags, loc, "invalid hex escape: expected exactly two hex digits after \\x");
            return false;
        }
        *pos += 2;
        *col += 2;
        *out_byte = (uint8_t)((h1 << 4) | h2);
        return true;
    }
    default:
        diag_error(diags, loc, "unknown escape sequence '\\%c'", c);
        return false;
    }
}

bool lex_source(const char *filename, const char *src, size_t src_len,
                TokenList *out, DiagList *diags) {
    return lex_source_ex(filename, src, src_len, out, NULL, diags);
}

bool lex_source_ex(const char *filename, const char *src, size_t src_len,
                   TokenList *out, CommentList *comments_out, DiagList *diags) {
    out->items = NULL;
    out->len = 0;
    out->cap = 0;
    if (comments_out) {
        comments_out->items = NULL;
        comments_out->len = 0;
        comments_out->cap = 0;
    }
    size_t start_errs = diags->len;

    size_t i = 0;
    int line = 1;
    int col = 1;

    while (i < src_len) {
        unsigned char c = (unsigned char)src[i];

        /* Horizontal whitespace */
        if (c == ' ' || c == '\t' || c == '\r' || c == '\v' || c == '\f') {
            i++;
            col++;
            continue;
        }

        /* Newline */
        if (c == '\n') {
            Token t = { .kind = TOK_NEWLINE, .loc = { filename, line, col } };
            tl_push(out, t);
            i++;
            line++;
            col = 1;
            continue;
        }

        /* Line and block comments */
        if (c == '/' && i + 1 < src_len && src[i + 1] == '/') {
            int start_line = line;
            int start_col = col;
            i += 2;
            col += 2;
            size_t body_start = i;
            while (i < src_len && src[i] != '\n') {
                i++;
                col++;
            }
            if (comments_out) {
                size_t blen = i - body_start;
                char *body = xmalloc(blen + 1);
                if (blen) memcpy(body, src + body_start, blen);
                body[blen] = '\0';
                cl_push(comments_out, (CommentSpan){
                    .line = start_line,
                    .col = start_col,
                    .is_line_comment = true,
                    .text = body,
                });
            }
            continue;
        }
        if (c == '/' && i + 1 < src_len && src[i + 1] == '*') {
            SrcLoc open_loc = { filename, line, col };
            i += 2;
            col += 2;
            size_t body_start = i;
            size_t body_end = i;
            bool closed = false;
            while (i + 1 < src_len) {
                if (src[i] == '*' && src[i + 1] == '/') {
                    body_end = i;
                    i += 2;
                    col += 2;
                    closed = true;
                    break;
                }
                if (src[i] == '\n') {
                    line++;
                    col = 1;
                } else {
                    col++;
                }
                i++;
            }
            if (!closed) {
                diag_error(diags, open_loc, "unterminated block comment");
                break;
            }
            if (comments_out) {
                size_t blen = body_end - body_start;
                char *body = xmalloc(blen + 1);
                if (blen) memcpy(body, src + body_start, blen);
                body[blen] = '\0';
                cl_push(comments_out, (CommentSpan){
                    .line = open_loc.line,
                    .col = open_loc.col,
                    .is_line_comment = false,
                    .text = body,
                });
            }
            continue;
        }

        SrcLoc loc = { filename, line, col };

        /* Bare semicolon is explicitly a syntax error */
        if (c == ';') {
            diag_error(diags, loc, "unexpected ';' (use '//' or '/* ... */' for comments)");
            i++;
            col++;
            continue;
        }

        /* String literal */
        if (c == '"') {
            i++;
            col++;
            ByteBuf buf;
            bytebuf_init(&buf);
            bool closed = false;
            while (i < src_len) {
                char sc = src[i];
                if (sc == '"') {
                    i++;
                    col++;
                    closed = true;
                    break;
                }
                if (sc == '\n' || sc == '\r') {
                    diag_error(diags, loc, "unterminated string literal");
                    break;
                }
                if (sc == '\\') {
                    SrcLoc eloc = { filename, line, col };
                    i++;
                    col++;
                    uint8_t b = 0;
                    if (parse_escape(src, src_len, &i, &col, eloc, &b, diags)) {
                        bytebuf_push(&buf, b);
                    }
                } else {
                    bytebuf_push(&buf, (uint8_t)sc);
                    i++;
                    col++;
                }
            }
            if (!closed) {
                if (i >= src_len) diag_error(diags, loc, "unterminated string literal");
                bytebuf_free(&buf);
                continue;
            }
            char *s = xmalloc(buf.len + 1);
            if (buf.len) memcpy(s, buf.data, buf.len);
            s[buf.len] = '\0';
            Token t = {
                .kind = TOK_STRING,
                .loc = loc,
                .text = s,
                .text_len = buf.len,
            };
            bytebuf_free(&buf);
            tl_push(out, t);
            continue;
        }

        /* Character literal */
        if (c == '\'') {
            i++;
            col++;
            uint8_t ch = 0;
            bool ok = true;
            if (i >= src_len || src[i] == '\n' || src[i] == '\r') {
                diag_error(diags, loc, "unterminated character literal");
                continue;
            }
            if (src[i] == '\'') {
                diag_error(diags, loc, "empty character literal");
                i++;
                col++;
                continue;
            }
            if (src[i] == '\\') {
                SrcLoc eloc = { filename, line, col };
                i++;
                col++;
                ok = parse_escape(src, src_len, &i, &col, eloc, &ch, diags);
            } else {
                ch = (uint8_t)src[i++];
                col++;
            }
            if (i >= src_len || src[i] != '\'') {
                diag_error(diags, loc, "character literal must denote exactly one byte");
                while (i < src_len && src[i] != '\'' && src[i] != '\n') {
                    i++;
                    col++;
                }
                if (i < src_len && src[i] == '\'') {
                    i++;
                    col++;
                }
                continue;
            }
            i++;
            col++;
            if (ok) {
                Token t = {
                    .kind = TOK_INT,
                    .loc = loc,
                    .int_val = i128_from_u64(ch),
                };
                tl_push(out, t);
            }
            continue;
        }

        /* Numbers: decimal, 0x..., 0b..., floats, or AArch64 arrangement suffix after '.' (e.g. v0.16b) */
        if (c >= '0' && c <= '9') {
            /* Check for AArch64 vector arrangement suffix immediately after '.' (e.g. v0.16b, v1.4s) */
            if (out->len > 0 && out->items[out->len - 1].kind == TOK_DOT &&
                out->items[out->len - 1].loc.line == line &&
                out->items[out->len - 1].loc.col + 1 == col) {
                size_t k = i;
                while (k < src_len && src[k] >= '0' && src[k] <= '9') k++;
                if (k < src_len && is_ident_start((unsigned char)src[k])) {
                    size_t start = i;
                    while (i < src_len && is_ident_char((unsigned char)src[i])) {
                        i++;
                        col++;
                    }
                    tl_push(out, (Token){
                        .kind = TOK_IDENT,
                        .loc = loc,
                        .text = xstrndup(src + start, i - start),
                        .text_len = i - start,
                    });
                    continue;
                }
            }

            /* Check for hex float literal: 0x... with '.' or 'p'/'P' */
            if (c == '0' && i + 1 < src_len && (src[i + 1] == 'x' || src[i + 1] == 'X')) {
                size_t k = i + 2;
                bool has_dot = false, has_p = false;
                while (k < src_len && (hex_val((unsigned char)src[k]) >= 0)) k++;
                if (k < src_len && src[k] == '.' && !(k + 1 < src_len && src[k + 1] == '.')) {
                    has_dot = true;
                    k++;
                    while (k < src_len && (hex_val((unsigned char)src[k]) >= 0)) k++;
                }
                if (k < src_len && (src[k] == 'p' || src[k] == 'P')) {
                    has_p = true;
                    k++;
                    if (k < src_len && (src[k] == '+' || src[k] == '-')) k++;
                    while (k < src_len && src[k] >= '0' && src[k] <= '9') k++;
                }
                if (has_dot || has_p) {
                    char *raw = xstrndup(src + i, k - i);
                    char *endp = NULL;
                    double fv = strtod(raw, &endp);
                    if (!has_p || !endp || *endp != '\0') {
                        diag_error(diags, loc, "invalid hexadecimal floating-point literal '%s'", raw);
                        free(raw);
                    } else {
                        tl_push(out, (Token){
                            .kind = TOK_FLOAT,
                            .loc = loc,
                            .text = raw,
                            .text_len = k - i,
                            .float_val = fv,
                        });
                    }
                    col += (int)(k - i);
                    i = k;
                    continue;
                }
            }

            /* Check for decimal float literal: digits '.' digits [e[+-]digits] or digits e[+-]digits */
            if (!(c == '0' && i + 1 < src_len &&
                  (src[i + 1] == 'x' || src[i + 1] == 'X' || src[i + 1] == 'b' || src[i + 1] == 'B'))) {
                size_t k = i;
                while (k < src_len && src[k] >= '0' && src[k] <= '9') k++;
                bool is_flt = false;
                if (k + 1 < src_len && src[k] == '.' && src[k + 1] >= '0' && src[k + 1] <= '9') {
                    is_flt = true;
                    k++;
                    while (k < src_len && src[k] >= '0' && src[k] <= '9') k++;
                }
                if (k < src_len && (src[k] == 'e' || src[k] == 'E')) {
                    size_t ek = k + 1;
                    if (ek < src_len && (src[ek] == '+' || src[ek] == '-')) ek++;
                    if (ek < src_len && src[ek] >= '0' && src[ek] <= '9') {
                        is_flt = true;
                        k = ek;
                        while (k < src_len && src[k] >= '0' && src[k] <= '9') k++;
                    }
                }
                if (is_flt) {
                    char *raw = xstrndup(src + i, k - i);
                    char *endp = NULL;
                    double fv = strtod(raw, &endp);
                    if (!endp || *endp != '\0') {
                        diag_error(diags, loc, "invalid floating-point literal '%s'", raw);
                        free(raw);
                    } else {
                        tl_push(out, (Token){
                            .kind = TOK_FLOAT,
                            .loc = loc,
                            .text = raw,
                            .text_len = k - i,
                            .float_val = fv,
                        });
                    }
                    col += (int)(k - i);
                    i = k;
                    continue;
                }
            }

            I128 val = i128_from_i64(0);
            bool bad = false;
            if (c == '0' && i + 1 < src_len && (src[i + 1] == 'x' || src[i + 1] == 'X')) {
                i += 2;
                col += 2;
                size_t digits = 0;
                while (i < src_len && is_ident_char((unsigned char)src[i])) {
                    int hv = hex_val((unsigned char)src[i]);
                    if (hv < 0) {
                        diag_error(diags, loc, "invalid digit '%c' in hexadecimal literal", src[i]);
                        bad = true;
                    } else {
                        val = i128_add(i128_shl(val, 4), i128_from_i64(hv));
                    }
                    digits++;
                    i++;
                    col++;
                }
                if (digits == 0) {
                    diag_error(diags, loc, "hexadecimal literal requires at least one digit");
                    bad = true;
                }
            } else if (c == '0' && i + 1 < src_len && (src[i + 1] == 'b' || src[i + 1] == 'B')) {
                i += 2;
                col += 2;
                size_t digits = 0;
                while (i < src_len && is_ident_char((unsigned char)src[i])) {
                    if (src[i] != '0' && src[i] != '1') {
                        diag_error(diags, loc, "invalid digit '%c' in binary literal", src[i]);
                        bad = true;
                    } else {
                        val = i128_add(i128_shl(val, 1), i128_from_i64(src[i] - '0'));
                    }
                    digits++;
                    i++;
                    col++;
                }
                if (digits == 0) {
                    diag_error(diags, loc, "binary literal requires at least one digit");
                    bad = true;
                }
            } else {
                while (i < src_len && is_ident_char((unsigned char)src[i])) {
                    if (src[i] < '0' || src[i] > '9') {
                        diag_error(diags, loc, "invalid digit '%c' in decimal literal", src[i]);
                        bad = true;
                    } else {
                        val = i128_add(i128_mul(val, i128_from_i64(10)), i128_from_i64(src[i] - '0'));
                    }
                    i++;
                    col++;
                }
            }
            if (!bad) {
                Token t = { .kind = TOK_INT, .loc = loc, .int_val = val };
                tl_push(out, t);
            }
            continue;
        }

        /* Identifier */
        if (is_ident_start(c)) {
            size_t start = i;
            while (i < src_len && is_ident_char((unsigned char)src[i])) {
                i++;
                col++;
            }
            Token t = {
                .kind = TOK_IDENT,
                .loc = loc,
                .text = xstrndup(src + start, i - start),
                .text_len = i - start,
            };
            tl_push(out, t);
            continue;
        }

        /* Dot: either standalone '.' (after IDENT for qualified name or b.eq) or '.local' */
        if (c == '.') {
            bool prev_is_ident = (out->len > 0 && out->items[out->len - 1].kind == TOK_IDENT &&
                                  out->items[out->len - 1].loc.line == line &&
                                  out->items[out->len - 1].loc.col + (int)out->items[out->len - 1].text_len == col);
            if (!prev_is_ident && i + 1 < src_len && is_ident_start((unsigned char)src[i + 1])) {
                size_t start = i;
                i++;
                col++;
                while (i < src_len && is_ident_char((unsigned char)src[i])) {
                    i++;
                    col++;
                }
                Token t = {
                    .kind = TOK_DOT_IDENT,
                    .loc = loc,
                    .text = xstrndup(src + start, i - start),
                    .text_len = i - start,
                };
                tl_push(out, t);
                continue;
            }
            Token t = { .kind = TOK_DOT, .loc = loc };
            tl_push(out, t);
            i++;
            col++;
            continue;
        }

        /* Three- and two-char operators */
        if (c == '<' && i + 2 < src_len && src[i + 1] == '<' && src[i + 2] == '=') {
            tl_push(out, (Token){ .kind = TOK_SHLEQ, .loc = loc });
            i += 3; col += 3;
            continue;
        }
        if (c == '>' && i + 2 < src_len && src[i + 1] == '>' && src[i + 2] == '=') {
            tl_push(out, (Token){ .kind = TOK_SHREQ, .loc = loc });
            i += 3; col += 3;
            continue;
        }
        if (c == '<' && i + 1 < src_len && src[i + 1] == '<') {
            tl_push(out, (Token){ .kind = TOK_SHL, .loc = loc });
            i += 2; col += 2;
            continue;
        }
        if (c == '>' && i + 1 < src_len && src[i + 1] == '>') {
            tl_push(out, (Token){ .kind = TOK_SHR, .loc = loc });
            i += 2; col += 2;
            continue;
        }
        if (c == '<' && i + 1 < src_len && src[i + 1] == '=') {
            tl_push(out, (Token){ .kind = TOK_LE, .loc = loc });
            i += 2; col += 2;
            continue;
        }
        if (c == '>' && i + 1 < src_len && src[i + 1] == '=') {
            tl_push(out, (Token){ .kind = TOK_GE, .loc = loc });
            i += 2; col += 2;
            continue;
        }
        if (c == '+' && i + 1 < src_len && src[i + 1] == '=') {
            tl_push(out, (Token){ .kind = TOK_PLUSEQ, .loc = loc });
            i += 2; col += 2;
            continue;
        }
        if (c == '-' && i + 1 < src_len && src[i + 1] == '=') {
            tl_push(out, (Token){ .kind = TOK_MINUSEQ, .loc = loc });
            i += 2; col += 2;
            continue;
        }
        if (c == '&' && i + 1 < src_len && src[i + 1] == '=') {
            tl_push(out, (Token){ .kind = TOK_AMPEQ, .loc = loc });
            i += 2; col += 2;
            continue;
        }
        if (c == '|' && i + 1 < src_len && src[i + 1] == '=') {
            tl_push(out, (Token){ .kind = TOK_PIPEEQ, .loc = loc });
            i += 2; col += 2;
            continue;
        }
        if (c == '=' && i + 1 < src_len && src[i + 1] == '=') {
            tl_push(out, (Token){ .kind = TOK_EQEQ, .loc = loc });
            i += 2; col += 2;
            continue;
        }
        if (c == '~' && i + 1 < src_len && src[i + 1] == '=') {
            tl_push(out, (Token){ .kind = TOK_NEQ, .loc = loc });
            i += 2; col += 2;
            continue;
        }

        /* Single-char punctuation & operators */
        TokenKind sk = TOK_EOF;
        switch (c) {
        case '$': sk = TOK_DOLLAR; break;
        case ':': sk = TOK_COLON; break;
        case ',': sk = TOK_COMMA; break;
        case '[': sk = TOK_LBRACKET; break;
        case ']': sk = TOK_RBRACKET; break;
        case '(': sk = TOK_LPAREN; break;
        case ')': sk = TOK_RPAREN; break;
        case '+': sk = TOK_PLUS; break;
        case '-': sk = TOK_MINUS; break;
        case '*': sk = TOK_STAR; break;
        case '~': sk = TOK_TILDE; break;
        case '&': sk = TOK_AMP; break;
        case '<': sk = TOK_LT; break;
        case '>': sk = TOK_GT; break;
        case '^': sk = TOK_CARET; break;
        case '|': sk = TOK_PIPE; break;
        case '=': sk = TOK_EQ; break;
        case '@': sk = TOK_AT; break;
        case '#': sk = TOK_HASH; break;
        case '!': sk = TOK_BANG; break;
        case '{': sk = TOK_LBRACE; break;
        case '}': sk = TOK_RBRACE; break;
        default: break;
        }
        if (sk != TOK_EOF) {
            tl_push(out, (Token){ .kind = sk, .loc = loc });
            i++;
            col++;
            continue;
        }

        diag_error(diags, loc, "unexpected character '%c' (0x%02x)",
                   (c >= 32 && c < 127) ? (char)c : '?', c);
        i++;
        col++;
    }

    tl_push(out, (Token){ .kind = TOK_EOF, .loc = { filename, line, col } });
    return diags->len == start_errs;
}

const char *token_kind_name(TokenKind k) {
    switch (k) {
    case TOK_EOF: return "end of file";
    case TOK_NEWLINE: return "newline";
    case TOK_IDENT: return "identifier";
    case TOK_DOT_IDENT: return "local label";
    case TOK_INT: return "integer";
    case TOK_FLOAT: return "float";
    case TOK_STRING: return "string";
    case TOK_DOLLAR: return "'$'";
    case TOK_COLON: return "':'";
    case TOK_COMMA: return "','";
    case TOK_LBRACKET: return "'['";
    case TOK_RBRACKET: return "']'";
    case TOK_LPAREN: return "'('";
    case TOK_RPAREN: return "')'";
    case TOK_PLUS: return "'+'";
    case TOK_MINUS: return "'-'";
    case TOK_STAR: return "'*'";
    case TOK_TILDE: return "'~'";
    case TOK_AMP: return "'&'";
    case TOK_CARET: return "'^'";
    case TOK_PIPE: return "'|'";
    case TOK_SHL: return "'<<'";
    case TOK_SHR: return "'>>'";
    case TOK_EQ: return "'='";
    case TOK_EQEQ: return "'=='";
    case TOK_NEQ: return "'~='";
    case TOK_LT: return "'<'";
    case TOK_LE: return "'<='";
    case TOK_GT: return "'>'";
    case TOK_GE: return "'>='";
    case TOK_PLUSEQ: return "'+='";
    case TOK_MINUSEQ: return "'-='";
    case TOK_AMPEQ: return "'&='";
    case TOK_PIPEEQ: return "'|='";
    case TOK_SHLEQ: return "'<<='";
    case TOK_SHREQ: return "'>>='";
    case TOK_AT: return "'@'";
    case TOK_DOT: return "'.'";
    case TOK_HASH: return "'#'";
    case TOK_BANG: return "'!'";
    case TOK_LBRACE: return "'{'";
    case TOK_RBRACE: return "'}'";
    }
    return "token";
}
