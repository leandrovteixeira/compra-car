-- QA-only cleanup: remove the automated concurrency regression RPC.
drop function public.qa_mmv_resolution_concurrency_probe(uuid);
notify pgrst,'reload schema';
