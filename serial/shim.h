#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
typedef uint64_t daos_size_t, daos_epoch_t;
struct dtx_id {uint64_t dti_uuid,dti_hlc;};
struct dtx_handle {struct dtx_id dth_xid;};
typedef struct {struct {uint64_t lo,hi;} id_pub;} daos_unit_oid_t;
struct vos_tls {int dummy;};
static struct vos_ts_table *tab;
static const uint64_t vos_start_epoch=1;
#define vos_ts_table_get(x) (tab)
#define vos_kh_clear(x) ((void)0)
#define vos_hash_get(p,n,s) (*(const uint64_t*)(p))
#define dtx_is_real_handle(d) ((d)!=NULL)
#define daos_dti_copy(d,s) (*(d)=*(s))
#define daos_dti_equal(a,b) ((a)->dti_uuid==(b)->dti_uuid && (a)->dti_hlc==(b)->dti_hlc)
#define uuid_clear(x) ((x)=0)
#define uuid_copy(x,y) ((x)=(y))
#define MIN(a,b) ((a)<(b)?(a):(b))
#define D_ASSERT assert
#define D_ASSERTF(x,...) assert(x)
#define D_ALLOC(x,n) ((x)=calloc(1,n))
#define D_ALLOC_PTR(x) D_ALLOC(x,sizeof(*(x)))
#define D_ALLOC_ARRAY(x,n) D_ALLOC(x,(n)*sizeof(*(x)))
#define D_FREE(x) do{free(x);(x)=NULL;}while(0)
#define D_WARN(...) ((void)0)
#define D_ERROR(...) ((void)0)
#define D_DEBUG(...) ((void)0)
#define likely(x) (x)
#define unlikely(x) (x)
#define vos_lru_alloc_track(...) ((void)0)
#define vos_lru_free_track(...) ((void)0)
#define d_tm_inc_gauge(...) ((void)0)
#define d_tm_dec_gauge(...) ((void)0)
#define DAOS_FAIL_CHECK(x) 0
enum {DER_BUSY=1,DER_INVAL,DER_NOMEM,DER_NO_PERM,DER_TX_RESTART,
 VOS_COND_FETCH_MASK=1,VOS_COND_UPDATE_MASK=2,VOS_OF_COND_PER_AKEY=4,VOS_OF_PUNCH_PROPAGATE=8};
