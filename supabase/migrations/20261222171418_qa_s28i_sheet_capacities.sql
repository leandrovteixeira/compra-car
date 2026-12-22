-- Extend the verified sheet with its separate two-column volume table.
do $patch$
declare src text; old text;
begin
 src:=pg_get_functiondef('public.qa_s28i_extract(jsonb)'::regprocedure);
 old:=' select k,true,null::numeric,line,false from marks';
 if position(old in src)=0 then raise exception 'EXPECTED_SHEET_EXTRACTOR';end if;
 execute replace(src,old,$new$
 , engine as (
 select m[1] proof,m[2]::numeric cylinders,count(*) over() n from regexp_matches(body,
 '(Tipo ([1-9]) cilindros em linha / ímã permanente motor síncrono MOTOR '||replace(tag,'.','[.]')||'[.]2627) ','g') m
 ), volumes as (
 select v.k,v.u,v.evidence,v.val from regexp_matches(body,
 'Outras Especificações Item N[.]855 N[.]861 (Volume do tanque de combustível [(]l[)] ([0-9]{2}) ([0-9]{2})) (Média do Consumo Energetico [(]MJ/Km[)] ([0-9],[0-9]{2}) ([0-9],[0-9]{2})) (Volume do porta malas rebatido [(]l[)] ([0-9]{3,4}) [(]VDA[)] ([0-9]{3,4}) [(]VDA[)]) (Volume do porta malas normal [(]l[)] ([0-9]{3}) [(]VDA[)] ([0-9]{3}) [(]VDA[)]) ') m
 cross join lateral (select case tag when 'N.855' then 2 else 3 end idx) col
 cross join lateral (values
 ('OW_0006','L',m[1],m[idx]::numeric),('OW_0001','MJ/Km',m[4],replace(m[idx+3],',','.')::numeric),
 ('DM_0007','L',m[7],m[idx+6]::numeric),('DM_0006','L',m[10],m[idx+9]::numeric)) v(k,u,evidence,val)
 where regexp_count(body,'Outras Especificações Item')=1
 )
 select k,true,null::numeric,line,false from marks
 union all select 'PW_0021',true,null::numeric,e.proof,false from engine e where e.n=1
 union all select 'PW_0008',null,e.cylinders,e.proof,false from engine e where e.n=1
 and exists(select from public.specs s where s.code='PW_0008' and s.unit='unit')
 union all select v.k,null,v.val,v.evidence,false from volumes v join public.specs s on s.code=v.k and s.unit=v.u where v.val>0$new$);
 src:=pg_get_functiondef('public.qa_s28h_hour(public.qa_execution_policy_revisions)'::regprocedure);
 if position('''28I''' in src)=0 then raise exception 'EXPECTED_HOURLY_VERSION';end if;
 execute replace(src,'''28I''','''28I.2''');
end $patch$;
