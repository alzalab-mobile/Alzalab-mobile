-- OPTIONAL, run once right after part69: treat every report that exists today as already transferred
-- (so only NEW reports appear in the transfer queue). Skip it if you want to transfer old ones too.
update public.ret_reports
   set xfer_out_no = 'old', xfer_out_at = created_at, xfer_out_by = 'legacy'
 where xfer_out_no is null;
