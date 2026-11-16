#include "raw_deflate.h"

#include <CommonCrypto/CommonCryptor.h>
#include <CommonCrypto/CommonKeyDerivation.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

int cb_deflate_raw(const uint8_t *src, size_t src_len, uint8_t **dst, size_t *dst_len) {
    z_stream stream;
    size_t capacity;
    uint8_t *buffer;
    int result;

    if (dst == NULL || dst_len == NULL || src_len > 0xffffffffu) {
        return -1;
    }
    memset(&stream, 0, sizeof(stream));
    if (deflateInit2(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        return -1;
    }
    capacity = (size_t)compressBound((uLong)src_len) + 64;
    buffer = malloc(capacity);
    if (buffer == NULL) {
        deflateEnd(&stream);
        return -1;
    }
    stream.next_in = (Bytef *)src;
    stream.avail_in = (uInt)src_len;
    stream.next_out = buffer;
    stream.avail_out = (uInt)capacity;
    result = deflate(&stream, Z_FINISH);
    if (result != Z_STREAM_END) {
        free(buffer);
        deflateEnd(&stream);
        return -1;
    }
    *dst = buffer;
    *dst_len = (size_t)stream.total_out;
    deflateEnd(&stream);
    return 0;
}

int cb_inflate_raw(const uint8_t *src, size_t src_len, uint8_t *dst, size_t dst_cap, size_t *dst_len) {
    z_stream stream;
    int result;

    if (dst == NULL || dst_len == NULL || src_len > 0xffffffffu || dst_cap > 0xffffffffu) {
        return -1;
    }
    memset(&stream, 0, sizeof(stream));
    if (inflateInit2(&stream, -15) != Z_OK) {
        return -1;
    }
    stream.next_in = (Bytef *)src;
    stream.avail_in = (uInt)src_len;
    stream.next_out = dst;
    stream.avail_out = (uInt)dst_cap;
    result = inflate(&stream, Z_FINISH);
    if (result != Z_STREAM_END) {
        inflateEnd(&stream);
        return -1;
    }
    *dst_len = (size_t)stream.total_out;
    inflateEnd(&stream);
    return 0;
}

int cb_pbkdf2_sha1(
    const uint8_t *password,
    size_t password_len,
    const uint8_t *salt,
    size_t salt_len,
    uint32_t iterations,
    uint8_t *out,
    size_t out_len
) {
    int status = CCKeyDerivationPBKDF(
        kCCPBKDF2,
        (const char *)password,
        password_len,
        salt,
        salt_len,
        kCCPRFHmacAlgSHA1,
        iterations,
        out,
        out_len
    );
    return status == kCCSuccess ? 0 : -1;
}

int cb_aes_ecb_encrypt_block(
    const uint8_t *key,
    size_t key_len,
    const uint8_t *block,
    uint8_t *out
) {
    size_t moved = 0;
    CCCryptorStatus status = CCCrypt(
        kCCEncrypt,
        kCCAlgorithmAES,
        kCCOptionECBMode,
        key,
        key_len,
        NULL,
        block,
        16,
        out,
        16,
        &moved
    );
    return status == kCCSuccess && moved == 16 ? 0 : -1;
}
