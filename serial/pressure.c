static struct dtx_id a={.dti_uuid=101}, b={.dti_uuid=102};
static void pressure(unsigned t) {
    struct vos_ts_entry *e;
    unsigned n=type_counts[t];
    uint32_t *id=calloc(n+1,sizeof(*id));
    assert(id);
    for(unsigned i=0;i<n;i++){
        vos_ts_evict_lru(tab,&e,&id[i],t?7:0,t);
        if(i==1){
            assert(!vos_ts_rl_update(e,11,&a));
            assert(!vos_ts_rh_update(e,15,&b));
            vos_ts_update_wcache(&e->te_w_cache,17);
            vos_ts_update_wcache(&e->te_w_cache,20);
        }
    }
    assert(lrua_lookup(tab->tt_type_info[t].ti_array,&id[0],&e));
    assert(vos_ts_peek_entry(&id[1],t,&e,false)); /* must not promote */
    vos_ts_evict_lru(tab,&e,&id[n],t?7:0,t);
    assert(!vos_ts_peek_entry(&id[1],t,&e,false));
    assert(vos_ts_peek_entry(&id[0],t,&e,false));
    assert(vos_ts_peek_entry(&id[n],t,&e,false));
    assert(e->te_ts.tp_ts_rl==11 && e->te_ts.tp_ts_rh==15);
    assert(daos_dti_equal(&e->te_ts.tp_tx_rl,&a) && daos_dti_equal(&e->te_ts.tp_tx_rh,&b));
    assert(vos_ts_rh_update(e,15,&a)==-DER_TX_RESTART);
    assert(!vos_ts_rh_update(e,15,&b));
    vos_ts_update_wcache(&e->te_w_cache,19);
    vos_ts_update_wcache(&e->te_w_cache,20);
    vos_ts_update_wcache(&e->te_w_cache,5);
    vos_ts_evict(&id[n],t,false);
    vos_ts_evict(&id[n],t,false);
    vos_ts_evict_lru(tab,&e,&id[1],t?7:0,t);
    struct vos_wts_cache *w=&e->te_w_cache;
    assert(w->wc_ts_w[w->wc_w_high]==20 && w->wc_ts_w[1-w->wc_w_high]==19);
    printf("level=%u capacity=%u hit/peek/auto/manual/double-evict/reload/owners/top2 PASS\n",t,n);
    vos_ts_table_free(&tab,NULL);
    free(id);
}
static uint32_t ids[8];
static uint32_t *fill_idx;
static struct vos_ts_set *path(unsigned leaf,uint64_t key,bool absent,struct dtx_id owner){
    struct dtx_handle d={.dth_xid=owner};
    struct vos_ts_set *s;
    daos_unit_oid_t oid={.id_pub={3,5}};
    uint64_t dk=4;
    assert(!vos_ts_set_allocate(&s,0,VOS_TS_WRITE_AKEY|VOS_TS_READ_AKEY,1,&d,false));
    assert(!vos_ts_set_add(s,&ids[0],NULL,0));
    assert(!vos_ts_set_add(s,&ids[1],&oid,sizeof(oid)));
    assert(!vos_ts_set_add(s,&ids[2],&dk,sizeof(dk)));
    assert(!vos_ts_set_add(s,absent?NULL:(leaf<8?&ids[leaf]:&fill_idx[leaf-8]),&key,sizeof(key)));
    unsigned hash=(key+17*(4+17*(3^5)))&65535;
    struct vos_ts_entry *e=s->ts_entries[3].se_entry;
    assert((absent?e:e->te_negative)==&tab->tt_type_info[3].ti_misses[hash]);
    return s;
}
static void hierarchy(void){
    struct vos_ts_set *s=path(3,1,true,a);
    assert(vos_ts_set_update(s,20));
    vos_ts_set_mark_entry(s,&ids[3]);
    vos_ts_set_upgrade(s);
    assert(s->ts_entries[3].se_entry->te_negative);
    assert(!vos_ts_set_check_conflict(s,20));
    assert(vos_ts_set_check_conflict(s,19));
    vos_ts_set_wupdate(s,23);vos_ts_set_wupdate(s,26);
    for(unsigned t=0;t<4;t++){
        struct vos_ts_entry *e=s->ts_entries[t].se_entry;
        assert(e->te_ts.tp_ts_rh==20 && e->te_ts.tp_ts_rl==(t==3?20:1));
        assert(e->te_w_cache.wc_ts_w[e->te_w_cache.wc_w_high]==26);
    }
    vos_ts_set_free(s);
    for(int i=3;i>=0;i--) vos_ts_evict(&ids[i],i,false);
    s=path(3,1,false,b);
    assert(vos_ts_set_check_conflict(s,20));
    assert(!vos_ts_set_check_conflict(s,21));
    assert(!vos_ts_set_update(s,20));
    for(int e=1;e<=30;e++)for(int bound=e;bound<=30;bound++)
        assert(vos_ts_wcheck(s,e,bound)==(bound>e && e<26 && (e<23 || bound>=26)));
    vos_ts_set_free(s);
    s=path(4,65537,false,b);
    assert(vos_ts_set_check_conflict(s,20)); /* false sharing */
    vos_ts_set_free(s);
    s=path(5,2,false,b);
    assert(!vos_ts_set_check_conflict(s,20)); /* disjoint sibling */
    s->ts_wr_level=VOS_TS_TYPE_DKEY;
    assert(vos_ts_set_check_conflict(s,20)); /* whole parent */
    vos_ts_set_free(s);
    puts("negative/upgrade/hash collision/ancestor/sibling/465 uncertainty windows PASS");
}
/* Two valid read owners, different keys, same leaf bucket. */
static void tie(void){
    struct dtx_id later={.dti_uuid=103};
    memset(ids,0,sizeof(ids));
    struct vos_ts_set *s=path(5,2,false,later);
    assert(vos_ts_set_update(s,31)); /* ancestors already have higher rh */
    vos_ts_set_free(s);
    s=path(3,1,false,a);
    assert(vos_ts_set_update(s,30));
    vos_ts_set_free(s);
    s=path(4,65537,false,b);
    assert(vos_ts_set_update(s,30));
    vos_ts_set_free(s);
    s=path(3,1,false,b);
    bool before=vos_ts_set_check_conflict(s,30);
    vos_ts_set_free(s);
    vos_ts_evict(&ids[4],3,false);
    vos_ts_evict(&ids[3],3,false);
    s=path(3,1,false,b);
    bool after=vos_ts_set_check_conflict(s,30);
    assert(before && after==MULTI);
    printf("equal epoch, colliding keys: B writing A's key, conflict before=%d after=%d\n",before,after);
    vos_ts_set_free(s);
}
/* Supply the resulting hashes through the same pre-hashed key interface. */
static bool replay;
static void cycle(bool pressure_on,bool same_epoch,bool reverse,const unsigned *perm) {
    memset(ids,0,sizeof(ids));
    assert(!vos_ts_table_alloc(&tab,NULL));
    struct dtx_id later={.dti_uuid=103}, older={.dti_uuid=104};
    struct vos_ts_set *s=path(7,5,false,later);
    assert(vos_ts_set_update(s,31));
    vos_ts_set_free(s);
    /* A reads X, D. B reads S, Y. S aliases X, D aliases Y. */
    uint64_t h[4]={0};
    for(uint64_t i=0;i<2000000 && !(h[0]&&h[1]&&h[2]&&h[3]);i++){
        uint64_t v=d_hash_murmur64((unsigned char*)&i,8,BTR_MUR_SEED);
        unsigned low=v&65535;
        if(low!=1 && low!=2)continue;
        unsigned k=(low-1)*2;
        if(!h[k])h[k]=v; else if(!h[k+1])h[k+1]=v;
    }
    unsigned epochB=same_epoch?30:29;
    unsigned order[]={1,2,0,3};
    for(int j=0;j<4;j++){
        unsigned k=order[j];
        bool isA=k==1 || k==2;
        assert(h[k]);
        s=path(3+k,h[k],false,isA?a:b);
        assert(vos_ts_set_update(s,isA?30:epochB));
        vos_ts_set_free(s);
    }
    /* Older reads promote the entries without displacing the newer read timestamps. */
    for(int j=0;j<4;j++){
        unsigned k=perm?perm[j]:(reverse?3-j:j);
        s=path(3+k,h[k],false,older);
        s->ts_cflags=VOS_TS_READ_AKEY;
        assert(vos_ts_set_update(s,20));
        vos_ts_set_free(s);
    }
    uint32_t *filler=NULL;
    if(pressure_on){
        unsigned n=type_counts[3];
        filler=calloc(n,sizeof(uint32_t));assert(filler);
        fill_idx=filler;
        for(unsigned i=0;i<n;i++){
            uint64_t raw=10000000+i;
            uint64_t hashed=d_hash_murmur64((unsigned char*)&raw,8,BTR_MUR_SEED);
            s=path(8+i,hashed,false,older);
            s->ts_cflags=VOS_TS_READ_AKEY;
            assert(vos_ts_set_update(s,20));
            vos_ts_set_free(s);
        }
        fill_idx=NULL;
        for(int i=3;i<=6;i++){
            struct vos_ts_entry *e;
            assert(!vos_ts_peek_entry(&ids[i],3,&e,false));
        }
    }
    if(replay){
        bool read_ok=true;
        for(int i=0;i<4;i++){
            bool isA=i==1||i==2;
            s=path(3+i,h[i],false,isA?a:b);
            s->ts_cflags=VOS_TS_READ_AKEY;
            if(!vos_ts_set_update(s,isA?30:epochB))read_ok=false;
            vos_ts_set_free(s);
        }
        printf("repeat read set AFTER eviction: all reads accepted=%d\n",read_ok);
        assert(!read_ok);
        vos_ts_table_free(&tab,NULL);
        free(filler);
        return;
    }
    s=path(6,h[3],false,a);
    s->ts_cflags=VOS_TS_WRITE_AKEY;
    bool blockA=vos_ts_set_check_conflict(s,30);
    if(!blockA)vos_ts_set_wupdate(s,30);
    vos_ts_set_free(s);
    s=path(4,h[1],false,b);
    s->ts_cflags=VOS_TS_WRITE_AKEY;
    bool blockB=vos_ts_set_check_conflict(s,epochB);
    if(!blockB)vos_ts_set_wupdate(s,epochB);
    vos_ts_set_free(s);
    if(perm) {
        printf("ORDER %u%u%u%u %d %d\n",perm[0],perm[1],perm[2],perm[3],!blockA,!blockB);
    } else {
    printf("pressure=%d sameEpoch=%d reverse=%d rejected A=%d B=%d\n",
        pressure_on,same_epoch,reverse,blockA,blockB);
    if(!pressure_on || !same_epoch || reverse)assert(blockA || blockB);
    else if(MULTI)assert(blockA && blockB);
    else assert(!blockA && !blockB);
    }
    vos_ts_table_free(&tab,NULL);
    free(filler);
}
int main(void){
    cycle(false,true,false,NULL);cycle(true,true,false,NULL);cycle(true,false,false,NULL);cycle(true,true,true,NULL);
    replay=true;
    cycle(true,true,false,NULL);
    replay=false;
    for(unsigned i=0;i<4;i++)for(unsigned j=0;j<4;j++)for(unsigned k=0;k<4;k++){
        if(i==j||j==k||i==k)continue;
        unsigned perm[4]={i,j,k,6-i-j-k};
        cycle(true,true,false,perm);
    }
    for(int i=0;i<4;i++){
        assert(!vos_ts_table_alloc(&tab,NULL));
        pressure(i);
    }
    assert(!vos_ts_table_alloc(&tab,NULL));
    hierarchy();
    vos_ts_table_free(&tab,NULL);
    assert(!vos_ts_table_alloc(&tab,NULL));
    tie();
    vos_ts_table_free(&tab,NULL);
}
