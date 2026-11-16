#ifndef COGNIBAL_RAW_DEFLATE_H
#define COGNIBAL_RAW_DEFLATE_H

#include <stddef.h>
#include <stdint.h>

/// ZIP 方法 8 使用的 raw deflate。成功返回 0，并让调用方 free(*dst)。
int cb_deflate_raw(const uint8_t *src, size_t src_len, uint8_t **dst, size_t *dst_len);

/// 解 raw deflate。out_cap 是调用方准备的输出上限。
int cb_inflate_raw(const uint8_t *src, size_t src_len, uint8_t *dst, size_t dst_cap, size_t *dst_len);

/// PBKDF2-HMAC-SHA1。成功返回 0。
int cb_pbkdf2_sha1(
    const uint8_t *password,
    size_t password_len,
    const uint8_t *salt,
    size_t salt_len,
    uint32_t iterations,
    uint8_t *out,
    size_t out_len
);

/// 加密一个 16 字节分组。key_len 为 32。成功返回 0。
int cb_aes_ecb_encrypt_block(
    const uint8_t *key,
    size_t key_len,
    const uint8_t *block,
    uint8_t *out
);

#endif
