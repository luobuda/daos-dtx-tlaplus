"""Experiment only. Zero XID stands for multiple readers in the test ABI."""
import difflib
def multi_reader(source):
    start=source.index('\tif (entry->te_negative == NULL)',source.index('\nts_update_on_evict('))
    end=source.index('update_w_cache:',start)
    code='''\t/* Experiment: when equal epochs carry different XIDs, keep no sole owner. */
\tstruct vos_ts_entry *neg = entry->te_negative;
\tdest = neg ? &neg->te_w_cache : &ts_table->tt_w_cache;
'''
    for name in ['rl','rh']:
        code+=f'''
\t{{
\t\tdaos_epoch_t *ts = neg ? &neg->te_ts.tp_ts_{name} : &ts_table->tt_ts_{name};
\t\tstruct dtx_id *id = neg ? &neg->te_ts.tp_tx_{name} : &ts_table->tt_tx_{name};
\t\tconst struct dtx_id *from = &entry->te_ts.tp_tx_{name};
\t\tdaos_epoch_t time = entry->te_ts.tp_ts_{name};

\t\tif (time > *ts)
\t\t\tvos_ts_copy(ts, id, time, from);
\t\telse if (time == *ts && !daos_dti_equal(id, from))
\t\t\tmemset(id, 0, sizeof(*id));
\t}}
'''
    return source[:start]+code+source[end+len('update_w_cache:'):]
def patch(source):
    return ''.join(difflib.unified_diff(source.splitlines(True),multi_reader(source).splitlines(True),
                   fromfile='a/src/vos/vos_ts.c',tofile='b/src/vos/vos_ts.c'))
