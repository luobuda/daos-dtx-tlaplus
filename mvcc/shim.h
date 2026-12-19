#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <assert.h>
typedef uint64_t daos_epoch_t;
typedef struct { daos_epoch_t epr_lo,epr_hi; } daos_epoch_range_t;
struct vos_punch_record { daos_epoch_t pr_epc; uint16_t pr_minor_epc; };
struct ilog_entry {
    struct {daos_epoch_t id_epoch; uint16_t id_punch_minor_eph,id_update_minor_eph;} ie_id;
    int ie_status;
};
struct entries {int n; struct ilog_entry data[2];};
struct vos_ilog_info {
    struct entries ii_entries;
    struct vos_punch_record ii_prior_punch,ii_prior_any_punch;
    daos_epoch_t ii_create,ii_next_punch,ii_uncertain_create,ii_uncommitted;
    uint16_t ii_create_minor;
    bool ii_empty,ii_full_scan;
};
enum {ILOG_COMMITTED=1,ILOG_REMOVED,ILOG_UNCOMMITTED,DER_TX_RESTART,DER_NONEXIST,DER_INPROGRESS};
#define D_ASSERT(x) assert(x)
#define D_ASSERTF(x,...) assert(x)
#define D_DEBUG(...) ((void)0)
#define ilog_foreach_entry_reverse(v,e) for(int i=(v)->n-1;i>=0 && ((*(e)=(v)->data[i]),1);i--)
#define ilog_foreach_entry(v,e) for(int i=0;i<(v)->n && ((*(e)=(v)->data[i]),1);i++)
