CREATE OR REPLACE FUNCTION public.qa_s28k_heading(body text, model text, trim_name text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE STRICT
 SET search_path TO ''
AS $function$
 with identity_label as (select lower(model||' '||trim_name) label),
 occurrence as (select label,strpos(lower(body),label) pos from identity_label),
 matched as (select label,pos,regexp_match(substr(body,pos+length(label),70),
  '^[ ,:–-]*(ano[ -]?modelo|MY|linha modelo|linha)[ :–-]+(20[0-9]{2})(?![0-9]| */ *[0-9]| *- *[0-9]| *ou +[0-9]|[[:space:]]+(?:MY|linha(?: modelo)?)[[:space:]:-]*20[0-9]{2})','i') m
  from occurrence where pos>0 and length(trim_name)>0 and (pos=1 or substr(body,pos-1,1) !~ '[[:alnum:]]')
   and strpos(lower(substr(body,pos+length(label))),label)=0
   and substr(body,greatest(1,pos-30),least(30,pos-1)) !~* '(usado|seminovo|opcional|exemplo)')
 select jsonb_build_object('model',model,'version',trim_name,'locator','text:'||pos,
   'excerpt',substr(body,pos,length(label)+strpos(substr(body,pos+length(label)),m[2])+3),
   'modelYear',case when m[1] ~* '^ano' then m[2]::int end,'year',m[2]::int)
 from matched where m is not null
$function$
;
