-- Actual immutable validators; never replaced by permissive test stubs.
set check_function_bodies=off;
CREATE OR REPLACE FUNCTION public.watcher_array_digest(p_namespace text, p_fields text[])
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select p_namespace||':sha256:'||encode(sha256(convert_to(array_to_json(p_fields)::text,'UTF8')),'hex');
$function$
;

CREATE OR REPLACE FUNCTION public.watcher_batch_receipt(b watcher_batches, p_replayed boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('batch_id',b.id,'source_id',b.source_id,'status',b.status,'state_version',b.state_version,'checkpoint_advanced',b.checkpoint_advanced,'replayed',p_replayed);
$function$
;

CREATE OR REPLACE FUNCTION public.watcher_exact_object(v jsonb, fields text[])
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select jsonb_typeof(v) = 'object' and v ?& fields and v - fields = '{}'::jsonb;
$function$
;

CREATE OR REPLACE FUNCTION public.watcher_hosts_ok(v jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare h jsonb;
begin
 if jsonb_typeof(v) <> 'array' or jsonb_array_length(v) not between 1 and 20 then return false; end if;
 for h in select value from jsonb_array_elements(v) loop
  if jsonb_typeof(h) <> 'string' or not public.watcher_url_ok('https://' || (h #>> '{}') || '/') or (h #>> '{}') ~ '[/?:@]' then return false; end if;
 end loop;
 return true;
end $function$
;

CREATE OR REPLACE FUNCTION public.watcher_strings_ok(v jsonb, required text[], nullable text[])
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare k text;
begin
 foreach k in array required loop if jsonb_typeof(v->k) is distinct from 'string' then return false; end if; end loop;
 foreach k in array nullable loop if jsonb_typeof(v->k) not in ('string','null') or not(v?k) then return false; end if; end loop;
 return true;
end $function$
;

CREATE OR REPLACE FUNCTION public.watcher_text_ok(v text, max_length integer)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select v is not null and length(btrim(v)) > 0 and length(v)+length(regexp_replace(v,U&'[^\+010000-\+10FFFF]','','g')) <= max_length and v !~ '[[:cntrl:]]';
$function$
;

CREATE OR REPLACE FUNCTION public.watcher_url_ok(v text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select public.watcher_text_ok(v,2048) and v ~ '^https://[a-z0-9][a-z0-9.-]*\.[a-z][a-z0-9-]*(/|[?]|$)' and v !~ '[[:space:]\\#]' and split_part(split_part(v,'://',2),'/',1) !~ '@';
$function$

set check_function_bodies=on;

