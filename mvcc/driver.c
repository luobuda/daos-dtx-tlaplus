int main(int argc, char **argv) {
    daos_epoch_range_t range={0,argc==1?2:3};
    for(int parent=0;parent<=3;parent++)
    for(int p=0;p<=3;p++)
    for(int u=0;u<=3;u++) {
        struct vos_punch_record inherited={parent?2:0,parent};
        struct vos_ilog_info info={.ii_empty=true,.ii_full_scan=true,.ii_prior_any_punch=inherited};
        struct entries *list=&info.ii_entries;
        list->data[list->n++]=(struct ilog_entry){{1,0,1},ILOG_COMMITTED};
        if(p||u) list->data[list->n++]=(struct ilog_entry){{2,p,u},ILOG_COMMITTED};
        assert(vos_parse_ilog(&info,&range,range.epr_hi,&inherited)==0);
        printf("%d\n",vos_ilog_update_check(&info,&range)==0);
    }
}
