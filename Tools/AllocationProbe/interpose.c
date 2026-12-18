#define _GNU_SOURCE
#include <errno.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <unistd.h>

extern void *__libc_malloc(size_t);
extern void *__libc_calloc(size_t,size_t);
extern void *__libc_realloc(void *,size_t);
extern void *__libc_memalign(size_t,size_t);
extern void __libc_free(void *);
static _Atomic uint64_t counts[5], nonnull[5], requested[5];
static _Atomic int overflow;

static void record_nonnull(unsigned int index, size_t bytes) {
 atomic_fetch_add_explicit(&nonnull[index],1,memory_order_relaxed);
 uint64_t old=atomic_load_explicit(&requested[index],memory_order_relaxed);
 do {
  if ((uint64_t)bytes > UINT64_MAX - old) {
   atomic_store_explicit(&overflow,1,memory_order_relaxed);
   return;
  }
 } while (!atomic_compare_exchange_weak_explicit(&requested[index],&old,old+(uint64_t)bytes,memory_order_relaxed,memory_order_relaxed));
}
void *malloc(size_t n) {
 atomic_fetch_add_explicit(&counts[0],1,memory_order_relaxed);
 void *p=__libc_malloc(n); if (p) record_nonnull(0,n); return p;
}
void *calloc(size_t n, size_t s) {
 atomic_fetch_add_explicit(&counts[1],1,memory_order_relaxed);
 void *p=__libc_calloc(n,s);
 if (p) {
  if (n && s > SIZE_MAX/n) atomic_store_explicit(&overflow,1,memory_order_relaxed);
  else record_nonnull(1,n*s);
 }
 return p;
}
void *realloc(void *old,size_t n) {
 atomic_fetch_add_explicit(&counts[2],1,memory_order_relaxed);
 void *p=__libc_realloc(old,n); if (p) record_nonnull(2,n); return p;
}
void free(void *p) { atomic_fetch_add_explicit(&counts[3],1,memory_order_relaxed); __libc_free(p); }
int posix_memalign(void **out, size_t alignment, size_t n) {
 atomic_fetch_add_explicit(&counts[4],1,memory_order_relaxed);
 if (alignment < sizeof(void *) || (alignment & (alignment - 1)) != 0) return EINVAL;
 void *pointer=__libc_memalign(alignment,n);
 int result=pointer ? 0 : ENOMEM;
 if (pointer) { *out=pointer; record_nonnull(4,n); }
 return result;
}
void swift_sql_counts_reset(void) {
 for (int i=0;i<5;i++) {
  atomic_store_explicit(&counts[i],0,memory_order_relaxed);
  atomic_store_explicit(&nonnull[i],0,memory_order_relaxed);
  atomic_store_explicit(&requested[i],0,memory_order_relaxed);
 }
 atomic_store_explicit(&overflow,0,memory_order_relaxed);
}
uint64_t swift_sql_count(unsigned int i) { return i<5 ? atomic_load_explicit(&counts[i],memory_order_relaxed) : 0; }
uint64_t swift_sql_nonnull(unsigned int i) { return i<5 ? atomic_load_explicit(&nonnull[i],memory_order_relaxed) : 0; }
uint64_t swift_sql_requested(unsigned int i) { return i<5 ? atomic_load_explicit(&requested[i],memory_order_relaxed) : 0; }
int swift_sql_overflow(void) { return atomic_load_explicit(&overflow,memory_order_relaxed); }
__attribute__((destructor)) static void report(void) {
 char out[800];
 int n=snprintf(out,sizeof(out),
  "SWIFT_SQL_MEMCOUNTS malloc=%lu calloc=%lu realloc=%lu free=%lu posix_memalign=%lu "
  "malloc_nonnull=%lu malloc_requested=%lu calloc_nonnull=%lu calloc_requested=%lu "
  "realloc_nonnull=%lu realloc_requested=%lu posix_nonnull=%lu posix_requested=%lu overflow=%d\n",
  (unsigned long)swift_sql_count(0),(unsigned long)swift_sql_count(1),(unsigned long)swift_sql_count(2),
  (unsigned long)swift_sql_count(3),(unsigned long)swift_sql_count(4),
  (unsigned long)swift_sql_nonnull(0),(unsigned long)swift_sql_requested(0),
  (unsigned long)swift_sql_nonnull(1),(unsigned long)swift_sql_requested(1),
  (unsigned long)swift_sql_nonnull(2),(unsigned long)swift_sql_requested(2),
  (unsigned long)swift_sql_nonnull(4),(unsigned long)swift_sql_requested(4),swift_sql_overflow());
 if (n>0 && (size_t)n<sizeof(out)) (void)write(2,out,(size_t)n);
}
