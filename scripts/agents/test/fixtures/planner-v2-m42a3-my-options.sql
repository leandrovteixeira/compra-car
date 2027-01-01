CREATE OR REPLACE FUNCTION public.qa_s28j_options(a text, b text, doc jsonb, url text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare body text:=doc->>'text'; model_name text; v jsonb; m public.catalog_mmvs;
 ln text; yr int; label text;
begin
 if a='BRAND_CONNECTOR' then
  if jsonb_array_length(doc->'vehicles') is distinct from 0 or body !~* '(versões|escolha a versão)' then return;end if;
  model_name:=replace(substring(url from '/([[:alnum:]-]{2,45})(?:[.]html)?/?$'),'-',' ');
  if model_name is null or lower(model_name) in ('carros','modelos','veiculos','index','versoes','ofertas')
    or position(lower(model_name) in lower(body))=0 then return;end if;
  -- Ambiguous merchandising cards may price a trim, option or package.
  for ln in select distinct btrim(x[1]) from regexp_matches(body,
    '(?:^|[ •])([[:alnum:]][[:alnum:]/. -]{1,46}) R[$] *[1-9][0-9]{1,2}[.][0-9]{3}(?:,[0-9]{2})?(?: |$)','g') x loop
   if position(lower(model_name)||' ' in lower(ln))<>1 or ln ~* '(bônus|pintura|desconto|entrada|usado|taxa|parcela|pacote|opcional)' then continue;end if;
   label:=btrim(substr(ln,length(model_name)+1));
   if length(label)<2 or exists(select from public.catalog_mmvs cm where public.qa_s28f_key(cm.brand)=b and cm.market='BR'
     and lower(cm.model)=lower(model_name) and lower(cm.official_version_label)=lower(label))
    or exists(select from public.agent_findings f where upper(f.subject->>'brand')=b and lower(f.subject->>'model')=lower(model_name)
      and lower(f.subject->>'officialVersionLabel')=lower(label)) then continue;end if;
   return next jsonb_build_object('model',left(ln,length(model_name)),'version',label,'excerpt',
    substring(body from greatest(position(ln in body)-100,1) for 370),'locator','text:'||position(ln in body));
  end loop;
 elsif a='PRODUCT_YEAR' then
  for v in select value from jsonb_array_elements(doc->'vehicles')
   union select o from public.catalog_mmvs cm
    cross join lateral public.qa_s28k_heading(regexp_replace(body,'[[:space:]]+',' ','g'),cm.model,cm.official_version_label) o
    where cm.market='BR' and cm.status='ACTIVE' and public.qa_s28f_key(cm.brand)=b and o is not null
  loop
   if v->>'modelYear' is not null or nullif(v->>'version','') is null then continue;end if;
   ln:=v->>'excerpt';
   -- Schema.org excerpts contain only identity. Reuse a unique contiguous heading in the same capture.
   label:=lower(btrim(v->>'model')||' '||btrim(v->>'version'));
   if v->>'locator'='schema.org/Vehicle' and label<>'' and position(label in lower(body))>0
    and position(label in substr(lower(body),position(label in lower(body))+length(label)))=0 then
    ln:=substr(body,position(label in lower(body)),length(label)+96);
    if substr(ln,length(label)+1) !~* '^[ ,:–-]*(linha|MY|linha modelo) +20[0-9]{2}' then continue;end if;
   end if;
   if ln is null or position(lower(v->>'model') in lower(ln))=0 or position(lower(v->>'version') in lower(ln))=0
    or ln ~* '(ano[ -]?modelo|ano [0-9]{4}, modelo|opcional|usado|seminovo)' then continue;end if;
   select * into m from public.catalog_mmvs cm where cm.market='BR' and public.qa_s28f_key(cm.brand)=b
    and cm.status='ACTIVE' and upper(cm.model)=upper(v->>'model') and upper(cm.official_version_label)=upper(v->>'version')
    and (select count(*) from public.catalog_mmvs cm2 where cm2.status='ACTIVE' and cm2.market=cm.market
     and public.qa_s28f_key(cm2.brand)=b and upper(cm2.model)=upper(cm.model)
     and upper(cm2.official_version_label)=upper(cm.official_version_label))=1;
   if not found then continue;end if;
   if regexp_count(ln,'(?:linha|MY|linha modelo) +20[0-9]{2}\M',1,'i')<>1 then continue;end if;
   for yr in select distinct x[1]::int from regexp_matches(ln,'(?:linha|MY|linha modelo) +(20[0-9]{2})\M','gi') x loop
    if yr not between extract(year from now())-1 and extract(year from now())+1
     or exists(select from public.catalog_mmv_model_years where mmv_id=m.id and model_year=yr)
     or exists(select from public.products where mmv_id=m.id and model_year=yr)
     or exists(select from public.agent_fipe_model_year_candidates where mmv_id=m.id and model_year=yr and decision in ('PENDING','REJECT','DEFER'))
     or exists(select from jsonb_array_elements(public.qa_s28b_my_reuse_snapshot(m.id)->'sources') old
       where old#>>'{candidate,modelYear}'=yr::text)
     or exists(select from public.agent_findings f where coalesce(f.proposal->>'mmvId',f.subject->>'mmvId')=m.id::text
       and coalesce(f.proposal->>'modelYear',f.subject->>'modelYear')=yr::text and f.finding_type='NEW_PRODUCT_YEAR')
    then continue;end if;
    return next jsonb_build_object('mmvId',m.id,'model',m.model,'version',m.official_version_label,
     'year',yr,'excerpt',ln,'locator',v->>'locator');
   end loop;
  end loop;
 end if;
end $function$
;
