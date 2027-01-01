-- QA-only cleanup: remove temporary rollback-only concurrency harness.
drop function public.qa_mmv_resolution_concurrency_probe(uuid);
notify pgrst,'reload schema';
