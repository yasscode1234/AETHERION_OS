#include "kernel.h"
#include "vga.h"
#include "string.h"
#include "stdlib.h"
#include "stdint.h"

/* Simple bump allocator for kernel memory */
static u64 g_mem_alloc_ptr = 0x1000000; /* Start at 16MB */

/* Kernel memory allocation */
void* kernel_malloc(size_t size) {
    u64 aligned = (g_mem_alloc_ptr + 0xFFF) & ~0xFFF;
    u64 ptr = aligned;
    g_mem_alloc_ptr = ptr + size;
    return (void*)ptr;
}

/* Kernel memory free (no-op for bump allocator) */
void kernel_free(void* ptr) {
    /* No-op - bump allocator doesn't support free */
}

/* String conversion */
int atoi(const char* str) {
    int result = 0;
    int sign = 1;
    if (*str == '-') {
        sign = -1;
        str++;
    }
    while (*str >= '0' && *str <= '9') {
        result = result * 10 + (*str - '0');
        str++;
    }
    return result * sign;
}

/* Simple random number generator (LCG) */
static u32 g_rand_seed = 12345;
int rand(void) {
    g_rand_seed = (g_rand_seed * 1103515245 + 12345) & 0x7FFFFFFF;
    return (int)(g_rand_seed % RAND_MAX);
}
void srand(unsigned int seed) {
    g_rand_seed = seed;
}

/* Memory copy */
void* memcpy(void* dest, const void* src, size_t count) {
    char* d = (char*)dest;
    const char* s = (const char*)src;
    while (count--) {
        *d++ = *s++;
    }
    return dest;
}

/* Memory set */
void* memset(void* dest, int c, size_t count) {
    char* d = (char*)dest;
    while (count--) {
        *d++ = (char)c;
    }
    return dest;
}

/* String length */
size_t strlen(const char* str) {
    size_t len = 0;
    while (str[len]) len++;
    return len;
}

/* String comparison */
int strcmp(const char* s1, const char* s2) {
    while (*s1 && (*s1 == *s2)) {
        s1++;
        s2++;
    }
    return *(const unsigned char*)s1 - *(const unsigned char*)s2;
}

/* String comparison (n characters) */
int strncmp(const char* s1, const char* s2, size_t n) {
    while (n--) {
        if (*s1 != *s2) return *(const unsigned char*)s1 - *(const unsigned char*)s2;
        if (*s1 == 0) break;
        s1++;
        s2++;
    }
    return 0;
}