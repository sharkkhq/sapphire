#ifndef KYOGRE_LEXER_H
#define KYOGRE_LEXER_H

#include "common.h"

typedef enum {
    TOK_EOF = 0,
    TOK_NEWLINE,
    TOK_IDENT,     /* [A-Za-z_][A-Za-z0-9_]* */
    TOK_DOT_IDENT, /* .[A-Za-z_][A-Za-z0-9_]* (or bare '.' if needed) */
    TOK_INT,       /* decimal, 0x..., 0b..., or char literal '...' */
    TOK_FLOAT,     /* floating-point literal (decimal or 0x...p... hex float) */
    TOK_STRING,    /* "..." with unescaped bytes */
    TOK_DOLLAR,    /* $ */
    TOK_COLON,     /* : */
    TOK_COMMA,     /* , */
    TOK_LBRACKET,  /* [ */
    TOK_RBRACKET,  /* ] */
    TOK_LPAREN,    /* ( */
    TOK_RPAREN,    /* ) */
    TOK_PLUS,      /* + */
    TOK_MINUS,     /* - */
    TOK_STAR,      /* * */
    TOK_TILDE,     /* ~ */
    TOK_AMP,       /* & */
    TOK_CARET,     /* ^ */
    TOK_PIPE,      /* | */
    TOK_SHL,       /* << */
    TOK_SHR,       /* >> */
    TOK_EQ,        /* = */
    TOK_EQEQ,      /* == */
    TOK_NEQ,       /* ~= */
    TOK_LT,        /* < */
    TOK_LE,        /* <= */
    TOK_GT,        /* > */
    TOK_GE,        /* >= */
    TOK_PLUSEQ,    /* += */
    TOK_MINUSEQ,   /* -= */
    TOK_AMPEQ,     /* &= */
    TOK_PIPEEQ,    /* |= */
    TOK_SHLEQ,     /* <<= */
    TOK_SHREQ,     /* >>= */
    TOK_AT,        /* @ */
    TOK_DOT,       /* . (standalone, e.g. console.write or b.eq) */
    TOK_HASH,      /* # (for AArch64 immediate prefix) */
    TOK_BANG,      /* ! (for AArch64 pre-index writeback) */
    TOK_LBRACE,    /* { (for AArch64 vector register lists) */
    TOK_RBRACE,    /* } */
} TokenKind;

typedef struct {
    TokenKind kind;
    SrcLoc loc;
    char *text;      /* for IDENT, DOT_IDENT, STRING, FLOAT */
    size_t text_len; /* byte length (strings may contain \0) */
    I128 int_val;    /* for TOK_INT */
    double float_val;/* for TOK_FLOAT */
} Token;

typedef struct {
    Token *items;
    size_t len;
    size_t cap;
} TokenList;

typedef struct {
    int line;
    int col;
    bool is_line_comment; /* true for line comments, false for block comments */
    char *text;           /* comment body text */
} CommentSpan;

typedef struct {
    CommentSpan *items;
    size_t len;
    size_t cap;
} CommentList;

void tokenlist_free(TokenList *tl);
void commentlist_free(CommentList *cl);
bool lex_source(const char *filename, const char *src, size_t src_len,
                TokenList *out, DiagList *diags);
bool lex_source_ex(const char *filename, const char *src, size_t src_len,
                   TokenList *out, CommentList *comments_out, DiagList *diags);
const char *token_kind_name(TokenKind k);

#endif /* KYOGRE_LEXER_H */
