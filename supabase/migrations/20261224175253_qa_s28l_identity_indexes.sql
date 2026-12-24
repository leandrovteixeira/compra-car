-- QA 28L: expression indexes match the proven historical-identity scan.
-- Read acceleration only; no identity rewrite, filter weakening or retroactive MY.
create index qa_s28l_products_unlinked_identity_idx on public.products
 (public.qa_s28f_key(brand),public.qa_s28l_identity_key(model),public.qa_s28l_identity_key(version))
 include(model_year) where mmv_id is null;
create index qa_s28l_mmvs_exact_identity_idx on public.catalog_mmvs
 (market,public.qa_s28f_key(brand),public.qa_s28l_identity_key(model),public.qa_s28l_identity_key(official_version_label))
 include(id);
analyze public.products;
analyze public.catalog_mmvs;
